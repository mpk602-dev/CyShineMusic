import '../models/enums.dart';
import '../models/music_info.dart';
import '../models/music_url.dart';
import '../sdk/tx_cookie.dart';
import '../sdk/tx_sdk.dart';
import 'music_source_models.dart';

/// A source record for the QQ resolver that ships inside the app.
///
/// Playback for every platform normally goes through user-imported scripts, so
/// when a script's upstream changes, that platform goes silent with no in-app
/// remedy. This record lets the resolver fall back to a direct HTTP call for
/// QQ, which keeps the platform usable at 128k until the script is replaced.
class BuiltinTxSource {
  const BuiltinTxSource._();

  static const id = 'builtin-tx';

  static final record = MusicSourceRecord(
    id: id,
    name: '内置 QQ 音乐',
    description: '应用内置的 QQ 取流，音源脚本失败时兜底',
    author: 'CyShineMusic',
    homepage: '',
    version: '1',
    origin: 'builtin',
    importedAt: DateTime.utc(2026, 12, 5),
    updatedAt: DateTime.utc(2026, 12, 5),
    capabilities: const {
      MusicSource.tx: [Quality.k320, Quality.k128],
    },
  );

  /// [cookie] is the signed-in session, when there is one. Without it QQ only
  /// serves 128k, so the quality chain simply degrades to that.
  static Future<MusicUrl?> resolve(
    MusicInfo music,
    Quality quality, {
    TxCookie? cookie,
  }) => TxSdk.getBuiltinUrl(music, quality, cookie: cookie);
}
