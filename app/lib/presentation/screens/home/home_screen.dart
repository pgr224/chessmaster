import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/di/injection_container.dart' as di;
import '../../../core/theme/app_theme.dart';
import '../../../core/router/app_router.dart';
import '../../../presentation/blocs/auth/auth_bloc.dart';
import '../../../presentation/blocs/multiplayer/multiplayer_bloc.dart';
import '../../../presentation/blocs/settings/settings_bloc.dart';
import '../../../data/models/game_model.dart';
import '../../../data/models/achievement_model.dart';
import '../../../data/models/user_model.dart';
import '../../../data/repositories/game_repository.dart';
import '../../../data/repositories/puzzle_repository.dart';
import '../../../data/services/elo_service.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final GameRepository _gameRepository = di.sl<GameRepository>();
  final PuzzleRepository _puzzleRepository = di.sl<PuzzleRepository>();
  Future<List<GameModel>>? _recentGamesFuture;
  String? _recentForUser;
  String? _lastActiveGameId;
  bool _notificationsExpanded = false;

  @override
  void initState() {
    super.initState();
    _checkActiveGame();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context
          .read<AuthBloc>()
          .add(const AuthCheckStatusEvent(refreshFromServer: true));
    });
  }

  Future<void> _checkActiveGame() async {
    final id = await _gameRepository.getLastActiveGameId();
    if (mounted) setState(() => _lastActiveGameId = id);
  }

  @override
  Widget build(BuildContext context) {
    final bgTheme = context.watch<SettingsBloc>().state.backgroundTheme;
    final pendingChallenges = context.select<MultiplayerBloc, int>(
      (bloc) => bloc.state.incomingChallenges
          .where((request) => request.status == 'pending')
          .length,
    );
    final multiplayerState = context.watch<MultiplayerBloc>().state;
    final incomingPending = multiplayerState.incomingChallenges
        .where((request) => request.status == 'pending')
        .length;
    final outgoingPending = multiplayerState.outgoingChallenges
        .where((request) =>
            request.status == 'pending' || request.status == 'queued')
        .length;
    return BlocBuilder<AuthBloc, AuthState>(
      builder: (context, authState) {
        final user =
            authState is AuthAuthenticatedState ? authState.user : null;
        if (user != null && _recentForUser != user.id) {
          _recentForUser = user.id;
          _recentGamesFuture =
              _gameRepository.getRecentGames(user.id, limit: 8);
        }
        return Scaffold(
          backgroundColor: Colors.transparent,
          body: Container(
            decoration:
                BoxDecoration(gradient: AppTheme.getBackground(bgTheme)),
            child: SafeArea(
              child: CustomScrollView(
                physics: const BouncingScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(child: _buildHeader(user)),
                  if (user != null)
                    SliverToBoxAdapter(
                      child: _buildGlobalNotifications(
                        incomingPending: incomingPending,
                        outgoingPending: outgoingPending,
                        multiplayerState: multiplayerState,
                      ),
                    ),
                  SliverToBoxAdapter(child: _buildLevelProgress(user)),
                  SliverToBoxAdapter(child: _buildQuickStats(user)),
                  if (user != null && user.xp < 0)
                    SliverToBoxAdapter(child: _buildLowXPWarning(user)),
                  if (_lastActiveGameId != null)
                    SliverToBoxAdapter(child: _buildResumeCard()),
                  SliverToBoxAdapter(
                      child: _buildSectionTitle('🎮 Game Modes')),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverList(
                      delegate: SliverChildListDelegate([
                        _buildModeCard(
                          emoji: '🤖',
                          title: 'Play vs AI',
                          subtitle: 'Challenge the computer!',
                          gradient: const LinearGradient(
                            colors: [Color(0xFF74B9FF), Color(0xFFA29BFE)],
                          ),
                          shadowColor: const Color(0xFF74B9FF),
                          onTap: () => context.push('/game/setup',
                              extra: GameMode.singlePlayer),
                          delay: 0,
                        ),
                        _buildModeCard(
                          emoji: '👫',
                          title: 'Two Players',
                          subtitle: 'Play with a friend!',
                          gradient: const LinearGradient(
                            colors: [Color(0xFF6BCB77), Color(0xFF4ECDC4)],
                          ),
                          shadowColor: const Color(0xFF6BCB77),
                          onTap: () => context.push('/game/setup',
                              extra: GameMode.twoPlayer),
                          delay: 80,
                        ),
                        _buildModeCard(
                          emoji: '🌍',
                          title: 'Online Battle',
                          subtitle: pendingChallenges > 0
                              ? '$pendingChallenges request${pendingChallenges == 1 ? '' : 's'} waiting in your inbox'
                              : 'Play with the world!',
                          gradient: const LinearGradient(
                            colors: [Color(0xFFFF6B9D), Color(0xFFA29BFE)],
                          ),
                          shadowColor: const Color(0xFFFF6B9D),
                          badgeText: pendingChallenges > 0
                              ? '$pendingChallenges new'
                              : null,
                          onTap: () => context.push('/lobby'),
                          delay: 160,
                        ),
                        _buildModeCard(
                          emoji: '🎓',
                          title: 'Practice Mode',
                          subtitle: 'AI Coach & Guidance',
                          gradient: const LinearGradient(
                            colors: [Color(0xFFA29BFE), Color(0xFF6C5CE7)],
                          ),
                          shadowColor: const Color(0xFFA29BFE),
                          onTap: () => context.go('/game/play',
                              extra: const GameConfig(mode: GameMode.practice)),
                          delay: 180,
                        ),
                        _buildModeCard(
                          emoji: '📰',
                          title: 'Chess World',
                          subtitle: 'News, events, and career tips!',
                          gradient: LinearGradient(
                            colors: [
                              const Color(0xFFFFD93D),
                              const Color(0xFFFF8A5C)
                            ],
                          ),
                          shadowColor: const Color(0xFFFFD93D),
                          onTap: () => context.push('/chess_world'),
                          delay: 240,
                        ),
                        _buildModeCard(
                          emoji: '📚',
                          title: 'Learn Chess',
                          subtitle: 'Become a master!',
                          gradient: const LinearGradient(
                            colors: [Color(0xFFFFB347), Color(0xFFFF8A5C)],
                          ),
                          shadowColor: const Color(0xFFFF8A5C),
                          onTap: () => context.push('/tutorial'),
                          delay: 320,
                        ),
                        _buildModeCard(
                          emoji: '🏆',
                          title: 'Achievements',
                          subtitle:
                              '${allAchievements.length} badges to collect!',
                          gradient: const LinearGradient(
                            colors: [Color(0xFFFFD93D), Color(0xFFF0C929)],
                          ),
                          shadowColor: const Color(0xFFFFD93D),
                          onTap: () => context.push('/achievements'),
                          delay: 400,
                        ),
                      ]),
                    ),
                  ),
                  SliverToBoxAdapter(
                      child: _buildSectionTitle('🧩 Daily Puzzle')),
                  SliverToBoxAdapter(child: _buildDailyPuzzle()),
                  SliverToBoxAdapter(
                      child: _buildSectionTitle(
                    '🕹️ Recent Games',
                    showShare: true,
                  )),
                  SliverToBoxAdapter(child: _buildRecentGames(user)),
                  const SliverToBoxAdapter(child: SizedBox(height: 32)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader(UserModel? user) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _greeting(),
                  style: GoogleFonts.baloo2(
                    color: AppTheme.textSecondary,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  user?.username ?? 'Player',
                  style: GoogleFonts.fredoka(
                    color: AppTheme.textPrimary,
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                  ),
                ).animate().fadeIn(duration: 400.ms).slideX(begin: -0.1),
              ],
            ),
          ),
          // Avatar — big and colorful
          GestureDetector(
            onTap: () => context.push('/profile'),
            child: Hero(
              tag: 'user-avatar',
              child: Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: AppTheme.rainbowGradient,
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.goldPrimary.withValues(alpha: 0.4),
                      blurRadius: 16,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: user?.avatarUrl != null
                    ? ClipOval(
                        child:
                            Image.network(user!.avatarUrl!, fit: BoxFit.cover))
                    : const Icon(Icons.person_rounded,
                        color: AppTheme.midnight, size: 32),
              ),
            ),
          ).animate().scale(duration: 500.ms, curve: Curves.elasticOut),
        ],
      ),
    );
  }

  Widget _buildLevelProgress(UserModel? user) {
    if (user == null) return const SizedBox.shrink();

    final level = user.level;
    final progress = user.levelProgress;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: AppTheme.navyCard.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      gradient: AppTheme.rainbowGradient,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'LVL $level',
                      style: GoogleFonts.fredoka(
                        color: AppTheme.midnight,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'PROGESSION',
                    style: GoogleFonts.fredoka(
                      color: AppTheme.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.2,
                    ),
                  ),
                ],
              ),
              Text(
                '${(progress * 100).toInt()}%',
                style: GoogleFonts.fredoka(
                  color: AppTheme.goldPrimary,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Progress Bar
          Stack(
            children: [
              Container(
                height: 8,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              AnimatedContainer(
                duration: 1.seconds,
                curve: Curves.easeOutCubic,
                height: 8,
                width: MediaQuery.of(context).size.width *
                    (progress.clamp(0.0, 1.0) * 0.85),
                decoration: BoxDecoration(
                  gradient: AppTheme.rainbowGradient,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.goldPrimary.withValues(alpha: 0.3),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    ).animate().fadeIn(delay: 50.ms).slideY(begin: 0.05);
  }

  Widget _buildQuickStats(UserModel? user) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppTheme.cardGradient,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.goldPrimary.withValues(alpha: 0.25)),
        boxShadow: AppTheme.cardShadow,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _statItem(
              '${user?.stats.wins ?? 0}', '🏆 Wins', AppTheme.goldPrimary),
          _divider(),
          _statItem(
            '${user?.stats.winRate.toStringAsFixed(0) ?? 0}%',
            '📈 Rate',
            AppTheme.accentCyan,
          ),
          _divider(),
          _statItem(
              '${user?.stats.eloRating ?? 1200}',
              '${EloService.getRankEmoji(user?.stats.eloRating ?? 1200)} Rating',
              AppTheme.lavender),
          _divider(),
          _statItem('${user?.xp ?? 0}', '✨ XP', AppTheme.goldPrimary),
        ],
      ),
    ).animate().fadeIn(delay: 150.ms).slideY(begin: 0.1);
  }

  Widget _buildGlobalNotifications({
    required int incomingPending,
    required int outgoingPending,
    required MultiplayerState multiplayerState,
  }) {
    // FILTER: Only show active incoming challenges from online players
    final activeIncoming = multiplayerState.incomingChallenges.where((req) {
      if (req.status != 'pending') return false;
      final player = multiplayerState.availablePlayers.firstWhere(
        (p) => p.id == req.playerId,
        orElse: () => OnlineLobbyUser(
            id: req.playerId,
            name: req.playerName,
            xp: 0,
            presence: LobbyPresence.offline),
      );
      return player.presence != LobbyPresence.offline;
    }).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final totalActive = activeIncoming.length + outgoingPending;
    if (totalActive == 0 && !_notificationsExpanded)
      return const SizedBox.shrink();

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOutExpo,
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        decoration: BoxDecoration(
          gradient: AppTheme.cardGradient,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.2),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // HEADER (Clickable to expand)
            InkWell(
              onTap: () => setState(
                  () => _notificationsExpanded = !_notificationsExpanded),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppTheme.accentCyan.withValues(alpha: 0.1),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        _notificationsExpanded
                            ? Icons.expand_less_rounded
                            : Icons.notifications_active_rounded,
                        color: AppTheme.accentCyan,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                'Multiplayer Requests',
                                style: GoogleFonts.fredoka(
                                  color: AppTheme.textPrimary,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (totalActive > 0) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 2),
                                  decoration: BoxDecoration(
                                    gradient: AppTheme.rainbowGradient,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    '$totalActive',
                                    style: GoogleFonts.fredoka(
                                      color: AppTheme.midnight,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (!_notificationsExpanded &&
                              activeIncoming.isNotEmpty)
                            Text(
                              'Challenge from ${activeIncoming.first.playerName}...',
                              style: GoogleFonts.baloo2(
                                color: AppTheme.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          if (!_notificationsExpanded &&
                              activeIncoming.isEmpty &&
                              outgoingPending > 0)
                            Text(
                              'Outbound request pending...',
                              style: GoogleFonts.baloo2(
                                color: AppTheme.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const Icon(Icons.keyboard_arrow_down_rounded,
                        color: AppTheme.textMuted),
                  ],
                ),
              ),
            ),

            // EXPANDED CONTENT
            if (_notificationsExpanded) ...[
              const Divider(height: 1, color: Colors.white10),
              if (activeIncoming.isEmpty && outgoingPending == 0)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'No active requests. Head to the Lobby to find players!',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.baloo2(color: AppTheme.textMuted),
                  ),
                ),
              ...activeIncoming
                  .map((req) => _buildChallengeItem(req, isIncoming: true)),
              ...multiplayerState.outgoingChallenges
                  .where((r) => r.status == 'pending' || r.status == 'queued')
                  .map((req) => _buildChallengeItem(req, isIncoming: false)),
              Padding(
                padding: const EdgeInsets.all(8.0),
                child: TextButton(
                  onPressed: () => context.push('/lobby'),
                  child: const Text('Go to Lobby 🌍'),
                ),
              ),
            ],
          ],
        ),
      ),
    ).animate().fadeIn(delay: 150.ms).slideY(begin: 0.1);
  }

  Widget _buildChallengeItem(ChallengeRequest req, {required bool isIncoming}) {
    final player =
        context.read<MultiplayerBloc>().state.availablePlayers.firstWhere(
              (p) => p.id == req.playerId,
              orElse: () => OnlineLobbyUser(
                  id: req.playerId,
                  name: req.playerName,
                  xp: 0,
                  presence: LobbyPresence.offline),
            );

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        children: [
          Row(
            children: [
              // Tiny presence indicator
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: player.presence == LobbyPresence.offline
                      ? Colors.grey
                      : AppTheme.accentCyan,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          req.playerName,
                          style: GoogleFonts.fredoka(
                            color: AppTheme.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '(${player.presenceLabel})',
                          style: GoogleFonts.baloo2(
                            color: player.isAvailable
                                ? AppTheme.accentCyan
                                : AppTheme.textMuted,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      req.summary,
                      style: GoogleFonts.baloo2(
                        color: AppTheme.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              if (isIncoming) ...[
                IconButton(
                  onPressed: () => context.read<MultiplayerBloc>().add(
                      MpAcceptChallengeEvent(req.playerId, requestId: req.id)),
                  icon: const Icon(Icons.check_circle_rounded,
                      color: AppTheme.accentCyan, size: 28),
                ),
                IconButton(
                  onPressed: () => context.read<MultiplayerBloc>().add(
                      MpDeclineChallengeEvent(req.playerId, requestId: req.id)),
                  icon: const Icon(Icons.cancel_rounded,
                      color: AppTheme.accentRed, size: 28),
                ),
              ] else ...[
                const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: AppTheme.accentCyan),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLowXPWarning(UserModel user) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.accentRed.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.accentRed.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded,
              color: AppTheme.accentRed, size: 36),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Negative XP Warning',
                  style: GoogleFonts.fredoka(
                    color: AppTheme.accentRed,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Your XP is critically low. Play Online Multiplayer mode and kindly request XP donations from other players to recover!',
                  style: GoogleFonts.baloo2(
                    color: AppTheme.textPrimary.withValues(alpha: 0.9),
                    fontSize: 14,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ).animate().fadeIn().slideY(begin: 0.1);
  }

  Widget _statItem(String value, String label, Color? color) {
    return Column(
      children: [
        Text(value,
            style: GoogleFonts.fredoka(
              color: color ?? AppTheme.textPrimary,
              fontSize: 22,
              fontWeight: FontWeight.w700,
            )),
        const SizedBox(height: 4),
        Text(label,
            style: GoogleFonts.baloo2(
                color: AppTheme.textSecondary, fontSize: 13)),
      ],
    );
  }

  Widget _divider() => Container(
        width: 1,
        height: 44,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.transparent,
              AppTheme.textMuted.withValues(alpha: 0.3),
              Colors.transparent
            ],
          ),
        ),
      );

  Widget _buildSectionTitle(String title, {bool showShare = false}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 14),
      child: Row(
        children: [
          Container(
            width: 5,
            height: 24,
            decoration: BoxDecoration(
              gradient: AppTheme.rainbowGradient,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(title,
                style: GoogleFonts.fredoka(
                  color: AppTheme.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                )),
          ),
          if (showShare)
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () {
                  final url = Uri.base.toString();
                  // Basic platform share or copy
                  _showShareOptions(context, url);
                },
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.goldPrimary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppTheme.goldPrimary.withValues(alpha: 0.3),
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.share_rounded,
                          color: AppTheme.goldPrimary, size: 18),
                      SizedBox(width: 6),
                      Text(
                        'Share',
                        style: TextStyle(
                          color: AppTheme.goldPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _showShareOptions(BuildContext context, String url) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.midnight,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Share Chess Master',
              style: GoogleFonts.fredoka(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Invite your friends to battle! ♟️',
              style: GoogleFonts.baloo2(color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 32),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _shareAction(
                  icon: Icons.copy_rounded,
                  label: 'Copy Link',
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: url));
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                          content: Text('Link copied to clipboard!')),
                    );
                  },
                ),
                _shareAction(
                  icon: Icons.qr_code_rounded,
                  label: 'QR Code',
                  onTap: () {
                    // Placeholder for QR
                    Navigator.pop(ctx);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _shareAction({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white10),
            ),
            child: Icon(icon, color: AppTheme.goldPrimary, size: 30),
          ),
          const SizedBox(height: 8),
          Text(label, style: GoogleFonts.baloo2(color: Colors.white)),
        ],
      ),
    );
  }

  Widget _buildModeCard({
    required String emoji,
    required String title,
    required String subtitle,
    required LinearGradient gradient,
    required Color shadowColor,
    required VoidCallback onTap,
    String? badgeText,
    int delay = 0,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          gradient: AppTheme.cardGradient,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
          boxShadow: [
            BoxShadow(
              color: shadowColor.withValues(alpha: 0.15),
              blurRadius: 20,
              offset: const Offset(0, 6),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.2),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(24),
            splashColor: shadowColor.withValues(alpha: 0.1),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
              child: Row(
                children: [
                  // Big gradient emoji container
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      gradient: gradient,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: shadowColor.withValues(alpha: 0.3),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Text(emoji, style: const TextStyle(fontSize: 34)),
                    ),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(title,
                                  style: GoogleFonts.fredoka(
                                    color: AppTheme.textPrimary,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w600,
                                  )),
                            ),
                            if (badgeText != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: shadowColor.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                      color:
                                          shadowColor.withValues(alpha: 0.28)),
                                ),
                                child: Text(
                                  badgeText,
                                  style: GoogleFonts.fredoka(
                                    color: shadowColor,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(subtitle,
                            style: GoogleFonts.baloo2(
                              color: AppTheme.textSecondary,
                              fontSize: 15,
                            )),
                      ],
                    ),
                  ),
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: shadowColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Icons.arrow_forward_ios_rounded,
                        color: shadowColor, size: 16),
                  ),
                ],
              ),
            ),
          ),
        ),
      ).animate().fadeIn(delay: delay.ms).slideX(begin: 0.05),
    );
  }

  Widget _buildDailyPuzzle() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2D1B69), Color(0xFF1A1A40)],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.lavender.withValues(alpha: 0.4)),
        boxShadow: [
          BoxShadow(
              color: AppTheme.lavender.withValues(alpha: 0.15), blurRadius: 20),
        ],
      ),
      child: Row(
        children: [
          const Text('🧩', style: TextStyle(fontSize: 48)),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('DAILY PUZZLE',
                    style: GoogleFonts.fredoka(
                      color: AppTheme.lavender,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.5,
                    )),
                Text('White to move and win!',
                    style: GoogleFonts.fredoka(
                      color: AppTheme.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    )),
                const SizedBox(height: 4),
                Text('Difficulty: ⭐⭐⭐',
                    style: GoogleFonts.baloo2(
                      color: AppTheme.textSecondary,
                      fontSize: 14,
                    )),
              ],
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.lavender,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
            ),
            onPressed: () async {
              final puzzle = await _puzzleRepository.getDailyPuzzle();
              if (mounted) {
                context.go('/game/play',
                    extra: GameConfig(
                      mode: GameMode.puzzle,
                      puzzle: puzzle,
                      playerColor: 'white',
                    ));
              }
            },
            child: Text('Solve!',
                style: GoogleFonts.fredoka(
                    fontWeight: FontWeight.w600, fontSize: 16)),
          ),
        ],
      ),
    ).animate().fadeIn(delay: 300.ms).slideY(begin: 0.1);
  }

  Widget _buildRecentGames(UserModel? user) {
    if (user == null) {
      return _emptyRecentGames('Sign in to see recent matches.');
    }

    final future =
        _recentGamesFuture ?? _gameRepository.getRecentGames(user.id, limit: 8);
    _recentGamesFuture = future;

    return FutureBuilder<List<GameModel>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Container(
            height: 110,
            margin: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: AppTheme.navyCard.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
            ),
            child:
                const Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }

        final games = snapshot.data ?? const <GameModel>[];
        if (games.isEmpty) {
          return _emptyRecentGames('No recent games. Start playing!');
        }

        return Container(
          height: 152,
          margin: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: AppTheme.navyCard.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
          ),
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            itemCount: games.length.clamp(0, 4),
            separatorBuilder: (_, __) =>
                const Divider(color: Colors.white10, height: 8),
            itemBuilder: (context, index) {
              final g = games[index];
              final outcome = _outcomeLabel(g, user.id);
              final cause = _causeLabel(g.termination);
              return Row(
                children: [
                  Text(outcome.$1, style: const TextStyle(fontSize: 18)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${g.mode} • ${outcome.$2}',
                          style: GoogleFonts.fredoka(
                              color: AppTheme.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          'Cause: $cause',
                          style: GoogleFonts.baloo2(
                              color: AppTheme.textMuted, fontSize: 12),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Widget _emptyRecentGames(String message) {
    return Container(
      height: 110,
      margin: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: AppTheme.navyCard.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
      ),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text('🕹️', style: TextStyle(fontSize: 32)),
            const SizedBox(height: 8),
            Text(
              message,
              style:
                  GoogleFonts.baloo2(color: AppTheme.textMuted, fontSize: 16),
            ),
          ],
        ),
      ),
    );
  }

  (String, String) _outcomeLabel(GameModel game, String userId) {
    if (game.status == 'abandoned') return ('⚠️', 'Abandoned');
    if (game.result == 'draw') return ('🤝', 'Draw');
    final isWhite = game.whiteUserId == userId;
    final win = game.result == 'white' ? isWhite : !isWhite;
    return win ? ('🏆', 'Win') : ('💥', 'Loss');
  }

  String _causeLabel(String? cause) {
    switch (cause) {
      case 'resignation_user_quit':
        return 'Opponent resigned';
      case 'agreement':
        return 'Draw agreement';
      case 'network_disconnect_or_app_crash':
      case 'network_disconnect':
        return 'Network disconnect/app crash';
      case null:
      case '':
        return 'Normal completion';
      default:
        return cause.replaceAll('_', ' ');
    }
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning ☀️';
    if (hour < 17) return 'Good afternoon 🌤️';
    return 'Good evening 🌙';
  }

  Widget _buildResumeCard() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppTheme.rainbowGradient,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
              color: AppTheme.goldPrimary.withValues(alpha: 0.3),
              blurRadius: 15,
              offset: const Offset(0, 5)),
        ],
      ),
      child: Row(
        children: [
          const Text('🔥', style: TextStyle(fontSize: 32)),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('UNFINISHED BATTLE!',
                    style: GoogleFonts.fredoka(
                        color: AppTheme.midnight,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2)),
                Text('Your last game is waiting...',
                    style: GoogleFonts.baloo2(
                        color: AppTheme.midnight.withValues(alpha: 0.8),
                        fontSize: 16,
                        fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.midnight,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
            onPressed: () => context.go('/game/play',
                extra: GameConfig(
                    mode: GameMode.singlePlayer,
                    activeGameId: _lastActiveGameId)),
            child: Text('RESUME',
                style: GoogleFonts.fredoka(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    ).animate().shimmer(duration: 2.seconds).scale(
        begin: const Offset(0.95, 0.95),
        duration: 400.ms,
        curve: Curves.easeOutBack);
  }
}
