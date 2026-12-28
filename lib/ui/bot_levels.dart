import 'package:flutter/material.dart';

import '../game/bot.dart';
import 'card_widgets.dart';
import 'panels.dart';
import 'strings.dart';
import 'theme.dart';

/// Opens the choice between the three levels when [child] is tapped.
class LevelMenu extends StatelessWidget {
  const LevelMenu({
    super.key,
    required this.level,
    required this.onChanged,
    required this.child,
  });

  final BotLevel level;
  final ValueChanged<BotLevel> onChanged;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return PopupMenuButton<BotLevel>(
      tooltip: s.botLevel,
      initialValue: level,
      onSelected: onChanged,
      borderRadius: BorderRadius.circular(AppTokens.radius),
      color: context.colors.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        side: BorderSide(color: context.tokens.hairline),
      ),
      itemBuilder: (context) => [
        for (final l in BotLevel.values)
          PopupMenuItem(
            value: l,
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.base,
              vertical: AppTokens.sm,
            ),
            child: Row(
              children: [
                ExcludeSemantics(child: BotIcon(size: 28, level: l)),
                const SizedBox(width: AppTokens.md),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(s.level(l), style: context.text.titleMedium),
                      Text(
                        s.levelHint(l),
                        style: context.text.bodySmall!.copyWith(
                          color: context.colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
      child: child,
    );
  }
}

/// The three bots of the next game, as they will sit around the table.
class Opponents extends StatelessWidget {
  const Opponents(this.levels, {super.key, required this.onChanged});

  /// In the order of play, which goes to the right.
  final List<BotLevel> levels;
  final void Function(int bot, BotLevel level) onChanged;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppTokens.sm,
      children: [
        for (final (bot, place) in [
          (2, s.onTheLeft),
          (1, s.across),
          (0, s.onTheRight),
        ])
          LevelMenu(
            level: levels[bot],
            onChanged: (level) => onChanged(bot, level),
            child: _Opponent(place, levels[bot]),
          ),
      ],
    );
  }
}

class _Opponent extends StatelessWidget {
  const _Opponent(this.place, this.level);
  final String place;
  final BotLevel level;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Panel(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.base,
        vertical: AppTokens.md,
      ),
      child: Row(
        children: [
          ExcludeSemantics(child: BotIcon(size: 30, level: level)),
          const SizedBox(width: AppTokens.base),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  place,
                  style: context.text.bodySmall!.copyWith(
                    color: context.colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                LevelLabel(Strings.of(context).level(level)),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// A level that can be changed.
class LevelLabel extends StatelessWidget {
  const LevelLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(child: Text(text, style: context.text.titleSmall)),
      Icon(
        Icons.arrow_drop_down_rounded,
        size: 20,
        color: context.colors.primary,
      ),
    ],
  );
}
