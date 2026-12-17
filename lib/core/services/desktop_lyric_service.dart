import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/player/lyric_parser.dart';
import '../../features/player/player_controller.dart';
import '../storage/settings_store.dart';

const String _kChannel = 'cy_shine_music/desktop_lyric';

/// Wraps the native floating-lyric window. All calls are best effort: the
/// overlay is an optional car/phone feature and must never break playback.
class DesktopLyricBridge {
  DesktopLyricBridge(this._channel);

  final MethodChannel _channel;

  Future<bool> hasPermission() async {
    try {
      return await _channel.invokeMethod<bool>('hasPermission') ?? false;
    } on Object catch (error) {
      debugPrint('desktop lyric hasPermission failed: $error');
      return false;
    }
  }

  Future<void> requestPermission() async {
    try {
      await _channel.invokeMethod<void>('requestPermission');
    } on Object catch (error) {
      debugPrint('desktop lyric requestPermission failed: $error');
    }
  }

  Future<bool> show({
    required Map<String, dynamic> config,
    required List<Map<String, dynamic>> lines,
    required int positionMs,
    required bool playing,
  }) async {
    try {
      return await _channel.invokeMethod<bool>('show', <String, dynamic>{
            'config': config,
            'lines': lines,
            'position': positionMs,
            'playing': playing,
          }) ??
          false;
    } on Object catch (error) {
      debugPrint('desktop lyric show failed: $error');
      return false;
    }
  }

  Future<void> hide() => _call('hide');

  Future<void> setLyrics(List<Map<String, dynamic>> lines) =>
      _call('setLyrics', <String, dynamic>{'lines': lines});

  Future<void> setPlaying(int positionMs, bool playing) => _call(
    'setPlaying',
    <String, dynamic>{'position': positionMs, 'playing': playing},
  );

  Future<void> pause() => _call('pause');

  Future<void> updateConfig(Map<String, dynamic> config) =>
      _call('updateConfig', <String, dynamic>{'config': config});

  Future<void> _call(String method, [Object? arguments]) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on Object catch (error) {
      debugPrint('desktop lyric $method failed: $error');
    }
  }
}

final desktopLyricBridgeProvider = Provider<DesktopLyricBridge>((ref) {
  return DesktopLyricBridge(const MethodChannel(_kChannel));
});

/// Converts the already-parsed Flutter lyrics into the flat payload the
/// native overlay draws from. Word timings are absolute milliseconds.
List<Map<String, dynamic>> serializeDesktopLyrics(KaraokeLyrics lyrics) {
  return <Map<String, dynamic>>[
    for (final line in lyrics.lines)
      <String, dynamic>{
        'text': line.text,
        'startMs': line.startMs,
        'endMs': line.endMs,
        'translation': line.translation,
        'roman': line.roman,
        'words': <Map<String, dynamic>>[
          for (final word in line.words)
            <String, dynamic>{
              'text': word.text,
              'startMs': word.startMs,
              'endMs': word.endMs,
            },
        ],
      },
  ];
}

/// Keeps the native window in sync with player state and settings.
/// Mounted once by the shell; never auto-disposed.
final desktopLyricControllerProvider = Provider<DesktopLyricController>((ref) {
  final controller = DesktopLyricController(
    ref,
    ref.read(desktopLyricBridgeProvider),
  );
  ref.onDispose(controller.dispose);
  return controller;
});

class DesktopLyricController {
  DesktopLyricController(this._ref, this._bridge) {
    _ref.listen<AppSettings>(settingsProvider, (previous, settings) {
      _settings = settings.desktopLyricSettings;
      _onSettingsChanged(previous?.desktopLyricSettings);
    });
    _ref.listen<PlayerState>(playerControllerProvider, (previous, state) {
      _onPlayerChanged(previous, state);
    });
    _settings = _ref.read(settingsProvider).desktopLyricSettings;
    _bridge._channel.setMethodCallHandler(_handleNativeCall);
    // The process may have been killed while the feature was enabled. On the
    // next launch nothing "changes", so the listeners above never fire and the
    // native overlay (whose state was reset) would stay hidden until the user
    // toggles the switch. Restore the persisted state proactively.
    if (_settings.enabled) {
      Timer(const Duration(milliseconds: 300), () {
        if (!_disposed && _settings.enabled) unawaited(_start());
      });
    }
  }

  final Ref _ref;
  final DesktopLyricBridge _bridge;
  DesktopLyricSettings _settings = const DesktopLyricSettings();
  bool _nativeShowing = false;
  String? _lastLyricIdentity;
  bool _lastPlaying = false;
  int _lastPositionMs = 0;
  Timer? _syncTimer;
  bool _disposed = false;

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onPositionChanged') {
      final args = call.arguments as Map<dynamic, dynamic>?;
      if (args == null) return null;
      final x = (args['x'] as num?)?.toInt();
      final y = (args['y'] as num?)?.toInt();
      if (x == null || y == null || x == _settings.x && y == _settings.y) {
        return null;
      }
      await _ref
          .read(settingsProvider.notifier)
          .updateDesktopLyricSettings(
            (current) => current.copyWith(x: x, y: y),
          );
    }
    return null;
  }

  void _onSettingsChanged(DesktopLyricSettings? previous) {
    if (_disposed) return;
    if (_settings.enabled != (previous?.enabled ?? false)) {
      if (_settings.enabled) {
        unawaited(_start());
      } else {
        unawaited(_stop());
      }
      return;
    }
    if (!_settings.enabled) return;
    if (previous == null || previous != _settings) {
      unawaited(_bridge.updateConfig(_settings.toNativeMap()));
    }
  }

  void _onPlayerChanged(PlayerState? previous, PlayerState state) {
    if (_disposed || !_settings.enabled) return;
    final identity = _lyricIdentity(state);
    final positionMs = state.position.inMilliseconds;
    if (identity != _lastLyricIdentity) {
      _lastLyricIdentity = identity;
      unawaited(_pushLyrics(state));
    }
    if (state.playing != _lastPlaying || _jumpDetected(positionMs)) {
      _lastPlaying = state.playing;
      _lastPositionMs = positionMs;
      unawaited(_bridge.setPlaying(positionMs, state.playing));
      _syncTimer?.cancel();
      if (state.playing) {
        _syncTimer = Timer.periodic(const Duration(seconds: 5), (_) {
          final current = _ref.read(playerControllerProvider);
          if (current.playing) {
            unawaited(
              _bridge.setPlaying(current.position.inMilliseconds, true),
            );
          }
        });
      }
    } else {
      _lastPositionMs = positionMs;
    }
  }

  bool _jumpDetected(int positionMs) =>
      (positionMs - _lastPositionMs).abs() > 2500;

  String _lyricIdentity(PlayerState state) =>
      '${state.track?.id ?? ''}|${state.lyrics.lines.length}|${state.lyrics.lines.isEmpty ? 0 : state.lyrics.lines.first.startMs}';

  Future<void> _pushLyrics(PlayerState state) async {
    await _bridge.setLyrics(serializeDesktopLyrics(state.lyrics));
  }

  Future<void> _start() async {
    if (!_settings.enabled) return;
    final granted = await _bridge.hasPermission();
    if (!granted) {
      await _bridge.requestPermission();
      return;
    }
    final state = _ref.read(playerControllerProvider);
    _lastLyricIdentity = _lyricIdentity(state);
    _lastPlaying = state.playing;
    _lastPositionMs = state.position.inMilliseconds;
    _nativeShowing = await _bridge.show(
      config: _settings.toNativeMap(),
      lines: serializeDesktopLyrics(state.lyrics),
      positionMs: _lastPositionMs,
      playing: state.playing,
    );
    if (_nativeShowing && state.playing) {
      _syncTimer?.cancel();
      _syncTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        final current = _ref.read(playerControllerProvider);
        if (current.playing) {
          unawaited(_bridge.setPlaying(current.position.inMilliseconds, true));
        }
      });
    }
  }

  Future<void> _stop() async {
    _syncTimer?.cancel();
    _syncTimer = null;
    _nativeShowing = false;
    _lastLyricIdentity = null;
    await _bridge.hide();
  }

  void dispose() {
    _disposed = true;
    _syncTimer?.cancel();
    _bridge._channel.setMethodCallHandler(null);
    unawaited(_bridge.hide());
  }
}
