import 'package:cy_shine_music/core/sdk/qq_wx_login.dart';
import 'package:cy_shine_music/core/sdk/wy_qr_login.dart';
import 'package:cy_shine_music/core/storage/wy_cookie_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('QqWxLogin', () {
    test('extracts the uuid from the qrconnect page', () {
      const html =
          '<img class="qrcode" src="https://open.weixin.qq.com/connect/qrcode/'
          '071K7I463EByml2x">';
      expect(QqWxLogin.uuidFromHtml(html), '071K7I463EByml2x');
      expect(QqWxLogin.uuidFromHtml('<html></html>'), isNull);
    });

    test('maps the poll payload to a scan state', () {
      expect(
        QqWxLogin.pollFromResponse(
          'window.wx_errcode=408;window.wx_code=\'\';',
        ).state,
        QqQrState.waiting,
      );
      expect(
        QqWxLogin.pollFromResponse(
          'window.wx_errcode=404;window.wx_code=\'\';',
        ).state,
        QqQrState.scanned,
      );
      // 405 without a code still means "not handed over yet".
      expect(
        QqWxLogin.pollFromResponse(
          'window.wx_errcode=405;window.wx_code=\'\';',
        ).state,
        QqQrState.scanned,
      );
    });

    test('a confirmed scan carries the exchange code', () {
      final poll = QqWxLogin.pollFromResponse(
        'window.wx_errcode=405;window.wx_code=\'081abc\';',
      );
      expect(poll.state, QqQrState.authorized);
      expect(poll.code, '081abc');
      expect(
        QqWxLogin.pollFromResponse(
          'window.wx_errcode=402;window.wx_code=\'\';',
        ).state,
        QqQrState.expired,
      );
    });

    test('reads the session out of the set-cookie headers', () {
      final headers = Headers.fromMap({
        'set-cookie': [
          'qm_keyst=Q_H_L_abc; Path=/; Domain=.qq.com; HttpOnly',
          'uin=o0123456789; Path=/; Domain=.qq.com',
          'deleted_thing=deleted; Path=/',
        ],
      });
      final pairs = QqWxLogin.cookiePairs(headers);
      expect(pairs['qm_keyst'], 'Q_H_L_abc');
      expect(pairs['uin'], 'o0123456789');
      expect(pairs.containsKey('deleted_thing'), isFalse);
    });

    test('a rejected code never yields a session', () {
      // QQ answers HTTP 200 with code 1000 for an expired or replayed code.
      final cookie = QqWxLogin.cookieFromExchange(
        {
          'code': 0,
          'req': {
            'code': 1000,
            'data': {'musicid': 0, 'musickey': ''},
          },
        },
        {'uin': 'o0'},
      );
      expect(cookie, isNull);
    });

    test('takes musickey from the body when no cookie is set', () {
      final cookie = QqWxLogin.cookieFromExchange(
        {
          'code': 0,
          'req': {
            'code': 0,
            'data': {'musicid': 987654321, 'musickey': 'Q_H_L_body'},
          },
        },
        const {},
      );
      expect(cookie, isNotNull);
      expect(cookie!.isLoggedIn, isTrue);
      expect(cookie.key, 'Q_H_L_body');
      expect(cookie.maskedUin, '尾号 4321');
    });

    test('prefers the header session over the body copy', () {
      final cookie = QqWxLogin.cookieFromExchange(
        {
          'code': 0,
          'req': {
            'code': 0,
            'data': {'musicid': 987654321, 'musickey': 'body-key'},
          },
        },
        {'qm_keyst': 'header-key', 'uin': 'o1234567'},
      );
      expect(cookie!.key, 'header-key');
      expect(cookie.uin, '1234567');
    });

    test('falls back to the body when the cookie omits the account id', () {
      final uin = QqWxLogin.uinFromPayload({
        'code': 0,
        'req': {
          'code': 0,
          'data': {
            'musicid': 123456789,
          },
        },
      });
      expect(uin, '123456789');
      expect(QqWxLogin.uinFromPayload({'code': -1}), isNull);
    });
  });

  group('WyQrLogin', () {
    test('builds a session from the unikey response', () {
      final session = WyQrLogin.sessionFromBody({
        'code': 200,
        'unikey': '83db80e5-1225-44af-97db-e120e8702ca2',
      });
      expect(session, isNotNull);
      expect(
        session!.content,
        'https://music.163.com/login?codekey=83db80e5-1225-44af-97db-e120e8702ca2',
      );
      expect(WyQrLogin.sessionFromBody({'code': 200}), isNull);
    });

    test('maps the poll codes', () {
      expect(WyQrLogin.stateFromCode(800), WyQrState.expired);
      expect(WyQrLogin.stateFromCode(801), WyQrState.waiting);
      expect(WyQrLogin.stateFromCode(802), WyQrState.scanned);
      expect(WyQrLogin.stateFromCode(803), WyQrState.authorized);
      expect(WyQrLogin.stateFromCode(null), WyQrState.waiting);
    });

    test('takes MUSIC_U from the confirmation headers', () {
      final headers = Headers.fromMap({
        'set-cookie': [
          'MUSIC_U=00ABCDEF; Path=/; Domain=.music.163.com',
          '__csrf=abc; Path=/',
        ],
      });
      final cookie = WyQrLogin.cookieFromHeaders(headers);
      expect(cookie, isNotNull);
      expect(cookie!.isLoggedIn, isTrue);
      expect(cookie.musicU, '00ABCDEF');
    });

    test('an empty header set means no session', () {
      expect(WyQrLogin.cookieFromHeaders(Headers()), isNull);
    });
  });

  group('WyCookie', () {
    test('survives a round trip through storage', () {
      const cookie = WyCookie(
        raw: 'MUSIC_U=00ABCDEF; __csrf=abc',
        nickname: '阿彬',
        userId: '12345',
      );
      final restored = WyCookie.decode(cookie.encode());
      expect(restored, isNotNull);
      expect(restored!.raw, cookie.raw);
      expect(restored.nickname, '阿彬');
      expect(restored.userId, '12345');
      expect(restored.isLoggedIn, isTrue);
      expect(restored.displayName, '阿彬');
    });

    test('a cookie without MUSIC_U is not a session', () {
      final cookie = WyCookie.parse('__csrf=abc');
      expect(cookie, isNotNull);
      expect(cookie!.isLoggedIn, isFalse);
      expect(cookie.displayName, '未登录');
    });

    test('display name degrades from nickname to id to a placeholder', () {
      expect(
        const WyCookie(raw: 'MUSIC_U=x', userId: '999').displayName,
        'ID 999',
      );
      expect(const WyCookie(raw: 'MUSIC_U=x').displayName, '已登录');
    });
  });
}
