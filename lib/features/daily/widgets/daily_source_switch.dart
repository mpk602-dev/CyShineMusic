import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../../core/models/enums.dart';
import '../daily_source.dart';

/// Header switch for the 每日30首 tab. It lives in the shell header so both
/// platforms share one page instead of competing for a capsule slot.
class DailySourceSwitch extends ConsumerWidget {
  const DailySourceSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = ref.watch(dailySourceProvider);
    return SizedBox(
      key: const ValueKey('daily-source-switch'),
      width: 148,
      child: prism.SegmentedControl<MusicSource>(
        segments: const [
          (MusicSource.tx, 'QQ'),
          (MusicSource.wy, '网易云'),
        ],
        value: source,
        onChanged: ref.read(dailySourceProvider.notifier).select,
      ),
    );
  }
}
