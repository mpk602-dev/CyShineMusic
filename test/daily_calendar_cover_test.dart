import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cy_shine_music/core/ui/daily_calendar_cover.dart';

void main() {
  test('same day resolves to the same provider so artwork is drawn once', () {
    final morning = DailyCalendarCover(
      date: DateTime(2026, 12, 6, 7, 12),
    );
    final night = DailyCalendarCover(
      date: DateTime(2026, 12, 6, 23, 58),
    );

    expect(morning, night);
    expect(morning.hashCode, night.hashCode);
  });

  test('a new day is a different provider', () {
    final today = DailyCalendarCover(date: DateTime(2026, 12, 6));
    final tomorrow = DailyCalendarCover(date: DateTime(2026, 12, 7));

    expect(today, isNot(tomorrow));
  });

  test('caption participates in the identity', () {
    final daily = DailyCalendarCover(date: DateTime(2026, 12, 6));
    final other = DailyCalendarCover(
      date: DateTime(2026, 12, 6),
      caption: '今日推荐',
    );

    expect(daily, isNot(other));
  });

  testWidgets('renders a square calendar image', (tester) async {
    final provider = DailyCalendarCover(date: DateTime(2026, 12, 6));

    await tester.runAsync(() async {
      final completer = Completer<ui.Image>();
      final stream = provider.resolve(ImageConfiguration.empty);
      late ImageStreamListener listener;
      listener = ImageStreamListener(
        (info, _) {
          if (!completer.isCompleted) completer.complete(info.image);
        },
        onError: (error, stack) {
          if (!completer.isCompleted) completer.completeError(error);
        },
      );
      stream.addListener(listener);
      final image = await completer.future;
      expect(image.width, 1024);
      expect(image.height, 1024);
      stream.removeListener(listener);
      image.dispose();
    });
  });

  testWidgets('every month paints without throwing', (tester) async {
    await tester.runAsync(() async {
      for (var month = 1; month <= 12; month++) {
        final provider = DailyCalendarCover(
          date: DateTime(2026, month, 28),
        );
        final completer = Completer<ui.Image>();
        final stream = provider.resolve(ImageConfiguration.empty);
        late ImageStreamListener listener;
        listener = ImageStreamListener(
          (info, _) => completer.complete(info.image),
          onError: (error, stack) => completer.completeError(error),
        );
        stream.addListener(listener);
        final image = await completer.future;
        expect(image.width, 1024, reason: 'month $month');
        stream.removeListener(listener);
        image.dispose();
      }
    });
  });
}
