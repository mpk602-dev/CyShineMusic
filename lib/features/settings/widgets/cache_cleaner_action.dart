import 'package:flutter/material.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../../core/services/app_cache_cleaner.dart';
import '../../../core/ui/app_toast.dart';
import '../widgets/settings_action.dart';
import '../widgets/settings_sheet.dart';

/// One tap: measure, confirm, sweep, report. Only the app's private cache is
/// touched, so downloaded music and library files survive.
class CacheCleanerAction extends StatefulWidget {
  const CacheCleanerAction({super.key});

  @override
  State<CacheCleanerAction> createState() => _CacheCleanerActionState();
}

class _CacheCleanerActionState extends State<CacheCleanerAction> {
  int? _bytes;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  Future<void> _measure() async {
    try {
      final bytes = await AppCacheCleaner.sizeInBytes();
      if (!mounted) return;
      setState(() => _bytes = bytes);
    } catch (_) {
      if (!mounted) return;
      setState(() => _bytes = null);
    }
  }

  Future<void> _clean() async {
    if (_busy) return;
    final size = _bytes;
    final confirmed =
        await showSettingsDialog<bool>(
          context: context,
          builder: (dialogContext) => prism.AlertDialog(
            title: '清理缓存？',
            actions: [
              prism.TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('取消'),
              ),
              prism.TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('清理'),
              ),
            ],
            child: Text(
              size == null
                  ? '会清除封面图片缓存与播放残留，不会删除已下载的音乐。'
                  : '将释放约 ${AppCacheCleaner.formatBytes(size)}。'
                        '只清除封面图片缓存与播放残留，不会删除已下载的音乐。',
            ),
          ),
        ) ??
        false;
    if (!confirmed || !mounted) return;

    setState(() => _busy = true);
    try {
      final freed = await AppCacheCleaner.clear();
      await _measure();
      if (!mounted) return;
      setState(() => _busy = false);
      showAppToast(
        context,
        freed == 0 ? '缓存已经是干净的' : '已释放 ${AppCacheCleaner.formatBytes(freed)}',
        type: freed == 0 ? AppToastType.info : AppToastType.success,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      showAppToast(context, '清理失败：$error', type: AppToastType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    return SettingsAction(
      key: const ValueKey('cache-cleaner-action'),
      icon: Icons.cleaning_services_outlined,
      title: '清理缓存',
      subtitle: '封面图片与播放残留，不会删除已下载的音乐',
      value: _busy
          ? '正在清理…'
          : bytes == null
          ? '计算中…'
          : AppCacheCleaner.formatBytes(bytes),
      trailing: Icons.chevron_right,
      onTap: _busy ? null : _clean,
    );
  }
}
