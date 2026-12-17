import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/tx_cookie_store.dart';
import 'settings_action.dart';

/// Settings row for the QQ session. Scripts still come first, so the row reads
/// as the fallback's quality ceiling rather than as a playback requirement.
class QqAccountSettingsAction extends ConsumerWidget {
  const QqAccountSettingsAction({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncCookie = ref.watch(txCookieProvider);
    final cookie = asyncCookie.valueOrNull;
    final loggedIn = cookie?.isLoggedIn ?? false;
    return SettingsAction(
      key: const ValueKey('qq-account-setting'),
      icon: Icons.account_circle_outlined,
      title: 'QQ 音乐账号',
      value: asyncCookie.isLoading
          ? '正在读取'
          : loggedIn
          ? '已登录 · ${cookie!.maskedUin}'
          : '未登录 · 兜底 128k',
      trailing: Icons.chevron_right_rounded,
      destination: '/settings/qq',
    );
  }
}
