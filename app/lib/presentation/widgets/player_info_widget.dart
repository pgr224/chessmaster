import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/engine/chess_engine.dart';

class PlayerInfoWidget extends StatelessWidget {
  final Widget? trailing;
  final String name;
  final PieceColor color;
  final bool isActive;
  final bool isAI;
  final bool isThinking;
  final String? avatarUrl;
  final String? localAvatar;

  const PlayerInfoWidget({
    super.key,
    this.trailing,
    required this.name,
    required this.color,
    required this.isActive,
    required this.isAI,
    required this.isThinking,
    this.avatarUrl,
    this.localAvatar,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: 400.ms,
      curve: Curves.easeInOut,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: isActive
            ? AppTheme.surface.withValues(alpha: 0.95)
            : AppTheme.navyCard.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isActive
              ? AppTheme.goldPrimary.withValues(alpha: 0.8)
              : Colors.transparent,
          width: 1.5,
        ),
        boxShadow: isActive
            ? [
                BoxShadow(
                    color: AppTheme.goldPrimary.withValues(alpha: 0.1),
                    blurRadius: 8)
              ]
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Avatar / piece color indicator
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: isActive
                  ? [
                      BoxShadow(
                        color: (avatarUrl != null
                                ? AppTheme.goldPrimary
                                : (color == PieceColor.white
                                    ? Colors.white70
                                    : Colors.black54))
                            .withValues(alpha: 0.3),
                        blurRadius: 8,
                        spreadRadius: 1,
                      )
                    ]
                  : null,
              border: Border.all(
                color: isActive
                    ? AppTheme.goldPrimary
                    : (color == PieceColor.white
                        ? AppTheme.goldDark
                        : AppTheme.textMuted),
                width: 2.5,
              ),
            ),
            child: ClipOval(
              child: _buildAvatarImage(),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
              child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: double.infinity,
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.fredoka(
                    color: AppTheme.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
              Text(
                color == PieceColor.white ? '⚪ White' : '⚫ Black',
                style: GoogleFonts.baloo2(
                  color: isActive ? AppTheme.textSecondary : AppTheme.textMuted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          )),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }

  Widget _buildAvatarImage() {
    if (avatarUrl != null && avatarUrl!.isNotEmpty) {
      return Image.network(
        avatarUrl!,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => _buildDefaultIcon(),
      );
    }

    if (localAvatar != null && localAvatar!.isNotEmpty) {
      if (localAvatar!.startsWith('assets/')) {
        return Image.asset(
          localAvatar!,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => _buildDefaultIcon(),
        );
      }
    }

    return _buildDefaultIcon();
  }

  Widget _buildDefaultIcon() {
    return Container(
      decoration: BoxDecoration(
        gradient: color == PieceColor.white
            ? const LinearGradient(colors: [Colors.white, Color(0xFFF5E6CA)])
            : const LinearGradient(
                colors: [Color(0xFF2D1B69), AppTheme.midnight]),
      ),
      child: Center(
        child: Icon(
          (isAI && isThinking)
              ? Icons.psychology_rounded
              : (isAI ? Icons.smart_toy_rounded : Icons.person_rounded),
          color: color == PieceColor.white ? AppTheme.midnight : Colors.white,
          size: 20,
        ),
      ),
    );
  }
}

/// Rebuild at expiry even in games without a ticking clock.
class PlayerUndoButton extends StatefulWidget {
  const PlayerUndoButton(
      {super.key, required this.label, this.deadline, this.onUndo});
  final String label;
  final DateTime? deadline;
  final VoidCallback? onUndo;

  @override
  State<PlayerUndoButton> createState() => _PlayerUndoButtonState();
}

class _PlayerUndoButtonState extends State<PlayerUndoButton> {
  Timer? _timer;
  bool _expired = false;

  void _schedule() {
    _timer?.cancel();
    final remaining = widget.deadline?.difference(DateTime.now());
    _expired = remaining != null && remaining <= Duration.zero;
    if (!_expired && remaining != null && widget.onUndo != null) {
      _timer = Timer(remaining, () => setState(() => _expired = true));
    }
  }

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(PlayerUndoButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.deadline != oldWidget.deadline ||
        (widget.onUndo == null) != (oldWidget.onUndo == null)) _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
        onPressed: _expired ? null : widget.onUndo,
        icon: const Icon(Icons.undo_rounded, size: 18),
        label: Text(widget.label),
        style: TextButton.styleFrom(
            foregroundColor: AppTheme.skyBlue,
            disabledForegroundColor: AppTheme.textMuted,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            visualDensity: VisualDensity.compact),
      );
}
