import 'dart:async';
import 'package:uuid/uuid.dart';
import '../../../data/services/multiplayer_service.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:vibration/vibration.dart';
import '../../../domain/engine/chess_engine.dart';
import '../../../domain/engine/ai_engine.dart';
import '../../../domain/engine/engine_controller.dart';
import '../../../domain/engine/coach_controller.dart';
import '../../../data/repositories/game_repository.dart';
import '../../../data/models/game_model.dart';
import '../../../data/models/game_config.dart';
import '../../../data/models/user_model.dart';
import '../../../data/models/coach_model.dart';
import '../../../data/models/tutorial_model.dart';
import '../../../data/models/puzzle_model.dart';
import '../../../data/services/audio_service.dart';
import '../../../data/services/mastery_service.dart';
import '../../../data/models/xp_rules.dart';
import '../../../data/repositories/auth_repository.dart';
import '../../../data/repositories/puzzle_repository.dart';
import '../../../data/services/achievement_service.dart';
import '../../../data/services/mission_service.dart';
import '../theme/theme_bloc.dart';
import '../../../domain/engine/personality_engine.dart';
import '../../../domain/engine/candidate_model.dart';

const bool _kLogGameOverMetrics =
    bool.fromEnvironment('LOG_GAME_OVER_METRICS', defaultValue: false);

// ═══════════════════════════════════════════
// EVENTS
// ═══════════════════════════════════════════
abstract class GameEvent extends Equatable {
  const GameEvent();
  @override
  List<Object?> get props => [];
}

class GameStartEvent extends GameEvent {
  final GameConfig config;
  final TutorialLesson? tutorial;
  const GameStartEvent(this.config, {this.tutorial});
  @override
  List<Object?> get props => [config, tutorial];
}

class GameServerSyncEvent extends GameEvent {
  final Map<String, dynamic> snapshot;
  const GameServerSyncEvent(this.snapshot);
  @override
  List<Object?> get props => [snapshot];
}

class GameResumeEvent extends GameEvent {
  final String gameId;
  const GameResumeEvent(this.gameId);
  @override
  List<Object?> get props => [gameId];
}

class GameExitEvent extends GameEvent {}

class GameSelectPieceEvent extends GameEvent {
  final Square square;
  const GameSelectPieceEvent(this.square);
  @override
  List<Object?> get props => [square];
}

class GameDiscardEvent extends GameEvent {}

class GameMakeMoveEvent extends GameEvent {
  final Square from;
  final Square to;
  final PieceType? promotion;
  const GameMakeMoveEvent(this.from, this.to, {this.promotion});
  @override
  List<Object?> get props => [from, to, promotion];
}

class GameUndoEvent extends GameEvent {
  final bool fromOpponent;
  const GameUndoEvent({this.fromOpponent = false});

  @override
  List<Object?> get props => [fromOpponent];
}

class GameRedoEvent extends GameEvent {}

class GameResignEvent extends GameEvent {}

class GameDrawOfferEvent extends GameEvent {}

class GameDrawAcceptEvent extends GameEvent {}

class GameDrawDeclineEvent extends GameEvent {}

class GameSaveEvent extends GameEvent {}

class GameRequestHintEvent extends GameEvent {
  const GameRequestHintEvent();
}

class GameSetOpponentNameEvent extends GameEvent {
  final String name;
  const GameSetOpponentNameEvent(this.name);
  @override
  List<Object?> get props => [name];
}

class GameUpdatePersonalityEvent extends GameEvent {
  final AIPersonality personality;
  final String message;
  const GameUpdatePersonalityEvent(
      {required this.personality, required this.message});
  @override
  List<Object?> get props => [personality, message];
}

class GamePromotionRequiredEvent extends GameEvent {
  final Square from;
  final Square to;
  const GamePromotionRequiredEvent(this.from, this.to);
  @override
  List<Object?> get props => [from, to];
}

class GameUpdateSettingsEvent extends GameEvent {
  final bool confirmMoves;
  final bool autoQueen;
  const GameUpdateSettingsEvent(
      {this.confirmMoves = false, this.autoQueen = false});
  @override
  List<Object?> get props => [confirmMoves, autoQueen];
}

class GameConfirmMoveEvent extends GameEvent {}

class GameDrawReceiveEvent extends GameEvent {
  final String? fromId;
  const GameDrawReceiveEvent(this.fromId);
}

class GameDismissMiniLessonEvent extends GameEvent {
  const GameDismissMiniLessonEvent();
}

class GamePuzzleRushTickEvent extends GameEvent {
  const GamePuzzleRushTickEvent();
}

class GameExplainMoveEvent extends GameEvent {
  final Move? move;
  final String? fen;
  const GameExplainMoveEvent({this.move, this.fen});
  @override
  List<Object?> get props => [move, fen];
}

class GamePuzzleGiveUpEvent extends GameEvent {
  const GamePuzzleGiveUpEvent();
}

class GamePuzzleNextEvent extends GameEvent {
  const GamePuzzleNextEvent();
}

class GameDismissCoachFeedbackEvent extends GameEvent {}

class GameDismissHintEvent extends GameEvent {
  const GameDismissHintEvent();
}

class GameClockTickEvent extends GameEvent {}

class GameTimerSyncEvent extends GameEvent {
  final double whiteTime;
  final double blackTime;
  const GameTimerSyncEvent(this.whiteTime, this.blackTime);
  @override
  List<Object?> get props => [whiteTime, blackTime];
}

class GameUpdateEvalEvent extends GameEvent {
  final double evalScore;
  const GameUpdateEvalEvent(this.evalScore);
  @override
  List<Object?> get props => [evalScore];
}

class GameUpdateCoachSettingsEvent extends GameEvent {
  final CoachSettings coachSettings;
  const GameUpdateCoachSettingsEvent(this.coachSettings);
  @override
  List<Object?> get props => [coachSettings];
}

class MpGameOverSyncEvent extends GameEvent {
  final GameResult result;
  final DrawReason? reason;
  final int xpGained;
  final int eloChange;
  final String? gameReason;
  const MpGameOverSyncEvent(this.result, this.reason, this.xpGained,
      {this.eloChange = 0, this.gameReason});
  @override
  List<Object?> get props => [result, reason, xpGained, eloChange, gameReason];
}

class GameFinalizePostGameAnalysisEvent extends GameEvent {
  const GameFinalizePostGameAnalysisEvent();
}

class GameAIRequestEvent extends GameEvent {}

class GameDismissErrorEvent extends GameEvent {}

class GameRetryAIEvent extends GameEvent {
  const GameRetryAIEvent();
}

// ═══════════════════════════════════════════
// STATE
// ═══════════════════════════════════════════
class GameState extends Equatable {
  final List<List<ChessPiece?>> board;
  final PieceColor currentTurn;
  final Square? selectedSquare;
  final List<Move> legalMoves;
  final List<Move> moveHistory;
  final GameStatus status;
  final GameResult result;
  final DrawReason? drawReason;
  final String? gameReason;
  final bool isAIThinking;
  final Move? hintMove;
  final int hintsUsed;
  final int maxHints;
  final PieceColor? playerColor;
  final GameMode mode;
  final AIDifficulty? aiDifficulty;
  final String? boardTheme;
  final String pieceShape;
  final String pieceStyle;
  final Color whitePieceColor;
  final Color blackPieceColor;
  final List<ChessPiece> capturedWhite;
  final List<ChessPiece> capturedBlack;
  final String currentFEN;
  final bool showPromotionDialog;
  final Square? promotionFrom;
  final Square? promotionTo;
  final DrawReason? drawOfferFrom;
  final TutorialLesson? tutorial;
  final int tutorialStep;
  final String? tutorialMessage;
  final Puzzle? puzzle;
  final List<Move?> parsedPuzzleMoves;
  final int puzzleStep;
  final bool isPuzzleHintUsed;
  // Multiplayer undo tracking
  final String? opponentName;
  final bool confirmMoves;
  final bool autoQueen;
  final Move? pendingMove;
  final int mpUndosUsed;
  final DateTime? lastMoveTimestamp;
  final double evalScore;
  final String? aiMessage;
  final AIPersonality? activePersonality;

  // Analytics & Rewards
  final double accuracy;
  final double opponentAccuracy;
  final int mistakes;
  final int opponentMistakes;
  final int blunders;
  final int opponentBlunders;
  final int missedWins;
  final int bestMoves;
  final int xpGained;
  final int xpReward;
  final int xpPenalty;
  final String? coachMessage;
  final String? analysisMessage;
  final String? engineError;
  final bool showMiniLesson;
  final String? lastAIMoveSource;
  final List<String> aiMoveSourceHistory;

  // AI Coach System
  final CoachFeedback? coachFeedback;
  final HintResult? activeHint;
  final CoachSettings coachSettings;
  final List<CoachFeedback> gameCoachHistory;
  final Map<int, CoachFeedback> moveAnalysisByIndex;
  final double masteryRating;
  final String? masteryRecommendation;

  // Puzzle Overhaul
  final int puzzleStreak;
  final int puzzleRushStrikes;
  final int puzzleRushTime; // seconds
  final bool isPuzzleRush;
  final Move? lastCorrectPuzzleMove;
  final bool showPuzzleCelebration;
  final String? puzzleExplanation;
  final int totalPuzzleXP;
  final bool puzzleGaveUp;

  // Real-time Highlighting & Undo
  final Move? coachMove;
  final Set<int> hintedIndices;

  // Time Control
  final double whiteTimeMs; // milliseconds remaining
  final double blackTimeMs;
  final int incrementMs; // increment in ms per move
  final bool clockRunning;

  // Premove
  final Move? preMove;

  // Eval history for post-game analysis chart
  final List<double> evalHistory;

  // ELO rating change
  final int eloChange;

  // Undo penalty source square for bubble animation
  final Square? lastUndoPenaltySquare;

  final int gameDurationSeconds;
  final bool isTournamentGame;
  final String? tournamentId;

  const GameState({
    required this.board,
    required this.currentTurn,
    this.selectedSquare,
    this.legalMoves = const [],
    this.moveHistory = const [],
    this.status = GameStatus.active,
    this.result = GameResult.ongoing,
    this.aiMessage,
    this.activePersonality,
    this.drawReason,
    this.gameReason,
    this.isAIThinking = false,
    this.hintMove,
    this.hintsUsed = 0,
    this.maxHints = 3,
    this.playerColor,
    this.mode = GameMode.singlePlayer,
    this.aiDifficulty,
    this.boardTheme,
    this.pieceShape = 'classic',
    this.pieceStyle = '3d',
    this.whitePieceColor = Colors.white,
    this.blackPieceColor = Colors.black,
    this.capturedWhite = const [],
    this.capturedBlack = const [],
    this.currentFEN = '',
    this.showPromotionDialog = false,
    this.promotionFrom,
    this.promotionTo,
    this.drawOfferFrom,
    this.tutorial,
    this.tutorialStep = 0,
    this.tutorialMessage,
    this.puzzle,
    this.parsedPuzzleMoves = const [],
    this.puzzleStep = 0,
    this.isPuzzleHintUsed = false,
    this.mpUndosUsed = 0,
    this.lastMoveTimestamp,
    this.evalScore = 0.0,
    this.opponentName,
    this.confirmMoves = false,
    this.autoQueen = false,
    this.pendingMove,
    this.accuracy = 100.0,
    this.opponentAccuracy = 100.0,
    this.mistakes = 0,
    this.opponentMistakes = 0,
    this.blunders = 0,
    this.opponentBlunders = 0,
    this.missedWins = 0,
    this.bestMoves = 0,
    this.xpGained = 0,
    this.xpReward = 0,
    this.xpPenalty = 0,
    this.analysisMessage,
    this.coachMessage,
    this.engineError,
    this.showMiniLesson = false,
    this.lastAIMoveSource,
    this.aiMoveSourceHistory = const [],
    this.coachFeedback,
    this.activeHint,
    this.coachSettings = const CoachSettings(),
    this.gameCoachHistory = const [],
    this.moveAnalysisByIndex = const {},
    this.masteryRating = 1000.0,
    this.masteryRecommendation,
    this.puzzleStreak = 0,
    this.puzzleRushStrikes = 0,
    this.puzzleRushTime = 180, // 3 minutes
    this.isPuzzleRush = false,
    this.lastCorrectPuzzleMove,
    this.showPuzzleCelebration = false,
    this.puzzleExplanation,
    this.totalPuzzleXP = 0,
    this.puzzleGaveUp = false,
    this.coachMove,
    this.hintedIndices = const {},
    this.whiteTimeMs = 0,
    this.blackTimeMs = 0,
    this.incrementMs = 0,
    this.clockRunning = false,
    this.preMove,
    this.evalHistory = const [],
    this.eloChange = 0,
    this.lastUndoPenaltySquare,
    this.gameDurationSeconds = 0,
    this.isTournamentGame = false,
    this.tournamentId,
  });

  bool get isGameOver =>
      status == GameStatus.checkmate ||
      status == GameStatus.stalemate ||
      status == GameStatus.draw;

  bool get isOnline =>
      mode == GameMode.multiplayer || mode == GameMode.tournament;

  bool get isPlayerTurn => playerColor == null || currentTurn == playerColor;

  int get hintsRemaining => maxHints - hintsUsed;
  bool get hasComputerOpponent =>
      mode == GameMode.singlePlayer || mode == GameMode.practice;
  bool get isComputerTurn =>
      hasComputerOpponent &&
      playerColor != null &&
      currentTurn != playerColor &&
      !isGameOver;
  bool get showComputerThinking => isComputerTurn && isAIThinking;
  bool coachesMoveBy(PieceColor color) => hasComputerOpponent
      ? color == playerColor
      : isOnline || mode == GameMode.twoPlayer;
  bool get showMoveFeedback =>
      coachFeedback != null &&
      moveHistory.isNotEmpty &&
      coachesMoveBy(currentTurn == PieceColor.white
          ? PieceColor.black
          : PieceColor.white);

  /// Whether the player can still undo in multiplayer (under 10s and <2 undos used)
  bool get canMpUndo {
    if (!isOnline || isGameOver) return false;
    if (mpUndosUsed >= 2) return false;
    if (lastMoveTimestamp == null) return false;
    // You can only undo if you were the last one to move (meaning it's now the opponent's turn)
    if (isPlayerTurn) return false;
    final elapsed = DateTime.now().difference(lastMoveTimestamp!);
    return elapsed.inSeconds < 10;
  }

  bool get canUndo {
    if (isGameOver || moveHistory.isEmpty) return false;
    if (isOnline) return canMpUndo;
    if (mode == GameMode.twoPlayer) {
      return lastMoveTimestamp != null &&
          DateTime.now().difference(lastMoveTimestamp!).inSeconds < 10;
    }
    return hasComputerOpponent && !(moveHistory.length == 1 && isPlayerTurn);
  }

  GameState copyWith({
    List<List<ChessPiece?>>? board,
    PieceColor? currentTurn,
    Square? selectedSquare,
    List<Move>? legalMoves,
    List<Move>? moveHistory,
    GameStatus? status,
    GameResult? result,
    DrawReason? drawReason,
    String? gameReason,
    bool? isAIThinking,
    Move? hintMove,
    int? hintsUsed,
    PieceColor? playerColor,
    GameMode? mode,
    AIDifficulty? aiDifficulty,
    String? boardTheme,
    String? pieceShape,
    String? pieceStyle,
    Color? whitePieceColor,
    Color? blackPieceColor,
    List<ChessPiece>? capturedWhite,
    List<ChessPiece>? capturedBlack,
    String? currentFEN,
    bool? showPromotionDialog,
    Square? promotionFrom,
    Square? promotionTo,
    DrawReason? drawOfferFrom,
    TutorialLesson? tutorial,
    int? tutorialStep,
    String? tutorialMessage,
    Puzzle? puzzle,
    List<Move?>? parsedPuzzleMoves,
    int? puzzleStep,
    bool? isPuzzleHintUsed,
    int? mpUndosUsed,
    DateTime? lastMoveTimestamp,
    double? evalScore,
    String? opponentName,
    bool? confirmMoves,
    bool? autoQueen,
    Move? pendingMove,
    double? accuracy,
    double? opponentAccuracy,
    int? mistakes,
    int? opponentMistakes,
    int? blunders,
    int? opponentBlunders,
    int? missedWins,
    int? bestMoves,
    int? xpGained,
    int? xpReward,
    int? xpPenalty,
    String? analysisMessage,
    String? coachMessage,
    String? engineError,
    bool? showMiniLesson,
    String? lastAIMoveSource,
    List<String>? aiMoveSourceHistory,
    CoachFeedback? coachFeedback,
    HintResult? activeHint,
    CoachSettings? coachSettings,
    List<CoachFeedback>? gameCoachHistory,
    Map<int, CoachFeedback>? moveAnalysisByIndex,
    double? masteryRating,
    String? masteryRecommendation,
    int? puzzleStreak,
    int? puzzleRushStrikes,
    int? puzzleRushTime,
    bool? isPuzzleRush,
    Move? lastCorrectPuzzleMove,
    bool? showPuzzleCelebration,
    String? puzzleExplanation,
    int? totalPuzzleXP,
    bool? puzzleGaveUp,
    Move? coachMove,
    Set<int>? hintedIndices,
    double? whiteTimeMs,
    double? blackTimeMs,
    int? incrementMs,
    bool? clockRunning,
    bool clearSelected = false,
    bool clearHint = false,
    bool clearDrawOffer = false,
    bool clearTutorialMessage = false,
    bool clearPendingMove = false,
    bool clearCoachMessage = false,
    bool clearCoachFeedback = false,
    bool clearActiveHint = false,
    bool clearCoachMove = false,
    bool clearPreMove = false,
    bool clearEngineError = false,
    bool clearExplanation = false,
    String? aiMessage,
    AIPersonality? activePersonality,
    Move? preMove,
    List<double>? evalHistory,
    int? eloChange,
    Square? lastUndoPenaltySquare,
    bool clearUndoPenalty = false,
    int? gameDurationSeconds,
    bool? isTournamentGame,
    String? tournamentId,
  }) {
    // Background results may arrive out of order. Use the same ordered set
    // for the sidebar, aggregate stats and undo.
    if (moveAnalysisByIndex != null &&
        !identical(moveAnalysisByIndex, this.moveAnalysisByIndex)) {
      final keys = moveAnalysisByIndex.keys.toList()..sort();
      final history = [for (final key in keys) moveAnalysisByIndex[key]!];
      gameCoachHistory = history;
      // Aggregate the focus player's own moves only so the in-game stat
      // matches the post-game analysis: White in two-player, otherwise the
      // local color. A null color (e.g. online spectator) keeps everything.
      final focusColor = (mode ?? this.mode) == GameMode.twoPlayer
          ? PieceColor.white
          : (playerColor ?? this.playerColor);
      final moves = moveHistory ?? this.moveHistory;
      final turn = currentTurn ?? this.currentTurn;
      bool isFocusMove(int index) {
        if (focusColor == null) return true;
        if (index < 0 || index >= moves.length) return true;
        // Movers alternate, so move i was played by the side to move now
        // when an even number of moves (including i) remain in the game.
        final mover = (moves.length - index).isEven
            ? turn
            : (turn == PieceColor.white ? PieceColor.black : PieceColor.white);
        return mover == focusColor;
      }

      final scored = [
        for (final key in keys)
          if (isFocusMove(key)) moveAnalysisByIndex[key]!
      ];
      accuracy = scored.isEmpty
          ? 100.0
          : scored.fold<double>(0, (total, f) => total + f.accuracyPercent) /
              scored.length;
      mistakes = scored
          .where((f) => f.classification == MoveClassification.mistake)
          .length;
      blunders = scored
          .where((f) => f.classification == MoveClassification.blunder)
          .length;
      bestMoves = scored
          .where((f) =>
              f.classification == MoveClassification.best ||
              f.classification == MoveClassification.brilliant)
          .length;

      // In two-player mode, keep Black's accuracy/mistakes/blunders live too.
      if ((mode ?? this.mode) == GameMode.twoPlayer) {
        final blackScored = [
          for (final key in keys)
            if (!isFocusMove(key)) moveAnalysisByIndex[key]!
        ];
        opponentAccuracy = blackScored.isEmpty
            ? 100.0
            : blackScored.fold<double>(
                    0, (total, f) => total + f.accuracyPercent) /
                blackScored.length;
        opponentMistakes = blackScored
            .where((f) => f.classification == MoveClassification.mistake)
            .length;
        opponentBlunders = blackScored
            .where((f) => f.classification == MoveClassification.blunder)
            .length;
      }
    }
    if (moveHistory != null && moveHistory.length < this.moveHistory.length) {
      hintedIndices =
          this.hintedIndices.where((i) => i < moveHistory.length).toSet();
      clearCoachFeedback =
          clearCoachMove = clearActiveHint = clearHint = clearPreMove = true;
      showMiniLesson = false;
    }
    return GameState(
      board: board ?? this.board,
      currentTurn: currentTurn ?? this.currentTurn,
      selectedSquare:
          clearSelected ? null : (selectedSquare ?? this.selectedSquare),
      legalMoves: clearSelected ? [] : (legalMoves ?? this.legalMoves),
      moveHistory: moveHistory ?? this.moveHistory,
      status: status ?? this.status,
      result: result ?? this.result,
      aiMessage: aiMessage ?? this.aiMessage,
      activePersonality: activePersonality ?? this.activePersonality,
      drawReason: drawReason ?? this.drawReason,
      gameReason: gameReason ?? this.gameReason,
      isAIThinking: isAIThinking ?? this.isAIThinking,
      hintMove: clearHint ? null : (hintMove ?? this.hintMove),
      hintsUsed: hintsUsed ?? this.hintsUsed,
      playerColor: playerColor ?? this.playerColor,
      mode: mode ?? this.mode,
      aiDifficulty: aiDifficulty ?? this.aiDifficulty,
      boardTheme: boardTheme ?? this.boardTheme,
      pieceShape: pieceShape ?? this.pieceShape,
      pieceStyle: pieceStyle ?? this.pieceStyle,
      whitePieceColor: whitePieceColor ?? this.whitePieceColor,
      blackPieceColor: blackPieceColor ?? this.blackPieceColor,
      capturedWhite: capturedWhite ?? this.capturedWhite,
      capturedBlack: capturedBlack ?? this.capturedBlack,
      currentFEN: currentFEN ?? this.currentFEN,
      showPromotionDialog: showPromotionDialog ?? this.showPromotionDialog,
      promotionFrom: promotionFrom ?? this.promotionFrom,
      promotionTo: promotionTo ?? this.promotionTo,
      drawOfferFrom:
          clearDrawOffer ? null : (drawOfferFrom ?? this.drawOfferFrom),
      tutorial: tutorial ?? this.tutorial,
      tutorialStep: tutorialStep ?? this.tutorialStep,
      tutorialMessage: clearTutorialMessage
          ? null
          : (tutorialMessage ?? this.tutorialMessage),
      puzzle: puzzle ?? this.puzzle,
      parsedPuzzleMoves: parsedPuzzleMoves ?? this.parsedPuzzleMoves,
      puzzleStep: puzzleStep ?? this.puzzleStep,
      isPuzzleHintUsed: isPuzzleHintUsed ?? this.isPuzzleHintUsed,
      mpUndosUsed: mpUndosUsed ?? this.mpUndosUsed,
      lastMoveTimestamp: lastMoveTimestamp ?? this.lastMoveTimestamp,
      evalScore: evalScore ?? this.evalScore,
      opponentName: opponentName ?? this.opponentName,
      confirmMoves: confirmMoves ?? this.confirmMoves,
      autoQueen: autoQueen ?? this.autoQueen,
      pendingMove: clearPendingMove ? null : (pendingMove ?? this.pendingMove),
      accuracy: accuracy ?? this.accuracy,
      opponentAccuracy: opponentAccuracy ?? this.opponentAccuracy,
      mistakes: mistakes ?? this.mistakes,
      opponentMistakes: opponentMistakes ?? this.opponentMistakes,
      blunders: blunders ?? this.blunders,
      opponentBlunders: opponentBlunders ?? this.opponentBlunders,
      missedWins: missedWins ?? this.missedWins,
      bestMoves: bestMoves ?? this.bestMoves,
      xpGained: xpGained ?? this.xpGained,
      xpReward: xpReward ?? this.xpReward,
      xpPenalty: xpPenalty ?? this.xpPenalty,
      analysisMessage: analysisMessage ?? this.analysisMessage,
      coachMessage:
          clearCoachMessage ? null : (coachMessage ?? this.coachMessage),
      engineError: clearEngineError ? null : (engineError ?? this.engineError),
      showMiniLesson: showMiniLesson ?? this.showMiniLesson,
      lastAIMoveSource: lastAIMoveSource ?? this.lastAIMoveSource,
      aiMoveSourceHistory: aiMoveSourceHistory ?? this.aiMoveSourceHistory,
      coachFeedback:
          clearCoachFeedback ? null : (coachFeedback ?? this.coachFeedback),
      activeHint: clearActiveHint ? null : (activeHint ?? this.activeHint),
      coachSettings: coachSettings ?? this.coachSettings,
      gameCoachHistory: gameCoachHistory ?? this.gameCoachHistory,
      moveAnalysisByIndex: moveAnalysisByIndex ?? this.moveAnalysisByIndex,
      masteryRating: masteryRating ?? this.masteryRating,
      masteryRecommendation: clearExplanation
          ? null
          : (masteryRecommendation ?? this.masteryRecommendation),
      puzzleStreak: puzzleStreak ?? this.puzzleStreak,
      puzzleRushStrikes: puzzleRushStrikes ?? this.puzzleRushStrikes,
      puzzleRushTime: puzzleRushTime ?? this.puzzleRushTime,
      isPuzzleRush: isPuzzleRush ?? this.isPuzzleRush,
      lastCorrectPuzzleMove:
          lastCorrectPuzzleMove ?? this.lastCorrectPuzzleMove,
      showPuzzleCelebration:
          showPuzzleCelebration ?? this.showPuzzleCelebration,
      puzzleExplanation: clearExplanation
          ? null
          : (puzzleExplanation ?? this.puzzleExplanation),
      totalPuzzleXP: totalPuzzleXP ?? this.totalPuzzleXP,
      puzzleGaveUp: puzzleGaveUp ?? this.puzzleGaveUp,
      coachMove: clearCoachMove ? null : (coachMove ?? this.coachMove),
      hintedIndices: hintedIndices ?? this.hintedIndices,
      whiteTimeMs: whiteTimeMs ?? this.whiteTimeMs,
      blackTimeMs: blackTimeMs ?? this.blackTimeMs,
      incrementMs: incrementMs ?? this.incrementMs,
      clockRunning: clockRunning ?? this.clockRunning,
      preMove: clearPreMove ? null : (preMove ?? this.preMove),
      evalHistory: evalHistory ?? this.evalHistory,
      eloChange: eloChange ?? this.eloChange,
      lastUndoPenaltySquare: clearUndoPenalty
          ? null
          : (lastUndoPenaltySquare ?? this.lastUndoPenaltySquare),
      gameDurationSeconds: gameDurationSeconds ?? this.gameDurationSeconds,
      isTournamentGame: isTournamentGame ?? this.isTournamentGame,
      tournamentId: tournamentId ?? this.tournamentId,
    );
  }

  @override
  List<Object?> get props => [
        status,
        result,
        drawReason,
        gameReason,
        isAIThinking,
        hintMove,
        hintsUsed,
        currentFEN,
        selectedSquare,
        legalMoves,
        currentTurn,
        moveHistory,
        showPromotionDialog,
        promotionFrom,
        promotionTo,
        tutorial,
        tutorialStep,
        tutorialMessage,
        pieceShape,
        pieceStyle,
        parsedPuzzleMoves,
        lastMoveTimestamp,
        opponentName,
        confirmMoves,
        autoQueen,
        pendingMove,
        accuracy,
        opponentAccuracy,
        mistakes,
        opponentMistakes,
        blunders,
        opponentBlunders,
        missedWins,
        bestMoves,
        xpGained,
        xpReward,
        xpPenalty,
        coachMessage,
        engineError,
        showMiniLesson,
        lastAIMoveSource,
        aiMoveSourceHistory,
        analysisMessage,
        coachFeedback,
        activeHint,
        coachSettings,
        gameCoachHistory,
        moveAnalysisByIndex,
        puzzleStreak,
        puzzleRushStrikes,
        puzzleRushTime,
        isPuzzleRush,
        lastCorrectPuzzleMove,
        showPuzzleCelebration,
        puzzleExplanation,
        totalPuzzleXP,
        coachMove,
        hintedIndices,
        whiteTimeMs,
        blackTimeMs,
        incrementMs,
        clockRunning,
        preMove,
        evalScore,
        aiMessage,
        activePersonality,
        evalHistory,
        eloChange,
        lastUndoPenaltySquare,
        gameDurationSeconds,
        isTournamentGame,
        tournamentId,
      ];
}

// ═══════════════════════════════════════════
// BLOC
// ═══════════════════════════════════════════
class GameBloc extends Bloc<GameEvent, GameState> {
  late ChessEngine _engine;
  final AIEngineController _engineController;
  final CoachController _coachController;
  final GameRepository _gameRepository;
  final AuthRepository _authRepository;
  final PuzzleRepository _puzzleRepository;
  final ThemeBloc _themeBloc;
  final AchievementService achievements;
  final MissionService _missionService;
  String? _gameId;
  int? _difficultyLevel;
  Map<String, dynamic>? _pendingServerSnapshot;
  int _aiRequestEpoch = 0;
  // A reply advances the AI epoch, but analysis still belongs to the same game.
  int _analysisEpoch = 0;

  void _resetAnalysis() {
    _analysisEpoch++;
    _coachController.resetAnalysis();
  }

  bool _hintLoading = false;
  bool _guestGame = false;
  String? _playerUsername;
  DateTime? _playerTurnStartTime;
  int? _lastPlayerThinkTimeMs;
  bool _hasLoggedGameOverMetrics = false;
  Timer? _rushTimer;
  Timer? _clockTimer;
  DateTime? _lastClockTickTime;

  ChessEngine get engine => _engine;
  AIEngineController get engineController => _engineController;
  CoachController get coachController => _coachController;

  GameBloc(this._gameRepository, this._authRepository, this._puzzleRepository,
      this._themeBloc, this.achievements, this._missionService,
      {AIEngineController? engineController, CoachController? coachController})
      : _engineController = engineController ?? AIEngineController(),
        _coachController = coachController ?? CoachController(),
        super(GameState(
          board: List.generate(8, (_) => List.filled(8, null)),
          currentTurn: PieceColor.white,
        )) {
    on<GameStartEvent>(_onStart);
    on<GameResumeEvent>(_onResume);
    on<GameExitEvent>(_onExit);
    on<GameSelectPieceEvent>(_onSelectPiece);
    on<GameMakeMoveEvent>(_onMakeMove);
    on<GameUndoEvent>(_onUndo);
    on<GameResignEvent>(_onResign);
    on<GameDrawOfferEvent>(_onDrawOffer);
    on<GameDrawAcceptEvent>(_onDrawAccept);
    on<GameDrawDeclineEvent>(_onDrawDecline);
    on<GameSaveEvent>(_onSave);
    on<GameRequestHintEvent>(_onRequestHint);
    on<GameDismissMiniLessonEvent>(_onDismissMiniLesson);
    on<GamePromotionRequiredEvent>(_onPromotionRequired);
    on<GameConfirmMoveEvent>(_onConfirmMove);
    on<GameUpdateSettingsEvent>((e, emit) => emit(
        state.copyWith(confirmMoves: e.confirmMoves, autoQueen: e.autoQueen)));
    on<GameSetOpponentNameEvent>(
        (event, emit) => emit(state.copyWith(opponentName: event.name)));
    on<GameDiscardEvent>(_onDiscard);
    on<GamePuzzleRushTickEvent>(_onPuzzleRushTick);
    on<GameExplainMoveEvent>(_onExplainMove);
    on<GamePuzzleGiveUpEvent>(_onPuzzleGiveUp);
    on<GamePuzzleNextEvent>(_onPuzzleNext);
    on<GameUpdateEvalEvent>(_onUpdateEval);
    on<GameDismissCoachFeedbackEvent>(
        (e, emit) => emit(state.copyWith(clearCoachFeedback: true)));
    on<GameDismissHintEvent>((e, emit) =>
        emit(state.copyWith(clearActiveHint: true, clearHint: true)));
    on<GameUpdateCoachSettingsEvent>((e, emit) {
      _coachController.updateSettings(e.coachSettings);
      emit(state.copyWith(coachSettings: e.coachSettings));
    });
    on<GameAIRequestEvent>(_onAIRequest);
    on<GameDismissErrorEvent>(
        (e, emit) => emit(state.copyWith(clearEngineError: true)));
    on<GameRetryAIEvent>(_onRetryAI);
    on<MpGameOverSyncEvent>((e, emit) async {
      _stopClock();
      final status =
          e.result == GameResult.draw ? GameStatus.draw : GameStatus.checkmate;
      emit(state.copyWith(
        status: status,
        result: e.result,
        drawReason: e.reason,
        gameReason: e.gameReason,
        xpGained: e.xpGained,
        xpReward: e.xpGained > 0 ? e.xpGained : 0,
        xpPenalty: e.xpGained < 0 ? -e.xpGained : 0,
        eloChange: e.eloChange,
        clockRunning: false,
      ));

      // Queue final analysis after pending move/timer events settle.
      add(const GameFinalizePostGameAnalysisEvent());
    });
    on<GameFinalizePostGameAnalysisEvent>((event, emit) async {
      final epoch = _analysisEpoch;
      await _settleLocalResult(emit);
      if (epoch == _analysisEpoch &&
          !emit.isDone &&
          state.coachSettings.enablePostGameAnalysis) {
        await _finalizeGameAnalysis(emit);
      }
    });
    on<GameServerSyncEvent>((event, emit) async {
      if (!state.isOnline) {
        _pendingServerSnapshot = event.snapshot;
        return;
      }
      final data = event.snapshot;
      final engine = ChessEngine.fromFEN(data['initialFen'] as String? ??
          'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1');
      final previousMoveCount = state.moveHistory.length;
      var fenBeforeLast = engine.toFEN();
      for (final raw in (data['moves'] as List? ?? const [])) {
        final m = raw as Map;
        fenBeforeLast = engine.toFEN();
        engine.makeMove(Move(
            from: Square.fromString(m['from'] as String),
            to: Square.fromString(m['to'] as String),
            promotion: pieceTypeFromPromotionCode(m['promotion'] as String?)));
      }
      _engine = engine;
      final oldLast = state.moveHistory.lastOrNull;
      final isUndo = engine.moveHistory.length < state.moveHistory.length;
      if (isUndo) _analysisEpoch++;
      final me = MultiplayerService().userId;
      final penalties = data['penalties'] as Map? ?? const {};
      final undos = data['undoCounts'] as Map? ?? const {};
      final captured = _collectCaptured();
      emit(state.copyWith(
          board: engine.board,
          currentTurn: engine.currentTurn,
          currentFEN: engine.toFEN(),
          moveHistory: engine.moveHistory,
          status: engine.status,
          result: engine.result,
          drawReason: engine.drawReason,
          capturedWhite: captured.$1,
          capturedBlack: captured.$2,
          whiteTimeMs: ((data['whiteTime'] as num?)?.toDouble() ?? 0) * 1000,
          blackTimeMs: ((data['blackTime'] as num?)?.toDouble() ?? 0) * 1000,
          clockRunning: data['status'] == 'active',
          clearSelected: true,
          clearPendingMove: true,
          isAIThinking: false,
          clearCoachFeedback: engine.moveHistory.length != previousMoveCount,
          clearCoachMessage: engine.moveHistory.length != previousMoveCount,
          clearActiveHint: engine.moveHistory.length != previousMoveCount,
          moveAnalysisByIndex: isUndo
              ? (Map<int, CoachFeedback>.from(state.moveAnalysisByIndex)
                ..removeWhere((k, _) => k >= engine.moveHistory.length))
              : state.moveAnalysisByIndex,
          mpUndosUsed: (undos[me] as num?)?.toInt() ?? 0,
          xpGained: (penalties[me] as num?)?.toInt() ?? 0,
          lastMoveTimestamp: data['lastMover'] == me
              ? DateTime.fromMillisecondsSinceEpoch(
                  (data['lastMoveAt'] as num?)?.toInt() ?? 0)
              : null,
          lastUndoPenaltySquare:
              isUndo && data['userId'] == me ? oldLast?.to : null,
          tutorialMessage: isUndo
              ? (data['userId'] == me
                  ? '⏪ Take back applied! (-25 XP)'
                  : '⏪ Opponent took back their move.')
              : null));
      if (engine.moveHistory.length == previousMoveCount + 1 &&
          state.coachSettings.enableMultiplayerCoaching) {
        await _analyzeCompletedMove(
            engine.moveHistory.last, fenBeforeLast, emit);
      }
    });
    on<GameClockTickEvent>(_onClockTick);
    on<GameUpdatePersonalityEvent>(_onUpdatePersonality);
    on<GameTimerSyncEvent>((e, emit) {
      if (state.isGameOver) return;
      final whiteMs = e.whiteTime * 1000;
      final blackMs = e.blackTime * 1000;
      emit(state.copyWith(
        whiteTimeMs: whiteMs,
        blackTimeMs: blackMs,
        clockRunning: true,
      ));
      if (_clockTimer == null && !state.isGameOver && !state.isOnline) {
        _startClock();
      }
    });
  }

  void _onUpdatePersonality(
      GameUpdatePersonalityEvent event, Emitter<GameState> emit) {
    emit(state.copyWith(
      activePersonality: event.personality,
      aiMessage: event.message,
    ));
  }

  static ({int xpDelta, Map<String, dynamic> statUpdates})
      buildMultiplayerResultDelta({
    required bool isWin,
    required bool isLoss,
    required bool isDraw,
    required int syncedXpDelta,
  }) {
    final updates = <String, dynamic>{'multiplayer_games': 1};

    if (isWin) {
      updates['wins'] = 1;
      updates['multiplayer_wins'] = 1;
      return (
        xpDelta: syncedXpDelta,
        statUpdates: updates,
      );
    }

    if (isLoss) {
      updates['losses'] = 1;
      return (
        xpDelta: syncedXpDelta,
        statUpdates: updates,
      );
    }

    if (isDraw) {
      updates['draws'] = 1;
      return (
        xpDelta: syncedXpDelta,
        statUpdates: updates,
      );
    }

    return (xpDelta: syncedXpDelta, statUpdates: updates);
  }

  Future<void> _onDiscard(
      GameDiscardEvent event, Emitter<GameState> emit) async {
    if (_gameId != null) {
      await _gameRepository.deleteGame(_gameId!);
      await _gameRepository.setLastActiveGameId(null);
      _gameId = null;
    }
  }

  Future<void> _onStart(GameStartEvent event, Emitter<GameState> emit) async {
    _resetAnalysis();
    // Invalidate any pending AI response from a previous game lifecycle.
    final lifecycle = ++_aiRequestEpoch;
    _engineController.cancelEngine();
    _stopClock();
    _hasLoggedGameOverMetrics = false;

    final userObj = await _authRepository.getCurrentUser();
    if (emit.isDone || lifecycle != _aiRequestEpoch) return;
    _guestGame = userObj?.isGuest ?? false;
    if (userObj?.isGuest == true && event.config.isOnline) {
      emit(state.copyWith(engineError: 'Sign in to play online.'));
      return;
    }
    _playerUsername = userObj?.username ?? 'Guest';

    // Trigger shuffle if the user has chosen it
    _themeBloc.add(ThemeShuffleEvent());

    _engine = ChessEngine.fromFEN(event.config.puzzle?.initialFEN ??
        event.tutorial?.initialFEN ??
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1');
    final config = event.config;

    AIDifficulty? difficulty = config.difficulty;

    // Fetch user's persistent difficulty if in Practice Mode
    if (config.mode == GameMode.practice) {
      final user = userObj;
      if (user != null) {
        final d = user.stats.practiceDifficulty;
        if (d < 1.0) {
          difficulty = AIDifficulty.basic;
        } else if (d < 2.0) {
          difficulty = AIDifficulty.intermediate;
        } else if (d < 3.0) {
          difficulty = AIDifficulty.advanced;
        } else {
          difficulty = AIDifficulty.impossible;
        }
      }
    }

    _difficultyLevel = config.difficultyLevel;
    _engineController.init(config.mode, difficulty,
        difficultyLevel: _difficultyLevel);

    final playerColor =
        config.playerColor == 'black' ? PieceColor.black : PieceColor.white;

    final parsedPuzzleMoves =
        (config.puzzle?.moves ?? const <PuzzleMove>[]).map<Move?>((m) {
      try {
        return Move.fromAlgebraic(m.uciMove);
      } catch (_) {
        return null;
      }
    }).toList(growable: false);

    final initialState = GameState(
      board: _engine.board,
      currentTurn: _engine.currentTurn,
      status: _engine.status,
      result: _engine.result,
      drawReason: _engine.drawReason,
      playerColor: (config.mode == GameMode.singlePlayer ||
              config.isOnline ||
              config.mode == GameMode.practice)
          ? playerColor
          : null,
      mode: config.mode,
      opponentName: config.opponentName,
      tournamentId: config.tournamentId,
      aiDifficulty: difficulty,
      boardTheme: config.boardTheme ?? 'classic',
      pieceShape: config.pieceShape ?? 'classic',
      pieceStyle: config.pieceStyle ?? '3d',
      whitePieceColor: config.whitePieceColor ?? Colors.white,
      blackPieceColor: config.blackPieceColor ?? Colors.black,
      currentFEN: _engine.toFEN(),
      tutorial: event.tutorial,
      tutorialMessage: (config.puzzle?.moves.isNotEmpty ?? false)
          ? config.puzzle!.moves.first.dialog
          : (event.tutorial?.steps.isNotEmpty ?? false)
              ? event.tutorial!.steps.first.text
              : null,
      puzzle: config.puzzle,
      parsedPuzzleMoves: parsedPuzzleMoves,
    );

    // --- LOAD PERSISTENT MASTERY FOR AI MODE ---
    GameState finalInitialState = initialState;
    if (difficulty == AIDifficulty.aiMode) {
      final masteryService = MasteryService();
      try {
        await masteryService.init().timeout(const Duration(seconds: 2));
      } catch (error) {
        debugPrint('[Game] Mastery storage unavailable: $error');
      }
      if (emit.isDone || lifecycle != _aiRequestEpoch) return;
      masteryService.startAdaptiveSession();
      final profile = masteryService.profile;
      final initialPersonality = profile.counterPersonality;
      final initialMessage = profile.openingMemoryMessage ??
          (profile.sampleSize > 0 ? profile.adaptationMessage : null);
      PersonalityEngine().forcePersonality(initialPersonality);

      finalInitialState = initialState.copyWith(
        activePersonality: initialPersonality,
        masteryRating: masteryService.masteryRating,
        aiMessage: initialMessage,
      );
    }

    emit(finalInitialState);

    // Initialize time control
    if (config.timeControl != null && config.timeControl! > 0) {
      final timeMs = config.timeControl!.toDouble() * 1000;
      final incMs = config.incrementSeconds * 1000;
      emit(state.copyWith(
        whiteTimeMs: timeMs,
        blackTimeMs: timeMs,
        incrementMs: incMs,
        clockRunning: !config.isOnline,
      ));
      if (!config.isOnline) {
        _startClock();
      }
    }

    if (state.currentTurn == state.playerColor) {
      _playerTurnStartTime = DateTime.now();
    } else {
      _playerTurnStartTime = null;
    }

    if (config.isOnline) {
      _gameId = config.activeGameId;
      if (_pendingServerSnapshot != null) {
        add(GameServerSyncEvent(_pendingServerSnapshot!));
        _pendingServerSnapshot = null;
      }
      MultiplayerService().requestGameSync();
    } else {
      // Initialize game record
      _gameId = null; // reset
      final firstGame = GameModel(
        id: '',
        fen: initialState.currentFEN,
        pgn: '',
        mode: initialState.mode.name,
        aiDifficulty: difficulty?.name,
        aiDifficultyLevel: _difficultyLevel,
        playerColor: config.playerColor,
        status: initialState.status.name,
        result: initialState.result.name,
        whiteUserId: initialState.playerColor == PieceColor.white ? 'me' : 'ai',
        blackUserId: initialState.playerColor == PieceColor.black ? 'me' : 'ai',
        moveCount: 0,
        updatedAt: DateTime.now(),
      );
      try {
        final id = await _gameRepository
            .saveGame(firstGame)
            .timeout(const Duration(seconds: 2));
        if (emit.isDone || lifecycle != _aiRequestEpoch) return;
        _gameId = id;
        unawaited(
            _gameRepository.setLastActiveGameId(id).catchError((Object _) {}));
      } catch (error) {
        if (emit.isDone || lifecycle != _aiRequestEpoch) return;
        _gameId = const Uuid().v4();
        debugPrint(
            '[Game] Local save unavailable; continuing in memory: $error');
      }
    }
    if (config.mode == GameMode.puzzle && config.isPuzzleRush) {
      _rushTimer?.cancel();
      _rushTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        add(const GamePuzzleRushTickEvent());
      });
      emit(state.copyWith(
          isPuzzleRush: true, puzzleRushTime: 180, puzzleRushStrikes: 0));
    }

    if (config.mode == GameMode.puzzle &&
        config.puzzle != null &&
        config.puzzle!.moves.isNotEmpty) {
      final firstMove = config.puzzle!.moves[0];
      if (firstMove.isOpponentMove) {
        await Future.delayed(const Duration(milliseconds: 600));
        if (isClosed) return;
        final setupMove =
            parsedPuzzleMoves.isNotEmpty ? parsedPuzzleMoves[0] : null;
        if (setupMove == null) {
          emit(state.copyWith(
            tutorialMessage:
                'Puzzle data issue: unable to parse opening move. Loading next puzzle...',
          ));
          add(const GamePuzzleNextEvent());
          return;
        }
        add(GameMakeMoveEvent(setupMove.from, setupMove.to,
            promotion: setupMove.promotion));
      }
    }

    // NEW: Trigger AI if it's AI's turn to start (e.g. user plays Black)
    if (!state.isGameOver &&
        (config.mode == GameMode.singlePlayer ||
            config.mode == GameMode.practice) &&
        initialState.currentTurn != initialState.playerColor) {
      add(GameAIRequestEvent());
    }
  }

  Future<void> _onResume(GameResumeEvent event, Emitter<GameState> emit) async {
    _resetAnalysis();
    final lifecycle = ++_aiRequestEpoch;
    _engineController.cancelEngine();
    _stopClock();
    GameModel? loaded;
    try {
      loaded = await _gameRepository
          .getSavedGame(event.gameId)
          .timeout(const Duration(seconds: 2));
    } catch (error) {
      if (!emit.isDone)
        emit(state.copyWith(
            engineError: 'Saved game unavailable. Please start a new game.'));
      return;
    }
    final game = loaded;
    if (game == null || emit.isDone || lifecycle != _aiRequestEpoch) return;
    _hasLoggedGameOverMetrics = false;
    _engine = ChessEngine.fromFEN(game.fen);
    _gameId = game.id;
    _gameRepository.setLastActiveGameId(game.id);

    final mode = GameMode.values.firstWhere((m) => m.name == game.mode,
        orElse: () => GameMode.singlePlayer);

    // Puzzle Rush check on resume
    if (mode == GameMode.puzzle) {
      // Usually we don't resume puzzle rush, but if we do, timer should restart
    }

    AIDifficulty difficulty = AIDifficulty.values.firstWhere(
        (d) => d.name == game.aiDifficulty,
        orElse: () => AIDifficulty.intermediate);
    _difficultyLevel = game.aiDifficultyLevel;
    if (mode == GameMode.practice && game.aiDifficulty == null) {
      final user = await _authRepository.getCurrentUser();
      if (emit.isDone || lifecycle != _aiRequestEpoch) return;
      if (user != null) {
        final d = user.stats.practiceDifficulty;
        if (d < 1.0) {
          difficulty = AIDifficulty.basic;
        } else if (d < 2.0) {
          difficulty = AIDifficulty.intermediate;
        } else if (d < 3.0) {
          difficulty = AIDifficulty.advanced;
        } else {
          difficulty = AIDifficulty.impossible;
        }
      }
    }

    _engineController.init(mode, difficulty, difficultyLevel: _difficultyLevel);

    final playerColorStr = game.playerColor == 'white' ||
            (game.playerColor == null && game.whiteUserId == 'me')
        ? PieceColor.white
        : PieceColor.black;

    emit(GameState(
      board: _engine.board,
      currentTurn: _engine.currentTurn,
      status: _engine.status,
      result: _engine.result,
      drawReason: _engine.drawReason,
      playerColor: (mode == GameMode.singlePlayer ||
              mode == GameMode.multiplayer ||
              mode == GameMode.practice)
          ? playerColorStr
          : null,
      mode: mode,
      aiDifficulty: difficulty,
      moveHistory: _engine.moveHistory,
      currentFEN: game.fen,
      // Restore other properties if needed, but these are essential for turn logic
    ));

    // After resume, trigger AI if it's its turn
    if (!state.isGameOver &&
        (mode == GameMode.singlePlayer || mode == GameMode.practice) &&
        _engine.currentTurn != playerColorStr) {
      add(GameAIRequestEvent());
    }
  }

  void _onExit(GameExitEvent event, Emitter<GameState> emit) {
    _resetAnalysis();
    _aiRequestEpoch++;
    _engineController.cancelEngine();
    _stopClock();
    _rushTimer?.cancel();
    if (_guestGame)
      _gameRepository.clearGuestGames();
    else
      _gameRepository.setLastActiveGameId(null);
  }

  void _onPuzzleRushTick(
      GamePuzzleRushTickEvent event, Emitter<GameState> emit) {
    if (state.puzzleRushTime <= 0 ||
        state.puzzleRushStrikes >= 3 ||
        state.isGameOver) {
      _rushTimer?.cancel();
      return;
    }
    final newTime = state.puzzleRushTime - 1;
    if (newTime <= 0) {
      _rushTimer?.cancel();
      emit(state.copyWith(
          puzzleRushTime: 0,
          status: GameStatus.draw,
          result: GameResult.ongoing));
    } else {
      emit(state.copyWith(puzzleRushTime: newTime));
    }
  }

  Future<void> _onExplainMove(
      GameExplainMoveEvent event, Emitter<GameState> emit) async {
    // If no move/fen provided, it's a "Clear" request
    if (event.move == null || event.fen == null) {
      emit(state.copyWith(clearExplanation: true));
      return;
    }

    if (state.isOnline) return;
    if (state.mode == GameMode.singlePlayer || state.mode == GameMode.puzzle) {
      final user = await _authRepository.getCurrentUser();
      if (user != null) {
        final actual = await _authRepository
            .updateXPProgress(userId: user.id, xpDelta: -15, statUpdates: {});
        if (emit.isDone) return;
        emit(state.copyWith(xpGained: state.xpGained + actual));
      }
    }
    emit(state.copyWith(puzzleExplanation: 'Analyzing position... 🧠'));

    try {
      final explanation = await _coachController.explainMove(
        fen: event.fen!,
        move: event.move!,
      );
      emit(state.copyWith(puzzleExplanation: explanation));
    } catch (e) {
      emit(state.copyWith(
          puzzleExplanation:
              'I analyzed this move and it looks solid! It focuses on board control and piece activity. 🧠'));
    }
  }

  void _onSelectPiece(GameSelectPieceEvent event, Emitter<GameState> emit) {
    final sq = event.square;
    if (state.isAIThinking) return;

    // Deselect if clicking same square
    if (state.selectedSquare == sq) {
      emit(state.copyWith(
          clearSelected: true, clearHint: true, clearPendingMove: true));
      return;
    }

    // Premove logic for multiplayer
    bool isPremove = false;
    if (state.isOnline && state.playerColor != null && !state.isPlayerTurn) {
      isPremove = true;
    }

    // In multiplayer, only allow controlling your own pieces or setting premove
    if (state.isOnline && state.playerColor != null) {
      // If no piece selected yet, only allow selecting own color
      if (state.selectedSquare == null) {
        final clickedPiece = _engine.pieceAt(sq);
        if (clickedPiece == null || clickedPiece.color != state.playerColor) {
          emit(state.copyWith(
              clearSelected: true, clearPendingMove: true, clearPreMove: true));
          return;
        }
      }
    }

    // If a piece is already selected, try to make a move (or premove)
    if (state.selectedSquare != null) {
      if (isPremove) {
        final from = state.selectedSquare!;
        emit(state.copyWith(
          preMove: Move(from: from, to: sq),
          clearSelected: true,
        ));
        return;
      }

      final isLegal = state.legalMoves.any((m) => m.to == sq);
      if (isLegal) {
        final from = state.selectedSquare!;
        final piece = _engine.pieceAt(from);

        // Auto-Queen
        if (state.autoQueen && piece?.type == PieceType.pawn) {
          final toRank = sq.rank;
          if ((piece!.color == PieceColor.white && toRank == 7) ||
              (piece.color == PieceColor.black && toRank == 0)) {
            add(GameMakeMoveEvent(from, sq, promotion: PieceType.queen));
            return;
          }
        }

        // Promotion Dialog
        if (piece?.type == PieceType.pawn) {
          final toRank = sq.rank;
          if ((piece!.color == PieceColor.white && toRank == 7) ||
              (piece.color == PieceColor.black && toRank == 0)) {
            emit(state.copyWith(
              showPromotionDialog: true,
              promotionFrom: from,
              promotionTo: sq,
              clearPendingMove: true,
            ));
            return;
          }
        }

        // Move Confirmation
        if (state.confirmMoves) {
          emit(state.copyWith(pendingMove: Move(from: from, to: sq)));
          return;
        }

        add(GameMakeMoveEvent(from, sq));
        return;
      }
    }

    // Select new piece
    final piece = _engine.pieceAt(sq);
    if (!isPremove) {
      if (piece == null || piece.color != _engine.currentTurn) {
        emit(state.copyWith(clearSelected: true, clearPendingMove: true));
        return;
      }
      if (!state.isPlayerTurn) return;
    } else {
      if (piece == null || piece.color != state.playerColor) {
        emit(state.copyWith(clearSelected: true, clearPendingMove: true));
        return;
      }
    }

    final moves = isPremove ? <Move>[] : _engine.legalMovesFrom(sq);
    emit(state.copyWith(
      selectedSquare: sq,
      legalMoves: moves,
      clearHint: true,
      clearPendingMove: true,
    ));
  }

  void _onConfirmMove(GameConfirmMoveEvent event, Emitter<GameState> emit) {
    if (state.pendingMove != null) {
      final move = state.pendingMove!;
      add(GameMakeMoveEvent(move.from, move.to, promotion: move.promotion));
      emit(state.copyWith(clearPendingMove: true));
    }
  }

  Future<void> _onMakeMove(
      GameMakeMoveEvent event, Emitter<GameState> emit) async {
    // A queued tap/computer reply must not change a result already displayed.
    if (state.isGameOver) return;
    final move =
        Move(from: event.from, to: event.to, promotion: event.promotion);

    // Tutorial check — wrong moves show error BUT keep instruction visible
    if (state.mode == GameMode.tutorial && state.tutorial != null) {
      final step = state.tutorial!.steps[state.tutorialStep];
      if (step.expectedMove != null &&
          step.expectedMove!.isNotEmpty &&
          move.toAlgebraic() != step.expectedMove) {
        // Show error for 2 seconds, then restore the original instruction
        final errorMsg = '❌ Not quite! Try again.\n\n${step.text}';
        emit(state.copyWith(
          tutorialMessage: errorMsg,
          clearSelected: true,
        ));
        return;
      }
    }

    // Puzzle check — only validate user moves (not opponent auto-plays)
    if (state.mode == GameMode.puzzle && state.puzzle != null) {
      final moves = state.puzzle!.moves;
      if (state.puzzleStep < 0 || state.puzzleStep >= moves.length) {
        emit(state.copyWith(
          tutorialMessage: 'Puzzle step out of sync. Loading a fresh puzzle...',
        ));
        add(const GamePuzzleNextEvent());
        return;
      }

      final currentMove = moves[state.puzzleStep];

      // Skip validation if this is an auto-played opponent move
      if (!currentMove.isOpponentMove) {
        if (move.toAlgebraic() != currentMove.uciMove &&
            move.toAlgebraic() != currentMove.move) {
          // WRONG MOVE
          Vibration.vibrate(duration: 400);
          int newStrikes = state.puzzleRushStrikes;
          if (state.isPuzzleRush) {
            newStrikes++;
            if (newStrikes >= 3) {
              _rushTimer?.cancel();
              emit(state.copyWith(
                puzzleRushStrikes: newStrikes,
                status: GameStatus.draw,
                tutorialMessage: '❌ 3 Strikes! Puzzle Rush Over.',
              ));
              return;
            }
          }

          emit(state.copyWith(
            puzzleRushStrikes: newStrikes,
            puzzleStreak: 0, // Reset streak on wrong move
            tutorialMessage:
                '❌ Oopsie! That\'s not quite right. Try again little champion! 🤔',
            clearSelected: true,
          ));
          return;
        }
      }

      // CORRECT MOVE (or auto-played opponent move)
      emit(state.copyWith(
        lastCorrectPuzzleMove: move,
        puzzleStreak: currentMove.isOpponentMove
            ? state.puzzleStreak
            : state.puzzleStreak + 1,
      ));
    }

    if (state.isOnline) {
      if (!state.clockRunning ||
          _engine.pieceAt(event.from)?.color != state.playerColor) return;
      MultiplayerService().sendMove({
        'from': event.from.toString(),
        'to': event.to.toString(),
        if (event.promotion != null) 'promotion': event.promotion!.name
      });
      emit(state.copyWith(clearSelected: true, showPromotionDialog: false));
      return;
    }

    // Capture pre-move FEN for coach analysis BEFORE making the move
    final fenBeforeMove = _engine.toFEN();

    final hadActiveHint = state.activeHint != null;
    final success = _engine.makeMove(move);
    if (!success && !(event.from == event.to)) return; // Invalid move
    final appliedMove =
        _engine.moveHistory.isNotEmpty ? _engine.moveHistory.last : move;

    final captured = _collectCaptured();

    // 1. IMPROVEMENT: Emit board state immediately so move is responsive
    emit(state.copyWith(
      board: _engine.board,
      currentTurn: _engine.currentTurn,
      moveHistory: _engine.moveHistory,
      status: _engine.status,
      result: _engine.result,
      drawReason: _engine.drawReason,
      capturedWhite: captured.$1,
      capturedBlack: captured.$2,
      currentFEN: _engine.toFEN(),
      clearSelected: true,
      showPromotionDialog: false,
      promotionFrom: null,
      promotionTo: null,
      hintedIndices: {
        ...state.hintedIndices,
        if (hadActiveHint) _engine.moveHistory.length - 1
      },
      clearActiveHint: true,
      isAIThinking: false, // Disappear JUST as the move is made
      lastMoveTimestamp: DateTime.now(),
      pendingMove: null, // Clear any pending move UI
      clearHint: true,
      clearCoachMove: true,
      clearCoachMessage: true,
      clearCoachFeedback: true,
      showMiniLesson: false,
    ));

    // Update Evaluation asynchronously to not block the UI
    final isPracticeOrSingle = state.mode == GameMode.singlePlayer ||
        state.mode == GameMode.practice ||
        state.mode == GameMode.twoPlayer;

    if (!state.isGameOver && isPracticeOrSingle) {
      final fenSnapshot = _engine.toFEN();
      final evalEpoch = _aiRequestEpoch;
      final currTurn = _engine.currentTurn;
      AIEngine.evaluatePosition(ChessEngine.fromFEN(fenSnapshot)).then((score) {
        if (!isClosed &&
            evalEpoch == _aiRequestEpoch &&
            state.currentFEN == fenSnapshot) {
          final absScore = currTurn == PieceColor.white ? score : -score;
          add(GameUpdateEvalEvent(absScore / 100.0));
        }
      }).catchError((_) {});
    }

    // Sound logic
    final theme = state.boardTheme ?? 'default';
    if (_engine.status == GameStatus.checkmate ||
        _engine.status == GameStatus.draw) {
      _stopClock();
      AudioService().playSound('game-end', theme);
    } else if (_engine.status == GameStatus.check) {
      AudioService().playSound('check', theme);
    } else if (move.promotion != null) {
      AudioService().playSound('promote', theme);
    } else if (move.isCastle == true) {
      // We might not have isCastle property natively here but we can check if it's capture
      // Actually let's assume move has no isCastle
      AudioService().playSound(
          (captured.$1.length + captured.$2.length) >
                  (state.capturedWhite.length + state.capturedBlack.length)
              ? 'capture'
              : 'move-self',
          theme);
    } else {
      AudioService().playSound(
          (captured.$1.length + captured.$2.length) >
                  (state.capturedWhite.length + state.capturedBlack.length)
              ? 'capture'
              : 'move-self',
          theme);
    }

    // Apply increment to the player who just moved
    if (state.incrementMs > 0 && state.whiteTimeMs > 0) {
      final justMoved = state
          .currentTurn; // currentTurn already flipped, so the OTHER color just moved
      final movedColor =
          justMoved == PieceColor.white ? PieceColor.black : PieceColor.white;
      if (movedColor == PieceColor.white) {
        emit(
            state.copyWith(whiteTimeMs: state.whiteTimeMs + state.incrementMs));
      } else {
        emit(
            state.copyWith(blackTimeMs: state.blackTimeMs + state.incrementMs));
      }
    }

    // 2. AI COACH MOVE ANALYSIS
    // Only analyze if:
    // a) It's a User Move (not Computer move)
    // b) Mode is Practice/SinglePlayer
    // c) Mode is Multiplayer/2-Player AND enabled in settings

    final justMovedColor = state.currentTurn == PieceColor.white
        ? PieceColor.black
        : PieceColor.white;
    final isHumanMove =
        (state.playerColor == null) || (justMovedColor == state.playerColor);

    if (isHumanMove && _playerTurnStartTime != null) {
      _lastPlayerThinkTimeMs =
          DateTime.now().difference(_playerTurnStartTime!).inMilliseconds;
      _playerTurnStartTime = null;
    } else {
      _lastPlayerThinkTimeMs = null;
    }

    bool shouldAnalyze = state.coachesMoveBy(justMovedColor);
    if (state.isOnline || state.mode == GameMode.twoPlayer) {
      shouldAnalyze = state.coachesMoveBy(justMovedColor) &&
          state.coachSettings.enableMultiplayerCoaching;
    } else if (state.mode == GameMode.singlePlayer ||
        state.mode == GameMode.practice) {
      shouldAnalyze = isHumanMove;
    } else {
      shouldAnalyze = false;
    }

    // Tutorial Progress — show success, then advance to next step
    if (state.mode == GameMode.tutorial && state.tutorial != null) {
      final currentStep = state.tutorial!.steps[state.tutorialStep];
      final nextIdx = state.tutorialStep + 1;
      final isLastStep = nextIdx >= state.tutorial!.steps.length;

      // Show the success message for this step
      if (currentStep.successMessage != null) {
        emit(state.copyWith(tutorialMessage: currentStep.successMessage));
        // Brief delay so user can read the success before advancing
        await Future.delayed(const Duration(milliseconds: 1800));
        if (isClosed) return;
      }

      if (isLastStep || currentStep.isCompletion) {
        // Tutorial complete!
        emit(state.copyWith(
          tutorialMessage:
              '🎓 Lesson Complete! ${currentStep.successMessage ?? "Well done!"}',
          status: GameStatus.draw, // Mark as finished
        ));
        achievements.evaluateSpecialActions('tutorial');
      } else {
        final nextStep = state.tutorial!.steps[nextIdx];
        if (nextStep.isCompletion) {
          // Next step is completion (info-only, no move needed) — show it and finish
          emit(state.copyWith(
            tutorialStep: nextIdx,
            tutorialMessage: nextStep.text,
            status: GameStatus.draw, // Mark as finished
          ));
          achievements.evaluateSpecialActions('tutorial');
        } else {
          await _autoAdvanceTutorialBoardForStep(nextStep, emit);
          // Advance to the next interactive step
          emit(state.copyWith(
            tutorialStep: nextIdx,
            tutorialMessage: nextStep.text,
          ));
        }
      }
    }

    // Puzzle Progress
    if (state.mode == GameMode.puzzle && state.puzzle != null) {
      final puzzleMoves = state.puzzle!.moves;
      if (state.puzzleStep < 0 || state.puzzleStep >= puzzleMoves.length) {
        emit(state.copyWith(
          tutorialMessage: 'Puzzle progression error. Loading next puzzle...',
        ));
        add(const GamePuzzleNextEvent());
        return;
      }

      final isLastMove = state.puzzleStep == puzzleMoves.length - 1;

      if (isLastMove) {
        // Puzzle solved! Award 50 XP
        emit(state.copyWith(
          showPuzzleCelebration: true,
          status: GameStatus.checkmate,
          tutorialMessage: '🌟 WOW! You solved it like a real grandmaster! 🧠✨',
          totalPuzzleXP: state.totalPuzzleXP + 50,
          xpGained: state.xpGained + 50,
        ));

        // SYNC XP + adaptive puzzle rating TO SERVER
        final user = await _authRepository.getCurrentUser();
        if (user != null) {
          // Increase puzzle rating on success (adaptive difficulty)
          final puzzleRating = user.stats.puzzleRating;
          final diff = (state.puzzle!.rating ?? 1200) - puzzleRating;
          final ratingGain = (diff > 0 ? 30 : 15).clamp(5, 50);
          final newPuzzleRating = puzzleRating + ratingGain;

          await _authRepository.updateXPProgress(
            userId: user.id,
            xpDelta: 50,
            eventId: 'puzzle:$_gameId:${state.puzzle?.id}:solved',
            statUpdates: {
              'puzzles_solved': 1,
              'puzzle_rating': newPuzzleRating,
            },
          );
        }

        await _missionService.updateProgress('puzzle_solver');

        // In Puzzle Rush, automatically go to the next puzzle
        if (state.isPuzzleRush) {
          await Future.delayed(const Duration(milliseconds: 1500));
          if (isClosed || state.puzzleRushTime <= 0 || !state.isPuzzleRush) {
            return;
          }

          final userForRating = await _authRepository.getCurrentUser();
          final rating = userForRating?.stats.puzzleRating ?? 1200;
          final nextPuzzle = await _puzzleRepository.getAdaptivePuzzle(rating);
          add(GameStartEvent(GameConfig(
            mode: GameMode.puzzle,
            playerColor: nextPuzzle.playerColor ?? 'white',
            puzzle: nextPuzzle,
            isPuzzleRush: true,
          )));
        }
      } else {
        final nextIdx = state.puzzleStep + 1;
        if (nextIdx < 0 || nextIdx >= puzzleMoves.length) {
          emit(state.copyWith(
              tutorialMessage: 'Puzzle complete! Loading next challenge...'));
          add(const GamePuzzleNextEvent());
          return;
        }

        final nextMove = puzzleMoves[nextIdx];

        emit(state.copyWith(
          puzzleStep: nextIdx,
          tutorialMessage: nextMove.dialog,
        ));

        // AUTO-PLAY opponent moves after a brief delay
        if (nextMove.isOpponentMove) {
          await Future.delayed(const Duration(milliseconds: 800));
          if (isClosed || state.isGameOver) return;

          final parsed = (nextIdx < state.parsedPuzzleMoves.length)
              ? state.parsedPuzzleMoves[nextIdx]
              : null;
          if (parsed == null) {
            emit(state.copyWith(
              tutorialMessage:
                  'Could not parse opponent puzzle move. Loading next puzzle...',
            ));
            add(const GamePuzzleNextEvent());
            return;
          }
          add(GameMakeMoveEvent(parsed.from, parsed.to,
              promotion: parsed.promotion));
        }
      }
    }

    // Vibrate on check
    if (_engine.status == GameStatus.check) {
      Vibration.vibrate(duration: 200);
    }

    final shouldDelayAIForAnalysis = shouldAnalyze &&
        !state.isGameOver &&
        (state.mode == GameMode.singlePlayer ||
            state.mode == GameMode.practice) &&
        _engine.currentTurn != state.playerColor;

    // Trigger AI immediately only when we don't need to analyze the human
    // move first (so a blunder popup appears immediately before AI replies).
    if (!shouldDelayAIForAnalysis &&
        !state.isGameOver &&
        (state.mode == GameMode.singlePlayer ||
            state.mode == GameMode.practice) &&
        _engine.currentTurn != state.playerColor) {
      add(GameAIRequestEvent());
    }

    // Auto-save & Post-Game Analysis
    if (_gameId != null) {
      if (state.isGameOver) {
        _gameRepository.setLastActiveGameId(null);

        final isLearningCompletion =
            state.mode == GameMode.tutorial || state.mode == GameMode.puzzle;

        final game = GameModel(
          id: _gameId ?? '',
          fen: state.currentFEN,
          pgn: _engine.toPGN(),
          mode: state.mode.name,
          aiDifficulty: state.aiDifficulty?.name,
          aiDifficultyLevel: _difficultyLevel,
          status: state.status.name,
          result: state.result.name,
          moveCount: state.moveHistory.length,
          playerColor:
              state.playerColor == PieceColor.black ? 'black' : 'white',
          updatedAt: DateTime.now(),
        );
        _gameRepository.completeGame(game);

        // Save the finished position and settle XP independently of review.
        if (!isLearningCompletion)
          add(const GameFinalizePostGameAnalysisEvent());
        final epoch = _analysisEpoch;
        // Scale Practice Difficulty
        if (state.mode == GameMode.practice) {
          final user = await _authRepository.getCurrentUser();
          if (epoch != _analysisEpoch || emit.isDone) return;
          if (user != null) {
            double currentD = user.stats.practiceDifficulty;
            final isWin = (state.result == GameResult.whiteWins &&
                    state.playerColor == PieceColor.white) ||
                (state.result == GameResult.blackWins &&
                    state.playerColor == PieceColor.black);

            if (isWin) {
              currentD += 0.5;
            } else if (state.result != GameResult.draw &&
                state.result != GameResult.ongoing) {
              currentD = math.max(1.0, currentD - 0.5);
            }
            await _authRepository.updatePracticeDifficulty(user.id, currentD);
          }
        }
      } else {
        add(GameSaveEvent());
      }
    }

    // After everything, check if we have a pending preMove and it's now our turn
    if (!state.isGameOver &&
        state.preMove != null &&
        _engine.currentTurn == state.playerColor) {
      final pre = state.preMove!;
      emit(state.copyWith(clearPreMove: true)); // Clear it to avoid looping

      final legals = _engine.legalMovesFrom(pre.from);
      final legit = legals.where((m) => m.to == pre.to).firstOrNull;
      if (legit != null) {
        add(GameMakeMoveEvent(legit.from, legit.to,
            promotion:
                legit.promotion ?? (state.autoQueen ? PieceType.queen : null)));
      }
    }

    // The reply, save and premove are already scheduled independently.
    if (!shouldAnalyze || state.isGameOver) return;
    final epoch = _analysisEpoch;
    final moveNumber = state.moveHistory.length;
    final analyzedPosition = state.currentFEN;
    final (adaptiveMoveAccuracy, adaptiveCentipawnLoss) =
        await _analyzeCompletedMove(appliedMove, fenBeforeMove, emit);

    if (shouldDelayAIForAnalysis &&
        !emit.isDone &&
        epoch == _analysisEpoch &&
        !state.isGameOver &&
        !state.showMiniLesson &&
        _engine.currentTurn != state.playerColor) {
      add(GameAIRequestEvent());
    }

    if (emit.isDone ||
        epoch != _analysisEpoch ||
        state.isGameOver ||
        state.moveHistory.length > moveNumber + 1) return;

    // DYNAMIC PERSONALITY ADAPTATION (ONLY FOR DYNAMIC AI MODE)
    final isDynamicAI = state.aiDifficulty == AIDifficulty.aiMode;
    if (isDynamicAI) {
      try {
        final masteryService = MasteryService();
        final previousPersonality = state.activePersonality;
        final profile = await masteryService
            .recordPlayerMove(
              move: appliedMove,
              engineAfterMove: ChessEngine.fromFEN(analyzedPosition),
              playerColor: state.playerColor ?? justMovedColor,
              moveNumber: moveNumber,
              moveAccuracy: adaptiveMoveAccuracy ?? state.accuracy,
              centipawnLoss: adaptiveCentipawnLoss,
            )
            .timeout(const Duration(seconds: 2));
        if (emit.isDone ||
            epoch != _analysisEpoch ||
            state.isGameOver ||
            state.moveHistory.length > moveNumber + 1) return;

        final personalityChanged =
            previousPersonality != profile.counterPersonality;
        final showPeriodicShift = !state.coachSettings.enableRealTimeCoaching &&
            (masteryService.sessionMoveCount <= 2 ||
                masteryService.sessionMoveCount % 4 == 0);

        if (personalityChanged || showPeriodicShift) {
          emit(state.copyWith(
            activePersonality: profile.counterPersonality,
            aiMessage: profile.adaptationMessage,
          ));
        } else if (state.activePersonality != profile.counterPersonality) {
          emit(state.copyWith(activePersonality: profile.counterPersonality));
        }
      } catch (e) {
        debugPrint('[Dynamic Personality Adaptation Error] $e');
      }
    }
  }

  Future<void> _onUndo(GameUndoEvent event, Emitter<GameState> emit) async {
    if (!state.canUndo) return;
    if (state.isOnline) {
      if (!event.fromOpponent && state.canMpUndo)
        MultiplayerService().sendUndo();
      return;
    }
    if (state.mode == GameMode.twoPlayer) {
      _analysisEpoch++;
      _engine.undoMove();
      final captured = _collectCaptured();
      final trimmedAnalysis =
          Map<int, CoachFeedback>.from(state.moveAnalysisByIndex)
            ..removeWhere((k, _) => k >= _engine.moveHistory.length);

      emit(state.copyWith(
        board: _engine.board,
        currentTurn: _engine.currentTurn,
        moveHistory: _engine.moveHistory,
        moveAnalysisByIndex: trimmedAnalysis,
        status: _engine.status,
        result: _engine.result,
        currentFEN: _engine.toFEN(),
        capturedWhite: captured.$1,
        capturedBlack: captured.$2,
        clearSelected: true,
        isAIThinking: false,
        lastMoveTimestamp: DateTime.now(),
      ));
      achievements.evaluateSpecialActions('undo');
      return;
    }

    _analysisEpoch++;
    final undoEpoch = ++_aiRequestEpoch;
    _engineController.cancelEngine();
    final undoCount = _engine.currentTurn == state.playerColor ? 2 : 1;
    emit(state.copyWith(
        isAIThinking: false,
        clearCoachFeedback: true,
        clearCoachMessage: true,
        clearEngineError: true));
    // Get the square of the last move to show the penalty bubble there
    final lastMove = _engine.moveHistory.last;
    final penaltySquare = lastMove.to;

    if (state.mode == GameMode.singlePlayer) {
      // Cost 25 XP for single player modes
      final newXpDelta = state.xpGained - 25;
      emit(state.copyWith(
        xpGained: newXpDelta,
        tutorialMessage: "⏪ Take back applied! (-25 XP)",
        lastUndoPenaltySquare: penaltySquare,
      ));

      // Sync XP reduction
      final user = await _authRepository.getCurrentUser();
      if (emit.isDone || undoEpoch != _aiRequestEpoch) return;
      if (user != null) {
        final actualCharge = await _authRepository.updateXPProgress(
          userId: user.id,
          xpDelta: -25,
          statUpdates: {},
        );
        if (!emit.isDone)
          emit(state.copyWith(xpGained: state.xpGained - (-25) + actualCharge));
      }
    } else {
      // Practice Mode: Free undo
      emit(state.copyWith(
        tutorialMessage: "⏪ Take back applied!",
      ));
    }

    if (emit.isDone || undoEpoch != _aiRequestEpoch) return;
    for (int i = 0; i < undoCount; i++) {
      if (_engine.moveHistory.isNotEmpty) _engine.undoMove();
    }

    final captured = _collectCaptured();
    final trimmedAnalysis =
        Map<int, CoachFeedback>.from(state.moveAnalysisByIndex)
          ..removeWhere((k, _) => k >= _engine.moveHistory.length);
    emit(state.copyWith(
      board: _engine.board,
      currentTurn: _engine.currentTurn,
      moveHistory: _engine.moveHistory,
      moveAnalysisByIndex: trimmedAnalysis,
      status: _engine.status,
      result: _engine.result,
      capturedWhite: captured.$1,
      capturedBlack: captured.$2,
      currentFEN: _engine.toFEN(),
      clearSelected: true,
      clearCoachMove: true,
    ));
    _playerTurnStartTime = DateTime.now();

    // Reset the penalty square after a brief delay so the bubble can animate
    await Future.delayed(const Duration(seconds: 2));
    if (!emit.isDone && undoEpoch == _aiRequestEpoch) {
      emit(state.copyWith(clearUndoPenalty: true));
    }

    achievements.evaluateSpecialActions('undo');
  }

  void _onResign(GameResignEvent event, Emitter<GameState> emit) {
    if (state.isOnline) {
      MultiplayerService().resign();
      return;
    }
    _stopClock();
    // Explicitly cancel any in-flight AI result and release engine work.
    _aiRequestEpoch++;
    _engineController.cancelEngine();
    emit(state.copyWith(
      result: (state.playerColor ?? state.currentTurn) == PieceColor.white
          ? GameResult.blackWins
          : GameResult.whiteWins,
      status: GameStatus.checkmate,
      isAIThinking: false,
      gameReason: 'resignation',
    ));
    add(const GameFinalizePostGameAnalysisEvent());
  }

  void _onDrawOffer(GameDrawOfferEvent event, Emitter<GameState> emit) {
    emit(state.copyWith(drawOfferFrom: DrawReason.agreement));
  }

  void _onDrawAccept(GameDrawAcceptEvent event, Emitter<GameState> emit) {
    _aiRequestEpoch++;
    _engineController.cancelEngine();
    emit(state.copyWith(
      result: GameResult.draw,
      status: GameStatus.draw,
      drawReason: DrawReason.agreement,
      isAIThinking: false,
      clearDrawOffer: true,
    ));
    _stopClock();
    add(const GameFinalizePostGameAnalysisEvent());
  }

  void _onDrawDecline(GameDrawDeclineEvent event, Emitter<GameState> emit) {
    emit(state.copyWith(clearDrawOffer: true));
  }

  Future<void> _onSave(GameSaveEvent event, Emitter<GameState> emit) async {
    final lifecycle = _aiRequestEpoch, id = _gameId;
    try {
      final game = GameModel(
        id: _gameId ?? '',
        fen: state.currentFEN,
        pgn: _engine.toPGN(),
        mode: state.mode.name,
        aiDifficulty: state.aiDifficulty?.name,
        aiDifficultyLevel: _difficultyLevel,
        status: state.status.name,
        result: state.result.name,
        whiteUserId: state.playerColor == PieceColor.white ? 'me' : 'ai',
        blackUserId: state.playerColor == PieceColor.black ? 'me' : 'ai',
        moveCount: state.moveHistory.length,
        updatedAt: DateTime.now(),
      );
      final saved = await _gameRepository
          .saveGame(game)
          .timeout(const Duration(seconds: 2));
      if (!emit.isDone && lifecycle == _aiRequestEpoch && id == _gameId)
        _gameId = saved;
    } catch (_) {}
  }

  Future<(double?, int?)> _analyzeCompletedMove(
      Move move, String fenBeforeMove, Emitter<GameState> emit) async {
    final epoch = _analysisEpoch;
    final moveIndex = state.moveHistory.length - 1;
    final engineAfter = ChessEngine.fromFEN(state.currentFEN);
    double? adaptiveMoveAccuracy;
    int? adaptiveCentipawnLoss;

    if (state.coachSettings.enableRealTimeCoaching && !state.isGameOver) {
      try {
        // Use pre-move FEN captured before engine.makeMove()
        final engineBefore = ChessEngine.fromFEN(fenBeforeMove);

        final feedback = await _coachController
            .evaluateMove(
              engineBeforeMove: engineBefore,
              playedMove: move,
              engineAfterMove: engineAfter,
            )
            .timeout(const Duration(seconds: 2));

        if (emit.isDone ||
            epoch != _analysisEpoch ||
            state.isGameOver ||
            moveIndex < 0 ||
            moveIndex >= state.moveHistory.length ||
            state.moveHistory[moveIndex].toAlgebraic() != move.toAlgebraic() ||
            !state.coachSettings.enableRealTimeCoaching) return (null, null);

        adaptiveMoveAccuracy = feedback.accuracyPercent;
        adaptiveCentipawnLoss = feedback.centipawnLoss;
        final updatedAnalysisMap = {
          ...state.moveAnalysisByIndex,
          moveIndex: feedback
        };
        if (moveIndex != state.moveHistory.length - 1 ||
            state.activeHint != null) {
          // A later position may have its own feedback or hint.
          emit(state.copyWith(moveAnalysisByIndex: updatedAnalysisMap));
          return (adaptiveMoveAccuracy, adaptiveCentipawnLoss);
        }

        // Highlight best move if user made a mistake
        Move? coachMove;
        if (feedback.isNegative && feedback.bestMoveAlgebraic != null) {
          try {
            coachMove = Move.fromAlgebraic(feedback.bestMoveAlgebraic!);
          } catch (_) {}
        }

        // Generate personality-flavored reaction if feedback has no message
        final personality = state.activePersonality ?? AIPersonality.aggressive;
        final classKey = switch (feedback.classification) {
          MoveClassification.brilliant => 'brilliant',
          MoveClassification.best => 'best',
          MoveClassification.good => 'good',
          MoveClassification.needsImprovement => 'mistake',
          MoveClassification.mistake => 'mistake',
          MoveClassification.blunder => 'blunder',
        };
        final isDynamicAI = state.aiDifficulty == AIDifficulty.aiMode;
        final reactionMsg = feedback.message.isNotEmpty
            ? feedback.message
            : (isDynamicAI
                ? personality.getMoveReaction(classKey,
                    username: _playerUsername)
                : personality.getMoveReaction(classKey));

        emit(state.copyWith(
          coachFeedback: feedback,
          aiMessage: reactionMsg, // Personality-driven reaction
          showMiniLesson: (!state.isOnline) &&
              (feedback.classification == MoveClassification.blunder),
          moveAnalysisByIndex: updatedAnalysisMap,
          coachMove: coachMove,
          clearActiveHint: true,
        ));

        // Dynamic duration based on text length (base 4s + 65ms per character)
        // Max duration is 20s for Practice Mode and 10s for other modes.
        final totalTextLength =
            reactionMsg.length + (feedback.explanation?.length ?? 0);
        final baseDurationMs = 4000;
        final perCharMs = 65;
        final maxDurationMs = state.mode == GameMode.practice ? 20000 : 10000;

        final dynamicDuration = (baseDurationMs + (totalTextLength * perCharMs))
            .clamp(baseDurationMs, maxDurationMs);

        final clearDelay = Duration(milliseconds: dynamicDuration);
        Future.delayed(clearDelay).then((_) {
          if (!isClosed && state.coachFeedback == feedback) {
            add(GameUpdatePersonalityEvent(
              personality: state.activePersonality ?? AIPersonality.aggressive,
              message: '',
            ));
            add(GameDismissCoachFeedbackEvent());
          }
        });
      } catch (e) {
        debugPrint('[Coach Analysis Error] $e');
      }
    }

    return (adaptiveMoveAccuracy, adaptiveCentipawnLoss);
  }

  Future<void> _onRequestHint(
      GameRequestHintEvent event, Emitter<GameState> emit) async {
    if (state.isOnline) return;
    // Puzzle Hint Logic — costs flat 10 XP (puzzle hint is from predefined data)
    if (state.mode == GameMode.puzzle && state.puzzle != null) {
      final moves = state.puzzle!.moves;
      if (state.puzzleStep < 0 || state.puzzleStep >= moves.length) {
        emit(state.copyWith(
          tutorialMessage: 'Hint unavailable: puzzle step is invalid.',
        ));
        return;
      }

      final currentMove = moves[state.puzzleStep];
      if (currentMove.isOpponentMove) return;

      final newXp = state.xpGained - 10;
      emit(state.copyWith(
        tutorialMessage: "💡 Psst! Here's a little hint: ${currentMove.hint}",
        isPuzzleHintUsed: true,
        xpGained: newXp,
      ));

      final user = await _authRepository.getCurrentUser();
      if (user != null) {
        final actualCharge = await _authRepository.updateXPProgress(
          userId: user.id,
          xpDelta: -10,
          statUpdates: {},
        );
        if (!emit.isDone)
          emit(state.copyWith(xpGained: state.xpGained - (-10) + actualCharge));
      }
      return;
    }

    final isLocalMode = state.mode == GameMode.practice ||
        state.mode == GameMode.twoPlayer ||
        state.mode == GameMode.tutorial;
    final isLearningMode = state.mode == GameMode.practice ||
        state.mode == GameMode.tutorial ||
        state.mode == GameMode.puzzle;
    if (state.isGameOver ||
        (state.activeHint == null && !isLocalMode && state.hintsRemaining <= 0))
      return;
    // Allow hints in local modes regardless of 'player side'
    if (!isLocalMode && !state.isPlayerTurn) return;

    // ── UPGRADE: If hint already showing, bump to next level ─────────────────
    if (state.activeHint != null) {
      final hint = state.activeHint!;
      if (!hint.canUpgrade) {
        return; // Already at level 3, nothing more to reveal
      }

      final nextLevel = hint.currentLevel + 1;
      final xpCost = isLearningMode ? 0 : hint.nextLevelXpCost;

      // Deduct XP for this upgrade (free in practice mode)
      final newXp = state.xpGained - xpCost;
      final upgradedHint = hint.copyWith(currentLevel: nextLevel);

      // At level 3, highlight the actual move on the board
      Move? hintMove;
      if (nextLevel >= 3) {
        hintMove = Move.fromAlgebraic(upgradedHint.bestMoveAlgebraic);
      }

      emit(state.copyWith(
        activeHint: upgradedHint,
        hintMove: hintMove,
        xpGained: newXp,
      ));

      // Sync XP deduction to server
      if (!isLearningMode && xpCost > 0) {
        final user = await _authRepository.getCurrentUser();
        if (user != null) {
          final actualCharge = await _authRepository.updateXPProgress(
            userId: user.id,
            xpDelta: -xpCost,
            statUpdates: {},
          );
          if (!emit.isDone)
            emit(state.copyWith(
                xpGained: state.xpGained - (-xpCost) + actualCharge));
        }
      }
      return;
    }

    // ── INITIAL HINT REQUEST (Level 1 — costs 5 XP) ────────────────────────
    if (_hintLoading) return;
    _hintLoading = true;
    final hintEpoch = _analysisEpoch;
    final hintPosition = state.currentFEN;
    HintResult? hintResult;
    try {
      hintResult =
          await _coachController.getHint(ChessEngine.fromFEN(hintPosition));
    } finally {
      _hintLoading = false;
    }
    if (emit.isDone ||
        hintEpoch != _analysisEpoch ||
        state.isGameOver ||
        state.currentFEN != hintPosition) return;

    if (hintResult != null) {
      if (isLearningMode) hintResult = hintResult.copyWith(currentLevel: 3);
      final xpCost = isLearningMode ? 0 : hintResult.xpCostLevel1;
      Move? hintMove;
      try {
        if (hintResult.currentLevel >= 3)
          hintMove = Move.fromAlgebraic(hintResult.bestMoveAlgebraic);
      } catch (_) {}

      emit(state.copyWith(
        activeHint: hintResult,
        hintMove: hintMove,
        hintsUsed: state.hintsUsed + 1,
        xpGained: state.xpGained - xpCost,
      ));

      // Sync XP to server
      if (!isLearningMode && xpCost > 0) {
        final user = await _authRepository.getCurrentUser();
        if (user != null) {
          final actualCharge = await _authRepository.updateXPProgress(
            userId: user.id,
            xpDelta: -xpCost,
            statUpdates: {},
          );
          if (!emit.isDone)
            emit(state.copyWith(
                xpGained: state.xpGained - (-xpCost) + actualCharge));
        }
      }
    }
  }

  void _onDismissMiniLesson(
      GameDismissMiniLessonEvent event, Emitter<GameState> emit) {
    emit(state.copyWith(showMiniLesson: false));
    if (!state.isGameOver &&
        state.hasComputerOpponent &&
        state.currentTurn != state.playerColor &&
        !state.isAIThinking) {
      add(GameAIRequestEvent());
    }
  }

  /// Give up puzzle — reveal solution with child-friendly message
  Future<void> _onPuzzleGiveUp(
      GamePuzzleGiveUpEvent event, Emitter<GameState> emit) async {
    if (state.mode != GameMode.puzzle || state.puzzle == null) return;
    if (state.isGameOver) return;

    // Build the solution explanation
    final puzzle = state.puzzle!;
    if (state.puzzleStep < 0 || state.puzzleStep > puzzle.moves.length) {
      emit(state.copyWith(
        status: GameStatus.draw,
        tutorialMessage:
            'This puzzle data is out of sync. Loading another puzzle now...',
        showPuzzleCelebration: false,
        puzzleGaveUp: true,
      ));
      add(const GamePuzzleNextEvent());
      return;
    }

    final remainingMoves = puzzle.moves
        .sublist(state.puzzleStep)
        .where((m) => !m.isOpponentMove)
        .toList();

    // Generate child-friendly give-up messages
    final giveUpMessages = [
      "Aww, don't worry! 🤗 Even grandmasters get stuck sometimes!",
      "Hey, that's okay! 🌈 Let me show you the secret moves!",
      "No worries champ! 🦁 This was a tricky one! Let's learn together!",
      "Oopsie daisy! 🌻 But guess what? Now you'll know this trick forever!",
      "It's okay to ask for help! 🎈 Smart players learn from solutions!",
    ];
    final randomMsg =
        giveUpMessages[DateTime.now().millisecond % giveUpMessages.length];

    // Build solution text
    final solutionSteps = <String>[];
    for (int i = 0; i < remainingMoves.length; i++) {
      solutionSteps.add('${i + 1}. ${remainingMoves[i].uciMove}');
    }

    final solutionText = solutionSteps.join(' → ');

    // Child-friendly explanation of the solution
    final explanations = [
      "If you had just played $solutionText... it was sooo simple! 😄",
      "See? The trick was $solutionText! Easy peasy lemon squeezy! 🍋",
      "All you needed was $solutionText! Now you know the magic trick! ✨",
      "The answer was $solutionText! Next time you'll spot it right away! 🔍",
      "Just $solutionText and BOOM! 💥 You would've won! Remember this pattern!",
    ];
    final explanation =
        explanations[DateTime.now().millisecond % explanations.length];

    emit(state.copyWith(
      status: GameStatus.draw,
      tutorialMessage: '$randomMsg\n\n🧩 Solution: $explanation',
      showPuzzleCelebration: false,
      puzzleGaveUp: true,
    ));

    // Decrease puzzle rating on failure (adaptive difficulty)
    final user = await _authRepository.getCurrentUser();
    if (user != null) {
      final puzzleRating = user.stats.puzzleRating;
      final diff = puzzleRating - (puzzle.rating ?? 1200);
      final ratingLoss = (diff > 0 ? 25 : 10).clamp(5, 40);
      final newPuzzleRating = (puzzleRating - ratingLoss).clamp(400, 3000);

      await _authRepository.updateXPProgress(
        userId: user.id,
        xpDelta: 0,
        statUpdates: {
          'puzzle_rating': newPuzzleRating,
        },
      );
    }
  }

  /// Load next adaptive puzzle
  Future<void> _onPuzzleNext(
      GamePuzzleNextEvent event, Emitter<GameState> emit) async {
    final user = await _authRepository.getCurrentUser();
    final rating = user?.stats.puzzleRating ?? 1200;
    final nextPuzzle = await _puzzleRepository.getAdaptivePuzzle(rating);

    add(GameStartEvent(GameConfig(
      mode: GameMode.puzzle,
      playerColor: nextPuzzle.playerColor ?? 'white',
      puzzle: nextPuzzle,
    )));
  }

  @override
  Future<void> close() {
    _resetAnalysis();
    _aiRequestEpoch++;
    _gameRepository.clearGuestGames();
    _engineController.dispose();
    _coachController.dispose();
    _clockTimer?.cancel();
    _rushTimer?.cancel();
    return super.close();
  }

  void _startClock() {
    _clockTimer?.cancel();
    _lastClockTickTime = DateTime.now();
    _clockTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!isClosed) add(GameClockTickEvent());
    });
  }

  void _stopClock() {
    _clockTimer?.cancel();
    _clockTimer = null;
  }

  void _onClockTick(GameClockTickEvent event, Emitter<GameState> emit) {
    if (state.isOnline || state.isGameOver || !state.clockRunning) return;
    if (state.whiteTimeMs <= 0 && state.blackTimeMs <= 0) return;

    final now = DateTime.now();
    final elapsedMs =
        now.difference(_lastClockTickTime ?? now).inMilliseconds.toDouble();
    _lastClockTickTime = now;

    double white = state.whiteTimeMs;
    double black = state.blackTimeMs;

    if (state.currentTurn == PieceColor.white) {
      white = (white - elapsedMs).clamp(0, double.infinity);
    } else {
      black = (black - elapsedMs).clamp(0, double.infinity);
    }

    // Check for timeout
    if (white <= 0) {
      _aiRequestEpoch++;
      _engineController.cancelEngine();
      _stopClock();
      emit(state.copyWith(
        whiteTimeMs: 0,
        blackTimeMs: black,
        clockRunning: false,
        status: _engine.canPossiblyMate(PieceColor.black)
            ? GameStatus.checkmate
            : GameStatus.draw,
        result: _engine.canPossiblyMate(PieceColor.black)
            ? GameResult.blackWins
            : GameResult.draw,
        gameReason: 'timeout',
        isAIThinking: false,
      ));
      add(const GameFinalizePostGameAnalysisEvent());
      return;
    }
    if (black <= 0) {
      _aiRequestEpoch++;
      _engineController.cancelEngine();
      _stopClock();
      emit(state.copyWith(
        whiteTimeMs: white,
        blackTimeMs: 0,
        clockRunning: false,
        status: _engine.canPossiblyMate(PieceColor.white)
            ? GameStatus.checkmate
            : GameStatus.draw,
        result: _engine.canPossiblyMate(PieceColor.white)
            ? GameResult.whiteWins
            : GameResult.draw,
        gameReason: 'timeout',
        isAIThinking: false,
      ));
      add(const GameFinalizePostGameAnalysisEvent());
      return;
    }

    emit(state.copyWith(
        whiteTimeMs: white, blackTimeMs: black, clockRunning: true));
  }

  void _onPromotionRequired(
      GamePromotionRequiredEvent event, Emitter<GameState> emit) {
    emit(state.copyWith(
      showPromotionDialog: true,
      promotionFrom: event.from,
      promotionTo: event.to,
    ));
  }

  (List<ChessPiece>, List<ChessPiece>) _collectCaptured() {
    final capturedWhite = <ChessPiece>[];
    final capturedBlack = <ChessPiece>[];

    for (final move in _engine.moveHistory) {
      if (move.capturedPiece != null) {
        if (move.capturedPiece!.color == PieceColor.white) {
          capturedWhite.add(move.capturedPiece!);
        } else {
          capturedBlack.add(move.capturedPiece!);
        }
      }
    }
    return (capturedWhite, capturedBlack);
  }

  void _onUpdateEval(GameUpdateEvalEvent event, Emitter<GameState> emit) {
    final updatedHistory = [...state.evalHistory, event.evalScore];
    emit(state.copyWith(
        evalScore: event.evalScore, evalHistory: updatedHistory));
  }

  /// Retry the same computer turn without reloading or resetting the game.
  void _onRetryAI(GameRetryAIEvent event, Emitter<GameState> emit) {
    if (state.engineError == null || !state.isComputerTurn) return;
    // Restart the failed engine, retaining this game's board, history and clock.
    // Clearing the error also makes duplicate retry taps harmless.
    _aiRequestEpoch++;
    try {
      _engineController.init(state.mode, state.aiDifficulty,
          difficultyLevel: _difficultyLevel);
      emit(state.copyWith(isAIThinking: false, clearEngineError: true));
      add(GameAIRequestEvent());
    } catch (error) {
      emit(state.copyWith(
          isAIThinking: false,
          engineError: 'The engine could not restart. Please try again.'));
    }
  }

  /// Centralized AI move generation guarded against stale lifecycle replies.
  Future<void> _onAIRequest(
      GameAIRequestEvent event, Emitter<GameState> emit) async {
    if (!state.isComputerTurn || state.isAIThinking) return;

    final aiRequestEpoch = ++_aiRequestEpoch;
    final requestedFen = _engine.toFEN();
    bool current() =>
        !emit.isDone &&
        aiRequestEpoch == _aiRequestEpoch &&
        state.isComputerTurn &&
        _engine.toFEN() == requestedFen;

    String? thinkingMsg;
    if (state.aiDifficulty == AIDifficulty.aiMode) {
      thinkingMsg = PersonalityEngine().generateNewMessage(
        username: _playerUsername,
        thinkTimeMs: _lastPlayerThinkTimeMs,
      );
      _lastPlayerThinkTimeMs = null;
    } else {
      thinkingMsg = _engineController.aiMessage;
    }

    emit(state.copyWith(
      isAIThinking: true,
      aiMessage: thinkingMsg,
    ));

    // UI Delay for "human feel"
    await Future.delayed(const Duration(milliseconds: 400));
    if (!current()) return;

    try {
      final moveStr = await _engineController.getBestMove(
        requestedFen,
        engine: ChessEngine.fromFEN(requestedFen),
        moveNumber: state.moveHistory.length,
        playerAccuracy: state.accuracy,
        adaptiveProfile: state.aiDifficulty == AIDifficulty.aiMode
            ? MasteryService().profile
            : null,
      );

      if (!current()) return;

      final isPlayable = _engine.status == GameStatus.active ||
          _engine.status == GameStatus.check;
      if (moveStr != null && !state.isGameOver && isPlayable) {
        // Clear AI specific message after move is decided
        _engineController.clearThinkingMessage();
        emit(state.copyWith(clearTutorialMessage: true));

        try {
          final aiMove = Move.fromAlgebraic(moveStr);
          final legal = _engine
              .legalMovesFrom(aiMove.from)
              .any((m) => m.to == aiMove.to && m.promotion == aiMove.promotion);

          if (legal) {
            final source = _engineController.lastMoveSource;
            emit(state.copyWith(
              lastAIMoveSource: source,
              aiMoveSourceHistory:
                  _appendAISource(state.aiMoveSourceHistory, source),
            ));
            add(GameMakeMoveEvent(aiMove.from, aiMove.to,
                promotion: aiMove.promotion));
            _playerTurnStartTime = DateTime.now();
            return;
          }
        } catch (_) {
          // Fall through to robust fallback below.
        }

        final fallback = await _engineController.fallbackMove(_engine.toFEN(),
            engine: _engine);
        if (!current()) return;
        if (fallback != null) {
          final fm = Move.fromAlgebraic(fallback);
          const source = 'dart-fallback';
          emit(state.copyWith(
            lastAIMoveSource: source,
            aiMoveSourceHistory:
                _appendAISource(state.aiMoveSourceHistory, source),
          ));
          add(GameMakeMoveEvent(fm.from, fm.to, promotion: fm.promotion));
          _playerTurnStartTime = DateTime.now();
        } else {
          emit(state.copyWith(
            isAIThinking: false,
            engineError:
                'The engine could not choose a legal move. Retry this position.',
          ));
        }
      } else if (!state.isGameOver && isPlayable) {
        // FAILSAFE: Try fallback first
        final fallback = await _engineController.fallbackMove(_engine.toFEN(),
            engine: _engine);
        if (!current()) return;
        if (fallback != null) {
          final fm = Move.fromAlgebraic(fallback);
          const source = 'dart-fallback';
          emit(state.copyWith(
            lastAIMoveSource: source,
            aiMoveSourceHistory:
                _appendAISource(state.aiMoveSourceHistory, source),
          ));
          add(GameMakeMoveEvent(fm.from, fm.to, promotion: fm.promotion));
        } else {
          // TOTAL FAILURE: Popup Error Message
          emit(state.copyWith(
            isAIThinking: false,
            engineError:
                'The engine did not respond. Retry to continue from this position.',
          ));
        }
      }
    } catch (e) {
      if (!current()) return;
      debugPrint('[AI Execution Error] $e');
      if (!isClosed) {
        emit(state.copyWith(
          isAIThinking: false,
          engineError:
              'The engine stopped unexpectedly. Retry to continue from this position.',
        ));
      }
    }
  }

  List<String> _appendAISource(List<String> history, String source) {
    const maxEntries = 10;
    final next = [...history, source];
    if (next.length <= maxEntries) return next;
    return next.sublist(next.length - maxEntries);
  }

  Future<void> _autoAdvanceTutorialBoardForStep(
      TutorialStep nextStep, Emitter<GameState> emit) async {
    // Many lessons describe an implied opponent reply between white moves.
    // If next expected move is not currently playable, auto-play one lightweight
    // legal reply to keep board state aligned with lesson instructions.
    if (nextStep.expectedMove == null || nextStep.expectedMove!.isEmpty) {
      return;
    }

    for (int i = 0; i < 2; i++) {
      if (_isExpectedTutorialMovePlayableNow(nextStep)) {
        return;
      }

      final legal = _engine.allLegalMoves();
      if (legal.isEmpty) return;

      final reply = _pickTutorialAutoReply(legal);
      final applied = _engine.makeMove(reply);
      if (!applied) return;

      final captured = _collectCaptured();
      emit(state.copyWith(
        board: _engine.board,
        currentTurn: _engine.currentTurn,
        moveHistory: _engine.moveHistory,
        status: _engine.status,
        result: _engine.result,
        currentFEN: _engine.toFEN(),
        capturedWhite: captured.$1,
        capturedBlack: captured.$2,
        clearSelected: true,
        clearHint: true,
        clearPendingMove: true,
      ));
    }
  }

  bool _isExpectedTutorialMovePlayableNow(TutorialStep step) {
    final expected = step.expectedMove;
    if (expected == null || expected.isEmpty) return true;

    Move parsed;
    try {
      parsed = Move.fromAlgebraic(expected);
    } catch (_) {
      return true;
    }

    final piece = _engine.pieceAt(parsed.from);
    if (piece == null || piece.color != _engine.currentTurn) return false;

    final legal = _engine.legalMovesFrom(parsed.from);
    return legal.any((m) => m.to == parsed.to);
  }

  Move _pickTutorialAutoReply(List<Move> legalMoves) {
    Move best = legalMoves.first;
    var bestScore = -100000;

    for (final move in legalMoves) {
      var score = 0;
      final piece = _engine.pieceAt(move.from);
      if (piece == null) continue;

      final capturedTarget = _engine.pieceAt(move.to);
      if (capturedTarget != null) score += 30;

      if (move.to.file >= 2 &&
          move.to.file <= 5 &&
          move.to.rank >= 2 &&
          move.to.rank <= 5) {
        score += 8;
      }

      if (piece.type == PieceType.knight || piece.type == PieceType.bishop) {
        score += 16;
      }

      if (piece.type == PieceType.pawn) {
        if (move.to.file == 3 || move.to.file == 4) {
          score += 10;
        }
        final forward = piece.color == PieceColor.white
            ? (move.to.rank - move.from.rank)
            : (move.from.rank - move.to.rank);
        if (forward > 0) score += 6;
      }

      if (score > bestScore) {
        bestScore = score;
        best = move;
      }
    }

    return best;
  }

  final Set<String> _settledLocalGames = {};
  Future<void> _settleLocalResult(Emitter<GameState> emit) async {
    if (!state.isGameOver ||
        state.isOnline ||
        _gameId == null ||
        !_settledLocalGames.add(_gameId!)) return;
    if (state.mode != GameMode.singlePlayer) return;
    final lifecycle = _aiRequestEpoch;
    final user = await _authRepository.getCurrentUser();
    if (user == null || isClosed || emit.isDone || lifecycle != _aiRequestEpoch)
      return;
    final isWin = (state.result == GameResult.whiteWins &&
            state.playerColor == PieceColor.white) ||
        (state.result == GameResult.blackWins &&
            state.playerColor == PieceColor.black);
    final isDraw = state.result == GameResult.draw;
    var reward = isWin
        ? calculateAIGameXP(state.aiDifficulty?.name ?? 'basic')
        : isDraw
            ? 10
            : -20;
    if (isWin) {
      if (state.status == GameStatus.checkmate &&
          state.gameReason != 'resignation' &&
          state.gameReason != 'timeout' &&
          state.moveHistory.length <= 10)
        reward += xpRules['milestones']!['mateIn5']!;
      final lost = state.playerColor == PieceColor.black
          ? state.capturedBlack
          : state.capturedWhite;
      if (lost.isEmpty && state.moveHistory.length > 10)
        reward += xpRules['milestones']!['perfectGame']!;
      final opponent = switch (state.aiDifficulty) {
        AIDifficulty.basic => 600,
        AIDifficulty.intermediate => 1200,
        AIDifficulty.advanced => 1800,
        AIDifficulty.impossible => 2400,
        AIDifficulty.aiMode => 2800,
        _ => 600
      };
      final diff = opponent - user.stats.eloRating;
      reward += diff > 1000
          ? 1000
          : diff >= 500
              ? 500
              : diff >= 200
                  ? 200
                  : 0;
      if ((user.stats.wins + 1) % 100 == 0)
        reward += xpRules['milestones']!['every100thWin']!;
      reward = (reward * (1 + (user.stats.currentStreak * 0.1).clamp(0.0, 1.0)))
          .round();
    }
    final actual = await _authRepository.updateXPProgress(
        userId: user.id,
        eventId: 'game:$_gameId:result',
        xpDelta: reward,
        statUpdates: {
          'ai_games': 1,
          if (isWin) 'ai_wins': 1,
          isWin
              ? 'wins'
              : isDraw
                  ? 'draws'
                  : 'losses': 1,
          'longest_streak':
              isWin && user.stats.currentStreak + 1 > user.stats.longestStreak
                  ? user.stats.currentStreak + 1
                  : user.stats.longestStreak,
          'current_streak': isWin
              ? user.stats.currentStreak + 1
              : isDraw
                  ? user.stats.currentStreak
                  : 0
        });
    if (emit.isDone || lifecycle != _aiRequestEpoch) return;
    final net = state.xpGained + actual;
    emit(state.copyWith(
        xpGained: net,
        xpReward: net > 0 ? net : 0,
        xpPenalty: net < 0 ? -net : 0,
        eloChange: 0));
    if (user.isGuest) return;
    _missionService.recordGameResult(_gameId!,
        isWin: isWin,
        isOnline: false,
        currentStreak: isWin
            ? user.stats.currentStreak + 1
            : isDraw
                ? user.stats.currentStreak
                : 0);
    evaluatePostGame(state, user.stats);
  }

  int evaluatePostGame(GameState state, UserStats stats,
      {bool syncToServer = true}) {
    int totalPoints = 0;
    // Beginner
    if (state.moveHistory.isNotEmpty) {
      totalPoints +=
          achievements.unlockAchievement('first_move', syncToServer: syncToServer);
    }
    if (stats.wins > 0) {
      totalPoints += achievements.unlockAchievement('first_win', syncToServer: syncToServer);
    }
    // first_capture: check that the PLAYER captured an opponent piece
    final playerCapturedOpponent = state.playerColor == PieceColor.white
        ? state.capturedBlack.isNotEmpty
        : state.capturedWhite.isNotEmpty;
    if (playerCapturedOpponent) {
      totalPoints +=
          achievements.unlockAchievement('first_capture', syncToServer: syncToServer);
    }
    final playerMoves = state.moveHistory
        .asMap()
        .entries
        .where((entry) => _isPlayerMove(entry.key, state.playerColor))
        .map((entry) => entry.value)
        .toList();
    final playerNotation =
        playerMoves.map((m) => m.algebraic ?? m.toAlgebraic()).join(' ');
    if (playerNotation.contains('+') || playerNotation.contains('#')) {
      totalPoints +=
          achievements.unlockAchievement('first_check', syncToServer: syncToServer);
    }
    if (playerMoves.any((m) => m.isCastle)) {
      totalPoints +=
          achievements.unlockAchievement('first_castle', syncToServer: syncToServer);
    }
    totalPoints += achievements.updateProgress('play_5_games', stats.gamesPlayed,
        syncToServer: syncToServer);
    if (stats.gamesPlayed >= 5) {
      totalPoints +=
          achievements.unlockAchievement('play_5_games', syncToServer: syncToServer);
    }
    totalPoints += achievements.updateProgress('play_100_games', stats.gamesPlayed,
        syncToServer: syncToServer);
    if (stats.gamesPlayed >= 100) {
      totalPoints +=
          achievements.unlockAchievement('play_100_games', syncToServer: syncToServer);
    }

    if (state.hintsUsed > 0) {
      totalPoints += achievements.unlockAchievement('use_hint', syncToServer: syncToServer);
    }
    // first_undo is evaluated on actual undo, or if they have undos locally

    final isPlayerWin = (state.result == GameResult.whiteWins &&
            state.playerColor == PieceColor.white) ||
        (state.result == GameResult.blackWins &&
            state.playerColor == PieceColor.black);

    if (isPlayerWin) {
      final playerLostQueen = state.playerColor == PieceColor.white
          ? state.capturedWhite.any((p) => p.type == PieceType.queen)
          : state.capturedBlack.any((p) => p.type == PieceType.queen);
      if (playerLostQueen) {
        totalPoints +=
            achievements.unlockAchievement('queen_sacrifice', syncToServer: syncToServer);
      }

      // Strategy: no_pieces_lost — works in ALL modes, not just singlePlayer
      if (state.playerColor == PieceColor.white &&
          state.capturedWhite.isEmpty) {
        totalPoints +=
            achievements.unlockAchievement('no_pieces_lost', syncToServer: syncToServer);
      } else if (state.playerColor == PieceColor.black &&
          state.capturedBlack.isEmpty) {
        totalPoints +=
            achievements.unlockAchievement('no_pieces_lost', syncToServer: syncToServer);
      }
    }

    // Bounty Hunter (Capture Opposition Queen in Multiplayer)
    if (state.mode == GameMode.multiplayer) {
      final capturedOppPieces = state.playerColor == PieceColor.white
          ? state.capturedBlack
          : state.capturedWhite;
      if (capturedOppPieces.any((p) => p.type == PieceType.queen)) {
        totalPoints += achievements.recordLocalCounter(
            'mp_queens_captured', 'bounty_hunter',
            syncToServer: syncToServer);
      }
    }

    // Combat
    totalPoints +=
        achievements.updateProgress('win_10', stats.wins, syncToServer: syncToServer);
    totalPoints +=
        achievements.updateProgress('win_50', stats.wins, syncToServer: syncToServer);
    totalPoints +=
        achievements.updateProgress('win_100', stats.wins, syncToServer: syncToServer);
    if (stats.wins >= 10) {
      totalPoints += achievements.unlockAchievement('win_10', syncToServer: syncToServer);
    }
    if (stats.wins >= 50) {
      totalPoints += achievements.unlockAchievement('win_50', syncToServer: syncToServer);
    }
    if (stats.wins >= 100) {
      totalPoints += achievements.unlockAchievement('win_100', syncToServer: syncToServer);
    }

    totalPoints += achievements.updateProgress('win_streak_3', stats.currentStreak,
        syncToServer: syncToServer);
    totalPoints += achievements.updateProgress('win_streak_5', stats.currentStreak,
        syncToServer: syncToServer);
    totalPoints += achievements.updateProgress('win_streak_10', stats.currentStreak,
        syncToServer: syncToServer);

    // Beating AIs
    if (isPlayerWin && state.mode == GameMode.singlePlayer) {
      if (state.aiDifficulty == AIDifficulty.basic) {
        totalPoints +=
            achievements.unlockAchievement('beat_ai_basic', syncToServer: syncToServer);
      }
      if (state.aiDifficulty == AIDifficulty.intermediate) {
        totalPoints += achievements.unlockAchievement('beat_ai_intermediate',
            syncToServer: syncToServer);
      }
      if (state.aiDifficulty == AIDifficulty.advanced ||
          state.aiDifficulty == AIDifficulty.aiMode) {
        totalPoints +=
            achievements.unlockAchievement('beat_ai_advanced', syncToServer: syncToServer);
      }
      if (state.aiDifficulty == AIDifficulty.impossible) {
        totalPoints +=
            achievements.unlockAchievement('beat_ai_impossible', syncToServer: syncToServer);
      }
    }

    // Accuracy
    if (state.accuracy >= 90.0) {
      totalPoints +=
          achievements.unlockAchievement('accuracy_90', syncToServer: syncToServer);
    }
    if (state.accuracy >= 95.0) {
      totalPoints +=
          achievements.unlockAchievement('accuracy_95', syncToServer: syncToServer);
    }
    if (state.blunders == 0 && isPlayerWin) {
      totalPoints +=
          achievements.unlockAchievement('zero_blunders', syncToServer: syncToServer);
    }

    // Promotions — only credit the PLAYER's promotions, not opponent's
    for (final entry in state.moveHistory.asMap().entries) {
      if (!_isPlayerMove(entry.key, state.playerColor)) continue;
      final move = entry.value;
      if (move.promotion == PieceType.queen) {
        totalPoints +=
            achievements.unlockAchievement('pawn_promotion', syncToServer: syncToServer);
      } else if (move.promotion == PieceType.knight) {
        totalPoints +=
            achievements.unlockAchievement('promote_knight', syncToServer: syncToServer);
      }
      // En passant detection
      if (move.isEnPassant) {
        totalPoints +=
            achievements.unlockAchievement('en_passant', syncToServer: syncToServer);
      }
    }

    // Fast checkmate — MUST be player's win, not opponent's
    if (state.status == GameStatus.checkmate && isPlayerWin) {
      if (state.moveHistory.length <= 40) {
        totalPoints += achievements.unlockAchievement('checkmate_fast',
            syncToServer: syncToServer); // Under 20 full moves
      }
      if (state.moveHistory.length <= 8) {
        totalPoints += achievements.unlockAchievement('scholars_mate',
            syncToServer: syncToServer); // Under 4 full moves
      }
    }

    // Long game — 100+ total moves (200 half-moves)
    if (state.moveHistory.length >= 200) {
      totalPoints += achievements.unlockAchievement('long_game', syncToServer: syncToServer);
    }

    // Depth Over Speed — Win a game with 50+ moves (100 half-moves)
    if (isPlayerWin && state.moveHistory.length >= 100) {
      totalPoints +=
          achievements.unlockAchievement('tc_depth_over_speed', syncToServer: syncToServer);
    }

    // Social / Multiplayer
    if (stats.multiplayerWins > 0) {
      totalPoints +=
          achievements.unlockAchievement('mp_first_win', syncToServer: syncToServer);
    }
    totalPoints += achievements.updateProgress('mp_win_10', stats.multiplayerWins,
        syncToServer: syncToServer);
    totalPoints += achievements.updateProgress('mp_win_50', stats.multiplayerWins,
        syncToServer: syncToServer);
    if (stats.multiplayerWins >= 50) {
      totalPoints += achievements.unlockAchievement('mp_win_50', syncToServer: syncToServer);
    }

    // Daily Warrior (Play 3 multiplayer games in one day)
    if (state.mode == GameMode.multiplayer) {
      totalPoints += achievements.recordMultiplayerGameToday(
          syncToServer: syncToServer);
    }

    // Speed Demon (Win any MP game in under 2 minutes)
    if (state.mode == GameMode.multiplayer &&
        isPlayerWin &&
        state.gameDurationSeconds > 0 &&
        state.gameDurationSeconds < 120) {
      totalPoints +=
          achievements.unlockAchievement('speed_demon_mp', syncToServer: syncToServer);
    }

    // Win on time — opponent ran out of clock
    if (isPlayerWin &&
        state.gameReason != null &&
        state.gameReason!.toLowerCase().contains('time')) {
      totalPoints +=
          achievements.unlockAchievement('win_on_time', syncToServer: syncToServer);
    }

    // Survive low time — Win with less than 10 seconds remaining
    if (isPlayerWin && state.mode != GameMode.twoPlayer) {
      final playerTimeMs = state.playerColor == PieceColor.white
          ? state.whiteTimeMs
          : state.blackTimeMs;
      if (playerTimeMs > 0 && playerTimeMs < 10000) {
        totalPoints +=
            achievements.unlockAchievement('survive_low_time', syncToServer: syncToServer);
      }
    }

    // Mastery
    // elo_1200: use > 0 since default starting ELO IS 0 now
    if (stats.eloRating > 0) {
      totalPoints += achievements.unlockAchievement('elo_1200', syncToServer: syncToServer);
    }
    if (stats.eloRating >= 1500) {
      totalPoints += achievements.unlockAchievement('elo_1500', syncToServer: syncToServer);
    }
    if (stats.eloRating >= 1800) {
      totalPoints += achievements.unlockAchievement('elo_1800', syncToServer: syncToServer);
    }
    if (stats.eloRating >= 2000) {
      totalPoints += achievements.unlockAchievement('elo_2000', syncToServer: syncToServer);
    }
    if (stats.eloRating >= 2200) {
      totalPoints += achievements.unlockAchievement('elo_2200', syncToServer: syncToServer);
    }

    // Puzzles
    if (stats.puzzlesSolved > 0) {
      totalPoints += achievements.updateProgress('puzzle_10', stats.puzzlesSolved,
          syncToServer: syncToServer);
      totalPoints += achievements.updateProgress('puzzle_50', stats.puzzlesSolved,
          syncToServer: syncToServer);
      if (stats.puzzlesSolved >= 10) {
        totalPoints +=
            achievements.unlockAchievement('puzzle_10', syncToServer: syncToServer);
      }
      if (stats.puzzlesSolved >= 50) {
        totalPoints +=
            achievements.unlockAchievement('puzzle_50', syncToServer: syncToServer);
      }
    }
    if (state.isPuzzleRush) {
      totalPoints +=
          achievements.unlockAchievement('puzzle_rush_survive', syncToServer: syncToServer);
    }

    // Tournament Star
    if (state.mode == GameMode.multiplayer && state.isTournamentGame) {
      totalPoints += achievements.recordLocalCounter(
          'tournament_games_played', 'tournament_star',
          syncToServer: syncToServer);
    }
    return totalPoints;
  }

  bool _isPlayerMove(int moveIndex, PieceColor? playerColor) {
    if (playerColor == null) return true;
    final isWhiteMove = moveIndex % 2 == 0;
    return (playerColor == PieceColor.white) == isWhiteMove;
  }

  Future<void> _finalizeGameAnalysis(Emitter<GameState> emit) async {
    if (state.moveHistory.isEmpty) return;
    if (!state.isGameOver) return;

    try {
      final epoch = _analysisEpoch;
      final analysis = await _coachController.analyzeFullGame(
        moveHistory: state.moveHistory,
        initialFEN: state.puzzle?.initialFEN ??
            'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      );

      if (emit.isDone ||
          epoch != _analysisEpoch ||
          !state.isGameOver ||
          analysis.isEmpty) return;
      final isWhite = state.playerColor == PieceColor.white;
      final won = (isWhite && state.result == GameResult.whiteWins) ||
          (!isWhite && state.result == GameResult.blackWins);

      final whiteAccuracy = _toClampedAccuracy(
        analysis['whiteAccuracy'],
        fallback: state.accuracy,
      );
      final blackAccuracy = _toClampedAccuracy(
        analysis['blackAccuracy'],
        fallback: state.accuracy,
      );

      final whiteMistakes = _toNonNegativeInt(analysis['whiteMistakes']);
      final blackMistakes = _toNonNegativeInt(analysis['blackMistakes']);
      final whiteBlunders = _toNonNegativeInt(analysis['whiteBlunders']);
      final blackBlunders = _toNonNegativeInt(analysis['blackBlunders']);

      final bool mapAsWhiteVsBlack = state.mode == GameMode.twoPlayer;

      final playerAcc = mapAsWhiteVsBlack
          ? whiteAccuracy
          : (isWhite ? whiteAccuracy : blackAccuracy);
      final oppAcc = mapAsWhiteVsBlack
          ? blackAccuracy
          : (isWhite ? blackAccuracy : whiteAccuracy);

      final playerMistakes = mapAsWhiteVsBlack
          ? whiteMistakes
          : (isWhite ? whiteMistakes : blackMistakes);
      final oppMistakes = mapAsWhiteVsBlack
          ? blackMistakes
          : (isWhite ? blackMistakes : whiteMistakes);
      final playerBlunders = mapAsWhiteVsBlack
          ? whiteBlunders
          : (isWhite ? whiteBlunders : blackBlunders);
      final oppBlunders = mapAsWhiteVsBlack
          ? blackBlunders
          : (isWhite ? blackBlunders : whiteBlunders);

      // Adaptive Mastery Analysis
      final masteryResult = MasteryService().updateMastery(
        accuracy: playerAcc,
        won: won,
        difficulty: state.aiDifficulty ?? AIDifficulty.intermediate,
      );

      emit(state.copyWith(
        accuracy: playerAcc,
        opponentAccuracy: oppAcc,
        mistakes: playerMistakes,
        opponentMistakes: oppMistakes,
        blunders: playerBlunders,
        opponentBlunders: oppBlunders,
        masteryRating: (masteryResult['newRating'] as double?) ?? 1000.0,
        masteryRecommendation: masteryResult['recommendation'] as String?,
      ));

      if (_kLogGameOverMetrics && !_hasLoggedGameOverMetrics) {
        debugPrint(
          '[GameOverMetrics] mode=${state.mode.name} result=${state.result.name} '
          'player=(acc:${playerAcc.toStringAsFixed(1)},mist:$playerMistakes,bl:$playerBlunders) '
          'mastery=${masteryResult['newRating']}',
        );
        _hasLoggedGameOverMetrics = true;
      }
    } catch (e) {
      debugPrint('[Game Analysis Error] $e');
    }
  }

  double _toClampedAccuracy(dynamic value, {required double fallback}) {
    final parsed = value is num
        ? value.toDouble()
        : double.tryParse(value?.toString() ?? '');
    final safe = parsed ?? fallback;
    return safe.clamp(0.0, 100.0);
  }

  int _toNonNegativeInt(dynamic value, {int fallback = 0}) {
    final parsed =
        value is num ? value.toInt() : int.tryParse(value?.toString() ?? '');
    final safe = parsed ?? fallback;
    return safe < 0 ? 0 : safe;
  }
}
