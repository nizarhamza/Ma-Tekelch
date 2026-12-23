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
    final stacked = AppTokens.stacked(context);
    final tiles = [
      for (final (bot, place) in [
        (2, s.onTheLeft),
        (1, s.across),
        (0, s.onTheRight),
      ])
        LevelMenu(
          level: levels[bot],
          onChanged: (level) => onChanged(bot, level),
          child: _Opponent(place, levels[bot], wide: stacked),
        ),
    ];
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppTokens.sm,
        children: tiles,
      );
    }
    return Row(
      spacing: AppTokens.sm,
      children: [for (final tile in tiles) Expanded(child: tile)],
    );
  }
}

class _Opponent extends StatelessWidget {
  const _Opponent(this.place, this.level, {required this.wide});
  final String place;
  final BotLevel level;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final icon = ExcludeSemantics(child: BotIcon(size: 30, level: level));
    final texts = Column(
      crossAxisAlignment: wide
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        Text(
          place,
          style: context.text.bodySmall!.copyWith(
            color: context.colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        LevelLabel(s.level(level)),
      ],
    );
    return MergeSemantics(
      child: Panel(
        padding: const EdgeInsets.symmetric(
          horizontal: AppTokens.sm,
          vertical: AppTokens.md,
        ),
        child: wide
            ? Row(
                children: [
                  const SizedBox(width: AppTokens.sm),
                  icon,
                  const SizedBox(width: AppTokens.base),
                  Expanded(child: texts),
                ],
              )
            : Column(
                children: [
                  icon,
                  const SizedBox(height: AppTokens.sm),
                  texts,
                ],
              ),
      ),
    );
  }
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
