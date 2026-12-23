import 'package:flutter/material.dart';

import '../game/cards.dart';
import '../settings.dart';
import 'card_widgets.dart';
import 'mode_icon.dart';
import 'panels.dart';
import 'score_chart.dart';
import 'strings.dart';
import 'theme.dart';

/// Everything known about the finished games on this phone.
class StatsView extends StatelessWidget {
  const StatsView(this.settings, {super.key});
  final Settings settings;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final stats = settings.stats;
    final modes = [for (final m in GameMode.values) stats.averageIn(m)];
    final worst = modes.reduce((a, b) => a > b ? a : b);
    final figures = [
      Figure(s.games, '${stats.played}'),
      Figure(s.winsLabel, '${stats.wins}', note: '${stats.winRate}%'),
      Figure(s.average, '${stats.average}'),
      Figure(s.best, '${stats.best}'),
    ];
    return ListView(
      padding: const EdgeInsets.all(AppTokens.base),
      children: [
        Text(s.yourProgress, style: context.text.headlineMedium),
        const SizedBox(height: AppTokens.base),
        if (stats.isEmpty)
          const NoStats()
        else ...[
          Panel(
            child: Column(
              children: [
                for (var i = 0; i < 4; i += 2) ...[
                  if (i > 0) const Divider(height: AppTokens.lg),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: figures[i]),
                      const SizedBox(width: AppTokens.md),
                      Expanded(child: figures[i + 1]),
                    ],
                  ),
                ],
              ],
            ),
          ),
          SectionLabel(s.scoreCurve),
          Panel(child: ScoreChart(stats.latest(20))),
          SectionLabel(s.placesTitle),
          Panel(
            child: Column(
              children: [
                for (final (i, count) in stats.places.indexed)
                  StatBar(
                    leading: ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 32),
                      child: Text(
                        s.place(i + 1),
                        style: context.text.titleMedium,
                      ),
                    ),
                    label: '',
                    value: count,
                    max: stats.played,
                  ),
              ],
            ),
          ),
          SectionLabel(s.eatenByMode),
          Panel(
            child: Column(
              children: [
                for (final m in GameMode.values)
                  StatBar(
                    leading: ModeIcon(m, size: 36),
                    label: s.mode(m),
                    value: modes[m.index],
                    max: worst,
                  ),
              ],
            ),
          ),
          SectionLabel(s.history),
          for (final g in stats.latest(10).reversed)
            Padding(
              padding: const EdgeInsets.only(bottom: AppTokens.sm),
              child: MergeSemantics(
                child: Panel(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTokens.base,
                    vertical: AppTokens.md,
                  ),
                  child: Row(
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 44),
                        child: Text(
                          s.place(g.place),
                          style: context.text.titleLarge!.copyWith(
                            color: g.won ? context.colors.primary : null,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              g.online ? s.online : s.offline,
                              style: context.text.titleSmall,
                            ),
                            Text(
                              s.date(g.date),
                              style: context.text.bodySmall!.copyWith(
                                color: context.colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text('${g.score}', style: context.text.titleMedium),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

/// Shown instead of figures until a first game is finished.
class NoStats extends StatelessWidget {
  const NoStats({super.key});

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return Panel(
      child: Row(
        children: [
          CrownIcon(size: 36, color: context.colors.outline),
          const SizedBox(width: AppTokens.base),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.noStatsTitle, style: context.text.titleMedium),
                const SizedBox(height: 2),
                Text(
                  s.noStatsBody,
                  style: context.text.bodyMedium!.copyWith(
                    color: context.colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
