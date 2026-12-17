import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../core/sdk/tx_cookie.dart';
import '../../core/storage/tx_cookie_store.dart';
import '../../core/ui/app_toast.dart';
import '../../core/ui/car_display_layout.dart';
import '../../core/ui/widgets/app_confirmation_buttons.dart';
import '../../theme/app_theme.dart';
import '../shell/shell_bottom_area.dart';
import '../shell/widgets/scrolling_page_header.dart';
import 'widgets/settings_action.dart';
import 'widgets/settings_sheet.dart';

/// Explains and manages the QQ session the built-in resolver uses. Scripts stay
/// first in line; the session only decides how good the last-resort fallback
/// can be (128k anonymous vs 320k/lossless signed in).
class QqAccountPage extends ConsumerWidget {
  const QqAccountPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncCookie = ref.watch(txCookieProvider);
    final cookie = asyncCookie.valueOrNull;
    final loggedIn = cookie?.isLoggedIn ?? false;
    final loading = asyncCookie.isLoading;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: scheme.appSettingsSurface,
      body: CustomScrollView(
        key: const PageStorageKey('qq-account-scroll'),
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
              ShellBottomArea.contentPadding(context, 118),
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
                      SettingsCard(
                        insetContent: true,
                        title: '登录状态',
                        children: [
                          prism.ListRow(
                            key: const ValueKey('qq-account-status'),
                            padding: EdgeInsets.zero,
                            leading: Icon(
                              loggedIn
                                  ? Icons.verified_user_outlined
                                  : Icons.account_circle_outlined,
                              color: loggedIn ? null : scheme.onSurfaceVariant,
                            ),
                            title: Text(switch (asyncCookie) {
                              AsyncLoading() => '正在读取',
                              AsyncError() => '读取失败',
                              _ => loggedIn ? '已登录' : '未登录',
                            }),
                            subtitle: Text(
                              loggedIn
                                  ? '${cookie!.maskedUin} · 内置兜底可取 320k 与无损'
                                  : '内置兜底只能取 128k',
                            ),
                          ),
                          const SizedBox(height: 18),
                          Wrap(
                            spacing: 12,
                            runSpacing: 10,
                            children: [
                              prism.FilledButton.icon(
                                key: const ValueKey('qq-account-login-button'),
                                onPressed: loading
                                    ? null
                                    : () => context.push('/settings/qq/login'),
                                icon: const Icon(Icons.qr_code_scanner_rounded),
                                label: Text(loggedIn ? '重新扫码' : '微信扫码登录'),
                              ),
                              prism.OutlinedButton.icon(
                                key: const ValueKey('qq-account-paste-button'),
                                onPressed: loading
                                    ? null
                                    : () => unawaited(
                                        _pasteCookie(context, ref),
                                      ),
                                icon: const Icon(Icons.content_paste_rounded),
                                label: const Text('粘贴 Cookie'),
                              ),
                              if (loggedIn)
                                prism.OutlinedButton.icon(
                                  key: const ValueKey(
                                    'qq-account-sign-out-button',
                                  ),
                                  onPressed: () =>
                                      unawaited(_signOut(context, ref)),
                                  icon: const Icon(Icons.logout_rounded),
                                  label: const Text('退出登录'),
                                ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SettingsCard(
                        insetContent: true,
                        title: '说明',
                        children: [
                          Text(
                            '用手机微信扫一扫即可登录，车机不需要键盘。'
                            '音源脚本仍然优先，只有当所有脚本都取流失败时，才会用到这里的账号。',
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              height: 1.45,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '未登录：128k。登录后：会员账号可取 320k 与无损，非会员账号仍按 QQ 的权限给。'
                            'Cookie 只保存在本机加密存储里，不上传。',
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _pasteCookie(BuildContext context, WidgetRef ref) async {
  final cookie = await showSettingsDialog<TxCookie>(
    context: context,
    builder: (_) => const _PasteCookieDialog(),
  );
  if (cookie == null) return;
  await ref.read(txCookieProvider.notifier).save(cookie);
  if (!context.mounted) return;
  showAppToast(
    context,
    cookie.isLoggedIn ? '已保存 · ${cookie.maskedUin}' : '已保存，但缺少登录信息，仍按 128k 处理',
    type: cookie.isLoggedIn ? AppToastType.success : AppToastType.warning,
  );
}

Future<void> _signOut(BuildContext context, WidgetRef ref) async {
  final confirmed =
      await showSettingsDialog<bool>(
        context: context,
        builder: (dialogContext) => prism.AlertDialog(
          title: '退出 QQ 音乐？',
          actions: [
            prism.TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            prism.TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('退出登录'),
            ),
          ],
          child: const Text('只会删除本机保存的 Cookie，内置兜底会退回 128k。'),
        ),
      ) ??
      false;
  if (!confirmed) return;
  await ref.read(txCookieProvider.notifier).clear();
  if (!context.mounted) return;
  showAppToast(context, '已退出 QQ 音乐', type: AppToastType.success);
}

class _PasteCookieDialog extends StatefulWidget {
  const _PasteCookieDialog();

  @override
  State<_PasteCookieDialog> createState() => _PasteCookieDialogState();
}

class _PasteCookieDialogState extends State<_PasteCookieDialog> {
  final _controller = TextEditingController();
  TxCookie? _parsed;
  bool _dirty = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    setState(() {
      _parsed = TxCookie.parse(value);
      _dirty = value.trim().isNotEmpty;
    });
  }

  @override
  Widget build(BuildContext context) {
    final parsed = _parsed;
    final scheme = Theme.of(context).colorScheme;
    return prism.AlertDialog(
      title: '粘贴 Cookie',
      hasFields: true,
      actions: [
        AppConfirmationButtons(
          onCancel: () => Navigator.of(context).pop(),
          onConfirm: _dirty ? () => Navigator.of(context).pop(parsed) : null,
          confirmChild: const Text('保存'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          const Text('在浏览器登录 y.qq.com 后，从开发者工具复制整行 Cookie 粘贴到这里。'),
          prism.TextField(
            controller: _controller,
            autofocus: false,
            maxLines: 4,
            minLines: 3,
            autocorrect: false,
            enableSuggestions: false,
            style: const TextStyle(fontSize: 12, height: 1.35),
            decoration: const prism.InputDecoration(
              hintText: 'uin=o0…; qm_keyst=…;',
            ),
            onChanged: _onChanged,
          ),
          Text(
            parsed == null
                ? '还没有粘贴内容'
                : parsed.isLoggedIn
                ? '识别到登录信息 · ${parsed.maskedUin}'
                : '缺少 uin 或会话密钥，保存后仍按 128k 处理',
            style: TextStyle(
              fontSize: 12,
              color: parsed?.isLoggedIn ?? false
                  ? scheme.primary
                  : scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
