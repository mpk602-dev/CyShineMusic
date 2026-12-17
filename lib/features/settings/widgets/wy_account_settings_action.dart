import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/wy_cookie_store.dart';
import 'settings_action.dart';

/// Settings row for the NetEase session. Same framing as the QQ row: it raises
/// the fallback's ceiling, it is not a requirement for playback.
class WyAccountSettingsAction extends ConsumerWidget {
  const WyAccountSettingsAction({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncCookie = ref.watch(wyCookieProvider);
    final cookie = asyncCookie.valueOrNull;
    final loggedIn = cookie?.isLoggedIn ?? false;
    return SettingsAction(
      key: const ValueKey('wy-account-setting'),
      icon: Icons.music_note_rounded,
      title: '网易云音乐账号',
      value: asyncCookie.isLoading
          ? '正在读取'
          : loggedIn
          ? '已登录 · ${cookie!.displayName}'
          : '未登录 · 匿名 320k',
      trailing: Icons.chevron_right_rounded,
      destination: '/settings/wy',
    );
  }
}
