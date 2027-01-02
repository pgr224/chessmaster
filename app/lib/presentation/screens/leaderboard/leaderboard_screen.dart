import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/injection_container.dart' as di;
import '../../../core/theme/app_theme.dart';
import '../../../data/models/online_standing.dart';
import '../../../data/services/elo_service.dart';
import '../../../data/services/mission_service.dart';
import '../../blocs/auth/auth_bloc.dart';
import '../../widgets/online_standing_card.dart';

class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({super.key});

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  List<OnlineStanding>? _players;
  OnlineStanding? _me;
  String? _bounty;
  String? _error;
  bool _loading = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 45), (_) {
      if (ModalRoute.of(context)?.isCurrent == true) _refresh();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_loading) return;
    final auth = context.read<AuthBloc>().state;
    if (auth is! AuthAuthenticatedState || auth.user.isGuest) {
      setState(() => _error = 'Sign in to see global rankings.');
      return;
    }
    setState(() => _loading = true);
    try {
      final dio = di.sl<Dio>();
      final response = await dio.get<Map<String, dynamic>>('/api/leaderboard',
          queryParameters: {'type': 'elo', 'limit': 50});
      final list = response.data?['leaderboard'];
      if (response.statusCode != 200 || list is! List) {
        throw const FormatException();
      }
      final players = list
          .whereType<Map<String, dynamic>>()
          .map(OnlineStanding.fromJson)
          .where((p) => p.rank > 0 && p.games != 0)
          .toList();
      // Use the visible row when possible so a concurrent result never
      // produces two different ranks on the same screen.
      var me = players.where((p) => p.id == auth.user.id).firstOrNull;
      if (me == null) {
        try {
          me = await OnlineStanding.fetch(dio, auth.user.id);
        } on Exception {
          // A personal rank failure should leave the public list usable.
        }
      }
      if (!mounted) return;
      setState(() {
        _players = players;
        _me = me;
        _error = null;
      });
      unawaited(_refreshBounty());
    } on Exception {
      if (mounted) setState(() => _error = 'Could not refresh rankings.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refreshBounty() async {
    try {
      final id = await di.sl<MissionService>().refreshBounty();
      if (mounted) setState(() => _bounty = id);
    } on Exception {
      if (mounted) setState(() => _bounty = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final players = _players ?? const <OnlineStanding>[];
    return Scaffold(
      backgroundColor: AppTheme.midnight,
      appBar: AppBar(title: const Text('Global rankings'), actions: [
        IconButton(
            tooltip: 'Refresh rankings',
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh)),
      ]),
      body: SafeArea(
          child: Center(
              child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                if (_loading) const LinearProgressIndicator(),
                if (_error != null)
                  ListTile(
                      title: Text(_error!),
                      trailing: TextButton(
                          onPressed: _refresh, child: const Text('Retry'))),
                if (_me != null)
                  OnlineStandingCard(player: _me!)
                else if (_players != null && !_loading)
                  const Text('Your rank is unavailable.'),
                const SizedBox(height: 16),
                const Text('Top 50 by Elo',
                    style: TextStyle(
                        color: AppTheme.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.bold)),
                const Text(
                    'Online battles and tournaments count. Higher XP breaks Elo ties.',
                    style: TextStyle(color: AppTheme.textSecondary)),
                const SizedBox(height: 12),
                if (_players != null && players.isEmpty)
                  const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(child: Text('No ranked players yet.'))),
                if (_me?.rank == 0 || _players?.isEmpty == true)
                  FilledButton(
                      onPressed: () => context.push('/lobby'),
                      child: const Text('Play online')),
                for (final player in players) _row(player),
              ],
            )),
      ))),
    );
  }

  Widget _row(OnlineStanding p) {
    final mine = p.id == _me?.id;
    final color = switch (p.rank) {
      1 => AppTheme.goldPrimary,
      2 => const Color(0xffcbd5e1),
      3 => const Color(0xffe6a674),
      _ => AppTheme.textSecondary,
    };
    return Material(
      color: mine
          ? AppTheme.accentCyan.withValues(alpha: 0.1)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        leading: Text('#${p.rank}',
            style: TextStyle(
                color: color, fontSize: 17, fontWeight: FontWeight.bold)),
        title: Row(children: [
          Flexible(
              child: Text(p.username,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold))),
          if (mine)
            const Text('  You',
                style: TextStyle(color: AppTheme.accentCyan, fontSize: 12)),
          if (p.id == _bounty)
            const Tooltip(
                message: 'Bounty target • +50% XP for a win',
                child: Icon(Icons.gps_fixed,
                    color: AppTheme.goldPrimary, size: 18)),
          if (p.hunter)
            const Tooltip(
                message: 'Bounty hunter',
                child: Icon(Icons.military_tech,
                    color: AppTheme.accentOrange, size: 18)),
        ]),
        subtitle: Text(
            p.games == null
                ? EloService.getRankTitle(p.elo)
                : '${p.wins ?? 0} wins · ${p.games} games',
            style: const TextStyle(color: AppTheme.textSecondary)),
        trailing: Text('${p.elo} Elo',
            style: const TextStyle(
                color: AppTheme.goldPrimary,
                fontWeight: FontWeight.bold,
                fontSize: 16)),
        onTap: () => _details(p),
      ),
    );
  }

  void _details(OnlineStanding p) {
    showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        backgroundColor: AppTheme.navyCard,
        builder: (context) => SafeArea(
                child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('#${p.rank}  ${p.username}',
                        style: const TextStyle(
                            fontSize: 22, fontWeight: FontWeight.bold)),
                    Text('${EloService.getRankTitle(p.elo)} · ${p.elo} Elo',
                        style: const TextStyle(color: AppTheme.goldPrimary)),
                    const Divider(),
                    if (p.games != null && p.games! > 0) ...[
                      Text('${p.wins ?? 0} wins in ${p.games} online games'),
                      Text(
                          'Win rate  ${(100 * (p.wins ?? 0) / p.games!).toStringAsFixed(1)}%'),
                    ],
                    const Divider(),
                    const Text('All modes',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    Text(
                        '${p.totalWins} wins · ${p.totalDraws} draws · ${p.totalLosses} losses'),
                    Text('Best streak  ${p.bestStreak}'),
                    Text('Total XP  ${p.xp}'),
                    const SizedBox(height: 14),
                    OutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Close')),
                  ]),
            )));
  }
}
