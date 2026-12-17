import 'dart:convert';

/// Snapshot of the floating desktop-lyric window appearance and behaviour.
/// Serialised as one JSON blob in SharedPreferences so adding a field never
/// requires a schema migration across a dozen separate preference keys.
class DesktopLyricSettings {
  const DesktopLyricSettings({
    this.enabled = false,
    this.singleLine = false,
    this.showContext = true,
    this.showToggleAnima = true,
    this.maxLines = 2,
    this.wordColoring = true,
    this.locked = false,
    this.fontSize = 18,
    this.lineSpacing = 1.0,
    this.unplayColor = 0xFFFFFFFF,
    this.playedColor = 0xFF07C556,
    this.shadowColor = 0x99000000,
    this.alpha = 1.0,
    this.hideWhenForeground = true,
    this.x = 8,
    this.y = 62,
    this.width = 80,
  });

  final bool enabled;
  final bool singleLine;
  final bool showContext;
  final bool showToggleAnima;
  final int maxLines;
  final bool wordColoring;
  final bool locked;
  final double fontSize;
  final double lineSpacing;
  final int unplayColor;
  final int playedColor;
  final int shadowColor;
  final double alpha;

  /// Hide the floating window while the app is in the foreground and restore
  /// it automatically when the user returns to the home screen / another app.
  final bool hideWhenForeground;
  final int x;
  final int y;
  final int width;

  DesktopLyricSettings copyWith({
    bool? enabled,
    bool? singleLine,
    bool? showContext,
    bool? showToggleAnima,
    int? maxLines,
    bool? wordColoring,
    bool? locked,
    double? fontSize,
    double? lineSpacing,
    int? unplayColor,
    int? playedColor,
    int? shadowColor,
    double? alpha,
    bool? hideWhenForeground,
    int? x,
    int? y,
    int? width,
  }) => DesktopLyricSettings(
    enabled: enabled ?? this.enabled,
    singleLine: singleLine ?? this.singleLine,
    showContext: showContext ?? this.showContext,
    showToggleAnima: showToggleAnima ?? this.showToggleAnima,
    maxLines: maxLines ?? this.maxLines,
    wordColoring: wordColoring ?? this.wordColoring,
    locked: locked ?? this.locked,
    fontSize: fontSize ?? this.fontSize,
    lineSpacing: lineSpacing ?? this.lineSpacing,
    unplayColor: unplayColor ?? this.unplayColor,
    playedColor: playedColor ?? this.playedColor,
    shadowColor: shadowColor ?? this.shadowColor,
    alpha: alpha ?? this.alpha,
    hideWhenForeground: hideWhenForeground ?? this.hideWhenForeground,
    x: x ?? this.x,
    y: y ?? this.y,
    width: width ?? this.width,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'enabled': enabled,
    'singleLine': singleLine,
    'showContext': showContext,
    'showToggleAnima': showToggleAnima,
    'maxLines': maxLines,
    'wordColoring': wordColoring,
    'locked': locked,
    'fontSize': fontSize,
    'lineSpacing': lineSpacing,
    'unplayColor': unplayColor,
    'playedColor': playedColor,
    'shadowColor': shadowColor,
    'alpha': alpha,
    'hideWhenForeground': hideWhenForeground,
    'x': x,
    'y': y,
    'width': width,
  };

  /// Payload consumed by the Kotlin overlay. Colours are passed as ARGB ints.
  Map<String, dynamic> toNativeMap() => <String, dynamic>{
    'singleLine': singleLine,
    'showContext': showContext,
    'showToggleAnima': showToggleAnima,
    'maxLines': maxLines,
    'wordColoring': wordColoring,
    'locked': locked,
    'fontSize': fontSize,
    'lineSpacing': lineSpacing,
    'unplayColor': unplayColor,
    'playedColor': playedColor,
    'shadowColor': shadowColor,
    'alpha': alpha,
    'hideWhenForeground': hideWhenForeground,
    'x': x,
    'y': y,
    'width': width,
  };

  @override
  bool operator ==(Object other) =>
      other is DesktopLyricSettings &&
      other.enabled == enabled &&
      other.singleLine == singleLine &&
      other.showContext == showContext &&
      other.showToggleAnima == showToggleAnima &&
      other.maxLines == maxLines &&
      other.wordColoring == wordColoring &&
      other.locked == locked &&
      other.fontSize == fontSize &&
      other.lineSpacing == lineSpacing &&
      other.unplayColor == unplayColor &&
      other.playedColor == playedColor &&
      other.shadowColor == shadowColor &&
      other.alpha == alpha &&
      other.hideWhenForeground == hideWhenForeground &&
      other.x == x &&
      other.y == y &&
      other.width == width;

  @override
  int get hashCode => Object.hash(
    enabled,
    singleLine,
    showContext,
    showToggleAnima,
    maxLines,
    wordColoring,
    locked,
    fontSize,
    lineSpacing,
    unplayColor,
    playedColor,
    shadowColor,
    alpha,
    hideWhenForeground,
    x,
    y,
    width,
  );

  static DesktopLyricSettings fromJson(Object? value) {
    if (value is! Map) return const DesktopLyricSettings();
    final json = Map<String, dynamic>.from(value);
    bool flag(String key, bool fallback) =>
        json[key] is bool ? json[key] as bool : fallback;
    int number(String key, int fallback) =>
        (json[key] is num) ? (json[key] as num).round() : fallback;
    double decimal(String key, double fallback) =>
        (json[key] is num) ? (json[key] as num).toDouble() : fallback;
    return DesktopLyricSettings(
      enabled: flag('enabled', false),
      singleLine: flag('singleLine', false),
      showContext: flag('showContext', true),
      showToggleAnima: flag('showToggleAnima', true),
      maxLines: number('maxLines', 2).clamp(1, 5),
      wordColoring: flag('wordColoring', true),
      locked: flag('locked', false),
      fontSize: decimal('fontSize', 18).clamp(10.0, 48.0),
      lineSpacing: decimal('lineSpacing', 1).clamp(0.6, 2.5),
      unplayColor: number('unplayColor', 0xFFFFFFFF),
      playedColor: number('playedColor', 0xFF07C556),
      shadowColor: number('shadowColor', 0x99000000),
      alpha: decimal('alpha', 1).clamp(0.2, 1.0),
      hideWhenForeground: flag('hideWhenForeground', true),
      x: number('x', 8).clamp(0, 90),
      y: number('y', 62).clamp(0, 95),
      width: number('width', 80).clamp(30, 100),
    );
  }

  static DesktopLyricSettings decode(String? raw) {
    if (raw == null || raw.isEmpty) return const DesktopLyricSettings();
    try {
      return fromJson(jsonDecode(raw));
    } catch (_) {
      return const DesktopLyricSettings();
    }
  }

  String encode() => jsonEncode(toJson());
}
