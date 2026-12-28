import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../core/theme.dart';
import '../../../domain/entities/session.dart';

class ControlBar extends StatelessWidget {
  const ControlBar({
    super.key,
    required this.status,
    required this.micOn,
    required this.cameraOn,
    required this.unreadChat,
    required this.onStart,
    required this.onNext,
    required this.onStop,
    required this.onToggleMic,
    required this.onToggleCamera,
    required this.onFlipCamera,
    required this.onToggleChat,
    required this.onReport,
  });

  final SessionStatus status;
  final bool micOn;
  final bool cameraOn;
  final int unreadChat;
  final VoidCallback onStart;
  final VoidCallback onNext;
  final VoidCallback onStop;
  final VoidCallback onToggleMic;
  final VoidCallback onToggleCamera;
  final VoidCallback onFlipCamera;
  final VoidCallback onToggleChat;
  final VoidCallback onReport;

  bool get _busy =>
      status == SessionStatus.searching || status == SessionStatus.connected;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.background,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Row(
        children: [
          _RoundButton(
            icon: micOn ? LucideIcons.mic : LucideIcons.micOff,
            active: micOn,
            tooltip: micOn ? 'Matikan mikrofon' : 'Nyalakan mikrofon',
            onTap: onToggleMic,
          ),
          _RoundButton(
            icon: cameraOn ? LucideIcons.video : LucideIcons.videoOff,
            active: cameraOn,
            tooltip: cameraOn ? 'Matikan kamera' : 'Nyalakan kamera',
            onTap: onToggleCamera,
          ),
          _RoundButton(
            icon: LucideIcons.switchCamera,
            active: true,
            tooltip: 'Balik kamera',
            onTap: onFlipCamera,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.icon(
              onPressed: _busy ? onNext : onStart,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(52),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                textStyle:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              icon: Icon(
                _busy ? LucideIcons.skipForward : LucideIcons.play,
                size: 22,
              ),
              label: Text(_busy ? 'Next' : 'Start'),
            ),
          ),
          const SizedBox(width: 8),
          if (_busy)
            _RoundButton(
              icon: LucideIcons.square,
              active: false,
              tooltip: 'Stop',
              onTap: onStop,
            ),
          _RoundButton(
            icon: LucideIcons.messageCircle,
            active: status == SessionStatus.connected,
            badge: unreadChat,
            tooltip: 'Chat',
            onTap: status == SessionStatus.connected ? onToggleChat : null,
          ),
          _RoundButton(
            icon: LucideIcons.flag,
            active: status == SessionStatus.connected,
            tooltip: 'Laporkan partner',
            onTap: status == SessionStatus.connected ? onReport : null,
          ),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.active,
    required this.tooltip,
    required this.onTap,
    this.badge = 0,
  });

  final IconData icon;
  final bool active;
  final String tooltip;
  final VoidCallback? onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          IconButton(
            onPressed: onTap,
            tooltip: tooltip,
            icon: Icon(icon, size: 22),
            color: active ? AppColors.textPrimary : AppColors.accentSoft,
            disabledColor: AppColors.textMuted.withValues(alpha: 0.4),
            style: IconButton.styleFrom(
              backgroundColor: AppColors.panelAlt,
              minimumSize: const Size(48, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
          if (badge > 0 && enabled)
            Positioned(
              right: -2,
              top: -2,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: AppColors.accent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  badge > 9 ? '9+' : '$badge',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
