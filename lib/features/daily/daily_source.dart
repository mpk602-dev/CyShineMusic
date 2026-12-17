import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/enums.dart';

/// Which platform's daily picks the 每日30首 tab is showing. Kept in memory
/// rather than settings: it is a view toggle, not a preference worth syncing.
class DailySourceController extends Notifier<MusicSource> {
  static const supported = [MusicSource.tx, MusicSource.wy];

  @override
  MusicSource build() => MusicSource.tx;

  void select(MusicSource source) {
    if (!supported.contains(source) || source == state) return;
    state = source;
  }
}

final dailySourceProvider = NotifierProvider<DailySourceController, MusicSource>(
  DailySourceController.new,
);
