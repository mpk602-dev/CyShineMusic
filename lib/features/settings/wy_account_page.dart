import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../core/sdk/wy_session_check.dart';
import '../../core/storage/wy_cookie_store.dart';
import '../../core/ui/app_toast.dart';
import '../../core/ui/car_display_layout.dart';
import '../../theme/app_theme.dart';
import '../shell/shell_bottom_area.dart';
import '../shell/widgets/scrolling_page_header.dart';
import 'widgets/settings_action.dart';
import 'widgets/settings_sheet.dart';

/// Manages the NetEase session. The daily list and 320k work anonymously, so
/// this page is only about unlocking the account's own ceiling.
class WyAccountPage extends ConsumerWidget {
  const WyAccountPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncCookie = ref.watch(wyCookieProvider);
    final cookie = asyncCookie.valueOrNull;
    final loggedIn = cookie?.isLoggedIn ?? false;
    final loading = asyncCookie.isLoading;
    final scheme = Theme.of(context).colorScheme;
    // Holding a cookie is not the same as NetEase still accepting it.
    final expired =
        loggedIn &&
        ref.watch(wySessionValidityProvider) == WySessionValidity.expired;

    return Scaffold(
      backgroundColor: scheme.appSettingsSurface,
      body: CustomScrollView(
        key: const PageStorageKey('wy-account-scroll'),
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
                            key: const ValueKey('wy-account-status'),
                            padding: EdgeInsets.zero,
                            leading: Icon(
                              expired
                                  ? Icons.link_off_rounded
                                  : loggedIn
                                  ? Icons.verified_user_outlined
                                  : Icons.account_circle_outlined,
                              color: expired
                                  ? scheme.error
                                  : loggedIn
                                  ? null
                                  : scheme.onSurfaceVariant,
                            ),
                            title: Text(
                              switch (asyncCookie) {
                                AsyncLoading() => '正在读取',
                                AsyncError() => '读取失败',
                                _ =>
                                  expired
                                      ? '登录已失效'
                                      : loggedIn
                                      ? '已登录'
                                      : '未登录',
                              },
                              key: const ValueKey('wy-account-status-title'),
                              style: expired
                                  ? TextStyle(color: scheme.error)
                                  : null,
                            ),
                            subtitle: Text(
                              expired
                                  ? '网易云已不再认可这个会话，每日推荐正在使用公共推荐'
                                  : loggedIn
                                  ? '${cookie!.displayName} · 内置兜底取账号权限内的最高音质'
                                  : '匿名最高约 320k，每日推荐照常可用',
                            ),
                          ),
                          const SizedBox(height: 18),
                          Wrap(
                            spacing: 12,
                            runSpacing: 10,
                            children: [
                              prism.FilledButton.icon(
                                key: const ValueKey('wy-account-login-button'),
                                onPressed: loading
                                    ? null
                                    : () => context.push('/settings/wy/login'),
                                icon: const Icon(Icons.qr_code_scanner_rounded),
                                label: Text(
                                  expired
                                      ? '重新扫码'
                                      : loggedIn
                                      ? '重新登录'
                                      : '扫码登录',
                                ),
                              ),
                              if (expired)
                                prism.OutlinedButton.icon(
                                  key: const ValueKey(
                                    'wy-account-recheck-button',
                                  ),
                                  onPressed: () =>
                                      unawaited(_recheck(context, ref)),
                                  icon: const Icon(Icons.refresh_rounded),
                                  label: const Text('重新校验'),
                                ),
                              if (loggedIn)
                                prism.OutlinedButton.icon(
                                  key: const ValueKey(
                                    'wy-account-sign-out-button',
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
                            '音源脚本仍然优先。只有当所有脚本都取流失败时，才会用到这里的账号。',
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              height: 1.45,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '扫码用的是网易云音乐官方的二维码登录，扫码在手机上完成，'
                            '车机不需要键盘。Cookie 只保存在本机加密存储里，不上传。',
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

Future<void> _recheck(BuildContext context, WidgetRef ref) async {
  await ref.read(wyCookieProvider.notifier).verifySession(force: true);
  if (!context.mounted) return;
  final validity = ref.read(wySessionValidityProvider);
  showAppToast(
    context,
    switch (validity) {
      WySessionValidity.valid => '登录仍然有效',
      WySessionValidity.expired => '登录仍然失效，请重新扫码',
      WySessionValidity.unknown => '暂时无法校验，请检查网络后重试',
    },
    type: validity == WySessionValidity.valid
        ? AppToastType.success
        : AppToastType.warning,
  );
}

Future<void> _signOut(BuildContext context, WidgetRef ref) async {
  final confirmed =
      await showSettingsDialog<bool>(
        context: context,
        builder: (dialogContext) => prism.AlertDialog(
          title: '退出网易云音乐？',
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
          child: const Text('只会删除本机保存的 Cookie，内置兜底会退回匿名音质。'),
        ),
      ) ??
      false;
  if (!confirmed) return;
  await ref.read(wyCookieProvider.notifier).clear();
  if (!context.mounted) return;
  showAppToast(context, '已退出网易云音乐', type: AppToastType.success);
}
