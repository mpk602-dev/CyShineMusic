import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../services/app_logger.dart';
import '../storage/wy_cookie_store.dart';
import 'wy_sdk.dart';

// Shared with the API calls the session later makes; see [wyDesktopUserAgent].
const _userAgent = wyDesktopUserAgent;

/// One NetEase QR session. [key] is the `unikey` the login page would embed, so
/// the QR content is the same string their own page renders.
class WyQrSession {
  const WyQrSession(this.key);

  final String key;

  String get content => 'https://music.163.com/login?codekey=$key';
}

enum WyQrState { waiting, scanned, authorized, expired }

class WyQrPoll {
  const WyQrPoll(this.state, {this.cookie});

  final WyQrState state;
  final WyCookie? cookie;
}

/// NetEase's own QR login: `unikey` → poll → cookies on confirmation. The
/// session is what unlocks lossless, so it is captured even though the daily
/// list itself works anonymously.
class WyQrLogin {
  WyQrLogin._();

  static final _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      headers: {
        'User-Agent': _userAgent,
        'Referer': 'https://music.163.com/',
        'Accept-Language': 'zh-CN,zh;q=0.9',
      },
    ),
  );

  static Future<WyQrSession?> create({Dio? client}) async {
    final dio = client ?? _dio;
    try {
      final response = await dio.post<String>(
        'https://music.163.com/api/login/qrcode/unikey',
        queryParameters: const {'type': '1'},
        options: Options(
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
        ),
      );
      final body = _decode(response.data);
      final session = sessionFromBody(body);
      if (session == null) {
        await AppLogger.write(
          'wy-qr',
          'no unikey: status=${response.statusCode} body=${response.data}',
        );
        return null;
      }
      return session;
    } catch (error) {
      await AppLogger.write('wy-qr', 'create failed: $error');
      return null;
    }
  }

  /// Polls once. NetEase answers immediately, so the caller decides the pacing
  /// (the page uses a 2s loop).
  static Future<WyQrPoll> poll(WyQrSession session, {Dio? client}) async {
    final dio = client ?? _dio;
    try {
      final response = await dio.post<String>(
        'https://music.163.com/api/login/qrcode/client/login',
        queryParameters: {'key': session.key, 'type': '1'},
        options: Options(
          responseType: ResponseType.plain,
          headers: {'Cookie': 'os=pc; appver=8.9.70'},
          validateStatus: (_) => true,
        ),
      );
      final body = _decode(response.data);
      final code = stateFromCode(
        body is Map ? int.tryParse('${body['code']}') : null,
      );
      if (code != WyQrState.authorized) return WyQrPoll(code);
      final cookie = cookieFromHeaders(response.headers);
      if (cookie == null) {
        await AppLogger.write('wy-qr', 'authorized but no cookies');
        return const WyQrPoll(WyQrState.expired);
      }
      final profile = await _profile(cookie, dio: dio);
      return WyQrPoll(
        WyQrState.authorized,
        cookie: profile == null
            ? cookie
            : cookie.copyWith(nickname: profile.$1, userId: profile.$2),
      );
    } catch (error) {
      await AppLogger.write('wy-qr', 'poll: $error');
      return const WyQrPoll(WyQrState.waiting);
    }
  }

  /// Best effort: the account name is cosmetic, the session is what matters.
  static Future<(String, String)?> _profile(
    WyCookie cookie, {
    required Dio dio,
  }) async {
    try {
      final response = await dio.post<String>(
        'https://music.163.com/api/nuser/account/get',
        options: Options(
          responseType: ResponseType.plain,
          headers: {'Cookie': cookie.raw},
          validateStatus: (_) => true,
        ),
      );
      final body = _decode(response.data);
      final profile = body is Map ? body['profile'] : null;
      if (profile is! Map) return null;
      final nickname = '${profile['nickname'] ?? ''}'.trim();
      final userId = '${profile['userId'] ?? ''}'.trim();
      if (nickname.isEmpty && userId.isEmpty) return null;
      return (nickname, userId);
    } catch (error) {
      await AppLogger.write('wy-qr', 'profile: $error');
      return null;
    }
  }

  /// NetEase answers 800 (dead), 801 (waiting), 802 (scanned), 803 (done).
  @visibleForTesting
  static WyQrState stateFromCode(int? code) => switch (code) {
    800 => WyQrState.expired,
    802 => WyQrState.scanned,
    803 => WyQrState.authorized,
    _ => WyQrState.waiting,
  };

  @visibleForTesting
  static WyQrSession? sessionFromBody(Object? body) {
    final key = body is Map ? '${body['unikey'] ?? ''}'.trim() : '';
    return key.isEmpty ? null : WyQrSession(key);
  }

  @visibleForTesting
  static WyCookie? cookieFromHeaders(Headers headers) {
    final raw = _cookieString(headers);
    if (raw.isEmpty) return null;
    return WyCookie.parse(raw);
  }

  static Object? _decode(String? text) {
    if (text == null || text.trim().isEmpty) return null;
    try {
      return jsonDecode(text);
    } catch (_) {
      return null;
    }
  }

  static String _cookieString(Headers headers) {
    final Object? raw = headers['set-cookie'];
    final lines = <String>[];
    if (raw is List) {
      for (final item in raw) {
        lines.add(item.toString());
      }
    } else if (raw != null) {
      lines.add(raw.toString());
    }
    final pairs = <String>[];
    for (final line in lines) {
      final first = line.split(';').first.trim();
      final index = first.indexOf('=');
      if (index <= 0) continue;
      final name = first.substring(0, index).trim();
      final value = first.substring(index + 1).trim();
      if (name.isEmpty || value.isEmpty || value == 'deleted') continue;
      pairs.add('$name=$value');
    }
    return pairs.join('; ');
  }
}
