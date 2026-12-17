import '../models/enums.dart';
import '../models/music_info.dart';
import '../models/music_url.dart';
import '../sdk/wy_sdk.dart';
import 'music_source_models.dart';

/// The NetEase counterpart of [BuiltinTxSource]: a source record that exists
/// only so the resolver can label where a URL came from. It never shows up in
/// the source manager, and scripts stay first in line.
class BuiltinWySource {
  const BuiltinWySource._();

  static const id = 'builtin-wy';

  static final record = MusicSourceRecord(
    id: id,
    name: '内置网易云音乐',
    description: '应用内置的网易云取流，音源脚本失败时兜底',
    author: 'CyShineMusic',
    homepage: '',
    version: '1',
    origin: 'builtin',
    importedAt: DateTime.utc(2026, 12, 5),
    updatedAt: DateTime.utc(2026, 12, 5),
    capabilities: const {
      MusicSource.wy: [
        Quality.hires,
        Quality.flac,
        Quality.k320,
        Quality.k192,
        Quality.k128,
      ],
    },
  );

  static Future<MusicUrl?> resolve(
    MusicInfo music,
    Quality quality, {
    String? cookie,
  }) => WySdk.getBuiltinUrl(music, quality, cookie: cookie);
}
