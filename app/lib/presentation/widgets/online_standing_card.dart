import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/online_standing.dart';

class OnlineStandingCard extends StatelessWidget {
  const OnlineStandingCard(
      {super.key, required this.player, this.onTap, this.showGoal = false});
  final OnlineStanding player;
  final VoidCallback? onTap;
  final bool showGoal;

  @override
  Widget build(BuildContext context) {
    final progress = player.dailyProgress;
    return Material(
      color: AppTheme.navyCard,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.emoji_events_rounded,
                  color: AppTheme.goldPrimary),
              const SizedBox(width: 10),
              Expanded(
                  child: Text(
                      player.rank > 0
                          ? 'Your rank  #${player.rank}'
                          : 'Unranked',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                          color: AppTheme.textPrimary))),
              Text('${player.elo} Elo',
                  style: const TextStyle(
                      color: AppTheme.goldPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.bold)),
              if (onTap != null)
                const Icon(Icons.chevron_right, color: AppTheme.textMuted),
            ]),
            if (player.rank == 0)
              const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('Finish one online game to earn a rank.',
                      style: TextStyle(color: AppTheme.textSecondary))),
            if (showGoal && progress != null) ...[
              const Divider(height: 26, color: Colors.white12),
              Row(children: [
                Expanded(
                    child: Text(
                        progress == 3
                            ? 'Daily goal complete'
                            : 'Play 3 online games today',
                        style: const TextStyle(
                            color: AppTheme.textPrimary,
                            fontWeight: FontWeight.w600))),
                Text('$progress / 3',
                    style: const TextStyle(color: AppTheme.accentCyan)),
              ]),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                  value: progress / 3,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(4),
                  backgroundColor: Colors.white12,
                  color: AppTheme.accentCyan),
              const SizedBox(height: 8),
              const Text('Resets at 00:00 UTC',
                  style:
                      TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
            ],
            if (showGoal && player.form.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('Latest first',
                        style: TextStyle(color: AppTheme.textSecondary)),
                    for (final outcome in player.form)
                      CircleAvatar(
                          radius: 13,
                          backgroundColor: switch (outcome) {
                            'W' => AppTheme.accentGreen,
                            'L' => AppTheme.accentRed,
                            _ => AppTheme.skyBlue
                          },
                          child: Text(outcome,
                              semanticsLabel: switch (outcome) {
                                'W' => 'Win',
                                'L' => 'Loss',
                                _ => 'Draw'
                              },
                              style: const TextStyle(
                                  color: AppTheme.midnight,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13))),
                  ]),
            ],
          ]),
        ),
      ),
    );
  }
}
