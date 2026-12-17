import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../services/app_logger.dart';
import 'tx_cookie.dart';

/// QQ Music's website signs in through the WeChat open platform, so the QR code
/// the app shows is a plain image and the session arrives as Set-Cookie. No
/// WebView is involved: one request mints the uuid, one long-poll waits for the
/// scan, one call swaps the code for cookies.
const _appId = 'wx48db31d50e334801';
const _userAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/120.0 Safari/537.36';

/// One QR session. [uuid] both names the image and identifies the long-poll.
class QqQrSession {
  const QqQrSession(this.uuid);

  final String uuid;

  String get imageUrl => 'https://open.weixin.qq.com/connect/qrcode/$uuid';
}

enum QqQrState {
  /// Nothing scanned yet; the same uuid is still valid.
  waiting,

  /// Scanned, waiting for the confirmation tap on the phone.
  scanned,

  /// Confirmed — [QqQrPoll.code] holds the code to exchange.
  authorized,

  /// The uuid is dead; a new QR has to be minted.
  expired,
}

class QqQrPoll {
  const QqQrPoll(this.state, {this.code});

  final QqQrState state;
  final String? code;
}

class QqWxLogin {
  QqWxLogin._();

  static final _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      headers: {
        'User-Agent': _userAgent,
        'Accept-Language': 'zh-CN,zh;q=0.9',
      },
    ),
  );

  /// Mints a uuid and returns the session that backs the QR image.
  static Future<QqQrSession?> create({Dio? client}) async {
    final dio = client ?? _dio;
    final redirect = Uri.encodeComponent(
      'https://y.qq.com/portal/wx_redirect.html'
      '?login_type=2&surl=https%3A%2F%2Fy.qq.com',
    );
    final state = Random().nextInt(1 << 30).toString();
    final url =
        'https://open.weixin.qq.com/connect/qrconnect'
        '?appid=$_appId&redirect_uri=$redirect&response_type=code'
        '&scope=snsapi_login&state=$state';
    try {
      final response = await dio.get<String>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          headers: const {'Referer': 'https://y.qq.com/'},
          validateStatus: (_) => true,
        ),
      );
      final uuid = uuidFromHtml(response.data ?? '');
      if (uuid == null) {
        await AppLogger.write(
          'qq-qr',
          'no uuid: status=${response.statusCode}',
        );
        return null;
      }
      return QqQrSession(uuid);
    } catch (error) {
      await AppLogger.write('qq-qr', 'create failed: $error');
      return null;
    }
  }

  /// Long-polls the scan state. Pass the previous `wx_errcode` as [last] so the
  /// server holds the request open instead of answering immediately.
  static Future<QqQrPoll> poll(
    QqQrSession session, {
    int last = 408,
    Dio? client,
  }) async {
    final dio = client ?? _dio;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final url =
        'https://lp.open.weixin.qq.com/connect/l/qrconnect'
        '?uuid=${session.uuid}&last=$last&_=$stamp';
    try {
      final response = await dio.get<String>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          headers: const {'Referer': 'https://open.weixin.qq.com/'},
          receiveTimeout: const Duration(seconds: 40),
          sendTimeout: const Duration(seconds: 15),
          validateStatus: (_) => true,
        ),
      );
      return pollFromResponse(response.data ?? '');
    } catch (error) {
      // A long-poll that times out is the normal "still waiting" case, so this
      // is diagnostics only — the caller keeps its own elapsed-time budget.
      await AppLogger.write('qq-qr', 'poll: $error');
      return const QqQrPoll(QqQrState.waiting);
    }
  }

  /// Swaps the WeChat `code` for a QQ Music session.
  ///
  /// The session is delivered as `Set-Cookie` on the very same request the web
  /// page makes, which is why the cookies are read off the response instead of
  /// being derived from the JSON body.
  static Future<TxCookie?> exchange(String code, {Dio? client}) async {
    final dio = client ?? _dio;
    final body = jsonEncode({
      'comm': {
        'tmeAppID': 'qqmusic',
        'tmeLoginType': '1',
        'g_tk': 0,
        'platform': 'yqq',
        'ct': 24,
        'cv': 0,
      },
      'req': {
        'module': 'music.login.LoginServer',
        'method': 'Login',
        'param': {'strAppid': _appId, 'code': code},
      },
    });
    try {
      final response = await dio.post<String>(
        'https://u.y.qq.com/cgi-bin/musicu.fcg',
        data: body,
        options: Options(
          responseType: ResponseType.plain,
          headers: const {
            'Content-Type': 'application/x-www-form-urlencoded',
            'Referer': 'https://y.qq.com/',
            'Origin': 'https://y.qq.com',
          },
          validateStatus: (_) => true,
        ),
      );
      final cookies = _cookiePairs(response.headers);
      Object? payload;
      try {
        payload = jsonDecode(response.data ?? '');
      } catch (_) {
        payload = null;
      }
      final code0 = payload is Map ? payload['code'] : null;
      final req = payload is Map ? payload['req'] : null;
      final reqCode = req is Map ? int.tryParse('${req['code']}') : null;
      await AppLogger.write(
        'qq-qr',
        'exchange status=${response.statusCode} code=$code0 req=$reqCode '
            'cookies=${cookies.keys.join(",")}',
      );
      if (reqCode != 0) return null;
      return cookieFromExchange(payload, cookies);
    } catch (error) {
      await AppLogger.write('qq-qr', 'exchange failed: $error');
      return null;
    }
  }

  /// Turns a successful exchange into a cookie.
  ///
  /// `req.code == 0` is the only proof of a session: a rejected code still
  /// answers HTTP 200 (code 1000) and may set anonymous cookies. Newer replies
  /// hand the session back in the body — `musickey` is the `qm_keyst` — so the
  /// headers alone are not enough.
  @visibleForTesting
  static TxCookie? cookieFromExchange(
    Object? payload,
    Map<String, String> cookies,
  ) {
    final req = payload is Map ? payload['req'] : null;
    final reqCode = req is Map ? int.tryParse('${req['code']}') : null;
    if (reqCode != 0) return null;
    final data = req is Map ? req['data'] : null;
    final merged = Map<String, String>.from(cookies);
    final musicKey = data is Map ? '${data['musickey'] ?? ''}'.trim() : '';
    if ((merged['qm_keyst'] ?? '').isEmpty && musicKey.isNotEmpty) {
      merged['qm_keyst'] = musicKey;
    }
    if ((merged['qm_keyst'] ?? '').isEmpty) return null;
    if ((merged['uin'] ?? '').isEmpty) {
      // Without the account id QQ treats the session as anonymous and every
      // VIP quality is refused.
      final uin = _uinFromPayload(payload);
      if (uin != null) merged['uin'] = 'o$uin';
    }
    final raw = merged.entries
        .map((entry) => '${entry.key}=${entry.value}')
        .join('; ');
    return TxCookie.parse(raw);
  }

  /// Pulls the uuid out of the qrconnect page. The same id names both the QR
  /// image and the long-poll.
  @visibleForTesting
  static String? uuidFromHtml(String html) => RegExp(
    r'connect/qrcode/([A-Za-z0-9_-]{6,})',
  ).firstMatch(html)?.group(1);

  /// Maps the `window.wx_errcode` payload. 408 = not scanned, 404 = scanned and
  /// waiting for confirmation, 405 = confirmed (carries the code), 402 = dead.
  @visibleForTesting
  static QqQrPoll pollFromResponse(String text) {
    final errCode = int.tryParse(
      RegExp(r'wx_errcode=(\d+)').firstMatch(text)?.group(1) ?? '',
    );
    final code = RegExp(r"wx_code='([^']*)'").firstMatch(text)?.group(1) ?? '';
    switch (errCode) {
      case 405:
        if (code.isNotEmpty) return QqQrPoll(QqQrState.authorized, code: code);
        return const QqQrPoll(QqQrState.scanned);
      case 404:
        return const QqQrPoll(QqQrState.scanned);
      case 402:
        return const QqQrPoll(QqQrState.expired);
      default:
        return const QqQrPoll(QqQrState.waiting);
    }
  }

  @visibleForTesting
  static Map<String, String> cookiePairs(Headers headers) =>
      _cookiePairs(headers);

  @visibleForTesting
  static String? uinFromPayload(Object? payload) => _uinFromPayload(payload);

  static Map<String, String> _cookiePairs(Headers headers) {
    final cookies = <String, String>{};
    final Object? raw = headers['set-cookie'];
    final lines = <String>[];
    if (raw is List) {
      for (final item in raw) {
        lines.add(item.toString());
      }
    } else if (raw != null) {
      lines.add(raw.toString());
    }
    for (final line in lines) {
      final first = line.split(';').first.trim();
      final index = first.indexOf('=');
      if (index <= 0) continue;
      final name = first.substring(0, index).trim();
      final value = first.substring(index + 1).trim();
      if (name.isEmpty || value.isEmpty || value == 'deleted') continue;
      cookies[name] = value;
    }
    return cookies;
  }

  static String? _uinFromPayload(Object? payload) {
    if (payload is! Map) return null;
    final visited = <Object?>{};
    final queue = <Object?>[payload];
    while (queue.isNotEmpty) {
      final node = queue.removeAt(0);
      if (node is! Map || !visited.add(node)) continue;
      for (final entry in node.entries) {
        final key = '${entry.key}'.toLowerCase();
        final value = entry.value;
        if (value is Map) {
          queue.add(value);
          continue;
        }
        if (key != 'uin' && key != 'musicid' && key != 'str_musicid') continue;
        final digits = '${value ?? ''}'.replaceFirst(RegExp('^[A-Za-z]+'), '');
        if (RegExp(r'^\d{4,}$').hasMatch(digits)) return digits;
      }
    }
    return null;
  }
}
