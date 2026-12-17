import '../../core/models/enums.dart';
import '../../core/models/music_info.dart';
import '../../core/models/online_collection_kind.dart';
import '../../core/models/playlist_info.dart';
import '../downloads/download_history_store.dart';
import 'playlist_models.dart';

/// Queue id for an online collection. The kind is part of it so a leaderboard
/// and a playlist that happen to share an id never collide in the queue.
String onlinePlaylistQueueId(
  MusicSource source,
  String playlistId, {
  OnlineCollectionKind kind = OnlineCollectionKind.playlist,
}) {
  return 'online:${kind.name}:${source.code}:$playlistId';
}

/// Turns a loaded collection into a playback queue. Tracks that cannot become
/// a queue entry (missing ids, unsupported sources) are skipped, so callers
/// must match against the queue rather than assume index alignment.
List<DownloadHistoryEntry> onlinePlaylistQueue(
  PlaylistInfo playlist, {
  OnlineCollectionKind kind = OnlineCollectionKind.playlist,
}) {
  final queueId = onlinePlaylistQueueId(
    playlist.source,
    playlist.id,
    kind: kind,
  );
  final queue = <DownloadHistoryEntry>[];
  for (final music in playlist.tracks) {
    final entry = PlaylistTrack.fromMusicInfo(
      music,
    ).toQueueEntry(playlistId: queueId);
    if (entry != null) queue.add(entry);
  }
  return queue;
}

/// Finds [selected] inside [queue] by identity, falling back to the
/// source + music id pair because the same song can be built from different
/// metadata snapshots.
DownloadHistoryEntry? matchingQueueEntry(
  Iterable<DownloadHistoryEntry> queue,
  DownloadHistoryEntry selected,
) {
  for (final entry in queue) {
    if (entry.id == selected.id ||
        (entry.sourceCode == selected.sourceCode &&
            entry.musicId == selected.musicId)) {
      return entry;
    }
  }
  return null;
}

/// Same as [matchingQueueEntry], for callers that hold a [MusicInfo] instead of
/// an already built entry.
DownloadHistoryEntry? queueEntryForMusic(
  Iterable<DownloadHistoryEntry> queue,
  MusicInfo music,
) {
  for (final entry in queue) {
    if (entry.sourceCode == music.source.code && entry.musicId == music.id) {
      return entry;
    }
  }
  return null;
}
