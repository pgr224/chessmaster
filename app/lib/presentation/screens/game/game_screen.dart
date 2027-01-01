import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:audioplayers/audioplayers.dart';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:confetti/confetti.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/extensions.dart';
import '../../../core/router/app_router.dart';
import '../../widgets/guest_account_prompt.dart';
import '../../../data/models/game_config.dart';
import '../../../data/models/tutorial_model.dart';
import '../../../data/services/elo_service.dart';
import '../../../presentation/blocs/game/game_bloc.dart';
import '../../../presentation/blocs/settings/settings_bloc.dart';
import '../../../presentation/blocs/multiplayer/multiplayer_bloc.dart';
import '../../../presentation/blocs/auth/auth_bloc.dart';
import '../../../presentation/blocs/theme/theme_bloc.dart';
import '../../../domain/engine/chess_engine.dart';
import '../../widgets/chess_board_widget.dart';
import '../../widgets/captured_pieces_widget.dart';
import '../../widgets/move_history_widget.dart';
import '../../widgets/promotion_dialog.dart';
import '../../widgets/game_over_overlay.dart';
import '../../widgets/game_over_reveal.dart';
import '../../widgets/player_info_widget.dart';

import '../../widgets/reacting_robot_widget.dart';
import '../../widgets/game_rules_dialog.dart';
import '../../widgets/eval_bar_widget.dart';
import '../../widgets/chat_widget.dart';
import '../../utils/game_feedback_changes.dart';

part 'game_screen_players.dart';
part 'game_screen_board.dart';
part 'game_screen_controls.dart';
part 'game_screen_overlays.dart';

class GameScreen extends StatefulWidget {
  final GameConfig config;
  final TutorialLesson? tutorial;
  const GameScreen({super.key, required this.config, this.tutorial});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with TickerProviderStateMixin {
  late ConfettiController _confettiController;
  late AnimationController _checkAnimController;
  final AudioPlayer _audioPlayer = AudioPlayer();
  Offset _chatPosition =
      const Offset(16, 450); // Initial floating chat position
  bool _isChatDragging = false;
  bool _didRefreshPostGameAuth = false;
  late GameState _previousGameState;
  String? _lastDisplayedChallengeId;
  bool _mpGameOverSyncPending = false;
  int _coachBubbleReplayToken = 0;

  Future<void> _playSound(String fileName) async {
    try {
      await _audioPlayer.stop();
      await _audioPlayer.play(AssetSource('sounds/$fileName'));
    } catch (e) {
      debugPrint('Audio playback skipped: $e');
    }
  }

  late final AuthBloc _sessionAuth;
  late final bool _guestAtStart;
  @override
  void initState() {
    super.initState();
    _sessionAuth = context.read<AuthBloc>();
    _guestAtStart = _sessionAuth.state is AuthAuthenticatedState &&
        (_sessionAuth.state as AuthAuthenticatedState).user.isGuest;
    _previousGameState = context.read<GameBloc>().state;
    _confettiController =
        ConfettiController(duration: const Duration(seconds: 3));
    _checkAnimController = AnimationController(vsync: this, duration: 500.ms);

    final multiplayerBloc = context.read<MultiplayerBloc>();
    if (widget.config.isOnline) {
      multiplayerBloc.add(const MpSetPresenceEvent(
        LobbyPresence.playing,
        context: 'multiplayer_game',
      ));
    } else {
      multiplayerBloc.add(const MpSetPresenceEvent(
        LobbyPresence.offlineGame,
        context: 'offline_game',
      ));
    }

    // Sync initial settings
    final settings = context.read<SettingsBloc>().state;
    context.read<GameBloc>().add(GameUpdateSettingsEvent(
          confirmMoves: widget.config.isOnline ? false : settings.confirmMoves,
          autoQueen: settings.autoQueen,
        ));

    if (widget.config.activeGameId != null && !widget.config.isOnline) {
      context
          .read<GameBloc>()
          .add(GameResumeEvent(widget.config.activeGameId!));
    } else {
      context
          .read<GameBloc>()
          .add(GameStartEvent(widget.config, tutorial: widget.tutorial));
    }
    if (widget.config.isOnline)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final snapshot = context.read<MultiplayerBloc>().state.serverPosition;
        if (snapshot != null)
          context.read<GameBloc>().add(GameServerSyncEvent(snapshot));
      });
  }

  @override
  void dispose() {
    if (_guestAtStart && !_sessionAuth.isClosed)
      _sessionAuth.add(AuthGuestGameEndedEvent());
    context
        .read<MultiplayerBloc>()
        .add(const MpSetPresenceEvent(LobbyPresence.online, context: 'app'));
    context.read<GameBloc>().add(GameExitEvent());
    _confettiController.dispose();
    _checkAnimController.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  bool _shouldUseCheckmateIntro(GameState state) {
    if (!state.isGameOver) return false;
    if (state.mode == GameMode.tutorial || state.mode == GameMode.puzzle) {
      return false;
    }
    if (state.result == GameResult.draw) return false;
    return state.gameReason == null || state.gameReason == 'checkmate';
  }

  void _updateMultiplayerGame(GameState state, MultiplayerState mpState) {
    if (!state.isOnline) {
      _didShowRules = false;
      return;
    }

    if (mpState.status == MultiplayerStatus.inGame &&
        state.moveHistory.isEmpty &&
        !state.isGameOver &&
        !_didShowRules) {
      _didShowRules = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !(ModalRoute.of(context)?.isCurrent ?? false) ||
            context.read<GameBloc>().state.isGameOver ||
            context.read<MultiplayerBloc>().state.status !=
                MultiplayerStatus.inGame) return;
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => GameRulesDialog(
            timeControl: mpState.timeControl ?? '30+0',
            mode: 'Multiplayer',
          ),
        );
      });
    }

    if (mpState.status != MultiplayerStatus.gameOver) {
      _mpGameOverSyncPending = false;
      return;
    }
    if (state.isGameOver) {
      if (state.xpGained != mpState.xpGained ||
          state.eloChange != mpState.eloChange)
        context.read<GameBloc>().add(MpGameOverSyncEvent(
            state.result, state.drawReason, mpState.xpGained,
            eloChange: mpState.eloChange, gameReason: mpState.gameReason));
      return;
    }
    if (_mpGameOverSyncPending) return;
    final result = switch (mpState.gameResult?.toLowerCase()) {
      'white' => GameResult.whiteWins,
      'black' => GameResult.blackWins,
      'draw' || 'tie' => GameResult.draw,
      'win' when state.playerColor != null =>
        state.playerColor == PieceColor.white
            ? GameResult.whiteWins
            : GameResult.blackWins,
      'loss' when state.playerColor != null =>
        state.playerColor == PieceColor.white
            ? GameResult.blackWins
            : GameResult.whiteWins,
      _ => GameResult.ongoing,
    };
    final reason = switch (mpState.gameReason) {
      'stalemate' => DrawReason.stalemate,
      'agreement' => DrawReason.agreement,
      'insufficient_material' => DrawReason.insufficientMaterial,
      _ => null,
    };
    if (result == GameResult.ongoing) return;
    _mpGameOverSyncPending = true;
    context.read<GameBloc>().add(MpGameOverSyncEvent(
        result, reason, mpState.xpGained,
        eloChange: mpState.eloChange, gameReason: mpState.gameReason));
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<MultiplayerBloc, MultiplayerState>(
      listener: (context, mpState) {
        _updateMultiplayerGame(context.read<GameBloc>().state, mpState);
        final notificationSettings = context.read<SettingsBloc>().state;
        if (notificationSettings.notificationsEnabled &&
            notificationSettings.notificationChallenges &&
            mpState.incomingChallenges.isNotEmpty) {
          final challenge = mpState.incomingChallenges.first;
          if (challenge.canAccept &&
              challenge.id != _lastDisplayedChallengeId) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false))
                return;
              if (_lastDisplayedChallengeId == challenge.id) return;
              _lastDisplayedChallengeId = challenge.id;
              showDialog(
                context: context,
                barrierDismissible: false,
                builder: (ctx) => _buildChallengeDialog(ctx, challenge),
              );
            });
          }
        }
      },
      child: BlocConsumer<GameBloc, GameState>(
        listener: (context, state) {
          final previous = _previousGameState;
          final changes = gameFeedbackChanges(previous, state);
          _previousGameState = state;
          final settings = context.read<SettingsBloc>().state;

          if (!state.isGameOver) {
            if (previous.isGameOver) _didShowRules = false;
            _didRefreshPostGameAuth = false;
          } else if (!_didRefreshPostGameAuth) {
            _showMoves = false;
            context.read<MultiplayerBloc>().add(const MpSetPresenceEvent(
                  LobbyPresence.online,
                  context: 'post_game',
                ));

            context.read<AuthBloc>().add(AuthCheckStatusEvent());
            _didRefreshPostGameAuth = true;
          }

          final isWin = (state.result == GameResult.whiteWins &&
                  state.playerColor == PieceColor.white) ||
              (state.result == GameResult.blackWins &&
                  state.playerColor == PieceColor.black);
          final celebrate =
              (changes.gameEnded && isWin) || changes.puzzleSolved;
          if (celebrate) _confettiController.play();
          if (changes.checkStarted) _checkAnimController.forward(from: 0);

          if (settings.soundEnabled) {
            final sound = celebrate
                ? 'win.wav'
                : changes.puzzleMistake
                    ? 'warning.wav'
                    : changes.movePlayed
                        ? 'move.wav'
                        : null;
            if (sound != null) unawaited(_playSound(sound));
          }

          _updateMultiplayerGame(state, context.read<MultiplayerBloc>().state);
        },
        builder: (context, state) {
          final minimalMotion = context.select<SettingsBloc, bool>(
            (bloc) => bloc.state.moveAnimationSpeed == 'off',
          );
          return Scaffold(
            backgroundColor: AppTheme.midnight,
            body: LayoutBuilder(
              builder: (context, constraints) {
                return Stack(
                  children: [
                    _buildBackground(),
                    SafeArea(
                      child: constraints.maxWidth >= 1080
                          ? _buildWideLayout(context, state, constraints)
                          : _buildCompactLayout(context, state, constraints),
                    ),
                    if (state.showPromotionDialog)
                      _buildPromotionOverlay(context, state),
                    _buildConfetti(),
                    if (state.status == GameStatus.check)
                      _buildCheckAlert(state, minimalMotion),
                    if (state.pendingMove != null)
                      _buildConfirmMoveOverlay(state),
                    if (_showMoves)
                      _buildMoveHistoryOverlay(state,
                          showAccuracy: constraints.maxWidth < 1080),
                    if (state.isPuzzleRush) _buildPuzzleRushOverlay(state),
                    if (state.showMiniLesson &&
                        !state.isOnline &&
                        state.mode != GameMode.twoPlayer)
                      _buildMiniLessonOverlay(context, state),
                    // Only show floating chat on mobile/compact, wide layout has sidebar chat
                    // Universal floating chat window (all layouts)
                    if (state.isOnline)
                      _buildFloatingChat(context, constraints),
                    if (state.puzzleExplanation != null &&
                        state.mode == GameMode.puzzle)
                      _buildBrainExplainer(state),
                    if (constraints.maxWidth < 1080 &&
                        (state.showComputerThinking ||
                            state.showMoveFeedback ||
                            state.activeHint != null))
                      Positioned(
                        top: MediaQuery.paddingOf(context).top + 60,
                        left: 16,
                        // In two-player the black undo button sits at the right
                        // of the opponent bar; keep the bubble clear of it.
                        right: state.mode == GameMode.twoPlayer ? 80 : 16,
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: ReactingRobotWidget(
                            state: state,
                            showIcon: false,
                            showBubble: true,
                            replayToken: _coachBubbleReplayToken,
                          ),
                        ),
                      ),
                    if (state.engineError != null)
                      _buildEngineErrorOverlay(context, state),
                    if (kDebugMode &&
                        (state.mode == GameMode.singlePlayer ||
                            state.mode == GameMode.practice) &&
                        state.aiMoveSourceHistory.isNotEmpty)
                      _buildAIMoveSourceOverlay(state),
                    if (kDebugMode) _buildDebugFullscreenPaintMarker(),
                    if (state.isGameOver)
                      GameOverReveal(
                        showFinalPosition:
                            state.status == GameStatus.checkmate &&
                                (state.gameReason == null ||
                                    state.gameReason == 'checkmate'),
                        delay: const Duration(milliseconds: 1800),
                        introDuration: const Duration(milliseconds: 1200),
                        intro: _shouldUseCheckmateIntro(state)
                            ? _buildCheckmateIntroOverlay(state)
                            : null,
                        child: _buildGameOverOverlay(context, state),
                      ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }

  Widget _buildMoveHistoryOverlay(GameState state, {bool showAccuracy = true}) {
    return Positioned.fill(
      child: Stack(
        children: [
          GestureDetector(
            onTap: () => setState(() => _showMoves = false),
            child: Container(color: Colors.black.withValues(alpha: 0.2)),
          ),
          Positioned(
            right: 16,
            top: 80,
            bottom: 120,
            width: 250,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.navyCard.withValues(alpha: 0.95),
                borderRadius: BorderRadius.circular(24),
                border:
                    Border.all(color: AppTheme.skyBlue.withValues(alpha: 0.3)),
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withValues(alpha: 0.4),
                      blurRadius: 20,
                      offset: const Offset(0, 8)),
                ],
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      const Icon(Icons.history_rounded,
                          color: AppTheme.skyBlue, size: 20),
                      const SizedBox(width: 8),
                      Text('MOVES',
                          style: GoogleFonts.fredoka(
                              color: AppTheme.skyBlue,
                              fontSize: 13,
                              fontWeight: FontWeight.w700)),
                      if (showAccuracy &&
                          state.moveAnalysisByIndex.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.accentCyan.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${state.accuracy.round()}%',
                            style: GoogleFonts.fredoka(
                              color: AppTheme.accentCyan,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                      const Spacer(),
                      _glassAction(
                          icon: Icons.close_rounded,
                          size: 24,
                          onTap: () => setState(() => _showMoves = false)),
                    ],
                  ),
                  const Divider(color: Colors.white10, height: 20),
                  Expanded(
                    child: MoveHistoryWidget(
                      moves: state.moveHistory,
                      currentFen: state.currentFEN,
                      moveAnalysisByIndex: state.moveAnalysisByIndex,
                    ),
                  ),
                ],
              ),
            )
                .animate()
                .slideX(begin: 1, duration: 300.ms, curve: Curves.easeOutCubic),
          ),
        ],
      ),
    );
  }

  Widget _glassAction(
      {required IconData icon, required double size, void Function()? onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.1), shape: BoxShape.circle),
        child: Icon(icon, color: AppTheme.textPrimary, size: size - 8),
      ),
    );
  }

  Widget _buildEngineErrorOverlay(BuildContext context, GameState state) {
    return Positioned.fill(
      child: Container(
        color: Colors.black87,
        padding: const EdgeInsets.all(32),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded,
                  color: AppTheme.accentRed, size: 64),
              const SizedBox(height: 24),
              Text(
                "ENGINE STALLED",
                style: GoogleFonts.fredoka(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              Text(
                state.engineError ?? "Oops! I can't think anymore.",
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(color: Colors.white70, fontSize: 16),
              ),
              const SizedBox(height: 32),
              ElevatedButton.icon(
                onPressed: () {
                  if (state.isComputerTurn) {
                    context.read<GameBloc>().add(const GameRetryAIEvent());
                  } else {
                    context.go('/home');
                  }
                },
                icon: const Icon(Icons.refresh_rounded),
                label: Text(
                    state.isComputerTurn ? 'RETRY MOVE' : 'BACK TO HOME',
                    style: GoogleFonts.fredoka(fontWeight: FontWeight.w600)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.goldPrimary,
                  foregroundColor: AppTheme.midnight,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
              ),
              TextButton.icon(
                onPressed: () => _copyGameReport(context),
                icon: const Icon(Icons.copy_rounded),
                label: const Text('Copy game report'),
              ),
            ],
          ),
        ),
      ),
    ).animate().fadeIn();
  }

  Future<void> _copyGameReport(BuildContext context) async {
    final bloc = context.read<GameBloc>();
    final state = bloc.state;
    final report = {
      'revision':
          const String.fromEnvironment('APP_REVISION', defaultValue: 'local'),
      'capturedAt': DateTime.now().toUtc().toIso8601String(),
      'mode': state.mode.name,
      'difficulty': state.aiDifficulty?.name,
      'status': state.status.name,
      'result': state.result.name,
      'reason': state.gameReason ?? state.drawReason?.name,
      'engineError': state.engineError,
      'thinking': state.isAIThinking,
      'playerColor': state.playerColor?.name,
      'fen': state.currentFEN,
      'moves': state.moveHistory.map((m) => m.toAlgebraic()).toList(),
      'clock': {
        'running': state.clockRunning,
        'whiteMs': state.whiteTimeMs,
        'blackMs': state.blackTimeMs,
      },
      'engine': bloc.engineController.diagnostics,
    };
    try {
      await Clipboard.setData(ClipboardData(
          text: const JsonEncoder.withIndent('  ').convert(report)));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Game report copied.')));
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Unable to copy the game report.')));
    }
  }

  Widget _buildConfirmMoveOverlay(GameState state) {
    return Positioned(
      bottom: 120,
      left: 0,
      right: 0,
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          decoration: BoxDecoration(
            color: AppTheme.navyCard.withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
                color: AppTheme.goldPrimary.withValues(alpha: 0.6), width: 2),
            boxShadow: [
              BoxShadow(
                  color: AppTheme.goldPrimary.withValues(alpha: 0.2),
                  blurRadius: 20,
                  offset: const Offset(0, 8)),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.close_rounded,
                    color: Colors.redAccent, size: 28),
                onPressed: () => context
                    .read<GameBloc>()
                    .add(const GameSelectPieceEvent(Square(0, 0))), // Deselect
              ),
              const SizedBox(width: 12),
              Text(
                'Confirm Move?',
                style: GoogleFonts.fredoka(
                    color: AppTheme.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 16),
              ),
              const SizedBox(width: 12),
              Container(
                decoration: const BoxDecoration(
                    color: Colors.green, shape: BoxShape.circle),
                child: IconButton(
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.check_rounded,
                      color: Colors.white, size: 28),
                  onPressed: () =>
                      context.read<GameBloc>().add(GameConfirmMoveEvent()),
                ),
              ),
            ],
          ),
        ).animate().scale(duration: 200.ms, curve: Curves.easeOutBack).fadeIn(),
      ),
    );
  }

  Widget _buildTutorialCard(GameState state) {
    final lesson = state.tutorial;
    final totalSteps = lesson?.steps.length ?? 1;
    final currentStep = state.tutorialStep + 1;
    final isCompleted = state.isGameOver;
    final step = lesson != null && state.tutorialStep < lesson.steps.length
        ? lesson.steps[state.tutorialStep]
        : null;

    return IgnorePointer(
      ignoring: false,
      child: Container(
        constraints: const BoxConstraints(maxHeight: 220),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppTheme.navyCard.withValues(alpha: 0.97),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isCompleted
                ? AppTheme.accentCyan.withValues(alpha: 0.7)
                : AppTheme.goldPrimary.withValues(alpha: 0.5),
            width: 2,
          ),
          boxShadow: [
            BoxShadow(
              color: (isCompleted ? AppTheme.accentCyan : AppTheme.goldPrimary)
                  .withValues(alpha: 0.2),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header with step counter
            Row(
              children: [
                Icon(
                  isCompleted
                      ? Icons.check_circle_rounded
                      : Icons.psychology_rounded,
                  color:
                      isCompleted ? AppTheme.accentCyan : AppTheme.goldPrimary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Text(
                  state.mode == GameMode.puzzle
                      ? 'CHALLENGE'
                      : isCompleted
                          ? '✅ COMPLETE'
                          : 'STEP $currentStep of $totalSteps',
                  style: GoogleFonts.fredoka(
                    color: isCompleted
                        ? AppTheme.accentCyan
                        : AppTheme.goldPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
                const Spacer(),
                // Progress dots
                if (lesson != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(totalSteps, (i) {
                      final isActive = i == state.tutorialStep;
                      final isDone = i < state.tutorialStep;
                      return Container(
                        width: isActive ? 14 : 8,
                        height: 8,
                        margin: const EdgeInsets.only(left: 3),
                        decoration: BoxDecoration(
                          color: isDone
                              ? AppTheme.accentCyan
                              : isActive
                                  ? AppTheme.goldPrimary
                                  : AppTheme.textMuted.withValues(alpha: 0.3),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      );
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            // Tutorial text (scrollable)
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      state.tutorialMessage!,
                      style: GoogleFonts.baloo2(
                        color: AppTheme.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        height: 1.4,
                      ),
                      textAlign: TextAlign.left,
                    ),
                    // Persistent hint
                    if (step?.hintText != null && !isCompleted) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppTheme.skyBlue.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: AppTheme.skyBlue.withValues(alpha: 0.2)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.lightbulb_rounded,
                                color: AppTheme.skyBlue, size: 14),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                step!.hintText!,
                                style: GoogleFonts.baloo2(
                                  color: AppTheme.skyBlue,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ).animate().fadeIn().slideY(begin: 0.15);
  }

  Widget _buildClockPanel(BuildContext context, GameState state) {
    final isWhite = state.playerColor != PieceColor.black;
    final whiteName = isWhite ? 'You' : (state.opponentName ?? 'White');
    final blackName = isWhite ? (state.opponentName ?? 'Black') : 'You';

    final myName = state.mode == GameMode.twoPlayer
        ? 'White'
        : (isWhite ? whiteName : blackName);
    final oppName = isWhite ? blackName : whiteName;
    final myTime = (isWhite ? state.whiteTimeMs : state.blackTimeMs) / 1000;
    final oppTime = (isWhite ? state.blackTimeMs : state.whiteTimeMs) / 1000;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.midnight.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          // Opponent Info
          Expanded(
            flex: 3,
            child: Text(
              oppName,
              style: GoogleFonts.fredoka(
                color: AppTheme.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),

          // Opponent Timer
          _timerDisplay(oppTime,
              isMyTurn:
                  state.currentTurn != (state.playerColor ?? PieceColor.white)),

          // Player Name (Middle)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              'VS',
              style: GoogleFonts.fredoka(
                color: AppTheme.goldPrimary.withValues(alpha: 0.6),
                fontSize: 12,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),

          // Player Timer
          _timerDisplay(myTime,
              isMyTurn:
                  state.currentTurn == (state.playerColor ?? PieceColor.white)),

          // Player Info
          Expanded(
            flex: 3,
            child: Text(
              myName,
              textAlign: TextAlign.end,
              style: GoogleFonts.fredoka(
                color: AppTheme.goldPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _timerDisplay(double time, {required bool isMyTurn}) {
    final minutes = (time / 60).floor();
    final seconds = (time % 60).floor();
    final timeStr =
        '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';

    final isLowTime = time < 30;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: isMyTurn
            ? (isLowTime ? AppTheme.accentRed : AppTheme.goldPrimary)
                .withValues(alpha: 0.15)
            : Colors.black.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isMyTurn
              ? (isLowTime ? AppTheme.accentRed : AppTheme.goldPrimary)
                  .withValues(alpha: 0.4)
              : Colors.white.withValues(alpha: 0.05),
          width: 1,
        ),
      ),
      child: Text(
        timeStr,
        style: GoogleFonts.jetBrainsMono(
          color: isMyTurn
              ? (isLowTime ? AppTheme.accentRed : AppTheme.goldPrimary)
              : AppTheme.textMuted,
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _buildBackground() {
    final bgTheme = context.watch<SettingsBloc>().state.backgroundTheme;
    return Container(
      decoration: BoxDecoration(gradient: AppTheme.getBackground(bgTheme)),
    );
  }

  Widget _buildTopBar(BuildContext context, GameState state,
      {bool inlineCoachBubble = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          // Back button
          _glassButton(
            icon: Icons.arrow_back_rounded,
            onTap: () => _showExitDialog(context),
          ),
          const SizedBox(width: 10),
          // Blinking AI coach icon (+ inline 1-2 line bubble on wide layout)
          Expanded(
            child: SizedBox(
              height: 48,
              child: Align(
                alignment: Alignment.centerLeft,
                child: ReactingRobotWidget(
                  state: state,
                  showIcon: true,
                  showBubble: inlineCoachBubble,
                  replayToken: _coachBubbleReplayToken,
                  onIconTap: inlineCoachBubble
                      ? null
                      : () => setState(() => _coachBubbleReplayToken++),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          // History button
          _glassButton(
            icon: Icons.history_rounded,
            onTap: () => setState(() => _showMoves = true),
          ),
          if (state.mode == GameMode.puzzle) ...[
            const SizedBox(width: 8),
            _glassButton(
              icon: Icons.psychology_rounded,
              onTap: () {
                if (state.puzzleStep < 0 ||
                    state.puzzleStep >= state.parsedPuzzleMoves.length) {
                  return;
                }

                final parsedMove = state.parsedPuzzleMoves[state.puzzleStep];
                if (parsedMove == null) return;
                context.read<GameBloc>().add(GameExplainMoveEvent(
                      move: parsedMove,
                      fen: state.currentFEN,
                    ));
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _glassButton({required IconData icon, VoidCallback? onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: 200.ms,
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: onTap != null
              ? AppTheme.surface.withValues(alpha: 0.8)
              : AppTheme.surface.withValues(alpha: 0.3),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: (onTap != null ? AppTheme.textMuted : Colors.transparent)
                  .withValues(alpha: 0.3)),
          boxShadow: onTap != null
              ? [
                  BoxShadow(
                      color: Colors.black.withValues(alpha: 0.1),
                      blurRadius: 4,
                      offset: const Offset(0, 2))
                ]
              : null,
        ),
        child: Icon(icon,
            color: onTap != null ? AppTheme.textPrimary : AppTheme.textMuted,
            size: 24),
      ),
    );
  }

  bool _showMoves = false;
  bool _didShowRules = false;

  Widget _buildCompactLayout(
      BuildContext context, GameState state, BoxConstraints constraints) {
    return Column(
      children: [
        _buildTopBar(context, state),
        const SizedBox(height: 2),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(
              children: [
                _buildOpponentInfo(state),
                _buildCapturedPieces(state, PieceColor.black),
                if (state.isOnline || state.clockRunning)
                  _buildClockPanel(context, state),
                Expanded(
                  child: Center(
                    child: _buildBoardFrame(
                      context,
                      state,
                      maxDimension: math.min(constraints.maxWidth - 8,
                          constraints.maxHeight * 0.58),
                    ),
                  ),
                ),
                _buildCapturedPieces(state, PieceColor.white),
                if (state.tutorialMessage != null &&
                    (state.mode == GameMode.tutorial ||
                        state.mode == GameMode.puzzle))
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                    child: _buildTutorialCard(state),
                  ),
                _buildPlayerInfo(state),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        _buildActionBar(context, state),
      ],
    );
  }

  Widget _buildFloatingChat(BuildContext context, BoxConstraints constraints) {
    return Positioned(
      left: _chatPosition.dx,
      top: _chatPosition.dy,
      child: BlocBuilder<MultiplayerBloc, MultiplayerState>(
        builder: (context, mpState) {
          final messages = mpState.chatMessages.where((msg) {
            // Auto-discard floating previews after 4 seconds.
            final age = DateTime.now().difference(msg.timestamp);
            return age.inMilliseconds < 4000;
          }).toList();

          return GestureDetector(
            onPanUpdate: (details) {
              setState(() {
                _isChatDragging = true;
                // Clamp to screen boundaries
                double newX = _chatPosition.dx + details.delta.dx;
                double newY = _chatPosition.dy + details.delta.dy;
                newX = newX.clamp(0.0, constraints.maxWidth - 60);
                newY = newY.clamp(80.0, constraints.maxHeight - 200);
                _chatPosition = Offset(newX, newY);
              });
            },
            onPanEnd: (_) => setState(() => _isChatDragging = false),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Recent message bubbles (Fade out preview)
                if (!_isChatDragging)
                  IgnorePointer(
                    child: Container(
                      constraints:
                          const BoxConstraints(maxWidth: 220, maxHeight: 60),
                      child: ClipRect(
                        child: BackdropFilter(
                          filter: ColorFilter.mode(
                              Colors.black.withValues(alpha: 0.1),
                              BlendMode.darken),
                          child: ListView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount:
                                messages.length > 2 ? 2 : messages.length,
                            itemBuilder: (context, index) {
                              final msg = messages[messages.length - 1 - index];
                              return _chatBubble(msg.message, msg.isMe)
                                  .animate()
                                  .fadeIn(duration: 400.ms)
                                  .slideX(begin: -0.1, end: 0)
                                  .fadeOut(delay: 3200.ms, duration: 800.ms);
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                // The main drabbable bubble/handle
                GestureDetector(
                  onTap: () => _showChatHistory(context, mpState.chatMessages),
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      gradient: AppTheme.rainbowGradient,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.4),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        const Icon(Icons.forum_rounded,
                            color: AppTheme.midnight, size: 28),
                        if (mpState.chatMessages.isNotEmpty)
                          Positioned(
                            top: 0,
                            right: 0,
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: const BoxDecoration(
                                color: AppTheme.accentRed,
                                shape: BoxShape.circle,
                              ),
                              constraints: const BoxConstraints(
                                  minWidth: 18, minHeight: 18),
                              child: Text(
                                '${mpState.chatMessages.length}',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ).animate(onPlay: (c) => c.repeat(reverse: true)).scale(
                    begin: const Offset(1, 1),
                    end: const Offset(1.05, 1.05),
                    duration: 2.seconds,
                    curve: Curves.easeInOut),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showChatHistory(BuildContext context, List<ChatMessage> messages) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => FractionallySizedBox(
        heightFactor: 0.22,
        child: ChatWidget(
          messages: messages,
          onSendMessage: (msg) {
            context.read<MultiplayerBloc>().add(MpSendChatEvent(msg));
          },
        ),
      ),
    );
  }

  Widget _chatBubble(String text, bool isMe) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: (isMe ? AppTheme.goldPrimary : Colors.white10)
              .withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
              color: (isMe ? AppTheme.goldPrimary : Colors.white24)
                  .withValues(alpha: 0.15)),
        ),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.baloo2(
              color: Colors.white.withValues(alpha: 0.9),
              fontSize: 13,
              fontWeight: FontWeight.w500),
        ),
      ),
    );
  }

  Widget _buildPuzzleRushOverlay(GameState state) {
    return Positioned(
      top: 140,
      left: 16,
      right: 16,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Strikes
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.black38,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white12),
            ),
            child: Row(
              children: List.generate(3, (i) {
                final isStrike = i < state.puzzleRushStrikes;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Icon(
                    isStrike
                        ? Icons.close_rounded
                        : Icons.check_circle_outline_rounded,
                    color: isStrike ? AppTheme.accentRed : Colors.white24,
                    size: 20,
                  ),
                );
              }),
            ),
          ),
          // Timer
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: AppTheme.navyCard,
              borderRadius: BorderRadius.circular(12),
              border:
                  Border.all(color: AppTheme.accentCyan.withValues(alpha: 0.5)),
            ),
            child: Row(
              children: [
                const Icon(Icons.timer_outlined,
                    color: AppTheme.accentCyan, size: 18),
                const SizedBox(width: 6),
                Text(
                  '${(state.puzzleRushTime ~/ 60)}:${(state.puzzleRushTime % 60).toString().padLeft(2, '0')}',
                  style: GoogleFonts.fredoka(
                      color: Colors.white, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          // XP
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: AppTheme.goldPrimary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: AppTheme.goldPrimary.withValues(alpha: 0.3)),
            ),
            child: Text(
              '${state.totalPuzzleXP} XP',
              style: GoogleFonts.fredoka(
                  color: AppTheme.goldPrimary, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    ).animate().fadeIn().slideY(begin: -0.2);
  }

  Widget _buildBrainExplainer(GameState state) {
    if (state.puzzleExplanation == null) return const SizedBox.shrink();

    return Positioned(
      top: 180,
      left: 24,
      right: 24,
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 400),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppTheme.navyCard.withValues(alpha: 0.98),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
                color: AppTheme.skyBlue.withValues(alpha: 0.4), width: 2),
            boxShadow: [
              BoxShadow(
                color: AppTheme.skyBlue.withValues(alpha: 0.15),
                blurRadius: 30,
                spreadRadius: 5,
              ),
              const BoxShadow(color: Colors.black54, blurRadius: 20),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.psychology_rounded,
                          color: AppTheme.skyBlue, size: 28),
                      const SizedBox(width: 12),
                      Text('BRAIN EXPLAINS',
                          style: GoogleFonts.fredoka(
                              color: AppTheme.skyBlue,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.1)),
                    ],
                  ),
                  IconButton(
                    onPressed: () => context
                        .read<GameBloc>()
                        .add(const GameExplainMoveEvent()), // Clear
                    icon: const Icon(Icons.close_rounded,
                        color: AppTheme.textMuted),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                state.puzzleExplanation!,
                style: GoogleFonts.baloo2(
                  color: Colors.white,
                  fontSize: 16,
                  height: 1.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => context
                      .read<GameBloc>()
                      .add(const GameExplainMoveEvent()), // Clear
                  child: Text('GOT IT!',
                      style: GoogleFonts.fredoka(
                          color: AppTheme.skyBlue,
                          fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ),
    ).animate().fadeIn().scale(curve: Curves.easeOutBack);
  }

  Widget _buildWideLayout(
      BuildContext context, GameState state, BoxConstraints constraints) {
    const sideWidth = 330.0;
    final maxBoard = math.min(
        constraints.maxHeight - 32, constraints.maxWidth - sideWidth - 56);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Column(
              children: [
                _buildTopBar(context, state, inlineCoachBubble: true),
                if (state.isOnline || state.clockRunning)
                  _buildClockPanel(context, state),
                const SizedBox(height: 8),
                Expanded(
                  child: Center(
                    child: _buildBoardFrame(context, state,
                        maxDimension: maxBoard),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 18),
          SizedBox(
            width: sideWidth,
            child: SingleChildScrollView(
              child: Column(
                children: [
                  _buildOpponentInfo(state),
                  _buildCapturedPieces(state, PieceColor.black),
                  const SizedBox(height: 10),
                  if (state.moveHistory.isNotEmpty)
                    _buildMoveHistoryCard(state),
                  if (state.tutorialMessage != null &&
                      (state.mode == GameMode.tutorial ||
                          state.mode == GameMode.puzzle))
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: _buildTutorialCard(state),
                    ),
                  const SizedBox(height: 10),
                  _buildCapturedPieces(state, PieceColor.white),
                  _buildPlayerInfo(state),
                  const SizedBox(height: 12),
                  _buildActionBar(context, state),
                  // Sidebar chat removed per user request - use floating chat instead
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAIMoveSourceOverlay(GameState state) {
    final history = state.aiMoveSourceHistory;
    final start = history.length > 6 ? history.length - 6 : 0;
    final recent = history.sublist(start).reversed.toList(growable: false);

    return Positioned(
      top: 88,
      right: 12,
      child: IgnorePointer(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 180),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'AI PATH',
                style: GoogleFonts.fredoka(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(height: 4),
              for (var i = 0; i < recent.length; i++)
                Text(
                  '${history.length - i}. ${recent[i]}',
                  style: GoogleFonts.inter(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _modeName(GameMode mode) => switch (mode) {
        GameMode.tutorial => '🚀 TUTORIAL',
        GameMode.singlePlayer => '🤖 VS ROBOT',
        GameMode.twoPlayer => '👥 2 PLAYER',
        GameMode.multiplayer => '🌍 ONLINE',
        GameMode.puzzle => '🧩 DAILY PUZZLE',
        GameMode.practice => '🎯 PRACTICE',
        GameMode.tournament => '🏆 TOURNAMENT',
      };

  Future<void> _showExitDialog(BuildContext context) async {
    final gameState = context.read<GameBloc>().state;
    if (_guestAtStart) {
      final action = await showDialog<String>(
          context: context,
          builder: (dialog) => AlertDialog(
                title: const Text('Leave this guest game?'),
                content: const Text(
                    'Your guest XP resets to zero when you leave, and this game will not be saved. Create an account to keep future progress.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialog),
                      child: const Text('Keep playing')),
                  TextButton(
                      onPressed: () => Navigator.pop(dialog, 'account'),
                      child: const Text('Create account / Log in')),
                  FilledButton(
                      onPressed: () => Navigator.pop(dialog, 'leave'),
                      child: const Text('Leave game')),
                ],
              ));
      if (context.mounted && action != null)
        context.go(action == 'account' ? '/onboarding?account=true' : '/home');
      return;
    }

    final isLocalMode = gameState.mode == GameMode.singlePlayer ||
        gameState.mode == GameMode.twoPlayer;

    if (isLocalMode) {
      final action = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppTheme.navyCard,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
          title: Text('Leave Game? 👋',
              style: GoogleFonts.fredoka(color: AppTheme.textPrimary)),
          content: Text(
            'Choose how you want to exit. Local games are not counted as losses when you quit.',
            style:
                GoogleFonts.baloo2(color: AppTheme.textSecondary, fontSize: 16),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'cancel'),
              child: Text('Keep Playing',
                  style: GoogleFonts.fredoka(color: AppTheme.textMuted)),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, 'quit_no_save'),
              style: OutlinedButton.styleFrom(
                side: BorderSide(
                    color: AppTheme.textMuted.withValues(alpha: 0.35)),
              ),
              child: Text('Quit Without Save',
                  style: GoogleFonts.fredoka(color: AppTheme.textSecondary)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.accentCyan,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
              ),
              onPressed: () => Navigator.pop(ctx, 'save_quit'),
              child: Text('Save & Quit',
                  style: GoogleFonts.fredoka(color: AppTheme.midnight)),
            ),
          ],
        ),
      );

      if (!context.mounted) return;

      if (action == 'save_quit') {
        context.read<GameBloc>().add(GameSaveEvent());
        await Future.delayed(const Duration(milliseconds: 200));
        if (context.mounted) context.go('/home');
      } else if (action == 'quit_no_save') {
        context.read<GameBloc>().add(GameDiscardEvent());
        await Future.delayed(const Duration(milliseconds: 200));
        if (context.mounted) context.go('/home');
      }
      return;
    }

    if (gameState.isOnline) {
      final forfeit = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppTheme.navyCard,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
          title: Text('Forfeit Match? ⚠️',
              style: GoogleFonts.fredoka(color: AppTheme.accentRed)),
          content: Text(
            'Leaving an online or tournament game counts as a loss for you.',
            style:
                GoogleFonts.baloo2(color: AppTheme.textSecondary, fontSize: 16),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Stay',
                  style: GoogleFonts.fredoka(color: AppTheme.textMuted)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.accentRed,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Forfeit',
                  style: GoogleFonts.fredoka(color: Colors.white)),
            ),
          ],
        ),
      );

      if (forfeit == true && context.mounted) {
        context.read<MultiplayerBloc>().add(MpResignEvent());
        context.read<GameBloc>().add(GameResignEvent());
        await Future.delayed(const Duration(milliseconds: 200));
        if (context.mounted) context.go('/home');
      }
      return;
    }
    // For puzzle and tutorial modes, simply leave
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.navyCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: Text('Leave Game? 👋',
            style: GoogleFonts.fredoka(color: AppTheme.textPrimary)),
        content: Text(
          'Your current progress will be lost. Are you sure?',
          style:
              GoogleFonts.baloo2(color: AppTheme.textSecondary, fontSize: 16),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Keep Playing',
                style: GoogleFonts.fredoka(color: AppTheme.textMuted)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.accentRed,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child:
                Text('Exit!', style: GoogleFonts.fredoka(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      context.read<GameBloc>().add(GameDiscardEvent());
      await Future.delayed(const Duration(milliseconds: 200));
      if (context.mounted) context.go('/home');
    }
  }

  Future<void> _showResignDialog(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.navyCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: Text('Give up? 🏳️',
            style: GoogleFonts.fredoka(color: AppTheme.accentRed)),
        content: Text(
          'Are you sure you want to stop this game? You can do it! 💪',
          style:
              GoogleFonts.baloo2(color: AppTheme.textSecondary, fontSize: 16),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('No, I can win!',
                style: GoogleFonts.fredoka(color: AppTheme.accentCyan)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.accentRed,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child:
                Text('Resign', style: GoogleFonts.fredoka(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      context.read<GameBloc>().add(GameResignEvent());
    }
  }

  void _resign(BuildContext context, bool requireConfirm) {
    if (requireConfirm) {
      _showResignDialog(context);
      return;
    }
    context.read<GameBloc>().add(GameResignEvent());
  }

  Widget _buildMiniLessonOverlay(BuildContext context, GameState state) {
    return Positioned.fill(
      child: Stack(
        children: [
          Container(color: Colors.black.withValues(alpha: 0.4)),
          Center(
            child: Container(
              width: 300,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: AppTheme.navyCard,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                    color: AppTheme.goldPrimary.withValues(alpha: 0.5)),
                boxShadow: [
                  BoxShadow(
                      color: Colors.black,
                      blurRadius: 30,
                      offset: const Offset(0, 10)),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('🚩', style: TextStyle(fontSize: 48)),
                  const SizedBox(height: 16),
                  Text('MINI LESSON',
                      style: GoogleFonts.fredoka(
                          color: AppTheme.goldPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.5)),
                  const SizedBox(height: 8),
                  Text('That move was a Blunder',
                      style: GoogleFonts.fredoka(
                          color: AppTheme.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 12),
                  Text(
                      'You just lost significant material or a tactical advantage. This typically happens when a piece is left hanging or a fork is missed.',
                      style: GoogleFonts.baloo2(
                          color: AppTheme.textSecondary, fontSize: 15),
                      textAlign: TextAlign.center),
                  const SizedBox(height: 24),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.goldPrimary,
                      foregroundColor: Colors.black,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 32, vertical: 12),
                    ),
                    onPressed: () =>
                        context.read<GameBloc>().add(GameUndoEvent()),
                    child: Text('TAKE BACK',
                        style:
                            GoogleFonts.fredoka(fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => context
                        .read<GameBloc>()
                        .add(const GameDismissMiniLessonEvent()),
                    child: Text('CONTINUE ANYWAY',
                        style: GoogleFonts.baloo2(color: AppTheme.textMuted)),
                  ),
                ],
              ),
            ).animate().scale(begin: const Offset(0.8, 0.8)).fadeIn(),
          ),
        ],
      ),
    );
  }

  Widget _buildChallengeDialog(
      BuildContext context, ChallengeRequest challenge) {
    return AlertDialog(
      backgroundColor: AppTheme.navyCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      title: Row(
        children: [
          CircleAvatar(
            backgroundColor: AppTheme.accentCyan,
            child: Text(
              challenge.playerName.characters.first.toUpperCase(),
              style: GoogleFonts.fredoka(color: AppTheme.midnight),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${challenge.playerName} challenges you!',
                  style: GoogleFonts.fredoka(
                    color: AppTheme.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  challenge.summary,
                  style: GoogleFonts.baloo2(
                    color: AppTheme.textSecondary,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (challenge.message != null) ...[
            Text(
              challenge.message!,
              style: GoogleFonts.baloo2(
                color: AppTheme.textSecondary,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 16),
          ],
          Text(
            'Mode: ${challenge.mode.toUpperCase()}',
            style: GoogleFonts.baloo2(
              color: AppTheme.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            'Time Control: ${challenge.timeControl}',
            style: GoogleFonts.baloo2(
              color: AppTheme.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (challenge.variantId != null &&
              challenge.variantId != 'standard') ...[
            Text(
              'Variant: ${challenge.variantId}',
              style: GoogleFonts.baloo2(
                color: AppTheme.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            context.read<MultiplayerBloc>().add(MpDeclineChallengeEvent(
                  challenge.playerId,
                  requestId: challenge.id,
                ));
            Navigator.of(context).pop();
          },
          child: Text(
            'Decline',
            style: GoogleFonts.fredoka(color: AppTheme.accentRed),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.accentGreen,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          onPressed: () {
            context.read<MultiplayerBloc>().add(MpAcceptChallengeEvent(
                  challenge.playerId,
                  requestId: challenge.id,
                ));
            Navigator.of(context).pop();
          },
          child: Text(
            'Accept',
            style: GoogleFonts.fredoka(color: Colors.white),
          ),
        ),
      ],
    );
  }

  // Temporary debug marker: helps detect whether a true fullscreen layer
  // is being painted above this screen at runtime.
  Widget _buildDebugFullscreenPaintMarker() {
    return Positioned.fill(
      child: IgnorePointer(
        child: CustomPaint(
          painter: _DebugFullscreenMarkerPainter(),
        ),
      ),
    );
  }
}

class _DebugFullscreenMarkerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const marker = Color(0xFFFF00FF);

    final borderPaint = Paint()
      ..color = marker.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    final cornerPaint = Paint()
      ..color = marker.withValues(alpha: 0.95)
      ..style = PaintingStyle.fill;

    // Border marker around the full game viewport.
    canvas.drawRect(Offset.zero & size, borderPaint);

    const corner = 14.0;
    canvas.drawRect(const Rect.fromLTWH(0, 0, corner, corner), cornerPaint);
    canvas.drawRect(
      Rect.fromLTWH(size.width - corner, 0, corner, corner),
      cornerPaint,
    );
    canvas.drawRect(
      Rect.fromLTWH(0, size.height - corner, corner, corner),
      cornerPaint,
    );
    canvas.drawRect(
      Rect.fromLTWH(size.width - corner, size.height - corner, corner, corner),
      cornerPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class DecorationOverlay extends StatelessWidget {
  final Widget child;
  const DecorationOverlay({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 24),
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          gradient: AppTheme.rainbowGradient,
          borderRadius: BorderRadius.circular(32),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: child,
        ),
      ),
    );
  }
}
