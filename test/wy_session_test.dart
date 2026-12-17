import 'package:cy_shine_music/core/models/enums.dart';
import 'package:cy_shine_music/core/sdk/leaderboard_sdk.dart';
import 'package:cy_shine_music/core/sdk/wy_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _song(int id, String name) => {
  'id': id,
  'name': name,
  'ar': [
    {'name': '歌手'},
  ],
  'al': {'id': 1, 'name': '专辑', 'picUrl': 'http://p1.music.126.net/a.jpg'},
  'dt': 200000,
};

Map<String, Object?> _dailyBody(List<Map<String, Object?>> songs) => {
  'code': 200,
  'data': {'dailySongs': songs},
};

void main() {
  tearDown(() => WySession.cookie = null);

  group('WySession', () {
    test('anonymous headers carry no Cookie', () {
      final headers = WySession.headers();
      expect(headers.containsKey('Cookie'), isFalse);
      expect(headers['Referer'], 'https://music.163.com/');
    });

    test('a session is attached to every web call', () {
      WySession.cookie = 'MUSIC_U=abc';
      expect(WySession.headers()['Cookie'], 'MUSIC_U=abc');
      expect(WySession.headers(withCookie: false).containsKey('Cookie'), false);
    });
  });

  group('网易云每日推荐', () {
    test('sends the session so the list matches the account', () async {
      WySession.cookie = 'MUSIC_U=abc';
      Map<String, String>? sent;
      final info = await LeaderboardSdk.get(
        source: MusicSource.wy,
        boardId: LeaderboardSdk.wyDailyBoardId,
        maxTracks: 30,
        jsonPoster: (url, {headers, body}) async {
          sent = headers;
          return _dailyBody([_song(1, '第一首'), _song(2, '第二首')]);
        },
      );
      expect(sent!['Cookie'], 'MUSIC_U=abc');
      expect(info.tracks.length, 2);
      expect(info.description, contains('为你挑选'));
    });

    test('falls back to the public pool when the session is stale', () async {
      WySession.cookie = 'MUSIC_U=expired';
      final seenCookies = <String?>[];
      final info = await LeaderboardSdk.get(
        source: MusicSource.wy,
        boardId: LeaderboardSdk.wyDailyBoardId,
        maxTracks: 30,
        jsonPoster: (url, {headers, body}) async {
          final cookie = headers?['Cookie'];
          seenCookies.add(cookie);
          if (cookie != null) return {'code': 301, 'data': null};
          return _dailyBody([_song(3, '公共推荐')]);
        },
      );
      expect(seenCookies.first, 'MUSIC_U=expired');
      expect(seenCookies.last, isNull);
      expect(info.tracks.single.name, '公共推荐');
      expect(info.description, contains('公共推荐'));
    });

    test('anonymous requests skip the header even with a session stored', () async {
      WySession.cookie = null;
      Map<String, String>? sent;
      await LeaderboardSdk.get(
        source: MusicSource.wy,
        boardId: LeaderboardSdk.wyDailyBoardId,
        jsonPoster: (url, {headers, body}) async {
          sent = headers;
          return _dailyBody([_song(4, '歌')]);
        },
      );
      expect(sent!.containsKey('Cookie'), isFalse);
    });
  });
}
