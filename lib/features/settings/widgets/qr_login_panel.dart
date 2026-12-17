import 'package:flutter/material.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:qr_flutter/qr_flutter.dart';

/// What the scan panel is currently waiting for. Both platforms share the same
/// four beats, so one widget covers them.
enum QrPanelState {
  loading,
  waiting,
  scanned,
  exchanging,
  authorized,
  expired,
  failed,
}

/// A QR code the user scans with a phone. Deliberately not a WebView: the code
/// itself is all a car head unit needs to show, and a phone does the scanning.
class QrLoginPanel extends StatelessWidget {
  const QrLoginPanel({
    super.key,
    required this.state,
    required this.hint,
    this.imageUrl,
    this.content,
    this.message,
    this.onRefresh,
  });

  final QrPanelState state;
  final String hint;

  /// Either an image the platform serves (QQ) or a payload we render ourselves
  /// (NetEase).
  final String? imageUrl;
  final String? content;

  /// Overrides the default status line, used for transport errors.
  final String? message;
  final VoidCallback? onRefresh;

  static const _size = 208.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dead = state == QrPanelState.expired || state == QrPanelState.failed;
    final status = message ?? _statusText();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          hint,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            height: 1.45,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 14),
        Center(
          child: _QrBox(
            size: _size,
            dead: dead,
            state: state,
            imageUrl: imageUrl,
            content: content,
            onRefresh: onRefresh,
          ),
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (state == QrPanelState.loading ||
                state == QrPanelState.exchanging)
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Icon(
                _statusIcon,
                size: 16,
                color: dead ? scheme.error : scheme.primary,
              ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                status,
                key: const ValueKey('qr-login-status'),
                style: TextStyle(
                  fontSize: 13,
                  color: dead ? scheme.error : scheme.onSurface,
                ),
              ),
            ),
          ],
        ),
        if (dead || state == QrPanelState.waiting) ...[
          const SizedBox(height: 12),
          Center(
            child: prism.OutlinedButton.icon(
              key: const ValueKey('qr-login-refresh'),
              onPressed: onRefresh,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(dead ? '重新获取二维码' : '刷新二维码'),
            ),
          ),
        ],
      ],
    );
  }

  String _statusText() => switch (state) {
    QrPanelState.loading => '正在获取二维码…',
    QrPanelState.waiting => '等待扫码',
    QrPanelState.scanned => '已扫码，请在手机上确认登录',
    QrPanelState.exchanging => '正在保存登录信息…',
    QrPanelState.authorized => '登录成功',
    QrPanelState.expired => '二维码已过期',
    QrPanelState.failed => '二维码获取失败',
  };

  IconData get _statusIcon => switch (state) {
    QrPanelState.scanned => Icons.phone_iphone_rounded,
    QrPanelState.authorized => Icons.check_circle_outline_rounded,
    QrPanelState.expired => Icons.timer_off_outlined,
    QrPanelState.failed => Icons.wifi_off_rounded,
    _ => Icons.qr_code_2_rounded,
  };
}

class _QrBox extends StatelessWidget {
  const _QrBox({
    required this.size,
    required this.dead,
    required this.state,
    required this.imageUrl,
    required this.content,
    required this.onRefresh,
  });

  final double size;
  final bool dead;
  final QrPanelState state;
  final String? imageUrl;
  final String? content;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final url = imageUrl;
    final payload = content;
    final Widget qr;
    if (url != null && url.isNotEmpty) {
      qr = Image.network(
        url,
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        errorBuilder: (context, error, stack) => SizedBox(
          width: size,
          height: size,
          child: Icon(Icons.broken_image_outlined, color: scheme.error),
        ),
        loadingBuilder: (context, child, progress) => progress == null
            ? child
            : SizedBox(
                width: size,
                height: size,
                child: const Center(
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              ),
      );
    } else if (payload != null && payload.isNotEmpty) {
      qr = QrImageView(
        data: payload,
        size: size,
        version: QrVersions.auto,
        padding: EdgeInsets.zero,
        backgroundColor: Colors.white,
        eyeStyle: const QrEyeStyle(
          eyeShape: QrEyeShape.square,
          color: Color(0xFF000000),
        ),
        dataModuleStyle: const QrDataModuleStyle(
          dataModuleShape: QrDataModuleShape.square,
          color: Color(0xFF000000),
        ),
      );
    } else {
      qr = SizedBox(
        width: size,
        height: size,
        child: Center(
          child: state == QrPanelState.loading
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(Icons.qr_code_2_rounded, color: scheme.onSurfaceVariant),
        ),
      );
    }

    return Stack(
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            // Always white: scanners need contrast, and a dark "themed" QR is
            // the single most common reason a code refuses to read.
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: scheme.outlineVariant.withValues(alpha: .4)),
          ),
          child: qr,
        ),
        if (dead)
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Material(
                color: Colors.black.withValues(alpha: .55),
                child: InkWell(
                  onTap: onRefresh,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.refresh_rounded,
                        color: Colors.white,
                        size: 30,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        state == QrPanelState.failed ? '点击重试' : '点击刷新',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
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
}
