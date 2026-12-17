import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cy_shine_music/core/models/enums.dart';
import 'package:cy_shine_music/core/models/music_info.dart';
import 'package:cy_shine_music/core/storage/settings_store.dart';
import 'package:cy_shine_music/features/playlists/playlist_store.dart';

MusicInfo _music(String id) => MusicInfo.fromJson({
  'id': id,
  'name': '歌曲 $id',
  'singer': '歌手',
  'source': MusicSource.tx.code,
  'meta': {
    'songId': id,
    'albumName': '专辑',
    'qualitys': [
      {'type': Quality.k320.code, 'size': '9.48 MB'},
    ],
  },
});

ProviderContainer _container(SharedPreferences prefs) {
  final container = ProviderContainer(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('我的收藏 appears only after the first heart tap', () async {
    final prefs = await SharedPreferences.getInstance();
    final container = _container(prefs);
    final store = container.read(localPlaylistsProvider.notifier);
    final music = _music('song-z');

    // A library that never used the heart keeps no extra empty playlist.
    expect(store.state, isEmpty);
    expect(store.isLiked(music), isFalse);

    expect(await store.toggleLike(music), isTrue);
    expect(store.state, hasLength(1));
    expect(store.state.first.id, favoritePlaylistId);
    expect(store.state.first.name, favoritePlaylistName);
    expect(store.state.first.tracks, hasLength(1));

    // The record is persisted, so a restart does not add a second one.
    final restored = _container(prefs).read(localPlaylistsProvider);
    expect(restored, hasLength(1));
    expect(restored.single.id, favoritePlaylistId);
  });

  test('the heart adds, de-duplicates and removes the same song', () async {
    final prefs = await SharedPreferences.getInstance();
    final container = _container(prefs);
    final store = container.read(localPlaylistsProvider.notifier);
    await store.create('另一个歌单');
    final music = _music('song-a');

    expect(store.isLiked(music), isFalse);
    expect(await store.toggleLike(music), isTrue);
    expect(store.isLiked(music), isTrue);
    expect(store.favorite!.tracks, hasLength(1));

    // Re-adding the same song does not duplicate the row.
    expect(await store.addMusic(favoritePlaylistId, _music('song-a')), 0);
    expect(store.favorite!.tracks, hasLength(1));

    expect(await store.toggleLike(music), isFalse);
    expect(store.isLiked(music), isFalse);
    expect(store.favorite!.tracks, isEmpty);

    // The user playlist is untouched by the heart.
    final other = store.state.firstWhere(
      (playlist) => playlist.name == '另一个歌单',
    );
    expect(other.tracks, isEmpty);
  });

  test('我的收藏 survives but cannot be renamed or deleted', () async {
    final prefs = await SharedPreferences.getInstance();
    final container = _container(prefs);
    final store = container.read(localPlaylistsProvider.notifier);
    await store.toggleLike(_music('song-b'));

    expect(await store.rename(favoritePlaylistId, '乱改的名字'), isFalse);
    expect(await store.delete(favoritePlaylistId), isFalse);
    expect(store.favorite!.name, favoritePlaylistName);
    expect(store.favorite!.tracks, hasLength(1));
  });

  test('liked state is read from the playlist, not a separate flag', () async {
    final prefs = await SharedPreferences.getInstance();
    final container = _container(prefs);
    final store = container.read(localPlaylistsProvider.notifier);
    final music = _music('song-c');
    await store.toggleLike(music);

    // Removing the row from anywhere clears the heart.
    await store.removeTrack(
      favoritePlaylistId,
      store.favorite!.tracks.first.id,
    );
    expect(store.isLiked(music), isFalse);
  });
}
