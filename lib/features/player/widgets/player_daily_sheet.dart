import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/enums.dart';
import '../../../core/models/music_info.dart';
import '../../../core/models/online_collection_kind.dart';
import '../../../core/models/playlist_info.dart';
import '../../../core/sdk/leaderboard_sdk.dart';
import '../../../core/sdk/wy_session_check.dart';
import '../../../core/storage/wy_cookie_store.dart';
import '../../daily/daily_source.dart';
import '../../daily/widgets/daily_source_switch.dart';
import '../../discovery/discovery_controller.dart';
import '../../music_sources/music_source_action_guard.dart';
import '../../playlists/online_queue.dart';
import '../../settings/widgets/settings_sheet.dart';
import '../../shell/shell_toolbar_visibility.dart';
import '../player_controller.dart';

/// Both platforms serve their daily picks under the same `daily` id — the
/// source is what tells them apart, exactly like the 每日30首 tab.
const _dailyKind = OnlineCollectionKind.leaderboard;

OnlinePlaylistKey _dailyKey(MusicSource source) => OnlinePlaylistKey(
  source: source,
  id: LeaderboardSdk.txDailyBoardId,
  kind: _dailyKind,
);

/// Opens 每日30首 as a sheet over the player instead of navigating away, so
/// picking a song never costs you the now-playing screen.
Future<void> showPlayerDailySheet(
  BuildContext context,
  WidgetRef ref,
  MusicSource source,
) async {
  FocusManager.instance.primaryFocus?.unfocus();
  ref.read(dailySourceProvider.notifier).select(source);
  if (source == MusicSource.wy) {
    // Opening the list is the moment the user would notice a dead session, so
    // check it here (throttled) instead of waiting for the next launch.
    unawaited(ref.read(wyCookieProvider.notifier).verifySession());
  }
  final toolbar = ref.read(shellToolbarVisibleProvider.notifier);
  final wasToolbarVisible = ref.read(shellToolbarVisibleProvider);
  toolbar.state = false;
  try {
    await showSettingsSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      heightFraction: 1,
      maxHeight: 1200,
      builder: (_) => const _PlayerDailySheet(),
    );
  } finally {
    if (toolbar.mounted) toolbar.state = wasToolbarVisible;
  }
}

class _PlayerDailySheet extends ConsumerWidget {
  const _PlayerDailySheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = ref.watch(dailySourceProvider);
    final key = _dailyKey(source);
    final detail = ref.watch(onlinePlaylistDetailProvider(key));
    final loggedIn =
        ref.watch(wyCookieProvider).valueOrNull?.isLoggedIn ?? false;
    final validity = ref.watch(wySessionValidityProvider);
    final wyNotice = source != MusicSource.wy
        ? null
        : validity == WySessionValidity.expired
        ? '网易云登录已失效，这里是公共推荐'
        : loggedIn
        ? null
        : '未登录网易云，这里是公共推荐';
    final playlist = detail.valueOrNull;

    final Widget body;
    if (playlist != null) {
      body = _DailyTrackList(playlist: playlist);
    } else if (detail.hasError) {
      body = _DailyMessage(
        message: '每日30首加载失败',
        onRetry: () => ref.invalidate(onlinePlaylistDetailProvider(key)),
      );
    } else {
      body = const Center(
        child: SizedBox.square(
          dimension: 28,
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
      );
    }

    return SettingsSheetLayout(
      key: const ValueKey('player-daily-sheet'),
      title: '每日30首',
      subtitle: wyNotice,
      trailing: const DailySourceSwitch(),
      body: body,
    );
  }
}

class _DailyTrackList extends ConsumerStatefulWidget {
  const _DailyTrackList({required this.playlist});

  final PlaylistInfo playlist;

  @override
  ConsumerState<_DailyTrackList> createState() => _DailyTrackListState();
}

class _DailyTrackListState extends ConsumerState<_DailyTrackList> {
  /// Close enough to the real row height to land near the playing song on the
  /// first jump; the follow-up ensureVisible does the exact centring.
  static const _rowExtentEstimate = 58.0;

  final _playingKey = GlobalKey();
  ScrollController? _controller;
  bool _ownsController = false;
  bool _positioned = false;
  bool _userScrolled = false;

  @override
  void didUpdateWidget(covariant _DailyTrackList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playlist.id != widget.playlist.id ||
        oldWidget.playlist.source != widget.playlist.source) {
      _positioned = false;
    }
  }

  @override
  void dispose() {
    if (_ownsController) _controller?.dispose();
    super.dispose();
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification is ScrollStartNotification &&
            notification.dragDetails != null ||
        notification is ScrollUpdateNotification &&
            notification.dragDetails != null) {
      _userScrolled = true;
    }
    return false;
  }

  /// Brings the playing song into view when the sheet opens. ListView.builder
  /// only builds what is visible, so the row starts as an estimate and is
  /// corrected with `ensureVisible` once it exists.
  void _positionOnPlaying(int index) {
    if (_userScrolled) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _userScrolled) return;
      if (_revealPlayingRow()) return;
      final controller = _controller;
      if (controller == null || !controller.hasClients) return;
      final viewport = controller.position.viewportDimension;
      final target =
          (index * _rowExtentEstimate - viewport / 2 + _rowExtentEstimate / 2)
              .clamp(0.0, controller.position.maxScrollExtent);
      if ((controller.offset - target).abs() > 0.5) controller.jumpTo(target);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _userScrolled) return;
        _revealPlayingRow();
      });
    });
  }

  bool _revealPlayingRow() {
    final context = _playingKey.currentContext;
    if (context == null) return false;
    Scrollable.ensureVisible(context, alignment: 0.5, duration: Duration.zero);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final currentId = ref.watch(
      playerControllerProvider.select((state) => state.track?.id),
    );
    if (widget.playlist.tracks.isEmpty) {
      return const _DailyMessage(message: '今天还没有推荐歌曲');
    }
    final tracks = widget.playlist.tracks;
    final playingIndex = currentId == null
        ? -1
        : tracks.indexWhere(
            (music) => PlayerTrack.remoteIdFor(music) == currentId,
          );

    if (_controller == null) {
      final inherited = PrimaryScrollController.maybeOf(context);
      _ownsController = inherited == null;
      _controller = inherited ?? ScrollController();
    }
    if (!_positioned && playingIndex >= 0) {
      _positioned = true;
      _positionOnPlaying(playingIndex);
    }

    return NotificationListener<ScrollNotification>(
      onNotification: _handleScrollNotification,
      child: ListView.builder(
        key: const ValueKey('player-daily-list'),
        controller: _controller,
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
        itemCount: tracks.length,
        itemBuilder: (context, index) {
          final music = tracks[index];
          final playing = index == playingIndex;
          return _DailyTrackRow(
            key: playing ? _playingKey : null,
            index: index + 1,
            music: music,
            playing: playing,
            playingColor: scheme.primary,
            onPressed: () => _play(context, ref, widget.playlist, music),
          );
        },
      ),
    );
  }

  Future<void> _play(
    BuildContext context,
    WidgetRef ref,
    PlaylistInfo playlist,
    MusicInfo music,
  ) async {
    final queue = onlinePlaylistQueue(playlist, kind: _dailyKind);
    final entry = queueEntryForMusic(queue, music);
    if (entry == null) return;
    if (!await ensureQueueEntryMusicSourceAvailable(context, entry)) return;
    if (!context.mounted) return;
    await ref
        .read(playerControllerProvider.notifier)
        .playFromPlaylistQueue(entry, queue);
    // Playing is the whole point of the sheet: drop it so the player, with the
    // new track loaded, is what the user sees next.
    if (context.mounted) Navigator.of(context).maybePop();
  }
}

class _DailyTrackRow extends StatelessWidget {
  const _DailyTrackRow({
    super.key,
    required this.index,
    required this.music,
    required this.playing,
    required this.playingColor,
    required this.onPressed,
  });

  final int index;
  final MusicInfo music;
  final bool playing;
  final Color playingColor;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final artist = music.singer.trim().isEmpty ? '未知歌手' : music.singer.trim();
    final interval = music.interval?.trim() ?? '';
    return InkWell(
      key: ValueKey('player-daily-track-${music.source.code}-${music.id}'),
      borderRadius: BorderRadius.circular(14),
      onTap: onPressed,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            SizedBox(
              width: 26,
              child: playing
                  ? Icon(
                      Icons.graphic_eq_rounded,
                      size: 18,
                      color: playingColor,
                    )
                  : Text(
                      '$index',
                      style: textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    music.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleSmall?.copyWith(
                      color: playing ? playingColor : scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (interval.isNotEmpty) ...[
              const SizedBox(width: 12),
              Text(
                interval,
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DailyMessage extends StatelessWidget {
  const _DailyMessage({required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            message,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          if (onRetry != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextButton(
                key: const ValueKey('player-daily-retry'),
                onPressed: onRetry,
                child: const Text('重试'),
              ),
            ),
        ],
      ),
    );
  }
}
