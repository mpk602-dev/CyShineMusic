import 'dart:io';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path_provider/path_provider.dart';

/// Everything under the app's private cache directory (封面图、播放残留、SAF 临时副本).
///
/// Downloading and library files live elsewhere, so clearing this can never
/// touch a song the user owns. Files still being written are skipped: the BASS
/// progressive stream and an external-audio copy both live here while playing.
class AppCacheCleaner {
  AppCacheCleaner._();

  /// Anything modified more recently than this is treated as in use. Playback
  /// writes its stream file continuously, so mtime is a reliable "busy" marker.
  static const Duration inUseWindow = Duration(minutes: 10);

  /// Bytes that [clear] would actually free right now — files still being
  /// written are excluded, so the number the user sees is the number they get.
  static Future<int> sizeInBytes({Directory? root}) async {
    final directory = await _root(root);
    if (directory == null) return 0;
    return _sizeOf(directory, cutoff: _cutoff());
  }

  /// A platform without a cache directory simply has nothing to clean.
  static Future<Directory?> _root(Directory? root) async {
    if (root != null) return root;
    try {
      return await getTemporaryDirectory();
    } catch (_) {
      return null;
    }
  }

  /// Clears the cache and reports how many bytes were actually freed.
  ///
  /// [root] and [clearImages] exist for tests; the app always uses the real
  /// cache directory and the real image cache.
  static Future<int> clear({Directory? root, bool clearImages = true}) async {
    final directory = await _root(root);
    if (directory == null) return 0;
    final cutoff = _cutoff();
    final before = _sizeOf(directory, cutoff: cutoff);

    // The image cache has its own database/index; let its manager drop both.
    if (clearImages) {
      try {
        await DefaultCacheManager().emptyCache();
      } catch (_) {
        // A broken index must not stop the file sweep below.
      }
    }

    await _deleteIdleFiles(directory, cutoff);

    final after = _sizeOf(directory, cutoff: cutoff);
    return before > after ? before - after : 0;
  }

  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    const units = ['KB', 'MB', 'GB'];
    var value = bytes / 1024;
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    final text = value >= 100
        ? value.round().toString()
        : value.toStringAsFixed(1);
    return '$text ${units[unit]}';
  }

  static DateTime _cutoff() => DateTime.now().subtract(inUseWindow);

  static int _sizeOf(Directory directory, {DateTime? cutoff}) {
    var total = 0;
    if (!directory.existsSync()) return total;
    try {
      for (final entity in directory.listSync(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        try {
          if (cutoff != null && entity.statSync().modified.isAfter(cutoff)) {
            continue;
          }
          total += entity.lengthSync();
        } catch (_) {
          // Vanished between listing and measuring.
        }
      }
    } catch (_) {
      // Unreadable cache: report what was counted so far.
    }
    return total;
  }

  static Future<void> _deleteIdleFiles(
    Directory directory,
    DateTime cutoff,
  ) async {
    if (!directory.existsSync()) return;
    final entries = <FileSystemEntity>[];
    try {
      entries.addAll(directory.listSync(recursive: true, followLinks: false));
    } catch (_) {
      return;
    }
    for (final entity in entries) {
      if (entity is! File) continue;
      try {
        if (entity.statSync().modified.isAfter(cutoff)) continue;
        await entity.delete();
      } catch (_) {
        // Locked by playback or already gone.
      }
    }
    // Remove directories that became empty, then leave the cache root alone.
    for (final entity in entries.whereType<Directory>().toList().reversed) {
      try {
        if (entity.path == directory.path) continue;
        if (entity.listSync().isEmpty) entity.deleteSync();
      } catch (_) {
        // Still in use.
      }
    }
  }
}
