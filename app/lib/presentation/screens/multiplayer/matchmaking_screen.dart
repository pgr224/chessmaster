import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../blocs/multiplayer/multiplayer_bloc.dart';

/// Retain the old route for bookmarked links. Normal search stays in the lobby.
class MatchmakingScreen extends StatefulWidget {
  const MatchmakingScreen({super.key});

  @override
  State<MatchmakingScreen> createState() => _MatchmakingScreenState();
}

class _MatchmakingScreenState extends State<MatchmakingScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _route(context.read<MultiplayerBloc>().state);
    });
  }

  void _route(MultiplayerState state) {
    if (state.status == MultiplayerStatus.matchmaking) return;
    context.go(state.status == MultiplayerStatus.inGame && state.gameId != null
        ? '/room/${state.gameId}'
        : '/lobby');
  }

  @override
  Widget build(BuildContext context) =>
      BlocListener<MultiplayerBloc, MultiplayerState>(
          listener: (_, state) => _route(state),
          child: const MatchSearchView());
}

class MatchSearchView extends StatefulWidget {
  const MatchSearchView({super.key});

  @override
  State<MatchSearchView> createState() => _MatchSearchViewState();
}

class _MatchSearchViewState extends State<MatchSearchView> {
  late final Timer _timer;
  int _elapsed = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
        const Duration(seconds: 1), (t) => setState(() => _elapsed = t.tick));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  void _cancel() =>
      context.read<MultiplayerBloc>().add(MpCancelMatchmakingEvent());

  @override
  Widget build(BuildContext context) {
    final state = context.watch<MultiplayerBloc>().state;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _cancel();
      },
      child: Scaffold(
        backgroundColor: AppTheme.midnight,
        body: SafeArea(
            child: Center(
                child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox.square(
                dimension: 80,
                child: Stack(alignment: Alignment.center, children: [
                  Positioned.fill(
                      child: CircularProgressIndicator(
                          color: AppTheme.goldPrimary)),
                  Icon(Icons.search_rounded,
                      size: 36, color: AppTheme.goldPrimary),
                ])),
            const SizedBox(height: 32),
            Text(
                state.connectionError == null
                    ? 'Finding an opponent'
                    : 'Search interrupted',
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 24)),
            const SizedBox(height: 10),
            Text('Standard · ${state.selectedTimeControl}',
                style:
                    const TextStyle(color: AppTheme.accentCyan, fontSize: 18)),
            const SizedBox(height: 16),
            Text(
                '${_elapsed ~/ 60}:${(_elapsed % 60).toString().padLeft(2, '0')}',
                style:
                    const TextStyle(fontSize: 36, fontWeight: FontWeight.bold)),
            if (state.connectionError != null) ...[
              Text(state.connectionError!, textAlign: TextAlign.center),
              TextButton(
                  onPressed: () =>
                      context.read<MultiplayerBloc>().add(MpReconnectEvent()),
                  child: const Text('Retry connection')),
            ] else ...[
              Text('${state.searchingCount} others searching across all clocks',
                  textAlign: TextAlign.center),
              if (_elapsed >= 20)
                const Text('Try another clock or challenge a player directly.',
                    textAlign: TextAlign.center),
            ],
            const SizedBox(height: 24),
            OutlinedButton.icon(
                onPressed: _cancel,
                icon: const Icon(Icons.close),
                label: const Text('Cancel search')),
          ]),
        ))),
      ),
    );
  }
}
