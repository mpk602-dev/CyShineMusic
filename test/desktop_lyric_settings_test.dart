import 'package:flutter_test/flutter_test.dart';

import 'package:cy_shine_music/core/storage/desktop_lyric_settings.dart';

void main() {
  test('round trip keeps every field', () {
    const original = DesktopLyricSettings(
      enabled: true,
      singleLine: true,
      showContext: false,
      showToggleAnima: false,
      maxLines: 4,
      wordColoring: false,
      locked: true,
      fontSize: 26,
      lineSpacing: 1.8,
      unplayColor: 0xFF112233,
      playedColor: 0xFFFF2D95,
      shadowColor: 0x55000000,
      alpha: 0.7,
      hideWhenForeground: false,
      x: 25,
      y: 40,
      width: 65,
    );

    final restored = DesktopLyricSettings.decode(original.encode());
    expect(restored, original);
    expect(restored.enabled, isTrue);
    expect(restored.playedColor, 0xFFFF2D95);
    expect(restored.maxLines, 4);
    expect(restored.alpha, closeTo(0.7, 0.0001));
    expect(restored.hideWhenForeground, isFalse);
  });

  test('hideWhenForeground defaults on for older backups', () {
    final restored = DesktopLyricSettings.fromJson(<String, dynamic>{
      'enabled': true,
    });
    expect(restored.hideWhenForeground, isTrue);
    expect(restored.toNativeMap()['hideWhenForeground'], isTrue);
  });

  test('native payload carries ARGB colours and all style fields', () {
    const settings = DesktopLyricSettings(
      fontSize: 20,
      wordColoring: true,
      maxLines: 3,
    );
    final payload = settings.toNativeMap();
    expect(payload['unplayColor'], 0xFFFFFFFF);
    expect(payload['playedColor'], 0xFF07C556);
    expect(payload['wordColoring'], isTrue);
    expect(payload['maxLines'], 3);
    expect(payload.containsKey('enabled'), isFalse);
  });

  test('malformed json falls back to defaults', () {
    expect(
      DesktopLyricSettings.decode('not json'),
      const DesktopLyricSettings(),
    );
    final clamped = DesktopLyricSettings.fromJson(<String, dynamic>{
      'maxLines': 99,
      'fontSize': 500,
      'alpha': -1,
      'x': 1000,
    });
    expect(clamped.maxLines, 5);
    expect(clamped.fontSize, 48);
    expect(clamped.alpha, 0.2);
    expect(clamped.x, 90);
  });
}
