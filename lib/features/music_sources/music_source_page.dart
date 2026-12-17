import '../settings/widgets/settings_sheet.dart';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/music_sources/music_source_controller.dart';
import '../../core/music_sources/music_source_models.dart';
import '../../core/music_sources/music_source_metadata_parser.dart';
import '../../core/services/media_library.dart';
import '../../core/services/permission_service.dart';
import '../../core/services/storage_browser_service.dart';
import '../../core/storage/settings_store.dart';
import '../../core/ui/app_toast.dart';
import '../../core/ui/car_display_layout.dart';
import '../shell/shell_bottom_area.dart';
import '../shell/widgets/scrolling_page_header.dart';
import '../shell/shell_toolbar_visibility.dart';
import '../settings/widgets/storage_folder_picker_sheet.dart';
import 'music_source_import_dialog.dart';
import 'widgets/music_source_card.dart';

/// Injectable so UI tests can simulate a newer Android SDK.
final sourcePickerSdkProvider = Provider<Future<int>>((ref) => MediaLibrary.sdk);

/// 是否有读取音源脚本所需的存储权限；可注入以便测试跳过系统权限通道。
final scriptFileAccessProvider = Provider<Future<bool>>(
  (ref) => PermissionService.hasScriptFileRead(),
);

class MusicSourcePage extends ConsumerStatefulWidget {
  const MusicSourcePage({super.key});

  @override
  ConsumerState<MusicSourcePage> createState() => _MusicSourcePageState();
}

class _MusicSourcePageState extends ConsumerState<MusicSourcePage> {
  bool _importing = false;
  String? _checkingId;

  @override
  Widget build(BuildContext context) {
    final sourceState = ref.watch(musicSourceControllerProvider);
    return CustomScrollView(
      key: const PageStorageKey('music-source-scroll'),
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        const SliverToBoxAdapter(child: ScrollHeaderSpacer()),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            ShellBottomArea.contentPadding(context, 126),
          ),
          sliver: SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: CarDisplayLayout.contentConstraints(
                  context,
                  maxWidth: 640,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _ImportToolbar(
                      busy:
                          _importing ||
                          _checkingId != null ||
                          sourceState.valueOrNull?.activatingId != null,
                      onFile: _importFile,
                      onUrl: _importUrl,
                    ),
                    const SizedBox(height: 22),
                    sourceState.when(
                      loading: () => const Center(
                        child: Padding(
                          padding: EdgeInsets.all(40),
                          child: CircularProgressIndicator(),
                        ),
                      ),
                      error: (error, _) => _MessagePanel(
                        icon: Icons.error_outline_rounded,
                        message: '读取音源失败：$error',
                      ),
                      data: (value) => _buildSources(value),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSources(MusicSourceState value) {
    if (value.records.isEmpty) {
      return const _MessagePanel(
        icon: Icons.audio_file_outlined,
        message: '还没有音源',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              '已导入音源',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            Text(
              '已启用 ${value.enabledIds.length}/$kMaxEnabledMusicSourceCount',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 13,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        for (var index = 0; index < value.records.length; index++) ...[
          MusicSourceCard(
            record: value.records[index],
            enabled: value.isEnabled(value.records[index].id),
            priority: value.priorityOf(value.records[index].id),
            busy:
                _importing || _checkingId != null || value.activatingId != null,
            activating:
                value.activatingId == value.records[index].id ||
                _checkingId == value.records[index].id,
            onToggle: (enabled) => _toggle(value.records[index], enabled),
            onDelete: () => _delete(value.records[index]),
            onUpdate: () => _checkUpdate(value.records[index]),
          ),
          if (index != value.records.length - 1) const SizedBox(height: 10),
        ],
      ],
    );
  }

  Future<void> _importFile() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      if (!await confirmThirdPartySourceRisk(context) || !mounted) return;
      final settings = ref.read(settingsProvider);
      final browser = ref.read(storageBrowserServiceProvider);
      // Android 9 car ROMs often ship without DocumentsUI, which makes the
      // system picker fail with PlatformException(FilePicker, Unsupported).
      // The built-in browser reads legacy external storage directly, so make
      // it the default on API 28 and below regardless of the legacy setting.
      var sdk = 0;
      try {
        sdk = await ref.read(sourcePickerSdkProvider);
      } catch (_) {
        // Unknown SDK: prefer the reliable built-in browser on Android.
      }
      final legacyAndroid = browser.isSupported && sdk <= 28;
      if (browser.isSupported &&
          (legacyAndroid || settings.useBuiltInSourceFilePicker)) {
        final handled = await _importViaBuiltInBrowser(browser);
        if (handled || !mounted) return;
      }
      try {
        await _pickWithSystemFilePicker();
      } catch (error) {
        if (!browser.isSupported || !mounted) rethrow;
        showAppToast(
          context,
          '系统文件选择器不可用，已切换到内置目录浏览器',
          type: AppToastType.warning,
        );
        final handled = await _importViaBuiltInBrowser(browser);
        if (!handled) rethrow;
      }
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  /// 主动申请存储权限；查询或申请本身失败时视为可继续，让后续读取自然报错。
  Future<bool> _ensureScriptFileAccess() async {
    try {
      if (await ref.read(scriptFileAccessProvider)) return true;
      return await PermissionService.requestExternalStorageWrite();
    } catch (_) {
      return true;
    }
  }

  Future<bool> _importViaBuiltInBrowser(StorageBrowserService browser) async {
    if (!browser.isSupported) return false;
    try {
      if (!await _ensureScriptFileAccess()) {
        if (mounted) {
          showAppToast(
            context,
            '未获得存储权限，请在系统设置中授予后再导入音源',
            type: AppToastType.warning,
          );
        }
        return true;
      }
      if (!mounted) return true;
      final toolbar = ref.read(shellToolbarVisibleProvider.notifier);
      final wasToolbarVisible = ref.read(shellToolbarVisibleProvider);
      toolbar.state = false;
      String? path;
      try {
        path = await showStorageFolderPickerSheet(
          context,
          title: '选择音源脚本（.js）',
          fileExtensions: const {'js'},
          service: browser,
        );
      } finally {
        if (toolbar.mounted) toolbar.state = wasToolbarVisible;
      }
      if (path == null || !mounted) return true;
      final script = await _readScriptFile(path);
      if (!mounted) return true;
      await _import(script, path, alreadyBusy: true);
      return true;
    } on MissingPluginException {
      // The native channel is missing in an older APK; allow the caller to
      // fall back to the system picker in that case.
      return false;
    } on FileSystemException {
      if (mounted) {
        showAppToast(
          context,
          '无法读取该脚本，请把 .js 文件放到内部存储后重试',
          type: AppToastType.error,
        );
      }
      return true;
    } catch (error) {
      _showError(error);
      return true;
    }
  }

  Future<void> _pickWithSystemFilePicker() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: '选择音源脚本',
      type: FileType.custom,
      allowedExtensions: const ['js'],
      withData: true,
    );
    if (result == null || !mounted) return;
    final picked = result.files.single;
    if (picked.size > kMaxMusicSourceScriptBytes) {
      throw const FormatException('音源脚本不能超过 2 MB');
    }
    final bytes = picked.bytes;
    final path = picked.path;
    if (bytes == null && path == null) {
      throw const FileSystemException('无法读取所选脚本，请尝试开启音源内置文件选择器');
    }
    final script = bytes != null
        ? utf8.decode(bytes)
        : await _readScriptFile(path!);
    if (!mounted) return;
    await _import(script, path ?? picked.name, alreadyBusy: true);
  }

  Future<String> _readScriptFile(String path) async {
    final file = File(path);
    if (await file.length() > kMaxMusicSourceScriptBytes) {
      throw const FormatException('音源脚本不能超过 2 MB');
    }
    return file.readAsString();
  }

  Future<void> _importUrl() async {
    final url = await showMusicSourceUrlDialog(context);
    if (url == null || !mounted) return;
    if (!await confirmThirdPartySourceRisk(context)) return;
    setState(() => _importing = true);
    try {
      final response = await ref
          .read(apiClientProvider)
          .get<String>(url, options: Options(responseType: ResponseType.plain));
      await _import(response.data ?? '', url, alreadyBusy: true);
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _import(
    String script,
    String origin, {
    bool alreadyBusy = false,
  }) async {
    if (!alreadyBusy) setState(() => _importing = true);
    try {
      final record = await ref
          .read(musicSourceControllerProvider.notifier)
          .importScript(script: script, origin: origin);
      if (!mounted) return;
      final enabled = ref
          .read(musicSourceControllerProvider)
          .valueOrNull
          ?.isEnabled(record.id);
      showAppToast(
        context,
        enabled == true
            ? '已导入并启用 ${record.name}'
            : '已导入 ${record.name}，启用数量已达上限',
        type: AppToastType.success,
      );
    } finally {
      if (!alreadyBusy && mounted) setState(() => _importing = false);
    }
  }

  Future<void> _toggle(MusicSourceRecord record, bool enabled) async {
    try {
      final controller = ref.read(musicSourceControllerProvider.notifier);
      if (enabled) {
        await controller.activate(record.id);
      } else {
        await controller.deactivate(record.id);
      }
      if (!mounted) return;
      showAppToast(
        context,
        enabled ? '已启用 ${record.name}' : '已停用 ${record.name}',
        type: AppToastType.success,
      );
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _checkUpdate(MusicSourceRecord record) async {
    if (_checkingId != null || _importing) return;
    setState(() => _checkingId = record.id);
    final progress = showAppToast(
      context,
      '正在检查音源更新…',
      duration: const Duration(seconds: 20),
    );
    try {
      final available = await ref
          .read(musicSourceControllerProvider.notifier)
          .checkForUpdate(record.id, showAgain: true);
      dismissAppToast(progress, showRemoveAnimation: false);
      if (mounted && !available) {
        showAppToast(context, '未发现可用更新');
      }
    } catch (error) {
      dismissAppToast(progress, showRemoveAnimation: false);
      _showError(error);
    } finally {
      if (mounted) setState(() => _checkingId = null);
    }
  }

  Future<void> _delete(MusicSourceRecord record) async {
    final confirmed = await showSettingsDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除音源'),
        content: Text('确定删除「${record.name}」吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(musicSourceControllerProvider.notifier).remove(record.id);
  }

  void _showError(Object error) {
    if (!mounted) return;
    showAppToast(context, '音源操作失败：$error', type: AppToastType.error);
  }
}

class _ImportToolbar extends StatelessWidget {
  const _ImportToolbar({
    required this.busy,
    required this.onFile,
    required this.onUrl,
  });

  final bool busy;
  final VoidCallback onFile;
  final VoidCallback onUrl;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 48,
            child: FilledButton.icon(
              onPressed: busy ? null : onFile,
              icon: const Icon(Icons.file_open_rounded, size: 20),
              label: const Text('本地导入'),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SizedBox(
            height: 48,
            child: OutlinedButton.icon(
              onPressed: busy ? null : onUrl,
              icon: const Icon(Icons.link_rounded, size: 20),
              label: const Text('URL 导入'),
            ),
          ),
        ),
      ],
    );
  }
}

class _MessagePanel extends StatelessWidget {
  const _MessagePanel({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 56),
      child: Column(
        children: [
          Icon(icon, size: 38, color: scheme.outline),
          const SizedBox(height: 12),
          Text(message, style: TextStyle(color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}
