import 'dart:convert';

import 'package:dio/dio.dart';

import '../services/app_logger.dart';
import '../storage/wy_cookie_store.dart';
import 'wy_sdk.dart';

/// How the stored session currently stands with NetEase.
///
/// [unknown] is "not checked yet" (or never signed in); it must never be
/// treated as expired, or an offline launch would wrongly accuse the user.
enum WySessionValidity { unknown, valid, expired }

class WySessionCheckResult {
  const WySessionCheckResult({
    required this.valid,
    required this.cookie,
    this.nickname = '',
    this.userId = '',
  });

  final bool valid;

  /// The session with any refreshed `Set-Cookie` values merged in.
  final WyCookie cookie;
  final String nickname;
  final String userId;
}

/// Asks the server whether it still accepts the stored cookie.
///
/// NetEase can void `MUSIC_U` at any time (another device, a changed IP, its
/// own risk control). The app used to only check that a cookie string existed,
/// so a voided session kept showing "已登录" while the daily list silently fell
/// back to the public pool.
class WySessionCheck {
  WySessionCheck._();

  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 12),
      headers: {
        'User-Agent': wyDesktopUserAgent,
        'Referer': 'https://music.163.com/',
      },
    ),
  );

  /// Returns null when the check itself failed (offline, timeout). Callers must
  /// keep the previous state in that case instead of marking the session dead.
  static Future<WySessionCheckResult?> verify(
    WyCookie cookie, {
    Dio? client,
  }) async {
    final dio = client ?? _dio;
    try {
      final response = await dio.post<String>(
        'https://music.163.com/api/nuser/account/get',
        options: Options(
          responseType: ResponseType.plain,
          headers: {'Cookie': cookie.raw},
          validateStatus: (_) => true,
        ),
      );
      final refreshed = refreshedCookie(cookie, response.headers);
      final body = _decode(response.data);
      final profile = body is Map ? body['profile'] : null;
      final code = body is Map ? int.tryParse('${body['code']}') : null;
      if (profile is! Map || profile['userId'] == null) {
        await AppLogger.write(
          'wy-session',
          'not accepted: code=$code profile=${profile is Map}',
        );
        return WySessionCheckResult(valid: false, cookie: refreshed);
      }
      final nickname = '${profile['nickname'] ?? ''}'.trim();
      final userId = '${profile['userId'] ?? ''}'.trim();
      return WySessionCheckResult(
        valid: true,
        cookie: refreshed.copyWith(nickname: nickname, userId: userId),
        nickname: nickname,
        userId: userId,
      );
    } catch (error) {
      await AppLogger.write('wy-session', 'verify failed: $error');
      return null;
    }
  }

  /// Merges the response's `Set-Cookie` lines into [cookie]. This is the only
  /// thing that actually extends a session's life: NetEase refreshes the
  /// cookies on live traffic, and a client that ignores them drifts towards
  /// expiry.
  static WyCookie refreshedCookie(WyCookie cookie, Headers headers) {
    final lines = headers['set-cookie'] ?? const <String>[];
    if (lines.isEmpty) return cookie;
    return cookie.mergedWith(lines);
  }

  static Object? _decode(String? text) {
    if (text == null || text.trim().isEmpty) return null;
    try {
      return jsonDecode(text);
    } catch (_) {
      return null;
    }
  }
}
