import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cy_shine_music/core/api/music_api.dart';
import 'package:cy_shine_music/core/models/download_capabilities.dart';
import 'package:cy_shine_music/core/models/enums.dart';
import 'package:cy_shine_music/core/models/music_info.dart';
import 'package:cy_shine_music/core/models/online_collection_kind.dart';
import 'package:cy_shine_music/core/models/playlist_info.dart';
import 'package:cy_shine_music/core/music_sources/music_source_controller.dart';
import 'package:cy_shine_music/core/storage/settings_store.dart';
import 'package:cy_shine_music/core/sdk/wy_sdk.dart';
import 'package:cy_shine_music/core/sdk/wy_session_check.dart';
import 'package:cy_shine_music/core/storage/wy_cookie_store.dart';
import 'package:cy_shine_music/features/downloads/download_history_entry.dart';
import 'package:cy_shine_music/features/player/player_audio_handler.dart';
import 'package:cy_shine_music/features/player/player_controller.dart';
import 'package:cy_shine_music/features/player/widgets/player_daily_sheet.dart';

import 'helpers/prism_test_environment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('daily sheet lists the platform picks without leaving the host '
      'page', (tester) async {
    final harness = await _pumpHarness(tester);

    await tester.tap(find.byKey(const ValueKey('open-daily')));
    await _settle(tester);

    expect(find.byKey(const ValueKey('player-daily-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('player-daily-list')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('player-daily-track-tx-tx-s1')),
      findsOneWidget,
    );
    // The point of the sheet: the page underneath is untouched.
    expect(find.text('host-page'), findsOneWidget);
    expect(harness.api.requested, [MusicSource.tx]);
  });

  testWidgets('switching platform inside the sheet reloads the other list', (
    tester,
  ) async {
    final harness = await _pumpHarness(tester);

    await tester.tap(find.byKey(const ValueKey('open-daily')));
    await _settle(tester);

    await tester.tap(find.text('网易云'));
    await _settle(tester);

    expect(harness.api.requested, [MusicSource.tx, MusicSource.wy]);
    expect(
      find.byKey(const ValueKey('player-daily-track-wy-wy-s1')),
      findsOneWidget,
    );
    expect(find.text('未登录网易云，这里是公共推荐'), findsOneWidget);
  });

  testWidgets('daily sheet opens scrolled to the playing song', (tester) async {
    final harness = await _pumpHarness(tester);
    harness.controller.setStateForTest(
      const PlayerState(
        track: PlayerTrack(
          // Remote tracks carry the ":remote" suffix; the sheet has to match it.
          id: 'tx:tx-s25:remote',
          kind: PlayerTrackKind.remote,
          title: 'tx 歌曲25',
          artist: '歌手25',
          album: '每日专辑',
          sourceLabel: 'QQ',
          qualityLabel: '320k',
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('open-daily')));
    await _settle(tester);

    final list = find.byKey(const ValueKey('player-daily-list'));
    final row = find.byKey(const ValueKey('player-daily-track-tx-tx-s25'));
    expect(row, findsOneWidget);

    final listRect = tester.getRect(list);
    final rowRect = tester.getRect(row);
    expect(rowRect.top, greaterThanOrEqualTo(listRect.top - 1));
    expect(rowRect.bottom, lessThanOrEqualTo(listRect.bottom + 1));

    // The playing row is marked, not just scrolled to.
    expect(
      find.descendant(of: row, matching: find.byIcon(Icons.graphic_eq_rounded)),
      findsOneWidget,
    );

    final controller = tester.widget<ListView>(list).controller!;
    expect(controller.offset, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('an expired session says so instead of blaming 未登录', (
    tester,
  ) async {
    final harness = await _pumpHarness(
      tester,
      loggedIn: true,
      validity: WySessionValidity.expired,
    );
    expect(harness.api, isNotNull);

    await tester.tap(find.byKey(const ValueKey('open-daily')));
    await _settle(tester);
    await tester.tap(find.text('网易云'));
    await _settle(tester);

    expect(find.text('网易云登录已失效，这里是公共推荐'), findsOneWidget);
    expect(find.text('未登录网易云，这里是公共推荐'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a pick queues the whole daily list and closes', (
    tester,
  ) async {
    final harness = await _pumpHarness(tester);

    await tester.tap(find.byKey(const ValueKey('open-daily')));
    await _settle(tester);

    await tester.tap(find.byKey(const ValueKey('player-daily-track-tx-tx-s2')));
    await _settle(tester);

    final played = harness.controller.played;
    expect(played, isNotNull);
    expect(played!.entry.musicId, 'tx-s2');
    expect(played.queue, hasLength(30));
    expect(played.queue.first.musicId, 'tx-s1');
    expect(find.byKey(const ValueKey('player-daily-sheet')), findsNothing);
    expect(find.text('host-page'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _Harness {
  _Harness({required this.api, required this.controller});

  final _FakeDailyApi api;
  final _RecordingController controller;
}

/// Sheets animate continuously (drag-handle shimmer), so `pumpAndSettle`
/// would never return. Advance a fixed number of frames instead.
Future<void> _settle(WidgetTester tester) async {
  for (var index = 0; index < 10; index++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<_Harness> _pumpHarness(
  WidgetTester tester, {
  bool loggedIn = false,
  WySessionValidity validity = WySessionValidity.unknown,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1080, 608);
  addTearDown(() {
    tester.view.resetDevicePixelRatio();
    tester.view.resetPhysicalSize();
  });

  final preferences = await SharedPreferences.getInstance();
  final audioHandler = PlayerAudioHandler();
  addTearDown(() => audioHandler.disposeHandler());

  final api = _FakeDailyApi();
  late _RecordingController controller;

  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(preferences),
      playerAudioHandlerProvider.overrideWithValue(audioHandler),
      musicApiProvider.overrideWithValue(api),
      downloadCapabilitiesProvider.overrideWithValue(
        AsyncValue.data(
          const DownloadCapabilities(
            sources: {
              MusicSource.tx: [Quality.k320],
              MusicSource.wy: [Quality.k320],
            },
            availableSources: [MusicSource.tx, MusicSource.wy],
          ),
        ),
      ),
      wyCookieProvider.overrideWith(
        loggedIn ? _LoggedInController.new : _NoCookieController.new,
      ),
      wySessionValidityProvider.overrideWith((ref) => validity),
      // Never hit the network from a widget test.
      wySessionVerifierProvider.overrideWithValue((cookie) async => null),
      playerControllerProvider.overrideWith(
        (ref) => controller = _RecordingController(ref),
      ),
    ],
  );
  addTearDown(container.dispose);
  // Force the override to run now: nothing else touches the controller.
  container.read(playerControllerProvider.notifier);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        ),
        builder: buildPrismTestEnvironment,
        home: const Scaffold(body: _SheetHost()),
      ),
    ),
  );

  await _settle(tester);
  return _Harness(api: api, controller: controller);
}

class _SheetHost extends ConsumerWidget {
  const _SheetHost();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('host-page'),
          TextButton(
            key: const ValueKey('open-daily'),
            onPressed: () => showPlayerDailySheet(context, ref, MusicSource.tx),
            child: const Text('打开每日'),
          ),
        ],
      ),
    );
  }
}

class _FakeDailyApi extends MusicApi {
  final List<MusicSource> requested = <MusicSource>[];

  @override
  Future<PlaylistInfo> getCollection({
    required MusicSource source,
    required String id,
    required OnlineCollectionKind kind,
    int? maxTracks,
  }) async {
    requested.add(source);
    return PlaylistInfo(
      id: id,
      name: '每日30首',
      source: source,
      trackCount: 30,
      tracks: [for (var index = 1; index <= 30; index++) _track(source, index)],
    );
  }

  static MusicInfo _track(MusicSource source, int index) {
    final musicId = '${source.code}-s$index';
    return MusicInfo.fromJson({
      'id': musicId,
      'name': '${source.label} 歌曲$index',
      'singer': '歌手$index',
      'source': source.code,
      'interval': '03:${index.toString().padLeft(2, '0')}',
      'meta': {
        'songId': musicId,
        'albumName': '每日专辑',
        'qualitys': [
          {'type': Quality.k320.code, 'size': '9.48 MB'},
        ],
      },
    });
  }
}

class _NoCookieController extends WyCookieController {
  @override
  Future<WyCookie?> build() async => null;
}

class _LoggedInController extends WyCookieController {
  @override
  Future<WyCookie?> build() async {
    const cookie = WyCookie(raw: 'MUSIC_U=abc', nickname: '小栖');
    WySession.cookie = cookie.raw;
    return cookie;
  }
}

class _RecordingController extends PlayerController {
  _RecordingController(super.ref);

  ({DownloadHistoryEntry entry, List<DownloadHistoryEntry> queue})? played;

  void setStateForTest(PlayerState next) => state = next;

  @override
  Future<void> playFromPlaylistQueue(
    DownloadHistoryEntry entry,
    List<DownloadHistoryEntry> queue, {
    String? playlistId,
  }) async {
    played = (entry: entry, queue: queue);
  }
}
