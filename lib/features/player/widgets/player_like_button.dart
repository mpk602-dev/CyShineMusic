import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/music_info.dart';
import '../../../core/ui/app_toast.dart';
import '../../playlists/playlist_models.dart';
import '../../playlists/playlist_store.dart';
import '../../playlists/widgets/add_music_to_playlist.dart';
import '../player_controller.dart';
import 'player_palette.dart';

/// The heart on the now-playing bar.
///
/// One tap writes the song into 我的收藏 and one more tap takes it out, so the
/// common case never opens a picker. A long press opens the existing playlist
/// picker for the cases where the song belongs somewhere specific.
class PlayerLikeButton extends ConsumerWidget {
  const PlayerLikeButton({super.key, this.color, this.iconSize = 26});

  /// Ink colour for the un-liked outline; the filled heart keeps its own red.
  final Color? color;
  final double iconSize;

  static const likedColor = Color(0xFFFF4D5A);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // `currentMusic` lives on the controller rather than in the state snapshot,
    // so the track id drives rebuilds and the getter is read afterwards.
    ref.watch(playerControllerProvider.select((state) => state.track?.id));
    final music = ref.read(playerControllerProvider.notifier).currentMusic;
    final loading = ref.watch(
      playerControllerProvider.select((state) => state.loading),
    );
    final liked = ref.watch(
      localPlaylistsProvider.select((playlists) {
        final target = music;
        if (target == null) return false;
        final key = PlaylistTrack.fromMusicInfo(target).identityKey;
        for (final playlist in playlists) {
          if (playlist.id != favoritePlaylistId) continue;
          return playlist.tracks.any((track) => track.identityKey == key);
        }
        return false;
      }),
    );

    final canUse = music != null && !loading;
    final outline = canUse
        ? (color ?? playerInk(context))
        : playerMuted(context);
    return GestureDetector(
      onLongPress: canUse
          ? () => showAddMusicToPlaylist(context, ref, music)
          : null,
      child: IconButton(
        key: const ValueKey('player-like-button'),
        tooltip: liked
            ? '取消收藏'
            : canUse
            ? '收藏到「$favoritePlaylistName」，长按可选择歌单'
            : '当前歌曲无法收藏',
        onPressed: canUse ? () => _toggle(context, ref, music) : null,
        style: IconButton.styleFrom(fixedSize: const Size.square(48)),
        icon: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          switchInCurve: Curves.easeOutBack,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (child, animation) => ScaleTransition(
            scale: Tween<double>(begin: 0.7, end: 1).animate(animation),
            child: FadeTransition(opacity: animation, child: child),
          ),
          child: Icon(
            liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            key: ValueKey<bool>(liked),
            size: iconSize,
            color: liked ? likedColor : outline,
          ),
        ),
      ),
    );
  }

  Future<void> _toggle(
    BuildContext context,
    WidgetRef ref,
    MusicInfo music,
  ) async {
    try {
      final liked = await ref
          .read(localPlaylistsProvider.notifier)
          .toggleLike(music);
      if (!context.mounted) return;
      showAppToast(
        context,
        liked ? '已收藏到「$favoritePlaylistName」' : '已取消收藏',
        type: liked ? AppToastType.success : AppToastType.info,
        position: AppToastPosition.topCenter,
      );
    } catch (error) {
      if (!context.mounted) return;
      showAppToast(context, '收藏失败：$error', type: AppToastType.error);
    }
  }
}
