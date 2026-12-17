import 'package:flutter/services.dart' show MissingPluginException, PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../sdk/tx_cookie.dart';

/// Persists the QQ session outside of the settings blob: the cookie grants
/// account access, so it lives in the encrypted store next to the WebDAV
/// password rather than in SharedPreferences.
class TxCookieStore {
  TxCookieStore(this._storage);

  static const _key = 'qq_session_cookie';

  final FlutterSecureStorage _storage;

  Future<TxCookie?> load() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null || raw.trim().isEmpty) return null;
      return TxCookie.parse(raw);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<void> save(TxCookie cookie) =>
      _storage.write(key: _key, value: cookie.raw);

  Future<void> clear() => _storage.delete(key: _key);
}

final txCookieStoreProvider = Provider<TxCookieStore>(
  (ref) => TxCookieStore(const FlutterSecureStorage()),
);

class TxCookieController extends AsyncNotifier<TxCookie?> {
  @override
  Future<TxCookie?> build() => ref.read(txCookieStoreProvider).load();

  Future<void> save(TxCookie cookie) async {
    await ref.read(txCookieStoreProvider).save(cookie);
    state = AsyncData(cookie);
  }

  Future<void> clear() async {
    await ref.read(txCookieStoreProvider).clear();
    state = const AsyncData(null);
  }
}

final txCookieProvider = AsyncNotifierProvider<TxCookieController, TxCookie?>(
  TxCookieController.new,
);
