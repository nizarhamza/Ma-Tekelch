import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:yakel/game/bot.dart';
import 'package:yakel/game/cards.dart';
import 'package:yakel/game/engine.dart';

void main() {
  test('bot beats random players and answers quickly', () {
    final totals = [0, 0, 0, 0];
    var slowest = Duration.zero;
    var wins = 0;
    const games = 12;
    for (var seed = 0; seed < games; seed++) {
      final r = Random(seed);
      final bot = Bot(random: r);
      final g = GameEngine(random: r);
      while (g.phase != Phase.gameDone) {
        switch (g.phase) {
          case Phase.choosing:
            final left = g.modesLeft(g.chooser);
            g.chooseMode(
              g.chooser,
              g.chooser == 0
                  ? bot.chooseMode(g.viewFor(0))
                  : left[r.nextInt(left.length)],
            );
          case Phase.playing:
            final seat = g.turn;
            if (seat == 0) {
              final watch = Stopwatch()..start();
              final card = bot.chooseCard(g.viewFor(0));
              if (watch.elapsed > slowest) slowest = watch.elapsed;
              g.playCard(0, card);
            } else {
              final legal = legalCards(g.hands[seat], g.trick);
              g.playCard(seat, legal[r.nextInt(legal.length)]);
            }
          case Phase.trickDone:
            g.collectTrick();
          case Phase.roundDone:
            g.nextRound();
          case Phase.gameDone:
            break;
        }
      }
      for (var s = 0; s < 4; s++) {
        totals[s] += g.scores[s];
      }
      if (g.viewFor(0).winners.contains(0)) wins++;
    }
    // ignore: avoid_print
    print(
      'average points: ${[for (final t in totals) t ~/ games]}, '
      'bot wins $wins/$games, slowest move ${slowest.inMilliseconds} ms',
    );
    expect(wins, greaterThanOrEqualTo(9));
    expect(slowest.inMilliseconds, lessThan(1000));
  });

  test('bot throws the king of hearts away as soon as it can', () {
    final json = GameEngine(random: Random(1)).toJson();
    // Seat 1 has no spades, so it may discard on the spade lead.
    // The 7 of hearts is still out, so keeping the king is dangerous.
    json['hands'] = [
      [8, 9],
      [PlayingCard.kingOfHearts.id, 24],
      [10, 0],
      [12, 13],
    ];
    json['chooser'] = 0;
    json['turn'] = 0;
    json['past'] = [
      for (final ids in [
        [11, 1, 2, 3],
        [4, 6, 7, 14],
        [15, 16, 17, 18],
        [19, 20, 21, 22],
        [23, 25, 26, 27],
        [28, 29, 30, 31],
      ])
        [
          for (var s = 0; s < 4; s++) [s, ids[s]],
        ],
    ];
    final g = GameEngine.fromJson(json);
    g.chooseMode(0, GameMode.king);
    g.playCard(0, PlayingCard.fromId(8));
    expect(
      Bot(random: Random(1)).chooseCard(g.viewFor(1)),
      PlayingCard.kingOfHearts,
    );
  });
}
