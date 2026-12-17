import 'dart:convert';

import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../sdk/wy_sdk.dart';
import '../sdk/wy_session_check.dart';

/// A NetEase web session. Unlike QQ there is only one cookie that matters —
/// `MUSIC_U` carries the account — but the whole string is kept so the request
/// looks exactly like the browser's.
class WyCookie {
  const WyCookie({required this.raw, this.nickname = '', this.userId = ''});

  final String raw;
  final String nickname;
  final String userId;

  Map<String, String> get _values {
    final values = <String, String>{};
    for (final part in raw.split(';')) {
      final index = part.indexOf('=');
      if (index <= 0) continue;
      values[part.substring(0, index).trim().toUpperCase()] = part
          .substring(index + 1)
          .trim();
    }
    return values;
  }

  String get musicU => _values['MUSIC_U'] ?? '';

  bool get isLoggedIn => musicU.isNotEmpty;

  String get displayName {
    if (nickname.isNotEmpty) return nickname;
    if (userId.isNotEmpty) return 'ID $userId';
    return isLoggedIn ? '已登录' : '未登录';
  }

  /// Applies the `Set-Cookie` lines a response came back with.
  ///
  /// A browser writes these back automatically, which is how a web session
  /// stays alive for months. Storing the login response once and never looking
  /// again is why this session needed re-scanning every few days.
  WyCookie mergedWith(Iterable<String> setCookieLines) {
    final pairs = <String, String>{};
    final spellings = <String, String>{};
    for (final part in raw.split(';')) {
      final index = part.indexOf('=');
      if (index <= 0) continue;
      final name = part.substring(0, index).trim();
      if (name.isEmpty) continue;
      final upper = name.toUpperCase();
      pairs[upper] = part.substring(index + 1).trim();
      spellings.putIfAbsent(upper, () => name);
    }
    var changed = false;
    for (final line in setCookieLines) {
      final first = line.split(';').first.trim();
      final index = first.indexOf('=');
      if (index <= 0) continue;
      final name = first.substring(0, index).trim();
      final value = first.substring(index + 1).trim();
      if (name.isEmpty) continue;
      final upper = name.toUpperCase();
      // NetEase clears a cookie with an empty value or the word `deleted`.
      if (value.isEmpty || value == 'deleted') {
        if (pairs.remove(upper) != null) changed = true;
        spellings.remove(upper);
        continue;
      }
      pairs[upper] = value;
      spellings.putIfAbsent(upper, () => name);
      changed = true;
    }
    if (!changed) return this;
    final merged = pairs.entries
        .map((entry) => '${spellings[entry.key] ?? entry.key}=${entry.value}')
        .join('; ');
    if (merged == raw.trim()) return this;
    return copyWith(raw: merged);
  }

  WyCookie copyWith({String? raw, String? nickname, String? userId}) =>
      WyCookie(
        raw: raw ?? this.raw,
        nickname: nickname ?? this.nickname,
        userId: userId ?? this.userId,
      );

  String encode() =>
      jsonEncode({'raw': raw, 'nickname': nickname, 'userId': userId});

  static WyCookie? parse(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    return WyCookie(raw: text);
  }

  static WyCookie? decode(String? stored) {
    if (stored == null || stored.trim().isEmpty) return null;
    try {
      final data = jsonDecode(stored);
      if (data is Map) {
        final raw = '${data['raw'] ?? ''}'.trim();
        if (raw.isEmpty) return null;
        return WyCookie(
          raw: raw,
          nickname: '${data['nickname'] ?? ''}'.trim(),
          userId: '${data['userId'] ?? ''}'.trim(),
        );
      }
    } catch (_) {
      // Older builds may have stored the bare cookie string.
    }
    return parse(stored);
  }
}

class WyCookieStore {
  WyCookieStore(this._storage);

  static const _key = 'wy_session_cookie';

  final FlutterSecureStorage _storage;

  Future<WyCookie?> load() async {
    try {
      return WyCookie.decode(await _storage.read(key: _key));
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<void> save(WyCookie cookie) =>
      _storage.write(key: _key, value: cookie.encode());

  Future<void> clear() => _storage.delete(key: _key);
}

final wyCookieStoreProvider = Provider<WyCookieStore>(
  (ref) => WyCookieStore(const FlutterSecureStorage()),
);

/// Result of the last server-side session check. Kept beside the cookie rather
/// than inside it so "we have a cookie" and "NetEase accepts it" stay separate.
final wySessionValidityProvider = StateProvider<WySessionValidity>(
  (ref) => WySessionValidity.unknown,
);

typedef WySessionVerifier =
    Future<WySessionCheckResult?> Function(WyCookie cookie);

/// Indirection so tests can answer the session check without the network.
final wySessionVerifierProvider = Provider<WySessionVerifier>(
  (ref) => WySessionCheck.verify,
);

class WyCookieController extends AsyncNotifier<WyCookie?> {
  static const _recheckInterval = Duration(minutes: 10);
  DateTime? _lastCheckedAt;

  @override
  Future<WyCookie?> build() async {
    final cookie = await ref.read(wyCookieStoreProvider).load();
    // The playlist / leaderboard SDKs are static, so the session is published
    // here as well as through the provider.
    WySession.cookie = cookie?.raw;
    return cookie;
  }

  Future<void> save(WyCookie cookie) async {
    await ref.read(wyCookieStoreProvider).save(cookie);
    WySession.cookie = cookie.raw;
    state = AsyncData(cookie);
    // A fresh scan is trusted until the next scheduled check.
    _lastCheckedAt = DateTime.now();
    ref.read(wySessionValidityProvider.notifier).state =
        WySessionValidity.valid;
  }

  /// Asks NetEase whether the stored session is still accepted, and writes any
  /// refreshed cookies back. Returns true only for "it was accepted before and
  /// is dead now", which is the one case worth interrupting the user for.
  ///
  /// Throttled, so it is safe to call on every daily-sheet open. A failed
  /// request leaves the previous verdict alone — being offline must not look
  /// like a revoked login.
  Future<bool> verifySession({bool force = false}) async {
    final cookie = state.valueOrNull;
    if (cookie == null || !cookie.isLoggedIn) {
      _setValidity(WySessionValidity.unknown);
      return false;
    }
    final now = DateTime.now();
    final last = _lastCheckedAt;
    if (!force && last != null && now.difference(last) < _recheckInterval) {
      return false;
    }
    _lastCheckedAt = now;

    final result = await ref.read(wySessionVerifierProvider)(cookie);
    if (result == null) return false;

    if (result.cookie.raw != cookie.raw) {
      // Refreshed cookies are the whole point of checking on live traffic.
      await save(result.cookie);
      _lastCheckedAt = now;
    }
    if (result.valid) {
      _setValidity(WySessionValidity.valid);
      return false;
    }
    _setValidity(WySessionValidity.expired);
    return true;
  }

  void _setValidity(WySessionValidity value) {
    final current = ref.read(wySessionValidityProvider);
    if (current == value) return;
    ref.read(wySessionValidityProvider.notifier).state = value;
  }

  Future<void> clear() async {
    await ref.read(wyCookieStoreProvider).clear();
    WySession.cookie = null;
    state = const AsyncData(null);
    _lastCheckedAt = null;
    _setValidity(WySessionValidity.unknown);
  }
}

final wyCookieProvider = AsyncNotifierProvider<WyCookieController, WyCookie?>(
  WyCookieController.new,
);
