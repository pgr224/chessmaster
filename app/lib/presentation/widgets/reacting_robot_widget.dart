/// ReactingRobotWidget — Compact blinking AI Coach icon with an
/// auto-disappearing 1-2 line bubble dialogue.
/// Designed to sit outside the chessboard container so it never overlaps
/// or resizes the board.
library;

import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:chess_master/presentation/blocs/game/game_bloc.dart';
import 'package:chess_master/core/theme/app_theme.dart';
import 'package:chess_master/data/models/coach_model.dart';
import 'package:chess_master/domain/engine/personality_engine.dart';

part 'reacting_robot_animator.dart';
part 'reacting_robot_bubble.dart';

// ═══════════════════════════════════════════════════
// ROBOT STATE — Determines the icon's mood color
// ═══════════════════════════════════════════════════
enum RobotMood {
  idle,
  thinking,
  happy,
  impressed,
  worried,
  disappointed,
  hinting,
  celebrating,
}

// ═══════════════════════════════════════════════════
// MAIN WIDGET
// ═══════════════════════════════════════════════════
class ReactingRobotWidget extends StatefulWidget {
  final GameState state;

  /// Whether to render the compact blinking icon.
  final bool showIcon;

  /// Whether to render the auto-disappearing 1-2 line bubble.
  final bool showBubble;

  /// When incremented by a parent (e.g. tapping a separate icon), re-shows
  /// the auto-disappearing bubble.
  final int replayToken;

  /// Optional override callback when the blinking icon is tapped.
  final VoidCallback? onIconTap;

  const ReactingRobotWidget({
    super.key,
    required this.state,
    this.showIcon = true,
    this.showBubble = true,
    this.replayToken = 0,
    this.onIconTap,
  });

  @override
  State<ReactingRobotWidget> createState() => _ReactingRobotWidgetState();
}

class _ReactingRobotWidgetState extends State<ReactingRobotWidget>
    with TickerProviderStateMixin {
  Timer? _bubbleHideTimer;
  bool _bubbleVisible = false;
  String? _currentReaction;
  String? _lastBubbleSignature;
  RobotMood _mood = RobotMood.idle;

  // Animation controllers for the blinking icon
  late AnimationController _blinkController;
  late AnimationController _pulseController;

  static const List<String> _thinkingShortLines = [
    'Thinking...',
    'Checking options...',
    'Calculating...',
  ];

  @override
  void initState() {
    super.initState();
    _blinkController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 140),
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    )..repeat(reverse: true);

    _startBlinkLoop();
    _syncState(forceShowBubble: true);
  }

  @override
  void didUpdateWidget(covariant ReactingRobotWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldState = oldWidget.state;
    final newState = widget.state;

    final replayTriggered = widget.replayToken != oldWidget.replayToken;
    final stateChanged =
        oldState.showComputerThinking != newState.showComputerThinking ||
            oldState.showMoveFeedback != newState.showMoveFeedback ||
            oldState.coachFeedback != newState.coachFeedback ||
            oldState.activeHint != newState.activeHint ||
            oldState.aiMessage != newState.aiMessage ||
            oldState.isGameOver != newState.isGameOver;

    if (replayTriggered || stateChanged) {
      _syncState(forceShowBubble: replayTriggered);
    }
  }

  void _syncState({bool forceShowBubble = false}) {
    final s = widget.state;
    final feedback = s.showMoveFeedback ? s.coachFeedback : null;
    final hint = s.activeHint;
    final isThinking = s.showComputerThinking;

    if (feedback != null) {
      _mood = _moodFromClassification(feedback.classification);
      _currentReaction = _generateReaction(feedback, s);
    } else if (hint != null) {
      _mood = RobotMood.hinting;
    } else if (isThinking) {
      _mood = RobotMood.thinking;
    } else if (s.isGameOver) {
      _mood = RobotMood.celebrating;
    } else {
      _mood = RobotMood.idle;
      _currentReaction = null;
    }

    final signature = _computeSignature(feedback, hint, isThinking, s);
    if (signature == null) {
      _lastBubbleSignature = null;
      _hideBubble();
      if (mounted) setState(() {});
      return;
    }

    if (forceShowBubble || signature != _lastBubbleSignature) {
      _lastBubbleSignature = signature;
      final duration = hint != null
          ? const Duration(seconds: 6)
          : isThinking
              ? const Duration(milliseconds: 3500)
              : const Duration(milliseconds: 4500);
      _showBubbleFor(duration);
    }
  }

  String? _computeSignature(
    CoachFeedback? feedback,
    HintResult? hint,
    bool isThinking,
    GameState s,
  ) {
    if (hint != null) {
      return 'hint:${hint.bestMoveAlgebraic}:${hint.currentHintText}';
    }
    if (feedback != null) {
      return 'fb:${feedback.timestamp.microsecondsSinceEpoch}:${feedback.message}';
    }
    if (isThinking) {
      return 'think:${s.currentFEN}:${s.aiMessage ?? ''}';
    }
    return null;
  }

  void _showBubbleFor(Duration duration) {
    _bubbleHideTimer?.cancel();
    if (!_bubbleVisible) {
      _bubbleVisible = true;
    }
    if (mounted) setState(() {});
    _bubbleHideTimer = Timer(duration, () {
      if (mounted) {
        setState(() {
          _bubbleVisible = false;
        });
      }
    });
  }

  void _hideBubble() {
    _bubbleHideTimer?.cancel();
    _bubbleHideTimer = null;
    _bubbleVisible = false;
  }

  void _handleIconTap() {
    if (widget.onIconTap != null) {
      widget.onIconTap!();
      return;
    }
    if (_bubbleVisible) {
      setState(() => _hideBubble());
    } else {
      _showBubbleFor(
        widget.state.activeHint != null
            ? const Duration(seconds: 6)
            : const Duration(milliseconds: 4500),
      );
    }
  }

  RobotMood _moodFromClassification(MoveClassification c) {
    return switch (c) {
      MoveClassification.brilliant => RobotMood.impressed,
      MoveClassification.best => RobotMood.happy,
      MoveClassification.good => RobotMood.happy,
      MoveClassification.needsImprovement => RobotMood.worried,
      MoveClassification.mistake => RobotMood.disappointed,
      MoveClassification.blunder => RobotMood.disappointed,
    };
  }

  String _generateReaction(CoachFeedback feedback, GameState state) {
    if (feedback.message.isNotEmpty) return feedback.message;
    final personality = state.activePersonality ?? AIPersonality.aggressive;
    final classKey = switch (feedback.classification) {
      MoveClassification.brilliant => 'brilliant',
      MoveClassification.best => 'best',
      MoveClassification.good => 'good',
      MoveClassification.needsImprovement => 'mistake',
      MoveClassification.mistake => 'mistake',
      MoveClassification.blunder => 'blunder',
    };
    return personality.getMoveReaction(classKey);
  }

  void _startBlinkLoop() {
    if (!widget.showIcon) return;
    _blinkTimer = Timer(
        Duration(milliseconds: 1200 + math.Random().nextInt(1800)), () async {
      await _blinkController.forward();
      if (!mounted) return;
      await _blinkController.reverse();
      if (mounted) _startBlinkLoop();
    });
  }

  Timer? _blinkTimer;

  @override
  void dispose() {
    _blinkTimer?.cancel();
    _bubbleHideTimer?.cancel();
    _blinkController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  // ═══════════════════════════════════════════════
  // COLORS
  // ═══════════════════════════════════════════════
  Color get _moodColor => switch (_mood) {
        RobotMood.idle => AppTheme.skyBlue,
        RobotMood.thinking => AppTheme.accentCyan,
        RobotMood.happy => const Color(0xFF81C784),
        RobotMood.impressed => AppTheme.lavender,
        RobotMood.worried => AppTheme.accentOrange,
        RobotMood.disappointed => AppTheme.accentRed,
        RobotMood.hinting => AppTheme.goldPrimary,
        RobotMood.celebrating => AppTheme.goldPrimary,
      };

  Color get _eyeColor => switch (_mood) {
        RobotMood.idle => AppTheme.skyBlue,
        RobotMood.thinking => const Color(0xFF00FFFF),
        RobotMood.happy => const Color(0xFF4CAF50),
        RobotMood.impressed => const Color(0xFFE040FB),
        RobotMood.worried => const Color(0xFFFF9800),
        RobotMood.disappointed => const Color(0xFFFF5722),
        RobotMood.hinting => AppTheme.goldPrimary,
        RobotMood.celebrating => AppTheme.goldLight,
      };

  String? _resolveBubbleMessage() {
    final s = widget.state;
    final feedback = s.showMoveFeedback ? s.coachFeedback : null;
    final hint = s.activeHint;
    final isThinking = s.showComputerThinking;

    if (hint != null) {
      return hint.currentHintText.replaceAll('\n', ' ').trim();
    }
    if (feedback != null) {
      final msg = (_currentReaction ?? feedback.message).trim();
      return msg.isNotEmpty ? msg.replaceAll('\n', ' ') : null;
    }
    if (isThinking) {
      final msg = s.aiMessage?.trim();
      if (msg != null && msg.isNotEmpty) {
        return msg.replaceAll('\n', ' ');
      }
      return _thinkingShortLines[
          s.moveHistory.length % _thinkingShortLines.length];
    }
    return null;
  }

  // ═══════════════════════════════════════════════
  // BUILD
  // ═══════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final isActive =
        s.showComputerThinking || s.showMoveFeedback || s.activeHint != null;
    if (!isActive) return const SizedBox.shrink();

    final bubbleText = _resolveBubbleMessage();
    final showBubbleNow =
        widget.showBubble && _bubbleVisible && bubbleText != null;

    if (!widget.showIcon) {
      if (!showBubbleNow) return const SizedBox.shrink();
      return _buildQuoteBubble(text: bubbleText);
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        GestureDetector(
          onTap: _handleIconTap,
          child: _buildBlinkingIcon(),
        ),
        if (widget.showBubble && bubbleText != null) ...[
          const SizedBox(width: 8),
          Flexible(
            child: AnimatedSwitcher(
              duration: 240.ms,
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: anim.drive(
                    Tween<Offset>(
                      begin: const Offset(-0.08, 0),
                      end: Offset.zero,
                    ),
                  ),
                  child: child,
                ),
              ),
              child: showBubbleNow
                  ? _buildQuoteBubble(
                      key: ValueKey(bubbleText),
                      text: bubbleText,
                    )
                  : const SizedBox.shrink(key: ValueKey('hidden')),
            ),
          ),
        ],
      ],
    );
  }
}
