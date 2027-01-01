part of 'game_screen.dart';

extension GameScreenPlayers on _GameScreenState {
  Widget _buildOpponentInfo(GameState state) {
    final multiplayerState = context.watch<MultiplayerBloc>().state;
    final bool isMultiplayer = state.isOnline;
    final bool isWhite = state.playerColor != PieceColor.black;

    String opponentName = 'Robot Master';
    String? opponentAvatar;
    String? opponentLocal;
    bool isOpponentThinking = false;
    bool isTwoPlayer = state.mode == GameMode.twoPlayer;

    if (isMultiplayer) {
      opponentName = multiplayerState.opponentName ?? 'Opponent';
      opponentAvatar = multiplayerState.opponentAvatarUrl;
      opponentLocal = multiplayerState.opponentLocalAvatar;
      // Don't show AI thinking indicator for human opponents
      isOpponentThinking = false;
    } else if (isTwoPlayer) {
      final customOpp = state.opponentName?.trim();
      opponentName = (customOpp != null && customOpp.isNotEmpty)
          ? customOpp
          : (isWhite ? 'Black' : 'White');
      isOpponentThinking = false;
    } else {
      opponentName = _aiName(state.aiDifficulty);
      isOpponentThinking = state.showComputerThinking;
    }

    Widget playerInfo = PlayerInfoWidget(
      name: opponentName,
      color: isWhite ? PieceColor.black : PieceColor.white,
      isActive: state.currentTurn != (state.playerColor ?? PieceColor.white),
      trailing: isTwoPlayer ? _undoButton(state, PieceColor.black) : null,
      isAI: state.hasComputerOpponent,
      isThinking: isOpponentThinking,
      avatarUrl: opponentAvatar,
      localAvatar: opponentLocal,
    );

    if (isTwoPlayer) {
      playerInfo = RotatedBox(
        quarterTurns: 2,
        child: playerInfo,
      );
    }

    return playerInfo;
  }

  Widget _buildPlayerInfo(GameState state) {
    final authState = context.watch<AuthBloc>().state;

    // Resolve player info
    String playerName = 'You';
    String? playerAvatar;
    String? playerLocal;

    if (authState is AuthAuthenticatedState) {
      playerName = authState.user.username;
      playerAvatar = authState.user.avatarUrl;
      playerLocal = authState.user.localAvatar;
    }

    return PlayerInfoWidget(
      name: state.mode == GameMode.twoPlayer ? 'White' : playerName,
      trailing: _undoButton(state, state.playerColor ?? PieceColor.white),
      color: state.playerColor ?? PieceColor.white,
      isActive: state.currentTurn == (state.playerColor ?? PieceColor.white),
      isAI: false,
      isThinking: false,
      avatarUrl: playerAvatar,
      localAvatar: playerLocal,
    );
  }

  Widget? _undoButton(GameState state, PieceColor side) {
    final local = state.mode == GameMode.twoPlayer;
    if (!local && !state.isOnline && !state.hasComputerOpponent) return null;
    final enabled = state.canUndo && (!local || state.currentTurn != side);
    return PlayerUndoButton(
      deadline: (local || state.isOnline)
          ? state.lastMoveTimestamp?.add(const Duration(seconds: 10))
          : null,
      label: state.isOnline
          ? 'Undo ${2 - state.mpUndosUsed}/2'
          : state.mode == GameMode.practice
              ? 'Undo ∞'
              : 'Undo',
      onUndo: !enabled
          ? null
          : () {
              context.read<GameBloc>().add(GameUndoEvent());
              if (state.isOnline && state.mpUndosUsed == 1) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('Undo attempts exhausted (2/2)')));
              }
            },
    );
  }

  Widget _buildCapturedPieces(GameState state, PieceColor color) {
    final captured =
        color == PieceColor.white ? state.capturedWhite : state.capturedBlack;
    if (captured.isEmpty) return const SizedBox.shrink();

    return CapturedPiecesWidget(
      pieces: captured,
      color: color,
    );
  }

  String _aiName(AIDifficulty? difficulty) {
    final key = switch (difficulty) {
      AIDifficulty.basic => 'basic',
      AIDifficulty.intermediate => 'intermediate',
      AIDifficulty.advanced => 'advanced',
      AIDifficulty.impossible => 'impossible',
      AIDifficulty.aiMode => 'aiMode',
      null => 'advanced',
    };
    final name = switch (difficulty) {
      AIDifficulty.basic => 'Junior Bot',
      AIDifficulty.intermediate => 'Master Deep',
      AIDifficulty.advanced => 'Grandmaster AI',
      AIDifficulty.impossible => 'The Machine',
      AIDifficulty.aiMode => 'Neural Mind',
      null => 'Grandmaster AI',
    };
    return '$name (${EloService.ratingForDifficulty(key)})';
  }
}
