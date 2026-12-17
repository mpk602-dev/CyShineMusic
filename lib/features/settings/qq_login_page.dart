import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/sdk/qq_wx_login.dart';
import '../../core/storage/tx_cookie_store.dart';
import '../../core/ui/app_toast.dart';
import '../../core/ui/car_display_layout.dart';
import '../../theme/app_theme.dart';
import '../shell/shell_bottom_area.dart';
import '../shell/widgets/scrolling_page_header.dart';
import 'widgets/qr_login_panel.dart';
import 'widgets/settings_action.dart';

/// Signs in to QQ Music with a WeChat scan. The QR is a plain image served by
/// the WeChat open platform — the app never loads a web page here.
class QqLoginPage extends ConsumerStatefulWidget {
  const QqLoginPage({super.key});

  @override
  ConsumerState<QqLoginPage> createState() => _QqLoginPageState();
}

class _QqLoginPageState extends ConsumerState<QqLoginPage> {
  /// Bumped on every restart so a stale poll loop cannot write state.
  int _generation = 0;
  QqQrSession? _session;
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
    final session = await QqWxLogin.create();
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

  Future<void> _loop(QqQrSession session, int generation) async {
    // WeChat codes live for a few minutes; past that the uuid is dead and a new
    // QR has to be minted, so the loop stops instead of hammering the endpoint.
    final deadline = DateTime.now().add(const Duration(minutes: 4));
    var last = 408;
    while (mounted && generation == _generation) {
      final startedAt = DateTime.now();
      final poll = await QqWxLogin.poll(session, last: last);
      if (!mounted || generation != _generation) return;
      switch (poll.state) {
        case QqQrState.waiting:
          if (DateTime.now().isAfter(deadline)) {
            setState(() => _state = QrPanelState.expired);
            return;
          }
          last = 408;
        case QqQrState.scanned:
          if (_state != QrPanelState.scanned) {
            setState(() => _state = QrPanelState.scanned);
          }
          last = 404;
        case QqQrState.expired:
          setState(() => _state = QrPanelState.expired);
          return;
        case QqQrState.authorized:
          await _exchange(poll.code!, generation);
          return;
      }
      // A long-poll that answers instantly would spin the CPU; keep it slow.
      if (DateTime.now().difference(startedAt) <
          const Duration(milliseconds: 600)) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
    }
  }

  Future<void> _exchange(String code, int generation) async {
    setState(() => _state = QrPanelState.exchanging);
    final cookie = await QqWxLogin.exchange(code);
    if (!mounted || generation != _generation) return;
    if (cookie == null || !cookie.isLoggedIn) {
      setState(() {
        _state = QrPanelState.failed;
        _message = '登录信息无效，请重新扫码';
      });
      return;
    }
    await ref.read(txCookieProvider.notifier).save(cookie);
    if (!mounted || generation != _generation) return;
    setState(() => _state = QrPanelState.authorized);
    showAppToast(
      context,
      '已登录 QQ 音乐 · ${cookie.maskedUin}',
      type: AppToastType.success,
    );
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (mounted && generation == _generation) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.appSettingsSurface,
      body: CustomScrollView(
        key: const PageStorageKey('qq-login-scroll'),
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
                        title: '微信扫码登录',
                        children: [
                          QrLoginPanel(
                            key: const ValueKey('qq-login-qr'),
                            state: _state,
                            message: _message,
                            hint:
                                '打开手机微信「扫一扫」，扫描下方二维码，'
                                '并在手机上点「确认登录」。',
                            imageUrl: _session?.imageUrl,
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
                            '扫码登录后，内置兜底可以取到会员账号的 320k 与无损。'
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
