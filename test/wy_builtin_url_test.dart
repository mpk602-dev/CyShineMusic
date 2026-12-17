import 'package:cy_shine_music/core/models/enums.dart';
import 'package:cy_shine_music/core/models/music_info.dart';
import 'package:cy_shine_music/core/sdk/leaderboard_sdk.dart';
import 'package:cy_shine_music/core/sdk/wy_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _wySong(int id, {String name = '歌'}) => {
  'id': id,
  'name': '$name$id',
  'ar': [
    {'id': 1, 'name': '歌手'},
  ],
  'al': {'id': 2, 'name': '专辑', 'picUrl': 'http://p1.music.126.net/cover.jpg'},
  'dt': 180000,
  'h': {'size': 8000000},
};

MusicInfo _music() => MusicInfo(
  id: 'wy:1',
  name: '测试歌曲',
  singer: '测试歌手',
  source: MusicSource.wy,
  interval: '03:00',
  meta: const MusicMeta(
    songId: 1,
    albumName: '测试专辑',
    qualitys: [],
    raw: {},
  ),
  raw: const {},
);

void main() {
  group('WySdk.getBuiltinUrl', () {
    test('labels the answer with what the server granted', () async {
      Object? sentBody;
      final url = await WySdk.getBuiltinUrl(
        _music(),
        Quality.flac,
        post: (url, {headers, body}) async {
          expect(url, contains('song/enhance/player/url'));
          expect(headers!['Referer'], 'https://music.163.com/');
          sentBody = body;
          return {
            'code': 200,
            'data': [
              {
                'id': 1,
                'url': 'http://m801.music.126.net/a.mp3',
                'br': 320000,
                'level': 'exhigh',
                'type': 'mp3',
              },
            ],
          };
        },
      );

      // Requested lossless, anonymous answer is 320k: report 320k, not flac.
      expect(url, isNotNull);
      expect(url!.type, Quality.k320);
      expect(url.url, 'http://m801.music.126.net/a.mp3');
      expect((sentBody as Map)['level'], 'lossless');
      expect((sentBody as Map)['ids'], '[1]');
    });

    test('falls back to a lower level when the first answer has no url', () async {
      final levels = <Object?>[];
      final url = await WySdk.getBuiltinUrl(
        _music(),
        Quality.k320,
        post: (url, {headers, body}) async {
          levels.add((body as Map)['level']);
          final level = body['level'];
          if (level != 'standard') {
            return {
              'code': 200,
              'data': [
                {'id': 1, 'url': '', 'code': 200},
              ],
            };
          }
          return {
            'code': 200,
            'data': [
              {
                'id': 1,
                'url': 'http://m801.music.126.net/b.mp3',
                'br': 128000,
                'level': 'standard',
                'type': 'mp3',
              },
            ],
          };
        },
      );
      expect(levels, ['exhigh', 'standard']);
      expect(url!.type, Quality.k128);
    });

    test('returns null for qualities NetEase does not serve', () async {
      final url = await WySdk.getBuiltinUrl(
        _music(),
        Quality.wav,
        post: (url, {headers, body}) async => throw StateError('must not post'),
      );
      expect(url, isNull);
    });
  });

  group('NetEase daily picks', () {
    test('caps the list at 30 and keeps playable tracks', () async {
      final songs = [
        for (var index = 0; index < 38; index++) _wySong(1000 + index),
      ];
      final detail = await LeaderboardSdk.get(
        source: MusicSource.wy,
        boardId: LeaderboardSdk.wyDailyBoardId,
        jsonPoster: (url, {headers, body}) async {
          expect(url, contains('discovery/recommend/songs'));
          return {
            'code': 200,
            'data': {'dailySongs': songs},
          };
        },
      );

      expect(detail.source, MusicSource.wy);
      expect(detail.tracks, hasLength(30));
      expect(detail.tracks.first.id, isNotEmpty);
      expect(detail.coverUrl, 'https://p1.music.126.net/cover.jpg');
      // Anonymous calls answer the public pool, not the account's daily list.
      expect(detail.description, contains('公共推荐'));
    });

    test('asks for 30 when the caller does not cap', () async {
      final detail = await LeaderboardSdk.get(
        source: MusicSource.wy,
        boardId: LeaderboardSdk.wyDailyBoardId,
        jsonPoster: (url, {headers, body}) async => {
          'code': 200,
          'data': {
            'dailySongs': [for (var index = 0; index < 5; index++) _wySong(index)],
          },
        },
      );
      expect(detail.tracks, hasLength(5));
      expect(detail.totalTracks, 5);
    });

    test('surfaces an empty answer instead of an empty page', () async {
      await expectLater(
        LeaderboardSdk.get(
          source: MusicSource.wy,
          boardId: LeaderboardSdk.wyDailyBoardId,
          jsonPoster: (url, {headers, body}) async => {
            'code': 200,
            'data': {'dailySongs': const []},
          },
        ),
        throwsA(isA<Exception>()),
      );
    });
  });
}
