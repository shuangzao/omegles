import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme.dart';
import '../application/video_chat_controller.dart';
import '../domain/session.dart';
import 'widgets/chat_panel.dart';
import 'widgets/control_bar.dart';
import 'widgets/sheets.dart';

/// Layar utama gaya OmeTV: partner di atas, kamu di bawah, full-screen.
class VideoChatScreen extends StatefulWidget {
  const VideoChatScreen({super.key});

  @override
  State<VideoChatScreen> createState() => _VideoChatScreenState();
}

class _VideoChatScreenState extends State<VideoChatScreen> {
  final _controller = VideoChatController();

  @override
  void initState() {
    super.initState();
    _controller.init();
    _controller.addListener(_showNotice);
  }

  void _showNotice() {
    final notice = _controller.notice;
    if (notice == null || !mounted) return;
    _controller.clearNotice();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(notice)));
  }

  @override
  void dispose() {
    _controller.removeListener(_showNotice);
    _controller.dispose();
    super.dispose();
  }

  Future<void> _openFilters() async {
    final result = await showFilterSheet(context, _controller.filters);
    if (result != null) await _controller.applyFilters(result);
  }

  Future<void> _openReport() async {
    final reason = await showReportSheet(context);
    if (reason != null) _controller.report(reason);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final c = _controller;
            return Column(
              children: [
                _Header(online: c.online),
                Expanded(child: _RemotePanel(controller: c)),
                _FilterBar(filters: c.filters, onTap: _openFilters),
                Expanded(child: _LocalPanel(controller: c)),
                if (c.chatOpen)
                  ChatPanel(
                    messages: c.messages,
                    onSend: c.sendChat,
                    onClose: () => c.setChatOpen(false),
                  ),
                ControlBar(
                  status: c.status,
                  micOn: c.micOn,
                  cameraOn: c.cameraOn,
                  unreadChat: c.unreadChat,
                  onStart: c.start,
                  onNext: c.next,
                  onStop: c.stop,
                  onToggleMic: c.toggleMic,
                  onToggleCamera: c.toggleCamera,
                  onFlipCamera: c.flipCamera,
                  onToggleChat: () => c.setChatOpen(!c.chatOpen),
                  onReport: _openReport,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.online});
  final int? online;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: AppColors.accent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(LucideIcons.video, color: Colors.white, size: 20),
          ),
          const SizedBox(width: 10),
          const Text(
            'Omegles',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const Spacer(),
          if (online != null) ...[
            const Icon(
              LucideIcons.users,
              color: AppColors.textSecondary,
              size: 16,
            ),
            const SizedBox(width: 6),
            Text(
              '$online online',
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

class _RemotePanel extends StatelessWidget {
  const _RemotePanel({required this.controller});
  final VideoChatController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return GestureDetector(
      onTap: c.status == SessionStatus.connected ? c.next : null,
      onVerticalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) < -300) c.next();
      },
      onHorizontalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) < -300) c.next();
      },
      child: Container(
        width: double.infinity,
        color: AppColors.panel,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (c.status == SessionStatus.connected)
              RTCVideoView(
                c.remoteRenderer,
                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
              ),
            if (c.status != SessionStatus.connected)
              _StatusPlaceholder(controller: c),
            if (c.peer != null && c.status == SessionStatus.connected)
              Positioned(
                left: 12,
                bottom: 12,
                child: _LabelChip(
                  icon: LucideIcons.globe,
                  text: c.peer!.label,
                ),
              ),
            if (c.status == SessionStatus.connected)
              const Positioned(
                right: 12,
                top: 12,
                child: _LabelChip(icon: LucideIcons.radio, text: 'Live'),
              ),
          ],
        ),
      ),
    );
  }
}

class _StatusPlaceholder extends StatelessWidget {
  const _StatusPlaceholder({required this.controller});
  final VideoChatController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final (icon, title, subtitle) = switch (c.status) {
      SessionStatus.searching => (
          LucideIcons.loaderCircle,
          'Mencari partner...',
          'Swipe ke atas atau tekan Next untuk lewati',
        ),
      SessionStatus.error => (
          LucideIcons.triangleAlert,
          'Ada kendala',
          c.errorMessage ?? 'Coba lagi ya.',
        ),
      _ => (
          LucideIcons.userRound,
          'Siap ngobrol?',
          'Tekan Start untuk mulai video chat acak',
        ),
    };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (c.status == SessionStatus.searching)
              const SizedBox(
                width: 56,
                height: 56,
                child: CircularProgressIndicator(
                  color: AppColors.accent,
                  strokeWidth: 4,
                ),
              )
            else
              Icon(
                icon,
                size: 56,
                color: c.status == SessionStatus.error
                    ? AppColors.danger
                    : AppColors.textMuted,
              ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.filters, required this.onTap});
  final Filters filters;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        color: AppColors.background,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            const Icon(
              LucideIcons.globe,
              color: AppColors.textSecondary,
              size: 16,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                filters.summary,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
            const Icon(
              LucideIcons.chevronUp,
              color: AppColors.textSecondary,
              size: 16,
            ),
          ],
        ),
      ),
    );
  }
}

class _LocalPanel extends StatelessWidget {
  const _LocalPanel({required this.controller});
  final VideoChatController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Container(
      width: double.infinity,
      color: AppColors.panel,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (c.hasLocalPreview && c.cameraOn)
            RTCVideoView(
              c.localRenderer,
              mirror: true,
              objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
            )
          else
            const Center(
              child: Icon(
                LucideIcons.videoOff,
                size: 40,
                color: AppColors.textMuted,
              ),
            ),
          const Positioned(
            left: 12,
            bottom: 12,
            child: _LabelChip(icon: LucideIcons.userRound, text: 'Kamu'),
          ),
          if (!c.micOn)
            const Positioned(
              right: 12,
              bottom: 12,
              child: _LabelChip(icon: LucideIcons.micOff, text: 'Mic mati'),
            ),
        ],
      ),
    );
  }
}

class _LabelChip extends StatelessWidget {
  const _LabelChip({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.accentSoft),
          const SizedBox(width: 6),
          Text(
            text,
            style: const TextStyle(color: Colors.white, fontSize: 13),
          ),
        ],
      ),
    );
  }
}
