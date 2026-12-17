import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../../core/ui/app_sheet.dart';
import '../../../core/storage/settings_store.dart';

Future<void> showDesktopLyricSettingsSheet(
  BuildContext context,
  WidgetRef ref,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => const _DesktopLyricSettingsSheet(),
);

class _DesktopLyricSettingsSheet extends ConsumerWidget {
  const _DesktopLyricSettingsSheet();

  Future<void> _update(
    WidgetRef ref,
    DesktopLyricSettings Function(DesktopLyricSettings settings) update,
  ) => ref.read(settingsProvider.notifier).updateDesktopLyricSettings(update);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(
      settingsProvider.select((settings) => settings.desktopLyricSettings),
    );
    final colors = prism.Theme.of(context).colorScheme;
    final notifier = ref.read(settingsProvider.notifier);

    Widget toggle({
      required String key,
      required String title,
      required bool value,
      required ValueChanged<bool> onChanged,
    }) => prism.DecorationListItem(
      key: ValueKey(key),
      title: Text(title),
      trailing: prism.Switch(value: value, onChanged: onChanged),
      onPressed: () => onChanged(!value),
    );

    Widget slider({
      required String key,
      required String title,
      required double value,
      required double min,
      required double max,
      required int divisions,
      required String label,
      required ValueChanged<double> onChanged,
    }) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(title, style: TextStyle(color: colors.onSurface)),
              const Spacer(),
              Text(
                label,
                style: prism.AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: colors.onSurfaceVariant),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            ),
            child: Slider(
              key: ValueKey(key),
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );

    return AppSheetLayout(
      key: const ValueKey('desktop-lyric-settings-sheet'),
      title: '桌面歌词设置',
      centerTitle: true,
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            prism.generateGroup([
              toggle(
                key: 'desktop-lyric-enable',
                title: '显示桌面歌词',
                value: settings.enabled,
                onChanged: (value) => unawaited(
                  _update(ref, (current) => current.copyWith(enabled: value)),
                ),
              ),
              toggle(
                key: 'desktop-lyric-hide-foreground',
                title: '仅在后台显示',
                value: settings.hideWhenForeground,
                onChanged: (value) => unawaited(
                  _update(
                    ref,
                    (current) => current.copyWith(hideWhenForeground: value),
                  ),
                ),
              ),
              toggle(
                key: 'desktop-lyric-lock',
                title: '锁定位置（不挡点击）',
                value: settings.locked,
                onChanged: (value) => unawaited(
                  _update(ref, (current) => current.copyWith(locked: value)),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            prism.ListFooter(
              text: settings.hideWhenForeground
                  ? '打开音乐时自动隐藏、回到桌面或其他应用时自动显示；锁定后窗口不再拦截点击。'
                  : '歌词会一直悬浮显示（包括打开音乐时）；锁定后窗口不再拦截点击。',
            ),
            const SizedBox(height: 20),
            prism.generateGroup([
              toggle(
                key: 'desktop-lyric-single-line',
                title: '单行显示',
                value: settings.singleLine,
                onChanged: (value) => unawaited(
                  _update(
                    ref,
                    (current) => current.copyWith(singleLine: value),
                  ),
                ),
              ),
              toggle(
                key: 'desktop-lyric-context',
                title: '显示前后歌词',
                value: settings.showContext,
                onChanged: (value) => unawaited(
                  _update(
                    ref,
                    (current) => current.copyWith(showContext: value),
                  ),
                ),
              ),
              toggle(
                key: 'desktop-lyric-animation',
                title: '换行动画',
                value: settings.showToggleAnima,
                onChanged: (value) => unawaited(
                  _update(
                    ref,
                    (current) => current.copyWith(showToggleAnima: value),
                  ),
                ),
              ),
              toggle(
                key: 'desktop-lyric-word-coloring',
                title: '逐字染色',
                value: settings.wordColoring,
                onChanged: (value) => unawaited(
                  _update(
                    ref,
                    (current) => current.copyWith(wordColoring: value),
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 20),
            slider(
              key: 'desktop-lyric-max-lines',
              title: '显示行数',
              value: settings.maxLines.toDouble(),
              min: 1,
              max: 5,
              divisions: 4,
              label: '${settings.maxLines} 行',
              onChanged: (value) => unawaited(
                _update(
                  ref,
                  (current) => current.copyWith(maxLines: value.round()),
                ),
              ),
            ),
            slider(
              key: 'desktop-lyric-font-size',
              title: '字号',
              value: settings.fontSize,
              min: 10,
              max: 48,
              divisions: 38,
              label: settings.fontSize.toStringAsFixed(0),
              onChanged: (value) => unawaited(
                _update(ref, (current) => current.copyWith(fontSize: value)),
              ),
            ),
            slider(
              key: 'desktop-lyric-line-spacing',
              title: '行距',
              value: settings.lineSpacing,
              min: 0.6,
              max: 2.5,
              divisions: 19,
              label: '${settings.lineSpacing.toStringAsFixed(1)} 倍',
              onChanged: (value) => unawaited(
                _update(ref, (current) => current.copyWith(lineSpacing: value)),
              ),
            ),
            slider(
              key: 'desktop-lyric-alpha',
              title: '不透明度',
              value: settings.alpha,
              min: 0.2,
              max: 1,
              divisions: 8,
              label: '${(settings.alpha * 100).round()}%',
              onChanged: (value) => unawaited(
                _update(ref, (current) => current.copyWith(alpha: value)),
              ),
            ),
            slider(
              key: 'desktop-lyric-width',
              title: '窗口宽度',
              value: settings.width.toDouble(),
              min: 30,
              max: 100,
              divisions: 14,
              label: '${settings.width}%',
              onChanged: (value) => unawaited(
                _update(
                  ref,
                  (current) => current.copyWith(width: value.round()),
                ),
              ),
            ),
            const SizedBox(height: 12),
            prism.generateGroup([
              prism.DecorationListItem(
                key: const ValueKey('desktop-lyric-played-color'),
                title: const Text('已播放颜色'),
                trailing: _ColorSwatch(color: settings.playedColor),
                onPressed: () => unawaited(
                  _pickColor(context, settings.playedColor, (color) {
                    unawaited(
                      _update(
                        ref,
                        (current) => current.copyWith(playedColor: color),
                      ),
                    );
                  }),
                ),
              ),
              prism.DecorationListItem(
                key: const ValueKey('desktop-lyric-unplay-color'),
                title: const Text('前后行文字颜色'),
                trailing: _ColorSwatch(color: settings.unplayColor),
                onPressed: () => unawaited(
                  _pickColor(context, settings.unplayColor, (color) {
                    unawaited(
                      _update(
                        ref,
                        (current) => current.copyWith(unplayColor: color),
                      ),
                    );
                  }),
                ),
              ),
              prism.DecorationListItem(
                key: const ValueKey('desktop-lyric-reset-position'),
                title: const Text('重置窗口位置'),
                onPressed: () => unawaited(
                  notifier.updateDesktopLyricSettings(
                    (current) => current.copyWith(x: 8, y: 62),
                  ),
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }

  Future<void> _pickColor(
    BuildContext context,
    int initial,
    ValueChanged<int> onPicked,
  ) async {
    final picked = await showDialog<int>(
      context: context,
      builder: (context) => _ColorGrid(initial: initial),
    );
    if (picked != null) onPicked(picked);
  }
}

class _ColorSwatch extends StatelessWidget {
  const _ColorSwatch({required this.color});

  final int color;

  @override
  Widget build(BuildContext context) => Container(
    width: 22,
    height: 22,
    decoration: BoxDecoration(
      color: Color(color),
      shape: BoxShape.circle,
      border: Border.all(
        color: prism.Theme.of(context).colorScheme.onSurfaceVariant,
        width: 0.5,
      ),
    ),
  );
}

class _ColorGrid extends StatelessWidget {
  const _ColorGrid({required this.initial});

  final int initial;

  static const List<int> _palette = <int>[
    0xFFFFFFFF,
    0xFFBDC3C7,
    0xFF7F8C8D,
    0xFF000000,
    0xFFF05252,
    0xFFF59E0B,
    0xFFFACC15,
    0xFF22C55E,
    0xFF07C556,
    0xFF06B6D4,
    0xFF3B82F6,
    0xFF6366F1,
    0xFFA855F7,
    0xFFFF2D95,
  ];

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('选择颜色'),
    content: SizedBox(
      width: 240,
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final color in _palette)
            GestureDetector(
              onTap: () => Navigator.of(context).pop(color),
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: Color(color),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: color == initial
                        ? prism.Theme.of(context).colorScheme.primary
                        : prism.Theme.of(context).colorScheme.onSurfaceVariant,
                    width: color == initial ? 3 : 1,
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
