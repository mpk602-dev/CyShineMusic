import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cy_shine_music/core/models/enums.dart';
import 'package:cy_shine_music/core/music_sources/bundled_music_sources.dart';
import 'package:cy_shine_music/core/music_sources/music_source_metadata_parser.dart';
import 'package:cy_shine_music/core/music_sources/music_source_models.dart';
import 'package:cy_shine_music/core/music_sources/music_source_store.dart';
import 'package:cy_shine_music/core/storage/settings_store.dart';

const _script = '''/*!
 * @name 测试内置音源
 * @description bundled source fixture
 * @version v1.0.0
 * @author tester
 */
send('inited', { status: true, sources: {} });
''';

const _assetPath = 'assets/music_sources/lianlan.js';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory scriptsDirectory;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    scriptsDirectory = await Directory.systemTemp.createTemp(
      'cyshine_bundled_source_test_',
    );
  });

  tearDown(() async {
    if (await scriptsDirectory.exists()) {
      await scriptsDirectory.delete(recursive: true);
    }
  });

  test('first launch imports the bundled script and enables it', () async {
    final container = await _container(scriptsDirectory);
    addTearDown(container.dispose);

    final result = await seedBundledMusicSources(
      container,
      bundle: _FakeBundle({_assetPath: _script}),
    );
    final id = _idOf(_script);

    expect(result.added, [id]);
    final state = await container.read(musicSourceStoreProvider).load();
    expect(state.records.map((record) => record.id), [id]);
    // Bundled first so paid quality is tried before the in-app resolver.
    expect(state.enabledIds, [id]);
    // Left at 0 so MusicSourceController.build initializes the script and
    // stores the capabilities it declares.
    expect(state.records.single.capabilitiesVersion, 0);
    expect(state.records.single.origin, kBundledMusicSourceOrigin);
    final script = await container
        .read(musicSourceStoreProvider)
        .readScript(id);
    expect(script, _script);
  });

  test('second launch does not import it again', () async {
    final container = await _container(scriptsDirectory);
    addTearDown(container.dispose);
    final bundle = _FakeBundle({_assetPath: _script});

    await seedBundledMusicSources(container, bundle: bundle);
    final again = await seedBundledMusicSources(container, bundle: bundle);

    expect(again.changed, isFalse);
    expect(again.added, isEmpty);
  });

  test('an imported copy is never overwritten', () async {
    final id = _idOf(_script);
    final store = _TestMusicSourceStore(
      await SharedPreferences.getInstance(),
      scriptsDirectory,
    );
    const localScript = '''/*!
 * @name 测试内置音源
 * @version v9.9.9
 * @author tester
 */
''';
    await store.writeScript(id, localScript);
    await store.save(
      MusicSourceState(
        records: [
          MusicSourceRecord(
            id: id,
            name: '测试内置音源',
            description: '',
            author: 'tester',
            homepage: '',
            version: 'v9.9.9',
            origin: 'https://example.com/source.js',
            importedAt: DateTime.utc(2026, 1, 1),
            updatedAt: DateTime.utc(2026, 1, 1),
            capabilities: const <MusicSource, List<Quality>>{},
          ),
        ],
        enabledIds: [id],
      ),
    );

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(await SharedPreferences.getInstance()),
        musicSourceStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(container.dispose);

    final result = await seedBundledMusicSources(
      container,
      bundle: _FakeBundle({_assetPath: _script}),
    );

    expect(result.added, isEmpty);
    expect(result.skipped, [id]);
    expect(await store.readScript(id), localScript);
  });
}

Future<ProviderContainer> _container(Directory scriptsDirectory) async {
  final preferences = await SharedPreferences.getInstance();
  return ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(preferences),
      musicSourceStoreProvider.overrideWithValue(
        _TestMusicSourceStore(preferences, scriptsDirectory),
      ),
    ],
  );
}

String _idOf(String script) => musicSourceId(parseMusicSourceMetadata(script));

class _TestMusicSourceStore extends MusicSourceStore {
  _TestMusicSourceStore(super.preferences, this.scriptsDirectory);

  final Directory scriptsDirectory;

  @override
  Future<File> scriptFile(String id) async {
    return File('${scriptsDirectory.path}${Platform.pathSeparator}$id.js');
  }
}

class _FakeBundle extends CachingAssetBundle {
  _FakeBundle(this.files);

  final Map<String, String> files;

  @override
  Future<ByteData> load(String key) async {
    final value = files[key];
    if (value == null) {
      throw FlutterError('missing asset $key');
    }
    return ByteData.sublistView(utf8.encode(value));
  }
}
