import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/enums.dart';
import '../services/app_logger.dart';
import '../storage/settings_store.dart';
import 'music_source_metadata_parser.dart';
import 'music_source_models.dart';
import 'music_source_store.dart';

/// Bump this whenever a script under `assets/music_sources/` changes, so an
/// already-installed build runs the seeding pass again. Deleting a bundled
/// source from the app is respected until the next bump.
const int kBundledMusicSourcesRevision = 1;

const String _revisionKey = 'bundled_music_sources_revision_v1';

/// Written into the record's origin. Deliberately not an HTTP URL: the update
/// check then skips URL comparison and defers to the script's own update
/// channel, which is what a paid source expects.
const String kBundledMusicSourceOrigin = '内置音源';

/// Scripts shipped inside the APK. They are imported and enabled on first
/// launch so a fresh install plays without the user importing anything.
const List<String> kBundledMusicSourceAssets = <String>[
  'assets/music_sources/lianlan.js',
];

class BundledMusicSourceResult {
  const BundledMusicSourceResult({required this.added, required this.skipped});

  static const empty = BundledMusicSourceResult(added: [], skipped: []);

  /// Ids written to the store during this pass.
  final List<String> added;

  /// Ids already present, so nothing was overwritten.
  final List<String> skipped;

  bool get changed => added.isNotEmpty;
}

/// Copies the bundled scripts into the music source store and enables them.
///
/// The new record is stored with an empty capability map and
/// [capabilitiesVersion] 0, which makes `MusicSourceController.build` initialize
/// the script and persist its real capabilities on the same launch. That keeps
/// the JavaScript runtime off the critical startup path: a failure here only
/// logs a line, it never blocks the first frame.
Future<BundledMusicSourceResult> seedBundledMusicSources(
  ProviderContainer container, {
  AssetBundle? bundle,
}) async {
  final preferences = container.read(sharedPreferencesProvider);
  final appliedRevision = preferences.getInt(_revisionKey) ?? 0;
  if (appliedRevision >= kBundledMusicSourcesRevision) {
    return BundledMusicSourceResult.empty;
  }

  final store = container.read(musicSourceStoreProvider);
  final assets = bundle ?? rootBundle;
  final added = <String>[];
  final skipped = <String>[];
  var failed = false;

  try {
    var state = await store.load();
    for (final asset in kBundledMusicSourceAssets) {
      try {
        final script = await assets.loadString(asset);
        final metadata = parseMusicSourceMetadata(script);
        final id = musicSourceId(metadata);
        if (state.records.any((record) => record.id == id)) {
          // The user already imported it (maybe a newer version), or a previous
          // pass added it. Never overwrite a script the user may have updated.
          skipped.add(id);
          continue;
        }
        if (state.records.length >= kMaxMusicSourceCount) {
          await AppLogger.write(
            'bundled-source',
            'skipped $asset: already at kMaxMusicSourceCount',
          );
          continue;
        }

        await store.writeScript(id, script);
        final now = DateTime.now();
        final record = MusicSourceRecord(
          id: id,
          name: metadata.name,
          description: metadata.description,
          author: metadata.author,
          homepage: metadata.homepage,
          version: metadata.version,
          origin: kBundledMusicSourceOrigin,
          importedAt: now,
          updatedAt: now,
          capabilities: const <MusicSource, List<Quality>>{},
          capabilitiesVersion: 0,
        );
        // Bundled sources go first: they are the ones that can serve paid
        // quality, and the in-app resolver still runs as a fallback.
        final enabledIds = <String>[
          id,
          ...state.enabledIds.where((enabledId) => enabledId != id),
        ];
        state = MusicSourceState(
          records: List.unmodifiable([...state.records, record]),
          enabledIds: List.unmodifiable(
            enabledIds.take(kMaxEnabledMusicSourceCount),
          ),
        );
        added.add(id);
      } catch (error, stackTrace) {
        failed = true;
        await AppLogger.write(
          'bundled-source',
          'seed $asset failed: $error\n$stackTrace',
        );
      }
    }
    if (added.isNotEmpty) await store.save(state);
    if (!failed) {
      await preferences.setInt(_revisionKey, kBundledMusicSourcesRevision);
    }
  } catch (error, stackTrace) {
    await AppLogger.write(
      'bundled-source',
      'seed aborted: $error\n$stackTrace',
    );
  }

  return BundledMusicSourceResult(added: added, skipped: skipped);
}
