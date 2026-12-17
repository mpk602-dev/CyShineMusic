import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/apple_music_service.dart';
import '../models/enums.dart';
import '../models/music_info.dart';
import '../models/music_url.dart';
import '../services/app_logger.dart';
import '../storage/apple_music_card_store.dart';
import '../storage/wy_cookie_store.dart';
import '../storage/tx_cookie_store.dart';
import 'music_source_controller.dart';
import 'music_source_models.dart';
import 'music_source_runtime.dart';
import 'music_source_store.dart';
import 'builtin_tx_source.dart';
import 'builtin_wy_source.dart';
import 'apple_music_resolver.dart';

typedef MusicSourceUrlConsumer<T> =
    Future<T> Function(MusicSourceRecord source, MusicUrl url);

abstract interface class MusicUrlResolver {
  Future<MusicUrl> resolve({
    required MusicInfo music,
    required Quality quality,
  });

  Future<Quality> highestQualityFor(MusicInfo music);

  Future<MusicSourceFallbackResult<T>> useFirstAvailable<T>({
    required MusicInfo music,
    required Quality quality,
    required MusicSourceUrlConsumer<T> use,
    Set<String> excludedSourceIds = const <String>{},
    bool Function()? isCancelled,
    bool Function(Object error)? shouldFallbackOnConsumerError,
  });
}

class LocalMusicUrlResolver implements MusicUrlResolver {
  const LocalMusicUrlResolver(
    this._ref, [
    this._appleMusicSelection,
    this._builtinResolver,
  ]);

  final Ref _ref;
  final Future<AppleMusicService>? _appleMusicSelection;

  /// Last-resort URL resolver that does not depend on a user script. Only used
  /// after every enabled script has failed for the track.
  final Future<MusicUrl?> Function(MusicInfo music, Quality quality)?
  _builtinResolver;

  @override
  Future<MusicUrl> resolve({
    required MusicInfo music,
    required Quality quality,
  }) async {
    final result = await useFirstAvailable<MusicUrl>(
      music: music,
      quality: quality,
      use: (_, url) async => url,
    );
    return result.value;
  }

  @override
  Future<Quality> highestQualityFor(MusicInfo music) async {
    if (music.source == MusicSource.am) {
      return highestAppleMusicQuality(
        _ref,
        music,
        selection: _appleMusicSelection,
      );
    }
    final sourceState = await _ref.read(musicSourceControllerProvider.future);
    final builtin = builtinRecordFor(music.source);
    final candidates = sourceState.enabledFor(music.source);
    if (candidates.isEmpty) {
      // No script for this platform: the built-in resolver is still a usable
      // source, so ask it for its ceiling instead of refusing to play.
      if (builtin == null) {
        if (sourceState.enabledRecords.isEmpty) {
          throw const MusicSourceRuntimeException('请先在设置中导入并启用音源');
        }
        throw MusicSourceRuntimeException('已启用的音源均不支持${music.source.label}');
      }
      return highestMusicSourceQuality(
        sourceQualities: builtin.qualitiesFor(music.source),
        trackQualities: music.sortedQualities.map((item) => item.type),
      );
    }
    return highestMusicSourceQuality(
      sourceQualities: candidates.expand(
        (source) => source.qualitiesFor(music.source),
      ),
      trackQualities: music.sortedQualities.map((item) => item.type),
    );
  }

  @override
  Future<MusicSourceFallbackResult<T>> useFirstAvailable<T>({
    required MusicInfo music,
    required Quality quality,
    required MusicSourceUrlConsumer<T> use,
    Set<String> excludedSourceIds = const <String>{},
    bool Function()? isCancelled,
    bool Function(Object error)? shouldFallbackOnConsumerError,
  }) async {
    if (music.source == MusicSource.am) {
      return useAppleMusic(
        _ref,
        music: music,
        quality: quality,
        use: use,
        excludedSourceIds: excludedSourceIds,
        isCancelled: isCancelled,
        shouldFallbackOnConsumerError: shouldFallbackOnConsumerError,
        selection: _appleMusicSelection,
      );
    }
    final sourceState = await _ref.read(musicSourceControllerProvider.future);
    final supported = sourceState.enabledFor(music.source);
    if (supported.isEmpty && builtinRecordFor(music.source) == null) {
      if (sourceState.enabledRecords.isEmpty) {
        throw const MusicSourceRuntimeException('请先在设置中导入并启用音源');
      }
      throw MusicSourceRuntimeException('已启用的音源均不支持${music.source.label}');
    }
    // Empty here is fine: the loop below is skipped and `_useBuiltin` answers.
    final sources = supported;

    final failures = <MusicSourceAttemptFailure>[];
    final qualityCandidates = musicSourceQualityFallbacks(
      requested: quality,
      sourceQualities: sources.expand(
        (source) => source.qualitiesFor(music.source),
      ),
    );
    final scripts = <String, String>{};
    outer:
    for (final resolvedQuality in qualityCandidates) {
      final attemptedSourceIds = <String>[];
      for (final source in sources) {
        // A late playback failure excludes this source only at the quality
        // that just failed. The same source must remain eligible after the
        // resolver downgrades to the next quality.
        if (resolvedQuality == quality &&
            excludedSourceIds.contains(source.id)) {
          continue;
        }
        final sourceQualities = source.qualitiesFor(music.source);
        final supportsQuality = sourceQualities.isEmpty
            ? resolvedQuality == quality
            : sourceQualities.contains(resolvedQuality);
        if (!supportsQuality) continue;
        if (isCancelled?.call() ?? false) {
          throw const MusicSourceFallbackCancelledException();
        }
        attemptedSourceIds.add(source.id);
        var consumerStarted = false;
        try {
          var script = scripts[source.id];
          if (script == null) {
            script = await _ref
                .read(musicSourceStoreProvider)
                .readScript(source.id);
            scripts[source.id] = script;
          }
          final url = await _ref
              .read(musicSourceRuntimeProvider)
              .resolveWithSource(
                record: source,
                script: script,
                music: music,
                quality: resolvedQuality,
              );
          if (isCancelled?.call() ?? false) {
            throw const MusicSourceFallbackCancelledException();
          }
          consumerStarted = true;
          final value = await use(source, url);
          if (isCancelled?.call() ?? false) {
            throw const MusicSourceFallbackCancelledException();
          }
          return MusicSourceFallbackResult(
            source: source,
            value: value,
            attemptedSourceIds: List.unmodifiable(attemptedSourceIds),
          );
        } on MusicSourceFallbackCancelledException {
          rethrow;
        } catch (error, stackTrace) {
          if (consumerStarted &&
              shouldFallbackOnConsumerError != null &&
              !shouldFallbackOnConsumerError(error)) {
            rethrow;
          }
          failures.add(
            MusicSourceAttemptFailure(
              source: source,
              quality: resolvedQuality,
              error: error,
            ),
          );
          await AppLogger.write(
            'music-source',
            'fallback failed source=${source.name} '
                'quality=${resolvedQuality.code} song=${music.name}: $error\n'
                '$stackTrace',
          );
          if (isCancelled?.call() ?? false) {
            throw const MusicSourceFallbackCancelledException();
          }
          // A script whose upstream host is unreachable will burn the whole
          // request timeout on every remaining script. Stop after the first
          // transport failure and let the built-in resolver have a turn.
          if (!consumerStarted && _isTransportFailure(error)) break outer;
        }
      }
    }
    final builtin = await _useBuiltin(
      music: music,
      qualityCandidates: qualityCandidates,
      use: use,
      isCancelled: isCancelled,
    );
    if (builtin != null) return builtin;
    throw MusicSourceFallbackException(failures);
  }

  /// Tries the in-app resolver for platforms that ship one, so a stale script
  /// degrades that platform instead of silencing it. Failures here are logged
  /// but never replace the script failures already collected.
  ///
  /// [builtinRecordFor] decides which platforms qualify; the injected closure
  /// is expected to answer null for anything it does not cover.
  Future<MusicSourceFallbackResult<T>?> _useBuiltin<T>({
    required MusicInfo music,
    required List<Quality> qualityCandidates,
    required MusicSourceUrlConsumer<T> use,
    bool Function()? isCancelled,
  }) async {
    final resolve = _builtinResolver;
    final record = builtinRecordFor(music.source);
    if (resolve == null || record == null) return null;
    for (final quality in qualityCandidates) {
      if (isCancelled?.call() ?? false) return null;
      MusicUrl? url;
      try {
        url = await resolve(music, quality);
      } catch (error, stackTrace) {
        await AppLogger.write(
          'music-source',
          'builtin failed quality=${quality.code} song=${music.name}: $error\n'
          '$stackTrace',
        );
        continue;
      }
      if (url == null || url.url.trim().isEmpty) continue;
      try {
        final value = await use(record, url);
        await AppLogger.write(
          'music-source',
          'builtin fallback hit song=${music.name} '
              'quality=${url.type?.code ?? quality.code}',
        );
        return MusicSourceFallbackResult(
          source: record,
          value: value,
          attemptedSourceIds: [record.id],
        );
      } catch (error, stackTrace) {
        if (error is MusicSourceFallbackCancelledException) rethrow;
        await AppLogger.write(
          'music-source',
          'builtin consumer failed song=${music.name}: $error\n$stackTrace',
        );
        if (isCancelled?.call() ?? false) return null;
      }
    }
    return null;
  }
}

/// Whether [error] looks like a transport problem (DNS, refused connection,
/// timeout) rather than the script answering with a bad result. Used to stop
/// walking sibling scripts once the path to a host is clearly dead.
final _transportFailurePattern = RegExp(
  r'failed host lookup|socketexception|connection (errored|error|refused|reset|'
  r'closed|abort|timed out|timeout)|network is unreachable|no route to host|'
  r'no address associated|software caused connection abort|timed out|timeout|'
  r'handshake|超时|网络|无法连接',
  caseSensitive: false,
);

bool _isTransportFailure(Object error) =>
    _transportFailurePattern.hasMatch(error.toString());

class MusicSourceFallbackResult<T> {  const MusicSourceFallbackResult({
    required this.source,
    required this.value,
    this.attemptedSourceIds = const [],
  });

  final MusicSourceRecord source;
  final T value;
  final List<String> attemptedSourceIds;
}

class MusicSourceAttemptFailure {
  const MusicSourceAttemptFailure({
    required this.source,
    required this.error,
    this.quality,
  });

  final MusicSourceRecord source;
  final Object error;
  final Quality? quality;
}

class MusicSourceFallbackException implements Exception {
  const MusicSourceFallbackException(this.failures);

  final List<MusicSourceAttemptFailure> failures;

  @override
  String toString() {
    if (failures.isEmpty) return '所有已启用音源均无法播放这首歌';
    final last = failures.last;
    final quality = last.quality;
    final suffix = quality == null ? '' : ' ${quality.code}';
    return '所有已启用音源均无法播放这首歌（已尝试 ${failures.length} 次）：'
        '${last.source.name}$suffix：${last.error}';
  }
}

class MusicSourceFallbackCancelledException implements Exception {
  const MusicSourceFallbackCancelledException();
}

Quality chooseMusicSourceQuality({
  required Quality requested,
  required Iterable<Quality> sourceQualities,
  required Iterable<Quality> trackQualities,
}) {
  final rankedSupported = rankMusicSourceQualities(sourceQualities);
  if (rankedSupported.isEmpty) return requested;
  final supported = rankedSupported.toSet();

  // The active source is the authority for requests it explicitly supports.
  // Search metadata is often incomplete and must not silently downgrade one.
  if (supported.contains(requested)) return requested;

  final available = trackQualities.toSet();
  final candidates = [
    for (final quality in rankedSupported)
      if (available.isEmpty || available.contains(quality)) quality,
  ];
  if (candidates.isEmpty) {
    throw const MusicSourceRuntimeException('歌曲与音源没有可用的共同音质');
  }
  final requestedRank = kQualityRank.indexOf(requested);
  for (final quality in candidates) {
    if (kQualityRank.indexOf(quality) >= requestedRank) return quality;
  }
  return candidates.first;
}

List<Quality> musicSourceQualityFallbacks({
  required Quality requested,
  required Iterable<Quality> sourceQualities,
}) {
  final supported = sourceQualities.toSet();
  final requestedRank = kQualityRank.indexOf(requested);
  return List<Quality>.unmodifiable([
    requested,
    for (var index = requestedRank + 1; index < kQualityRank.length; index++)
      if (supported.contains(kQualityRank[index])) kQualityRank[index],
  ]);
}

Quality highestMusicSourceQuality({
  required Iterable<Quality> sourceQualities,
  required Iterable<Quality> trackQualities,
}) {
  final rankedSource = rankMusicSourceQualities(sourceQualities);
  if (rankedSource.isNotEmpty) return rankedSource.first;

  final rankedTrack = rankMusicSourceQualities(trackQualities);
  return rankedTrack.isEmpty ? Quality.k128 : rankedTrack.first;
}

List<Quality> rankMusicSourceQualities(Iterable<Quality> qualities) {
  final values = qualities.toSet();
  return [
    for (final quality in kQualityRank)
      if (values.contains(quality)) quality,
  ];
}

/// Source record for a platform that ships an in-app resolver. Null means the
/// platform has none, and the fallback is skipped entirely.
MusicSourceRecord? builtinRecordFor(MusicSource source) => switch (source) {
  MusicSource.tx => BuiltinTxSource.record,
  MusicSource.wy => BuiltinWySource.record,
  _ => null,
};

/// The built-in fallback, bound to whatever QQ session is stored. Reading the
/// cookie lazily keeps the resolver usable before the store has finished
/// loading, and picks up a login made while the app is running.
Future<MusicUrl?> _builtinWithSession(
  Ref ref,
  MusicInfo music,
  Quality quality,
) async {
  switch (music.source) {
    case MusicSource.tx:
      final cookie = await ref.read(txCookieProvider.future);
      return BuiltinTxSource.resolve(music, quality, cookie: cookie);
    case MusicSource.wy:
      final cookie = await ref.read(wyCookieProvider.future);
      return BuiltinWySource.resolve(music, quality, cookie: cookie?.raw);
    default:
      return null;
  }
}

final musicUrlResolverProvider = Provider<MusicUrlResolver>(
  (ref) => LocalMusicUrlResolver(
    ref,
    null,
    (music, quality) => _builtinWithSession(ref, music, quality),
  ),
);

MusicUrlResolver readMusicUrlResolverForTrack(Ref ref, MusicSource source) {
  final resolver = ref.read(musicUrlResolverProvider);
  if (source != MusicSource.am || resolver is! LocalMusicUrlResolver) {
    return resolver;
  }
  // Read together with MusicApi so audio and metadata share the service even
  // if the user changes it during HLS preparation or metadata embedding.
  return LocalMusicUrlResolver(
    ref,
    ref.read(appleMusicServiceProvider.future),
    (music, quality) => _builtinWithSession(ref, music, quality),
  );
}
