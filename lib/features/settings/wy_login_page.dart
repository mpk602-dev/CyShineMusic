import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/sdk/wy_qr_login.dart';
import '../../core/storage/wy_cookie_store.dart';
import '../../core/ui/app_toast.dart';
import '../../core/ui/car_display_layout.dart';
import '../../theme/app_theme.dart';
import '../shell/shell_bottom_area.dart';
import '../shell/widgets/scrolling_page_header.dart';
import 'widgets/qr_login_panel.dart';
import 'widgets/settings_action.dart';

/// Signs in to NetEase with the official QR flow. The code is rendered locally,
/// so nothing but an HTTP call is needed to poll for the confirmation.
class WyLoginPage extends ConsumerStatefulWidget {
  const WyLoginPage({super.key});

  @override
  ConsumerState<WyLoginPage> createState() => _WyLoginPageState();
}

class _WyLoginPageState extends ConsumerState<WyLoginPage> {
  int _generation = 0;
  WyQrSession? _session;
  QrPanelState _state = QrPanelState.loading;
  String? _message;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  Future<void> _start() async {
    final generation = ++_generation;
    setState(() {
      _state = QrPanelState.loading;
      _message = null;
      _session = null;
    });
    final session = await WyQrLogin.create();
    if (!mounted || generation != _generation) return;
    if (session == null) {
      setState(() {
        _state = QrPanelState.failed;
        _message = '二维码获取失败，请检查网络后重试';
      });
      return;
    }
    setState(() {
      _session = session;
      _state = QrPanelState.waiting;
    });
    unawaited(_loop(session, generation));
  }

  Future<void> _loop(WyQrSession session, int generation) async {
    final deadline = DateTime.now().add(const Duration(minutes: 4));
    while (mounted && generation == _generation) {
      final poll = await WyQrLogin.poll(session);
      if (!mounted || generation != _generation) return;
      switch (poll.state) {
        case WyQrState.waiting:
          if (DateTime.now().isAfter(deadline)) {
            setState(() => _state = QrPanelState.expired);
            return;
          }
        case WyQrState.scanned:
          if (_state != QrPanelState.scanned) {
            setState(() => _state = QrPanelState.scanned);
          }
        case WyQrState.expired:
          setState(() => _state = QrPanelState.expired);
          return;
        case WyQrState.authorized:
          final cookie = poll.cookie;
          if (cookie == null || !cookie.isLoggedIn) {
            setState(() {
              _state = QrPanelState.failed;
              _message = '登录信息无效，请重新扫码';
            });
            return;
          }
          setState(() => _state = QrPanelState.exchanging);
          await ref.read(wyCookieProvider.notifier).save(cookie);
          if (!mounted || generation != _generation) return;
          setState(() => _state = QrPanelState.authorized);
          showAppToast(
            context,
            '已登录网易云 · ${cookie.displayName}',
            type: AppToastType.success,
          );
          await Future<void>.delayed(const Duration(milliseconds: 600));
          if (mounted && generation == _generation) context.pop();
          return;
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.appSettingsSurface,
      body: CustomScrollView(
        key: const PageStorageKey('wy-login-scroll'),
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
                        title: '扫码登录',
                        children: [
                          QrLoginPanel(
                            key: const ValueKey('wy-login-qr'),
                            state: _state,
                            message: _message,
                            hint: '打开手机「网易云音乐」App，'
                                '点右上角扫一扫，扫描下方二维码并确认登录。',
                            content: _session?.content,
                            onRefresh: () => unawaited(_start()),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SettingsCard(
                        insetContent: true,
                        title: '说明',
                        children: [
                          Text(
                            '登录后内置兜底可获取账号权限内的最高音质；未登录时匿名最高约 320k。'
                            'Cookie 只保存在本机加密存储里，不会上传到任何服务器。',
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              height: 1.45,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '二维码约 4 分钟有效。过期后点「重新获取二维码」即可。',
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
