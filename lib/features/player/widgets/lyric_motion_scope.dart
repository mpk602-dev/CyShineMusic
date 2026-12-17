import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/settings_store.dart';

/// Keeps lyric motion alive on devices whose platform reports
/// `MediaQueryData.disableAnimations`.
///
/// Car head units often ship with every system animation scale switched off,
/// which makes Flutter report `disableAnimations = true` and collapses the
/// lyric scroll / blur / focus tweens into instant jumps. Wrapping only the
/// lyric subtrees keeps the override local: page transitions, sheets and list
/// animations in the rest of the app still honour the platform preference.
class LyricMotionScope extends ConsumerWidget {
  const LyricMotionScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alwaysOn = ref.watch(
      settingsProvider.select((settings) => settings.lyricMotionAlwaysOn),
    );
    final media = MediaQuery.maybeOf(context);
    if (media == null) return child;
    // Always keep the MediaQuery in the tree so toggling the setting never
    // remounts the lyrics (and resets their scroll state); only the flag
    // itself changes.
    return MediaQuery(
      data: alwaysOn && media.disableAnimations
          ? media.copyWith(disableAnimations: false)
          : media,
      child: child,
    );
  }
}
