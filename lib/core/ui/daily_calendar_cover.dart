import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Artwork drawn in-app for the 每日30首 lists.
///
/// QQ Music answers these lists with a flat black calendar bitmap. Because
/// `PlaylistArtworkTheme` samples the page palette from the cover, that bitmap
/// drags the whole screen down to one dark tone. Painting the calendar here
/// keeps the palette inside a predictable range and lets it follow the month.
///
/// The image is square and `BoxFit.cover` may crop it on tall screens, so all
/// content sits in the middle band of the canvas.
@immutable
class DailyCalendarCover extends ImageProvider<DailyCalendarCover> {
  DailyCalendarCover({
    required DateTime date,
    this.caption = '每日 30 首',
  }) : year = date.year,
       month = date.month,
       day = date.day;

  final int year;
  final int month;
  final int day;
  final String caption;

  /// Rendered at a fixed resolution: the header crops it anyway, and one size
  /// keeps the artwork cache key stable across layouts.
  static const int _side = 1024;

  @override
  Future<DailyCalendarCover> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<DailyCalendarCover>(this);

  @override
  ImageStreamCompleter loadImage(
    DailyCalendarCover key,
    ImageDecoderCallback decode,
  ) {
    return OneFrameImageStreamCompleter(_render());
  }

  Future<ImageInfo> _render() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    _paint(canvas);
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(_side, _side);
      return ImageInfo(image: image);
    } finally {
      picture.dispose();
    }
  }

  void _paint(Canvas canvas) {
    const side = _side * 1.0;
    final rect = Rect.fromLTWH(0, 0, side, side);
    final palette = _paletteFor(month);
    final accent = _accentFor(month);

    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topLeft,
          rect.bottomRight,
          palette.colors,
          const [0.0, 0.55, 1.0],
        ),
    );

    // A single soft light in the upper right keeps the flat gradient from
    // looking like a solid fill without adding decode cost.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(side * 0.76, side * 0.16),
          side * 0.62,
          [
            Colors.white.withValues(alpha: 0.10),
            Colors.white.withValues(alpha: 0.0),
          ],
        ),
    );

    final rule = Paint()
      ..color = Colors.white.withValues(alpha: 0.05)
      ..strokeWidth = side * 0.0014;
    for (var index = 1; index < 6; index++) {
      final offset = side * index / 6;
      canvas.drawLine(Offset(offset, 0), Offset(offset, side), rule);
      canvas.drawLine(Offset(0, offset), Offset(side, offset), rule);
    }

    _text(
      canvas,
      caption,
      side * 0.160,
      fontSize: side * 0.045,
      color: Colors.white.withValues(alpha: 0.60),
      letterSpacing: side * 0.004,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          side * 0.5 - side * 0.0585,
          side * 0.225,
          side * 0.117,
          side * 0.007,
        ),
        Radius.circular(side * 0.004),
      ),
      Paint()..color = accent,
    );
    _text(
      canvas,
      _monthLabel(month),
      side * 0.275,
      fontSize: side * 0.058,
      color: Colors.white.withValues(alpha: 0.85),
      letterSpacing: side * 0.006,
    );
    _text(
      canvas,
      '$day',
      side * 0.355,
      fontSize: side * 0.280,
      color: Colors.white.withValues(alpha: 0.96),
      weight: FontWeight.w300,
      height: 1,
    );
    _text(
      canvas,
      _weekdayLabel(DateTime(year, month, day).weekday),
      side * 0.715,
      fontSize: side * 0.039,
      color: accent,
      letterSpacing: side * 0.006,
    );
  }

  /// Horizontal centring keeps the square balanced and survives the centre
  /// crop that `BoxFit.cover` applies on tall headers.
  void _text(
    Canvas canvas,
    String text,
    double top, {
    required double fontSize,
    required Color color,
    double letterSpacing = 0,
    FontWeight weight = FontWeight.w500,
    double height = 1.2,
  }) {
    const side = _side * 1.0;
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          color: color,
          letterSpacing: letterSpacing,
          fontWeight: weight,
          height: height,
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(minWidth: side, maxWidth: side);
    painter.paint(canvas, Offset(0, top));
    painter.dispose();
  }

  @override
  bool operator ==(Object other) =>
      other is DailyCalendarCover &&
      other.year == year &&
      other.month == month &&
      other.day == day &&
      other.caption == caption;

  @override
  int get hashCode => Object.hash(year, month, day, caption);

  @override
  String toString() => 'DailyCalendarCover($year-$month-$day)';
}

class _MonthPalette {
  const _MonthPalette(this.colors);

  /// Dark, mid, dark-again. Kept low-saturation so the extracted page palette
  /// stays readable behind white lyric and body text.
  final List<Color> colors;
}

const List<_MonthPalette> _palettes = [
  _MonthPalette([Color(0xFF22305F), Color(0xFF141F41), Color(0xFF11303A)]),
  _MonthPalette([Color(0xFF1F2D57), Color(0xFF162339), Color(0xFF123B3E)]),
  _MonthPalette([Color(0xFF1B3A4B), Color(0xFF153440), Color(0xFF164036)]),
  _MonthPalette([Color(0xFF1C4038), Color(0xFF173A32), Color(0xFF182F42)]),
  _MonthPalette([Color(0xFF20442F), Color(0xFF1B3A2D), Color(0xFF1B3140)]),
  _MonthPalette([Color(0xFF1B4030), Color(0xFF153A29), Color(0xFF102C3A)]),
  _MonthPalette([Color(0xFF24413A), Color(0xFF1B3631), Color(0xFF122B33)]),
  _MonthPalette([Color(0xFF2A4038), Color(0xFF20372F), Color(0xFF142C31)]),
  _MonthPalette([Color(0xFF3A3324), Color(0xFF2C2621), Color(0xFF20242C)]),
  _MonthPalette([Color(0xFF3B2A24), Color(0xFF2D2220), Color(0xFF22202A)]),
  _MonthPalette([Color(0xFF2E2836), Color(0xFF24212D), Color(0xFF1C2430)]),
  _MonthPalette([Color(0xFF243273), Color(0xFF14204A), Color(0xFF0F3038)]),
];

const List<Color> _accents = [
  Color(0xFF8FB3FF),
  Color(0xFF8FB3FF),
  Color(0xFF7FD9C0),
  Color(0xFF7FD9C0),
  Color(0xFF7FD9C0),
  Color(0xFF8FE3B0),
  Color(0xFF8FE3B0),
  Color(0xFF8FE3B0),
  Color(0xFFF2C08A),
  Color(0xFFF2C08A),
  Color(0xFFC9B0F0),
  Color(0xFF7FB2FF),
];

_MonthPalette _paletteFor(int month) => _palettes[(month - 1).clamp(0, 11)];

Color _accentFor(int month) => _accents[(month - 1).clamp(0, 11)];

const List<String> _months = [
  '一月',
  '二月',
  '三月',
  '四月',
  '五月',
  '六月',
  '七月',
  '八月',
  '九月',
  '十月',
  '十一月',
  '十二月',
];

String _monthLabel(int month) => _months[(month - 1).clamp(0, 11)];

const List<String> _weekdays = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

String _weekdayLabel(int weekday) => _weekdays[(weekday - 1).clamp(0, 6)];
