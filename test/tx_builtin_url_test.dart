import 'package:cy_shine_music/core/models/enums.dart';
import 'package:cy_shine_music/core/music_sources/builtin_tx_source.dart';
import 'package:cy_shine_music/core/models/music_info.dart';
import 'package:cy_shine_music/core/sdk/tx_cookie.dart';
import 'package:cy_shine_music/core/sdk/tx_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

MusicInfo _music({String mediaMid = '001VMm5Q0i2164'}) => MusicInfo(
  id: '001VMm5Q0i2164',
  name: '测试歌曲',
  singer: '测试歌手',
  source: MusicSource.tx,
  interval: '03:00',
  meta: MusicMeta(
    songId: '001VMm5Q0i2164',
    albumName: '测试专辑',
    qualitys: const [],
    strMediaMid: mediaMid,
    albumMid: '003abc',
    raw: const {},
  ),
  raw: const {},
);

void main() {
  group('TxSdk.getBuiltinUrl', () {
    test('requests the exact filename QQ requires and builds the url', () async {
      Object? sentBody;
      final url = await TxSdk.getBuiltinUrl(
        _music(),
        Quality.k128,
        post: (url, {headers, body}) async {
          expect(url, contains('musicu.fcg'));
          sentBody = body;
          return {
            'req_1': {
              'code': 0,
              'data': {
                'sip': ['http://ws.stream.qqmusic.qq.com/'],
                'midurlinfo': [
                  {
                    'filename': 'M500001VMm5Q0i2164.mp3',
                    'purl': 'M500001VMm5Q0i2164.mp3?vkey=ABC',
                  },
                ],
              },
            },
          };
        },
      );

      final param = ((sentBody as Map)['req_1'] as Map)['param'] as Map;
      expect(param['songmid'], ['001VMm5Q0i2164']);
      expect(param['filename'], contains('M500001VMm5Q0i2164.mp3'));
      expect(url, isNotNull);
      expect(url!.url, 'http://ws.stream.qqmusic.qq.com/M500001VMm5Q0i2164.mp3?vkey=ABC');
      expect(url.type, Quality.k128);
      expect(url.fileName, 'M500001VMm5Q0i2164.mp3');
    });

    test('asks for 320k and 128k when the caller wants 320k', () async {
      Object? sentBody;
      await TxSdk.getBuiltinUrl(
        _music(),
        Quality.k320,
        post: (url, {headers, body}) async {
          sentBody = body;
          return {'req_1': {'code': 0, 'data': {'midurlinfo': const []}}};
        },
      );
      final param = ((sentBody as Map)['req_1'] as Map)['param'] as Map;
      expect(
        param['filename'],
        containsAll(<String>[
          'M800001VMm5Q0i2164.mp3',
          'M500001VMm5Q0i2164.mp3',
        ]),
      );
    });

    test('returns null when QQ answers without a purl', () async {
      final url = await TxSdk.getBuiltinUrl(
        _music(),
        Quality.k128,
        post: (url, {headers, body}) async => {
          'req_1': {
            'code': 0,
            'data': {
              'midurlinfo': [
                {'filename': 'M500001VMm5Q0i2164.mp3', 'purl': ''},
              ],
            },
          },
        },
      );
      expect(url, isNull);
    });

    test('returns null without a media mid', () async {
      final url = await TxSdk.getBuiltinUrl(
        _music(mediaMid: ''),
        Quality.k128,
        post: (url, {headers, body}) async => throw StateError('must not post'),
      );
      expect(url, isNull);
    });
  });

  group('TxCookie', () {
    test('reads the numeric uin from an o-prefixed account id', () {
      final cookie = TxCookie.parse('uin=o0123456789; qm_keyst=Q_H_L_abc');
      expect(cookie, isNotNull);
      expect(cookie!.uin, '0123456789');
      expect(cookie.key, 'Q_H_L_abc');
      expect(cookie.isLoggedIn, isTrue);
      expect(cookie.maskedUin, '尾号 6789');
    });

    test('a session key without an account id is not logged in', () {
      final cookie = TxCookie.parse('qm_keyst=Q_H_L_abc');
      expect(cookie!.uin, isEmpty);
      expect(cookie.isLoggedIn, isFalse);
    });

    test('builds a cookie string from the webview jar', () {
      final cookie = TxCookie.fromMap({
        'uin': 'o0123456789',
        'qm_keyst': 'key',
        'pgv_pvid': 'ignored',
      });
      expect(cookie!.raw, contains('qm_keyst=key'));
      expect(cookie.isLoggedIn, isTrue);
    });

    test('rejects empty input', () {
      expect(TxCookie.parse('   '), isNull);
      expect(TxCookie.fromMap(const {}), isNull);
    });
  });

  group('TxSdk.getBuiltinUrl with a session', () {
    test('sends the cookie and echoes the uin', () async {
      Map<String, String>? sentHeaders;
      Object? sentBody;
      await TxSdk.getBuiltinUrl(
        _music(),
        Quality.k320,
        cookie: TxCookie.parse('uin=o0123456789; qm_keyst=Q_H_L_abc'),
        post: (url, {headers, body}) async {
          sentHeaders = headers;
          sentBody = body;
          return {'req_1': {'code': 0, 'data': {'midurlinfo': const []}}};
        },
      );
      expect(sentHeaders!['Cookie'], contains('qm_keyst=Q_H_L_abc'));
      expect(((sentBody as Map)['comm'] as Map)['uin'], 123456789);
      final param = ((sentBody as Map)['req_1'] as Map)['param'] as Map;
      expect(param['uin'], '0123456789');
    });

    test('stays anonymous when the cookie has no account id', () async {
      Map<String, String>? sentHeaders;
      Object? sentBody;
      await TxSdk.getBuiltinUrl(
        _music(),
        Quality.k320,
        cookie: TxCookie.parse('qm_keyst=only-key'),
        post: (url, {headers, body}) async {
          sentHeaders = headers;
          sentBody = body;
          return {'req_1': {'code': 0, 'data': {'midurlinfo': const []}}};
        },
      );
      expect(sentHeaders!.containsKey('Cookie'), isFalse);
      expect((sentBody as Map)['comm']['uin'], 0);
    });
  });

  group('BuiltinTxSource', () {
    test('advertises tx qualities so the player keeps its switcher', () {
      final record = BuiltinTxSource.record;
      expect(record.supports(MusicSource.tx), isTrue);
      expect(record.qualitiesFor(MusicSource.tx), contains(Quality.k128));
    });
  });
}
