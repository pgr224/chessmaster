import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/models/time_control.dart';
import 'package:dio/dio.dart';
import '../../../core/di/injection_container.dart' as di;
import '../../../data/models/online_standing.dart';
import '../../widgets/online_standing_card.dart';
import 'matchmaking_screen.dart';
import 'package:chess_master/presentation/blocs/auth/auth_bloc.dart' as auth;
import 'package:chess_master/presentation/blocs/multiplayer/multiplayer_bloc.dart';
import 'package:chess_master/presentation/blocs/settings/settings_bloc.dart';

class LobbyScreen extends StatefulWidget {
  final String? initialChallengeId;
  final bool autoAccept;
  final String? initialXpRequestId;
  final bool autoAcceptXp;
  final bool autoRejectXp;

  const LobbyScreen({
    super.key,
    this.initialChallengeId,
    this.autoAccept = false,
    this.initialXpRequestId,
    this.autoAcceptXp = false,
    this.autoRejectXp = false,
  });

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  Timer? _xpRequestsPoller;
  OnlineStanding? _player;
  bool _rankFailed = false;
  String? _pendingAutoAcceptRequestId;
  bool _hasAttemptedAutoAccept = false;

  @override
  void initState() {
    super.initState();
    final authState = context.read<auth.AuthBloc>().state;
    if (authState is auth.AuthAuthenticatedState) {
      final mp = context.read<MultiplayerBloc>();
      if (mp.state.status == MultiplayerStatus.inGame &&
          mp.state.gameId != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              mp.state.status == MultiplayerStatus.inGame &&
              mp.state.gameId != null) {
            context.go('/room/${mp.state.gameId}');
          }
        });
      }
      if (mp.state.status == MultiplayerStatus.gameOver) {
        mp.add(const MpLeaveGameEvent());
      }
      mp.add(MpConnectLobbyEvent(
        authState.user.id,
        authState.user.username,
        rating: authState.user.stats.eloRating,
      ));
      if (mp.state.status != MultiplayerStatus.matchmaking &&
          mp.state.status != MultiplayerStatus.inGame) {
        mp.add(
            const MpSetPresenceEvent(LobbyPresence.online, context: 'lobby'));
      }

      _pendingAutoAcceptRequestId = widget.initialChallengeId;
      if (widget.autoAccept) {
        _tryAutoAcceptDeepLink(mp.state);
      }
      _refreshRank();
      _refreshXpRequests();
      _xpRequestsPoller = Timer.periodic(
          const Duration(seconds: 20), (_) => _refreshXpRequests());

      if (widget.initialXpRequestId != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _handleDeepLinkedXpRequest(widget.initialXpRequestId!);
        });
      }
    }
  }

  @override
  void dispose() {
    _xpRequestsPoller?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<MultiplayerBloc, MultiplayerState>(
      listenWhen: (previous, current) =>
          previous.status != current.status ||
          previous.lobbyNotice != current.lobbyNotice ||
          previous.pendingTournamentId != current.pendingTournamentId ||
          previous.incomingChallenges != current.incomingChallenges,
      listener: (context, state) {
        if (state.status == MultiplayerStatus.inGame && state.gameId != null) {
          context.go('/room/${state.gameId}');
          return;
        }

        // Try to honor any pending auto-accept request once the lobby syncs.
        if (widget.autoAccept && _pendingAutoAcceptRequestId != null) {
          _tryAutoAcceptDeepLink(state);
        }

        final settings = context.read<SettingsBloc>().state;
        // Keep invites in the inbox even when their alerts are disabled.
        final incomingAlertEnabled = settings.notificationsEnabled &&
            (state.pendingTournamentId != null ||
                    state.challengerMode == 'tournament'
                ? settings.notificationTournaments
                : settings.notificationChallenges);
        // Show incoming tournament challenge dialog only when enabled.
        if (settings.notificationsEnabled &&
            settings.notificationTournaments &&
            state.pendingTournamentId != null &&
            state.pendingTournamentChallengerId != null) {
          _showTournamentChallengeDialog(context, state);
        }

        if (state.lobbyNotice != null &&
            ((state.challengerId == null &&
                    state.pendingTournamentId == null) ||
                incomingAlertEnabled)) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(
              content: Text(state.lobbyNotice!),
              backgroundColor: AppTheme.navyCard,
              action: (state.incomingChallenges.isNotEmpty)
                  ? SnackBarAction(
                      label: 'VIEW',
                      textColor: AppTheme.accentCyan,
                      onPressed: () => _showSocialWindow(initialTab: 1),
                    )
                  : null,
              onVisible: () =>
                  context.read<MultiplayerBloc>().add(MpClearNoticeEvent()),
            ));
        }
      },
      builder: (context, state) => state.status == MultiplayerStatus.matchmaking
          ? const MatchSearchView()
          : _lobby(state),
    );
  }

  Future<void> _refreshRank() async {
    final session = context.read<auth.AuthBloc>().state;
    if (session is! auth.AuthAuthenticatedState || session.user.isGuest) return;
    try {
      final player = await OnlineStanding.fetch(di.sl<Dio>(), session.user.id);
      if (!mounted) return;
      setState(() {
        _player = player;
        _rankFailed = false;
      });
    } on Exception {
      if (mounted) setState(() => _rankFailed = true);
    }
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/home');
    }
  }

  Widget _lobby(MultiplayerState state) {
    final pending =
        state.incomingChallenges.where((r) => r.status == 'pending').length;
    final ready = state.status == MultiplayerStatus.inLobby &&
        state.connectionError == null;
    final clock = TimeControlPreset.fromValue(state.selectedTimeControl);
    return Scaffold(
      backgroundColor: AppTheme.midnight,
      appBar: AppBar(
        leading: BackButton(onPressed: _back),
        title: const Text('Online Battle'),
        actions: [
          IconButton(
              tooltip: 'Battle requests',
              icon: Badge.count(
                  count: pending,
                  isLabelVisible: pending > 0,
                  child: const Icon(Icons.inbox_rounded)),
              onPressed: () => _showSocialWindow(initialTab: 1)),
          IconButton(
              tooltip: 'Global rankings',
              icon: const Icon(Icons.leaderboard_rounded),
              onPressed: _openRankings),
        ],
      ),
      body: Container(
        decoration: const BoxDecoration(gradient: AppTheme.backgroundGradient),
        child: SafeArea(
            child: Center(
                child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: RefreshIndicator(
              onRefresh: _refreshRank,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  if (state.connectionError != null)
                    ListTile(
                        title: Text(state.connectionError!),
                        trailing: TextButton(
                            onPressed: () => context
                                .read<MultiplayerBloc>()
                                .add(MpReconnectEvent()),
                            child: const Text('Retry'))),
                  Container(
                    decoration: BoxDecoration(
                        gradient: AppTheme.cardGradient,
                        borderRadius: BorderRadius.circular(20)),
                    padding: const EdgeInsets.all(16),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                const Text('Ranked chess',
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 21,
                                        color: AppTheme.textPrimary)),
                                Text(
                                    '${state.onlineCount} online · ${state.searchingCount} searching',
                                    style: const TextStyle(
                                        color: AppTheme.accentCyan)),
                              ]),
                          const SizedBox(height: 12),
                          Wrap(spacing: 8, runSpacing: 4, children: [
                            for (final value in {
                              '1+0',
                              '3+2',
                              '5+0',
                              '10+0',
                              clock.value
                            })
                              ChoiceChip(
                                label: Text(value),
                                selected: value == clock.value,
                                onSelected: (_) => _selectClock(value),
                                showCheckmark: false,
                                selectedColor: AppTheme.goldPrimary,
                                labelStyle: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: value == clock.value
                                        ? AppTheme.midnight
                                        : AppTheme.textPrimary),
                              ),
                            ActionChip(
                                label: const Text('More'),
                                avatar: const Icon(Icons.tune, size: 18),
                                onPressed: () => _allClocks(clock.value)),
                          ]),
                          const SizedBox(height: 8),
                          Text(
                              '${clock.label} · ${clock.value.split('+').first} min per side · +${clock.value.split('+').last}s per move',
                              style: const TextStyle(
                                  color: AppTheme.textSecondary)),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                              style: FilledButton.styleFrom(
                                  backgroundColor: AppTheme.goldPrimary,
                                  foregroundColor: AppTheme.midnight,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 16)),
                              onPressed: ready
                                  ? () => context
                                      .read<MultiplayerBloc>()
                                      .add(MpStartMatchmakingEvent())
                                  : null,
                              icon: const Icon(Icons.search_rounded),
                              label: Text(
                                  ready
                                      ? 'Find match · ${clock.value}'
                                      : state.connectionError == null
                                          ? 'Connecting…'
                                          : 'Offline',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 18))),
                        ]),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                      alignment: WrapAlignment.spaceEvenly,
                      spacing: 8,
                      children: [
                        TextButton.icon(
                            onPressed: () => _showSocialWindow(),
                            icon: const Icon(Icons.people_alt_outlined),
                            label: const Text('Players')),
                        TextButton.icon(
                            onPressed: () => context.push('/tournament/invite'),
                            icon: const Icon(Icons.emoji_events_outlined),
                            label: const Text('Tournament')),
                      ]),
                  const SizedBox(height: 12),
                  _buildActiveChallenges(state),
                  if (_rankFailed)
                    ListTile(
                        title: const Text('Rank unavailable'),
                        trailing: TextButton(
                            onPressed: _refreshRank,
                            child: const Text('Retry')))
                  else if (_player != null)
                    OnlineStandingCard(
                        player: _player!, showGoal: true, onTap: _openRankings)
                  else
                    const LinearProgressIndicator(),
                  const SizedBox(height: 16),
                  _buildOnlinePlayersPreview(state),
                  _buildXpBroadcasts(state),
                ],
              )),
        ))),
      ),
    );
  }

  Future<void> _openRankings() async {
    await context.push('/leaderboard');
    if (mounted) await _refreshRank();
  }

  void _selectClock(String value) {
    context.read<MultiplayerBloc>().add(MpChangeSelectedTimeEvent(value));
  }

  Future<void> _allClocks(String current) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppTheme.navyCard,
      builder: (context) => SafeArea(
          child: FractionallySizedBox(
              heightFactor: .75,
              child: ListView(
                children: [
                  const ListTile(
                      title: Text('Time control',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 20))),
                  for (final clock in TimeControlPreset.all
                      .where((c) => onlineClocks.contains(c.value)))
                    ListTile(
                        leading: Icon(clock.icon, color: clock.color),
                        title: Text('${clock.label} · ${clock.value}'),
                        subtitle: Text(clock.description),
                        trailing: current == clock.value
                            ? const Icon(Icons.check,
                                color: AppTheme.goldPrimary)
                            : null,
                        onTap: () => Navigator.pop(context, clock.value)),
                ],
              ))),
    );
    if (mounted && choice != null) _selectClock(choice);
  }

  Widget _buildXpBroadcasts(MultiplayerState state) {
    final authState = context.watch<auth.AuthBloc>().state;
    final bool needsXp =
        authState is auth.AuthAuthenticatedState && authState.user.xp < 0;

    if (!needsXp) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.redAccent.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.redAccent.withValues(alpha: 0.4)),
        ),
        child: Row(
          children: [
            const Icon(Icons.warning_amber_rounded,
                color: Colors.redAccent, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Negative XP Balance!',
                    style: GoogleFonts.fredoka(
                        color: Colors.redAccent,
                        fontSize: 18,
                        fontWeight: FontWeight.bold),
                  ),
                  Text(
                    'You need at least 0 XP to play. Request the community for help!',
                    style: GoogleFonts.baloo2(
                        color: AppTheme.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            _buildBroadcastButton(),
          ],
        ),
      ),
    ).animate().shake(duration: 500.ms);
  }

  Widget _buildBroadcastButton() {
    return FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: AppTheme.accentGreen,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      onPressed: () async {
        try {
          final ok =
              await context.read<auth.AuthBloc>().authRepository.requestXP(
                    amount: 500,
                  );
          if (!mounted) return;
          if (ok) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('XP Broadcast Request Sent!')),
            );
            _refreshXpRequests();
          }
        } catch (e) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not send request: ${e.toString()}')),
          );
        }
      },
      child: Text('BROADCAST',
          style: GoogleFonts.fredoka(fontWeight: FontWeight.bold)),
    );
  }

  void _handleDonateXP(String userId, String username, int amount,
      [int? requestId]) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.navyCard,
        title: Text('Donate XP to $username',
            style: GoogleFonts.fredoka(color: AppTheme.textPrimary)),
        content: Text(
            'Are you sure you want to donate $amount XP? This will be deducted from your total balance.',
            style: GoogleFonts.baloo2(color: AppTheme.textSecondary)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('CANCEL')),
          FilledButton(
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                final success = await context
                    .read<auth.AuthBloc>()
                    .authRepository
                    .donateXP(
                        recipientId: userId,
                        amount: amount,
                        requestId: requestId);

                if (!mounted) {
                  return;
                }

                if (success) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text('Donated $amount XP to $username!')));

                  context.read<auth.AuthBloc>().add(
                      auth.AuthCheckStatusEvent()); // Refresh local user XP
                  _refreshXpRequests();
                }
              } catch (e) {
                if (!mounted) {
                  return;
                }
                ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Error: ${e.toString()}')));
              }
            },
            child: const Text('DONATE'),
          ),
        ],
      ),
    );
  }

  Widget _buildOnlinePlayersPreview(MultiplayerState state) {
    final previewPlayers =
        state.availablePlayers.take(3).toList(growable: false);
    final pendingRequests = state.incomingChallenges
        .where((request) => request.status == 'pending')
        .length;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: AppTheme.cardGradient,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.person_search_rounded,
                  color: AppTheme.goldPrimary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Players Online',
                  style: GoogleFonts.fredoka(
                    color: AppTheme.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '${state.onlineCount}',
                style: GoogleFonts.fredoka(
                  color: AppTheme.accentCyan,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (pendingRequests > 0) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppTheme.accentCyan.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppTheme.accentCyan.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.mark_email_unread_rounded,
                      color: AppTheme.accentCyan),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '$pendingRequests pending battle request(s) waiting in your inbox',
                      style: GoogleFonts.fredoka(
                        color: AppTheme.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          Text(
            previewPlayers.isEmpty
                ? 'No opponents online yet. You can still start a search.'
                : 'Tap a player to challenge them.',
            style: GoogleFonts.baloo2(
                color: AppTheme.textSecondary,
                fontSize: 15,
                fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          ...previewPlayers.map(_buildPreviewPlayerTile),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => _showSocialWindow(),
              child: Text(
                'See all players',
                style: GoogleFonts.fredoka(
                    color: AppTheme.goldPrimary, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewPlayerTile(OnlineLobbyUser player) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.04)),
      ),
      child: InkWell(
        onTap: () => _showPlayerOptions(player),
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: player.isAvailable
                    ? AppTheme.accentCyan
                    : AppTheme.textMuted,
                child: Text(
                    player.name.isEmpty
                        ? '?'
                        : player.name.characters.first.toUpperCase(),
                    style: GoogleFonts.fredoka(color: AppTheme.midnight)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(player.name,
                        style: GoogleFonts.fredoka(
                            color: AppTheme.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w600)),
                    Text('${player.rating} Rating • ${player.flair}',
                        style: GoogleFonts.baloo2(
                            color: AppTheme.textSecondary, fontSize: 13)),
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.sports_martial_arts_rounded,
                  color: player.isAvailable
                      ? AppTheme.goldPrimary
                      : AppTheme.textMuted,
                  size: 20,
                ),
                tooltip: 'Send Request',
                onPressed: () => _handleChallengeTap(
                  player,
                  ChallengeMode.duel,
                ),
              ),
              const SizedBox(width: 4),
              _availabilityChip(player.presenceLabel, player.isAvailable),
            ],
          ),
        ),
      ),
    );
  }

  Widget _availabilityChip(String label, bool isAvailable) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: (isAvailable ? AppTheme.accentCyan : AppTheme.textMuted)
            .withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: GoogleFonts.fredoka(
          color: isAvailable ? AppTheme.accentCyan : AppTheme.textMuted,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Future<void> _showPlayerOptions(OnlineLobbyUser player) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return Container(
          padding:
              const EdgeInsets.only(top: 12, left: 16, right: 16, bottom: 32),
          decoration: const BoxDecoration(
            gradient: AppTheme.backgroundGradient,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 50,
                    height: 5,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Player Actions',
                  style: GoogleFonts.fredoka(
                    color: AppTheme.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 16),
                _buildChallengeCard(player),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showSocialWindow({int initialTab = 0}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return DefaultTabController(
          length: 3,
          initialIndex: initialTab,
          child: DraggableScrollableSheet(
            initialChildSize: 0.82,
            minChildSize: 0.55,
            maxChildSize: 0.96,
            builder: (context, scrollController) {
              return Container(
                decoration: const BoxDecoration(
                  gradient: AppTheme.backgroundGradient,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    children: [
                      const SizedBox(height: 14),
                      Center(
                        child: Container(
                          width: 56,
                          height: 6,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Expanded(
                          child: BlocBuilder<MultiplayerBloc, MultiplayerState>(
                        builder: (context, liveState) {
                          return Column(
                            children: [
                              TabBar(
                                isScrollable: true,
                                tabAlignment: TabAlignment.start,
                                dividerColor: Colors.transparent,
                                indicatorColor: AppTheme.accentCyan,
                                labelColor: AppTheme.accentCyan,
                                unselectedLabelColor: AppTheme.textMuted,
                                labelStyle: GoogleFonts.fredoka(
                                    fontWeight: FontWeight.bold, fontSize: 18),
                                tabs: [
                                  const Tab(
                                      text: 'Players',
                                      icon: Icon(Icons.people_rounded)),
                                  _buildGameRequestsTabWithBadge(liveState),
                                  const Tab(
                                      text: 'XP Requests',
                                      icon: Icon(
                                          Icons.volunteer_activism_rounded)),
                                ],
                              ),
                              Expanded(
                                child: TabBarView(
                                  children: [
                                    _buildPlayersTab(
                                        liveState, scrollController),
                                    _buildGameRequestsTab(
                                        liveState, scrollController),
                                    _buildRequestsTab(
                                        liveState, scrollController),
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
                      )),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildPlayersTab(
      MultiplayerState state, ScrollController scrollController) {
    final sortedPlayers = List<OnlineLobbyUser>.from(state.availablePlayers)
      ..sort((left, right) {
        if (left.isAvailable != right.isAvailable) {
          return left.isAvailable ? -1 : 1;
        }
        return left.name.toLowerCase().compareTo(right.name.toLowerCase());
      });

    return Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Available Online Players',
            style: GoogleFonts.fredoka(
                color: AppTheme.textPrimary,
                fontSize: 26,
                fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            'Choose a player to challenge, invite to tournament, or donate XP instantly.',
            style: GoogleFonts.baloo2(
                color: AppTheme.textSecondary,
                fontSize: 16,
                fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: sortedPlayers.isEmpty
                ? Center(
                    child: Text(
                      'No players visible right now. Keep this screen open and the list will refresh live.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.baloo2(
                        color: AppTheme.textMuted,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: scrollController,
                    itemCount: sortedPlayers.length,
                    itemBuilder: (context, index) =>
                        _buildChallengeCard(sortedPlayers[index]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildGameRequestsTabWithBadge(MultiplayerState state) {
    final pendingCount = state.incomingChallenges
        .where((challenge) => challenge.status == 'pending')
        .length;

    return Tab(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.inbox_rounded),
              SizedBox(width: 8),
              Text('Game Requests'),
            ],
          ),
          if (pendingCount > 0)
            Positioned(
              right: -8,
              top: -8,
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: AppTheme.accentRed,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppTheme.midnight, width: 2),
                ),
                constraints: const BoxConstraints(
                  minWidth: 20,
                  minHeight: 20,
                ),
                child: Text(
                  pendingCount > 99 ? '99+' : pendingCount.toString(),
                  style: GoogleFonts.fredoka(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildGameRequestsTab(
      MultiplayerState state, ScrollController scrollController) {
    final now = DateTime.now();
    final requests = <ChallengeRequest>[
      ...state.incomingChallenges,
      ...state.outgoingChallenges,
    ].where((r) => now.difference(r.createdAt).inHours < 1).toList()
      ..sort((left, right) => right.createdAt.compareTo(left.createdAt));

    return Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Battle Request Inbox',
            style: GoogleFonts.fredoka(
              color: AppTheme.accentCyan,
              fontSize: 26,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Accept, decline, or monitor queued requests while other players are still busy.',
            style: GoogleFonts.baloo2(
              color: AppTheme.textSecondary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: requests.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.inbox_outlined,
                            color: AppTheme.textMuted, size: 48),
                        const SizedBox(height: 12),
                        Text(
                          'No battle requests yet',
                          style: GoogleFonts.baloo2(color: AppTheme.textMuted),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    controller: scrollController,
                    itemCount: requests.length,
                    itemBuilder: (context, index) =>
                        _buildChallengeRequestCard(requests[index]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildRequestsTab(
      MultiplayerState state, ScrollController scrollController) {
    return Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'XP Broadcast Requests',
            style: GoogleFonts.fredoka(
                color: AppTheme.goldPrimary,
                fontSize: 26,
                fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            'Help fellow players get back in the game! Requests last for 24 hours.',
            style: GoogleFonts.baloo2(
                color: AppTheme.textSecondary,
                fontSize: 16,
                fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
          if (state.xpBroadcastRequests.isEmpty)
            Expanded(
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.hourglass_empty_rounded,
                        color: AppTheme.textMuted, size: 48),
                    const SizedBox(height: 12),
                    Text('No active requests',
                        style: GoogleFonts.baloo2(color: AppTheme.textMuted)),
                  ],
                ),
              ),
            )
          else
            Expanded(
              child: ListView.builder(
                controller: scrollController,
                itemCount: state.xpBroadcastRequests.length,
                itemBuilder: (context, index) {
                  final req = state.xpBroadcastRequests[index];
                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppTheme.navyCard,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                          color: AppTheme.accentOrange.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        const CircleAvatar(
                          backgroundColor: AppTheme.accentOrange,
                          child: Icon(Icons.person, color: Colors.white),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                req['username'] ?? 'Anonymous',
                                style: GoogleFonts.fredoka(
                                    color: AppTheme.textPrimary,
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold),
                              ),
                              Text(
                                'Asking for ${req['amount']} XP',
                                style: GoogleFonts.baloo2(
                                    color: AppTheme.accentOrange,
                                    fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                              backgroundColor: AppTheme.accentOrange),
                          onPressed: () => _handleDonateXP(
                              req['userId'],
                              req['username'],
                              req['amount'],
                              req['id'] is int
                                  ? req['id'] as int
                                  : int.tryParse('${req['id']}')),
                          child: const Text('DONATE'),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildChallengeCard(OnlineLobbyUser player) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: AppTheme.cardGradient,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: player.isAvailable
                    ? AppTheme.goldPrimary
                    : AppTheme.textMuted,
                child: Text(
                    player.name.isEmpty
                        ? '?'
                        : player.name.characters.first.toUpperCase(),
                    style: GoogleFonts.fredoka(
                        color: AppTheme.midnight, fontSize: 20)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(player.name,
                        style: GoogleFonts.fredoka(
                            color: AppTheme.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w700)),
                    Text('${player.rating} Rating • ${player.flair}',
                        style: GoogleFonts.baloo2(
                            color: AppTheme.textSecondary, fontSize: 14)),
                  ],
                ),
              ),
              _availabilityChip(player.presenceLabel, player.isAvailable),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                onPressed: () => _handleChallengeTap(
                  player,
                  ChallengeMode.duel,
                ),
                icon: const Icon(Icons.sports_martial_arts_rounded),
                label: Text(player.isAvailable
                    ? 'Send 1v1 Request'
                    : 'Queue 1v1 Request'),
              ),
              OutlinedButton.icon(
                onPressed: player.isAvailable || player.supportsQueuedChallenge
                    ? () => _handleChallengeTap(
                          player,
                          ChallengeMode.tournament,
                        )
                    : null,
                icon: const Icon(Icons.emoji_events_rounded),
                label: Text(
                    player.isAvailable ? 'Tournament Invite' : 'Queue Invite'),
              ),
              OutlinedButton.icon(
                onPressed: () => _handleDonateXP(
                  player.id,
                  player.name,
                  100,
                ),
                icon: const Icon(Icons.volunteer_activism_rounded),
                label: const Text('Donate 100 XP'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildChallengeRequestCard(ChallengeRequest request) {
    final isIncoming = request.isIncoming;
    final isPending = request.status == 'pending' || request.status == 'queued';
    final accent = isIncoming ? AppTheme.accentCyan : AppTheme.goldPrimary;
    final statusLabel = request.status == 'pending'
        ? (request.isQueued ? 'Queued' : 'Pending')
        : request.status.toUpperCase();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: AppTheme.cardGradient,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accent.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: accent,
                child: Text(
                  request.playerName.isEmpty
                      ? '?'
                      : request.playerName.characters.first.toUpperCase(),
                  style: GoogleFonts.fredoka(color: AppTheme.midnight),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            request.playerName,
                            style: GoogleFonts.fredoka(
                              color: AppTheme.textPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      request.summary,
                      style: GoogleFonts.baloo2(
                        color: AppTheme.textSecondary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              _availabilityChip(statusLabel, isPending),
            ],
          ),
          if (request.message != null) ...[
            const SizedBox(height: 10),
            Text(
              request.message!,
              style: GoogleFonts.baloo2(
                color: AppTheme.textSecondary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (isIncoming && isPending)
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                FilledButton(
                  onPressed: () {
                    context.read<MultiplayerBloc>().add(MpAcceptChallengeEvent(
                          request.playerId,
                          requestId: request.id,
                          mode: request.mode,
                          timeControl: request.timeControl,
                          variantId: request.variantId,
                          isQueued: request.isQueued,
                        ));
                  },
                  child: const Text('Accept'),
                ),
                OutlinedButton(
                  onPressed: () {
                    context.read<MultiplayerBloc>().add(MpDeclineChallengeEvent(
                          request.playerId,
                          requestId: request.id,
                        ));
                  },
                  child: const Text('Decline'),
                ),
              ],
            )
          else if (!isIncoming && isPending)
            OutlinedButton(
              onPressed: () {
                context.read<MultiplayerBloc>().add(MpDeclineChallengeEvent(
                      request.playerId,
                      requestId: request.id,
                    ));
              },
              child: const Text('Cancel Request'),
            )
          else
            Text(
              isPending
                  ? 'Waiting for ${request.playerName} to respond.'
                  : 'Request ${request.status}.',
              style: GoogleFonts.baloo2(
                color: AppTheme.textMuted,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
    );
  }

  void _tryAutoAcceptDeepLink(MultiplayerState state) {
    if (_hasAttemptedAutoAccept || _pendingAutoAcceptRequestId == null) return;

    ChallengeRequest? request;
    for (final incoming in state.incomingChallenges) {
      if (incoming.status == 'pending' &&
          incoming.id == _pendingAutoAcceptRequestId) {
        request = incoming;
        break;
      }
    }

    if (request != null) {
      _hasAttemptedAutoAccept = true;
      _pendingAutoAcceptRequestId = null;
      context.read<MultiplayerBloc>().add(MpAcceptChallengeEvent(
            request.playerId,
            requestId: request.id,
            mode: request.mode,
            timeControl: request.timeControl,
            variantId: request.variantId,
            isQueued: request.isQueued,
          ));
    }
  }

  void _handleChallengeTap(OnlineLobbyUser player, ChallengeMode mode) {
    if (mode == ChallengeMode.tournament) {
      context.push('/tournament/invite', extra: player);
      return;
    }
    final multiplayerState = context.read<MultiplayerBloc>().state;
    final requestEvent = MpSendChallengeEvent(
      opponent: player,
      mode: mode,
      timeControl: multiplayerState.selectedTimeControl,
      variantId: multiplayerState.selectedVariantId,
      allowOffline: !player.isAvailable,
    );

    if (player.isAvailable) {
      context.read<MultiplayerBloc>().add(requestEvent);
      return;
    }

    final modeLabel =
        mode == ChallengeMode.duel ? 'battle request' : 'tournament invite';
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.midnight,
        title: Text(
          'Player Busy',
          style: GoogleFonts.fredoka(color: AppTheme.goldPrimary),
        ),
        content: Text(
          '${player.name} is currently ${player.presenceLabel.toLowerCase()}. The request will be sent offline and appear when they are free. Send this $modeLabel anyway?',
          style: GoogleFonts.baloo2(color: AppTheme.textPrimary, fontSize: 15),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel',
                style: GoogleFonts.fredoka(color: AppTheme.textMuted)),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              context.read<MultiplayerBloc>().add(requestEvent);
            },
            child: const Text('Send Offline'),
          ),
        ],
      ),
    );
  }

  void _showTournamentChallengeDialog(
      BuildContext context, MultiplayerState state) {
    final challName = state.pendingTournamentChallengerName ?? 'Someone';
    final rounds = state.pendingTournamentRounds;
    final tc =
        state.pendingTournamentTimeControl ?? TimeControlPreset.defaultValue;
    final preset = TimeControlPreset.fromValue(tc);
    final tId = state.pendingTournamentId!;
    final cId = state.pendingTournamentChallengerId!;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.midnight,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text('🏆 Tournament Invite!',
            style: GoogleFonts.fredoka(color: AppTheme.goldPrimary)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$challName wants to play a $rounds-round tournament with ${preset.label} (${preset.value}) time control.',
              style:
                  GoogleFonts.baloo2(color: AppTheme.textPrimary, fontSize: 15),
            ),
            const SizedBox(height: 12),
            Text(preset.description,
                style: GoogleFonts.baloo2(
                    color: AppTheme.textSecondary, fontSize: 14)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              context.read<MultiplayerBloc>().add(MpClearNoticeEvent());
              Navigator.pop(ctx);
            },
            child: Text('Decline',
                style: GoogleFonts.fredoka(
                    color: AppTheme.accentRed, fontWeight: FontWeight.w600)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.goldPrimary,
              foregroundColor: AppTheme.midnight,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: () {
              // Accept via lobby WS
              final mpService = context.read<MultiplayerBloc>().mpService;
              mpService.acceptTournamentChallenge(cId, tId);
              context.read<MultiplayerBloc>().add(MpClearNoticeEvent());
              Navigator.pop(ctx);
              // Navigate to tournament lobby
              context.push('/tournament/$tId');
            },
            child: Text('Accept',
                style: GoogleFonts.fredoka(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Future<void> _refreshXpRequests() async {
    final authState = context.read<auth.AuthBloc>().state;
    if (authState is! auth.AuthAuthenticatedState) return;

    try {
      final requests = await context
          .read<auth.AuthBloc>()
          .authRepository
          .getActiveBroadcastRequests();
      if (!mounted) return;

      final normalized = requests
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(growable: false);

      context
          .read<MultiplayerBloc>()
          .add(MpSetXpBroadcastRequestsEvent(normalized));
    } catch (_) {
      // Silently ignore network timeouts — broadcast requests are non-critical
    }
  }

  Future<void> _handleDeepLinkedXpRequest(String requestIdRaw) async {
    final requestId = int.tryParse(requestIdRaw);
    if (requestId == null) return;

    if (widget.autoAcceptXp) {
      await _respondToXpRequest(requestId, 'accept');
      return;
    }

    if (widget.autoRejectXp) {
      await _respondToXpRequest(requestId, 'reject');
      return;
    }

    final request = await context
        .read<auth.AuthBloc>()
        .authRepository
        .getXpRequestById(requestId);

    if (!mounted || request == null) return;

    final requesterName = request['requester_username']?.toString() ?? 'Player';
    final amount = (request['amount'] as num?)?.toInt() ?? 0;

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.navyCard,
        title: Text('XP Help Request',
            style: GoogleFonts.fredoka(color: AppTheme.textPrimary)),
        content: Text(
          '$requesterName requested $amount XP from you.',
          style: GoogleFonts.baloo2(color: AppTheme.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await _respondToXpRequest(requestId, 'reject');
            },
            child: const Text('Reject'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await _respondToXpRequest(requestId, 'accept');
            },
            child: const Text('Accept'),
          ),
        ],
      ),
    );
  }

  Future<void> _respondToXpRequest(int requestId, String action) async {
    try {
      final ok = await context
          .read<auth.AuthBloc>()
          .authRepository
          .respondToXpRequest(requestId: requestId, action: action);
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ok
              ? (action == 'accept'
                  ? 'XP request accepted.'
                  : 'XP request rejected.')
              : 'Could not process XP request.'),
        ),
      );
      if (ok) {
        context.read<auth.AuthBloc>().add(auth.AuthCheckStatusEvent());
        _refreshXpRequests();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not process request: ${e.toString()}')),
      );
    }
  }

  Widget _buildActiveChallenges(MultiplayerState state) {
    final activeRequests = [
      ...state.incomingChallenges.where((c) => c.status == 'pending'),
      ...state.outgoingChallenges
          .where((c) => c.status == 'pending' || c.status == 'queued')
    ];
    if (activeRequests.isEmpty) return const SizedBox.shrink();

    return Column(
      children: activeRequests.map((challenge) {
        final isIncoming = challenge.isIncoming;
        final accent = isIncoming ? AppTheme.accentCyan : AppTheme.goldPrimary;
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: AppTheme.cardGradient,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: accent.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              Icon(
                  isIncoming ? Icons.bolt_rounded : Icons.schedule_send_rounded,
                  color: accent),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isIncoming
                          ? '${challenge.playerName} challenged you!'
                          : 'Waiting for ${challenge.playerName}...',
                      style: GoogleFonts.fredoka(
                          color: AppTheme.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.bold),
                    ),
                    Text(
                      '${challenge.mode.toUpperCase()} • ${challenge.timeControl}',
                      style: GoogleFonts.baloo2(
                          color: AppTheme.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.close_rounded,
                        color: AppTheme.accentRed),
                    tooltip: isIncoming ? 'Decline' : 'Cancel Request',
                    onPressed: () {
                      context
                          .read<MultiplayerBloc>()
                          .add(MpDeclineChallengeEvent(
                            challenge.playerId,
                            requestId: challenge.id,
                          ));
                    },
                  ),
                  if (isIncoming)
                    IconButton(
                      icon: const Icon(Icons.check_rounded,
                          color: AppTheme.accentGreen),
                      tooltip: 'Accept',
                      onPressed: () {
                        context
                            .read<MultiplayerBloc>()
                            .add(MpAcceptChallengeEvent(
                              challenge.playerId,
                              requestId: challenge.id,
                            ));
                      },
                    ),
                ],
              ),
            ],
          ),
        );
      }).toList(),
    ).animate().slideX(begin: -0.1).fadeIn();
  }
}
