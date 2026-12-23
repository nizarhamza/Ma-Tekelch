import 'package:flutter/material.dart';

import '../game/cards.dart';
import '../game/engine.dart';
import '../session/session.dart';
import 'card_widgets.dart';
import 'mode_icon.dart';
import 'room_tools.dart';
import 'strings.dart';
import 'table_view.dart';
import 'theme.dart';

/// Shown in the middle of the table after a round and at the end of the game.
class ResultPanel extends StatelessWidget {
  const ResultPanel(this.session, {super.key, required this.onHome});
  final GameSession session;
  final VoidCallback onHome;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final view = session.view!;
    final over = view.phase == Phase.gameDone;
    final last = view.history.last;
    final totals = view.liveScores;
    final winners = view.winners;
    final order = [0, 1, 2, 3]..sort((a, b) => totals[a].compareTo(totals[b]));
    final title = !over
        ? s.roundOver
        : winners.contains(view.seat) && winners.length == 1
        ? s.youWin
        : s.wins(winners.map((w) => session.seats[w].name).join(', '));
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: AppTokens.md),
        child: Container(
          padding: const EdgeInsets.all(AppTokens.base),
          decoration: BoxDecoration(
            color: context.tokens.panelBottom,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: context.tokens.hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (over) ...[
                const Center(
                  child: ExcludeSemantics(child: CrownIcon(size: 44)),
                ),
                const SizedBox(height: AppTokens.sm),
              ],
              Text(
                title,
                textAlign: TextAlign.center,
                style: context.text.headlineSmall!.copyWith(
                  color: over ? context.colors.primary : null,
                ),
              ),
              const SizedBox(height: AppTokens.md),
              for (final (place, seat) in order.indexed)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppTokens.xs),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 24,
                        child: Text(
                          '${place + 1}',
                          style: context.text.bodyMedium!.copyWith(
                            color: context.colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          session.seats[seat].name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.titleMedium!.copyWith(
                            color: seat == view.seat
                                ? context.colors.primary
                                : null,
                          ),
                        ),
                      ),
                      if (last.chooser == seat) const DoubleTag(),
                      SizedBox(
                        width: 56,
                        child: Text(
                          '+${last.points[seat]}',
                          textAlign: TextAlign.end,
                          style: context.text.bodyLarge!.copyWith(
                            color: last.points[seat] > 0
                                ? context.colors.error
                                : context.colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 60,
                        child: Text(
                          '${totals[seat]}',
                          textAlign: TextAlign.end,
                          style: context.text.titleMedium,
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: AppTokens.md),
              if (over) ...[
                if (session.isHost)
                  FilledButton(
                    onPressed: session.playAgain,
                    child: Text(s.playAgain),
                  )
                else
                  Text(
                    s.waitingAgain,
                    textAlign: TextAlign.center,
                    style: context.text.bodyMedium,
                  ),
                const SizedBox(height: AppTokens.sm),
                OutlinedButton(onPressed: onHome, child: Text(s.home)),
              ] else ...[
                if (session.isHost)
                  FilledButton(
                    onPressed: session.nextRound,
                    child: Text(s.nextRound),
                  ),
                Countdown(
                  session,
                  builder: (context, seconds) => seconds == null
                      ? session.isHost
                            ? const SizedBox.shrink()
                            : Text(
                                s.waitingNext,
                                textAlign: TextAlign.center,
                                style: context.text.bodyMedium,
                              )
                      : Padding(
                          padding: EdgeInsets.only(
                            top: session.isHost ? AppTokens.sm : 0,
                          ),
                          child: Text(
                            s.nextIn(seconds),
                            textAlign: TextAlign.center,
                            style: context.text.bodyMedium,
                          ),
                        ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

void showScores(BuildContext context, GameSession session) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 520),
      builder: (context) => ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          if (session.view == null) {
            // The host went back to the room, where there are no scores.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!context.mounted) return;
              final route = ModalRoute.of(context);
              if (route?.isActive ?? false) {
                Navigator.of(context).removeRoute(route!);
              }
            });
            return const SizedBox.shrink();
          }
          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.7,
            maxChildSize: 0.95,
            builder: (_, controller) => _ScoreTable(session, controller),
          );
        },
      ),
    );

class _ScoreTable extends StatelessWidget {
  const _ScoreTable(this.session, this.controller);
  final GameSession session;
  final ScrollController controller;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final view = session.view!;
    final seats = [for (var i = 0; i < 4; i++) (view.seat + i) % 4];
    final muted = context.colors.onSurfaceVariant;

    Widget row(Widget first, Widget Function(int seat) cell) => Padding(
      padding: const EdgeInsets.symmetric(vertical: AppTokens.xs),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            child: Align(alignment: Alignment.centerLeft, child: first),
          ),
          for (final seat in seats) Expanded(child: Center(child: cell(seat))),
        ],
      ),
    );

    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(
        AppTokens.base,
        0,
        AppTokens.base,
        AppTokens.xl,
      ),
      children: [
        Text(s.scores, style: context.text.headlineMedium),
        const SizedBox(height: AppTokens.md),
        row(
          const SizedBox(),
          (seat) => Text(
            session.seats[seat].name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.text.titleSmall!.copyWith(
              color: seat == view.seat ? context.colors.primary : null,
            ),
          ),
        ),
        row(
          Text(s.total, style: context.text.titleSmall, maxLines: 1),
          (seat) =>
              Text('${view.liveScores[seat]}', style: context.text.titleLarge),
        ),
        const Divider(),
        for (final RoundResult r in view.history.reversed)
          row(
            Semantics(
              label: s.mode(r.mode),
              excludeSemantics: true,
              child: ModeIcon(r.mode, size: 28),
            ),
            (seat) => Text(
              r.chooser == seat
                  ? '${r.points[seat]} (x2)'
                  : '${r.points[seat]}',
              style: context.text.bodyLarge!.copyWith(
                color: r.points[seat] > 0 ? context.colors.error : muted,
              ),
            ),
          ),
        const SizedBox(height: AppTokens.base),
        Text(s.modesLeft, style: context.text.titleMedium),
        for (final m in GameMode.values)
          row(
            Semantics(
              label: s.mode(m),
              excludeSemantics: true,
              child: ModeIcon(m, size: 28),
            ),
            (seat) {
              final left =
                  view.modesLeft(seat).contains(m) &&
                  !(view.chooser == seat && view.mode == m);
              return Icon(
                left ? Icons.circle_outlined : Icons.check_circle_rounded,
                size: 20,
                semanticLabel: left ? s.modesLeft : s.used,
                color: left ? context.colors.primary : context.colors.outline,
              );
            },
          ),
      ],
    );
  }
}
