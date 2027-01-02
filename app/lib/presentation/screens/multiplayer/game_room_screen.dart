import 'package:dio/dio.dart';
import '../../../core/di/injection_container.dart' as di;
import '../../blocs/auth/auth_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/router/app_router.dart';

import '../../blocs/game/game_bloc.dart';
import '../../blocs/multiplayer/multiplayer_bloc.dart';
import '../../blocs/settings/settings_bloc.dart';
import '../../blocs/theme/theme_bloc.dart';
import '../game/game_screen.dart';
import '../../../core/theme/app_theme.dart';
import '../../../domain/engine/chess_engine.dart';
import '../../../data/models/game_config.dart';
import '../../utils/engagement_notifier.dart';
import '../../utils/game_feedback_changes.dart';

class GameRoomScreen extends StatefulWidget {
  final String gameId;
  const GameRoomScreen({super.key, required this.gameId});

  @override
  State<GameRoomScreen> createState() => _GameRoomScreenState();
}

class _GameRoomScreenState extends State<GameRoomScreen> {
  final EngagementNotifier _engagement = EngagementNotifier(maxItems: 8);
  bool _didStartNotice = false;
  bool _didLowTimeNotice = false;
  int _lastOpponentUndoCount = 0;
  int _lastChatCount = 0;
  MultiplayerState _previousMpState = const MultiplayerState();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final mp = context.read<MultiplayerBloc>();
      if (mp.state.gameId != widget.gameId) {
        try {
          final response = await di.sl<Dio>().get('/api/game/${widget.gameId}');
          final game = Map<String, dynamic>.from(response.data['game'] as Map);
          if (!mounted) return;
          final auth = context.read<AuthBloc>().state;
          if (auth is! AuthAuthenticatedState) return;
          final white = game['white_user_id'] == auth.user.id;
          mp.add(MpGameFoundEvent(
              widget.gameId,
              white ? PieceColor.white : PieceColor.black,
              (game[white ? 'black_username' : 'white_username'] ?? 'Opponent')
                  .toString(),
              mode: game['mode']?.toString(),
              timeControl: game['time_control']?.toString()));
        } catch (_) {
          if (mounted) context.go('/lobby');
        }
      }
      if (mounted) _onMultiplayerState(context.read<MultiplayerBloc>().state);
    });
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<MultiplayerBloc, MultiplayerState>(
      listenWhen: shouldListenForRoomNotices,
      buildWhen: shouldRebuildGameRoom,
      listener: (context, mpState) => _onMultiplayerState(mpState),
      builder: (context, mpState) {
        if (mpState.status != MultiplayerStatus.inGame &&
            mpState.status != MultiplayerStatus.gameOver) {
          if (!mpState.opponentConnected) {
            // Show waiting screen for opponent
            return Scaffold(
              backgroundColor: AppTheme.midnight,
              body: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const CircularProgressIndicator(
                          color: AppTheme.goldPrimary),
                      const SizedBox(height: 24),
                      Text(
                        'Waiting for ${mpState.opponentName ?? 'opponent'} to join...',
                        style: GoogleFonts.fredoka(
                          color: AppTheme.textPrimary,
                          fontSize: 24,
                          fontWeight: FontWeight.w600,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'You can safely leave without penalty until they join.',
                        style: GoogleFonts.baloo2(
                          color: AppTheme.textSecondary,
                          fontSize: 16,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 32),
                      ElevatedButton.icon(
                        onPressed: () {
                          context
                              .read<MultiplayerBloc>()
                              .add(const MpLeaveGameEvent());
                          context.go('/home');
                        },
                        icon: const Icon(Icons.exit_to_app),
                        label: Text(
                          'Leave Game',
                          style: GoogleFonts.fredoka(),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.accentRed,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 24, vertical: 12),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          } else {
            return const Scaffold(
              backgroundColor: AppTheme.midnight,
              body: Center(
                child: CircularProgressIndicator(color: AppTheme.goldPrimary),
              ),
            );
          }
        }

        final themeState = context.read<ThemeBloc>().state;

        int? tcSeconds;
        int incSeconds = 0;
        if (mpState.timeControl != null && mpState.timeControl!.isNotEmpty) {
          final parsed = GameConfig.parseTimeControl(mpState.timeControl!);
          tcSeconds = parsed.$1;
          incSeconds = parsed.$2;
        }

        final config = GameConfig(
          mode: mpState.mode == 'tournament'
              ? GameMode.tournament
              : GameMode.multiplayer,
          activeGameId: mpState.gameId,
          tournamentId: mpState.serverPosition?['tournamentId']?.toString(),
          playerColor: mpState.playerColor?.name ?? 'white',
          boardTheme: themeState.boardTheme,
          pieceShape: themeState.pieceShape,
          pieceStyle: themeState.pieceStyle,
          timeControl: tcSeconds,
          incrementSeconds: incSeconds,
          variantId: mpState.variantId ?? 'standard',
        );

        return MultiBlocListener(
          listeners: [
            BlocListener<MultiplayerBloc, MultiplayerState>(
              listenWhen: (previous, current) =>
                  previous.serverPosition != current.serverPosition,
              listener: (context, state) {
                if (state.serverPosition != null)
                  context
                      .read<GameBloc>()
                      .add(GameServerSyncEvent(state.serverPosition!));
              },
            ),
            BlocListener<MultiplayerBloc, MultiplayerState>(
              listenWhen: (prev, current) =>
                  prev.opponentName != current.opponentName &&
                  current.opponentName != null,
              listener: (context, state) {
                context
                    .read<GameBloc>()
                    .add(GameSetOpponentNameEvent(state.opponentName!));
              },
            ),
            BlocListener<MultiplayerBloc, MultiplayerState>(
              listenWhen: (prev, current) =>
                  prev.whiteTime != current.whiteTime ||
                  prev.blackTime != current.blackTime,
              listener: (context, state) {
                context.read<GameBloc>().add(GameTimerSyncEvent(
                      state.whiteTime,
                      state.blackTime,
                    ));
              },
            ),
          ],
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: Stack(
              children: [
                BlocBuilder<MultiplayerBloc, MultiplayerState>(
                  buildWhen: (previous, current) =>
                      previous.gameConnected != current.gameConnected,
                  builder: (context, connection) => AbsorbPointer(
                    absorbing: !connection.gameConnected,
                    child: GameScreen(
                        key: ValueKey(mpState.gameId), config: config),
                  ),
                ),
                BlocBuilder<MultiplayerBloc, MultiplayerState>(
                  buildWhen: (previous, current) =>
                      previous.gameConnected != current.gameConnected ||
                      previous.gameReconnecting != current.gameReconnecting,
                  builder: (context, connection) => connection.gameConnected
                      ? const SizedBox.shrink()
                      : SafeArea(
                          child: Align(
                          alignment: Alignment.topCenter,
                          child: Card(
                              child: Padding(
                            padding: const EdgeInsets.all(12),
                            child:
                                Row(mainAxisSize: MainAxisSize.min, children: [
                              Flexible(
                                  child: Text(connection.gameReconnecting
                                      ? 'Reconnecting to your game...'
                                      : 'Game connection is offline.')),
                              TextButton(
                                  onPressed: () => context
                                      .read<MultiplayerBloc>()
                                      .add(MpReconnectEvent()),
                                  child: const Text('Retry')),
                              TextButton(
                                  onPressed: () {
                                    context
                                        .read<MultiplayerBloc>()
                                        .add(const MpLeaveGameEvent());
                                    context.go('/lobby');
                                  },
                                  child: const Text('Leave')),
                            ]),
                          )),
                        )),
                ),
                _buildEngagementOverlay(),
              ],
            ),
          ),
        );
      },
    );
  }

  void _onMultiplayerState(MultiplayerState mpState) {
    if (mpState.status == MultiplayerStatus.inGame &&
        mpState.gameId != null &&
        mpState.gameId != widget.gameId) {
      context.go('/room/${mpState.gameId}');
      return;
    }
    final previous = _previousMpState;
    _previousMpState = mpState;
    final changes = multiplayerPromptChanges(previous, mpState);
    _handleMilestones(previous, mpState);

    if (changes.gameEnded) {
      // Only show SnackBar for NETWORK-level endings.
      // Standard game-over reasons (checkmate, resignation, agreement,
      // timeout) are already displayed by the GameScreen overlay.
      const networkReasons = {
        'opponent_no_show',
        'disconnect_timeout',
        'network_disconnect',
        'network_disconnect_or_app_crash',
      };
      if (mpState.gameReason == 'opponent_no_show') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Your opponent did not join the game in time.')),
        );
        Future.delayed(const Duration(seconds: 2), () {
          if (context.mounted) {
            final latest = context.read<MultiplayerBloc>().state;
            if (latest.gameId == mpState.gameId &&
                latest.status == MultiplayerStatus.gameOver &&
                latest.gameReason == 'opponent_no_show') {
              context.read<MultiplayerBloc>().add(const MpLeaveGameEvent());
              context.go('/lobby');
            }
          }
        });
      } else if (networkReasons.contains(mpState.gameReason)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content:
                  Text('Match ended: ${_friendlyCause(mpState.gameReason)}')),
        );
      }
      // For standard reasons (checkmate, resignation, etc.) — no SnackBar.
      // The GameScreen's game-over overlay handles it.
    }
    if (changes.disconnected) {
      context.go('/home');
    }
    if (changes.drawOffered) {
      _showDrawOfferDialog(context);
    }
    if (changes.saveRequested) {
      _showSaveRequestDialog(context);
    }
  }

  void _handleMilestones(MultiplayerState previous, MultiplayerState mpState) {
    final changes = multiplayerPromptChanges(previous, mpState);
    if (previous.gameId != mpState.gameId) {
      _didStartNotice = false;
      _didLowTimeNotice = false;
      _lastOpponentUndoCount = 0;
      _lastChatCount = 0;
    }
    if (!_didStartNotice && mpState.status == MultiplayerStatus.inGame) {
      _didStartNotice = true;
      _pushEngagementNotice(
        title: 'Match Started',
        body: 'Playing against ${mpState.opponentName ?? 'opponent'}.',
        accent: AppTheme.accentCyan,
      );
    }

    if (mpState.opponentUndoCount > _lastOpponentUndoCount) {
      _lastOpponentUndoCount = mpState.opponentUndoCount;
      _pushEngagementNotice(
        title: 'Undo Activity',
        body: 'Opponent requested an undo.',
        accent: AppTheme.accentOrange,
      );
    }

    if (mpState.chatMessages.length > _lastChatCount &&
        mpState.chatMessages.isNotEmpty) {
      final last = mpState.chatMessages.last;
      if (!last.isMe) {
        _pushEngagementNotice(
          title: 'New Chat Message',
          body: '${last.username}: ${last.message}',
          accent: AppTheme.skyBlue,
        );
      }
    }
    _lastChatCount = mpState.chatMessages.length;

    final lowTime = multiplayerHasLowTime(mpState);
    if (lowTime && !_didLowTimeNotice) {
      _didLowTimeNotice = true;
      _pushEngagementNotice(
        title: 'Time Pressure',
        body: 'One of the clocks dropped below 30 seconds.',
        accent: AppTheme.accentRed,
      );
    }

    if (changes.drawOffered) {
      _pushEngagementNotice(
        title: 'Draw Offer Received',
        body: 'Your opponent offered a draw.',
        accent: AppTheme.skyBlue,
      );
    }

    if (changes.saveRequested) {
      _pushEngagementNotice(
        title: 'Save Request',
        body: 'Opponent wants to save and continue later.',
        accent: AppTheme.accentGreen,
      );
    }

    if (changes.gameEnded) {
      _pushEngagementNotice(
        title: 'Game Over',
        body: _friendlyCause(mpState.gameReason),
        accent: AppTheme.goldPrimary,
        silent:
            true, // The result overlay or network notice handles this ending.
      );
    }
  }

  void _pushEngagementNotice({
    required String title,
    required String body,
    required Color accent,
    bool silent = false,
  }) {
    if (!mounted) {
      return;
    }

    final settings = context.read<SettingsBloc>().state;
    if (!settings.notificationsEnabled || !settings.notificationGames) return;
    _engagement.push(
      context: context,
      globalNotificationsEnabled: settings.notificationsEnabled,
      title: title,
      body: body,
      accent: accent,
      snackAlwaysSilent: silent,
    );

    setState(() {});
  }

  Widget _buildEngagementOverlay() {
    if (_engagement.feed.isEmpty) {
      return const SizedBox.shrink();
    }

    return Positioned(
      top: 94,
      right: 12,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 260),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            const SizedBox(height: 8),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white24),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Live Notifications',
                    style: GoogleFonts.fredoka(
                      color: AppTheme.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ..._engagement.feed.take(3).map((item) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            margin: const EdgeInsets.only(top: 4),
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: item.accent,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${item.title}: ${item.body}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.baloo2(
                                color: AppTheme.textSecondary,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showDrawOfferDialog(BuildContext context) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.navyCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text('🤝 Draw Offer',
            style: GoogleFonts.fredoka(color: AppTheme.skyBlue)),
        content: Text(
          'Your opponent is offering a draw. Do you accept?',
          style:
              GoogleFonts.baloo2(color: AppTheme.textSecondary, fontSize: 16),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              context.read<MultiplayerBloc>().add(MpDrawDeclineEvent());
            },
            child: Text('Decline',
                style: GoogleFonts.fredoka(color: AppTheme.accentRed)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.accentCyan,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              context.read<MultiplayerBloc>().add(MpDrawAcceptEvent());
              context.read<GameBloc>().add(GameDrawAcceptEvent());
            },
            child: Text('Accept Draw',
                style: GoogleFonts.fredoka(color: AppTheme.midnight)),
          ),
        ],
      ),
    );
  }

  void _showSaveRequestDialog(BuildContext context) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.navyCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text('💾 Save & Quit?',
            style: GoogleFonts.fredoka(color: AppTheme.accentCyan)),
        content: Text(
          'Your opponent wants to save the game progress and quit. If you accept, both players can resume this later.',
          style:
              GoogleFonts.baloo2(color: AppTheme.textSecondary, fontSize: 16),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              context.read<MultiplayerBloc>().add(MpSaveDeclineEvent());
            },
            child: Text('Continue',
                style: GoogleFonts.fredoka(color: AppTheme.textMuted)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.accentCyan,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              context.read<MultiplayerBloc>().add(MpSaveAcceptEvent());
            },
            child: Text('Accept & Save',
                style: GoogleFonts.fredoka(color: AppTheme.midnight)),
          ),
        ],
      ),
    );
  }

  String _friendlyCause(String? cause) {
    switch (cause) {
      case 'resignation_user_quit':
      case 'resign':
      case 'resignation':
        return 'resignation';
      case 'agreement':
        return 'draw agreement';
      case 'network_disconnect':
      case 'network_disconnect_or_app_crash':
        return 'network disconnect / app crash';
      default:
        return cause ?? 'unknown reason';
    }
  }
}
