import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/online_collection_kind.dart';
import '../../core/models/playlist_summary.dart';
import '../../core/sdk/leaderboard_sdk.dart';
import '../discovery/online_playlist_detail_page.dart';
import 'daily_source.dart';
import 'widgets/daily_source_switch.dart';

/// The 每日30首 tab. QQ and NetEase are separate collections behind the same
/// "daily" id, so switching platforms is just a different source on the shared
/// detail page — the header owns the switch.
class DailyPage extends ConsumerWidget {
  const DailyPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = ref.watch(dailySourceProvider);
    return OnlinePlaylistDetailPage(
      key: ValueKey('daily-${source.code}'),
      source: source,
      playlistId: LeaderboardSdk.txDailyBoardId,
      kind: OnlineCollectionKind.leaderboard,
      headerTrailing: const DailySourceSwitch(),
      summary: PlaylistSummary(
        id: LeaderboardSdk.txDailyBoardId,
        name: '每日30首',
        source: source,
      ),
    );
  }
}
