import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:yakel/game/cards.dart';
import 'package:yakel/game/engine.dart';

PlayingCard c(Suit s, Rank r) => PlayingCard(s, r);

/// Plays random legal cards until the round ends.
void playRound(GameEngine g, Random r, GameMode mode) {
  g.chooseMode(g.chooser, mode);
  while (g.phase == Phase.playing || g.phase == Phase.trickDone) {
    if (g.phase == Phase.trickDone) {
      g.collectTrick();
      continue;
    }
    final legal = legalCards(g.hands[g.turn], g.trick);
    g.playCard(g.turn, legal[r.nextInt(legal.length)]);
  }
}

/// Seat 0 holds all hearts, 1 all spades, 2 all diamonds, 3 all clubs.
GameEngine oneSuitEach({required int chooser}) {
  final json = GameEngine(random: Random(1)).toJson();
  json['hands'] = [
    for (var s = 0; s < 4; s++) [for (var i = 0; i < 8; i++) s * 8 + i],
  ];
  json['chooser'] = chooser;
  json['turn'] = chooser;
  return GameEngine.fromJson(json);
}

void main() {
  group('cards', () {
    test('rank order is 7 8 9 V D R 10 A', () {
      final trick = [
        PlayedCard(0, c(Suit.spades, Rank.king)),
        PlayedCard(1, c(Suit.spades, Rank.ten)),
        PlayedCard(2, c(Suit.spades, Rank.queen)),
        PlayedCard(3, c(Suit.spades, Rank.nine)),
      ];
      expect(trickWinner(trick), 1);
      trick[3] = PlayedCard(3, c(Suit.spades, Rank.ace));
      expect(trickWinner(trick), 3);
    });

    test('a higher card of another suit does not win', () {
      expect(
        trickWinner([
          PlayedCard(2, c(Suit.clubs, Rank.seven)),
          PlayedCard(3, c(Suit.hearts, Rank.ace)),
          PlayedCard(0, c(Suit.diamonds, Rank.ace)),
          PlayedCard(1, c(Suit.spades, Rank.ace)),
        ]),
        2,
      );
    });

    test('must follow suit when possible, otherwise anything goes', () {
      final hand = [c(Suit.hearts, Rank.ace), c(Suit.clubs, Rank.seven)];
      final clubs = [PlayedCard(0, c(Suit.clubs, Rank.ace))];
      final spades = [PlayedCard(0, c(Suit.spades, Rank.ace))];
      expect(legalCards(hand, clubs), [c(Suit.clubs, Rank.seven)]);
      expect(legalCards(hand, spades), hand);
    });

    test('named cards', () {
      expect(PlayingCard.sevenOfHearts, c(Suit.hearts, Rank.seven));
      expect(PlayingCard.kingOfHearts, c(Suit.hearts, Rank.king));
      expect(PlayingCard.kingOfHearts.isKingOfHearts, isTrue);
    });
  });

  group('scoring', () {
    final all = PlayingCard.deck();
    test('whole deck per mode', () {
      int total(GameMode m) => trickPoints(m, all, isLastTrick: true);
      expect(total(GameMode.dineri), 80);
      expect(total(GameMode.king), 75);
      expect(total(GameMode.dames), 100);
      expect(total(GameMode.last), 100);
      expect(total(GameMode.generale), 355);
    });

    test('queen of diamonds counts twice in generale', () {
      expect(
        trickPoints(GameMode.generale, [
          c(Suit.diamonds, Rank.queen),
        ], isLastTrick: false),
        35,
      );
    });

    test('the chooser pays double, in every mode', () {
      for (final m in GameMode.values) {
        // The chooser leads a suit nobody else holds, so they eat everything.
        final g = oneSuitEach(chooser: 0);
        playRound(g, Random(3), m);
        final normal = trickPoints(m, all, isLastTrick: true);
        expect(g.history.single.points, [normal * 2, 0, 0, 0], reason: '$m');
      }
    });

    test('another player pays the normal price', () {
      // Seat 1 chooses and leads. Give seat 2 the higher spade.
      final json = oneSuitEach(chooser: 1).toJson();
      json['hands'] = [
        [0],
        [8],
        [15],
        [24],
      ];
      json['past'] = [
        for (var i = 0; i < 7; i++)
          [
            for (var s = 0; s < 4; s++) [s, 0],
          ],
      ];
      final g = GameEngine.fromJson(json);
      playRound(g, Random(1), GameMode.last);
      expect(g.history.single.points, [0, 0, 100, 0]);
    });
  });

  group('round flow', () {
    test('the 7 of hearts chooses first and leads, then the right', () {
      for (var seed = 0; seed < 50; seed++) {
        final r = Random(seed);
        final g = GameEngine(random: r);
        final first = g.chooser;
        expect(g.hands[first], contains(PlayingCard.sevenOfHearts));
        playRound(g, r, g.modesLeft(first).first);
        g.nextRound();
        expect(g.chooser, (first + 1) % 4);
        expect(g.turn, g.chooser);
      }
    });

    test('king round stops as soon as the king is eaten', () {
      for (var seed = 0; seed < 50; seed++) {
        final r = Random(seed);
        final g = GameEngine(random: r);
        playRound(g, r, GameMode.king);
        expect(g.pastTricks.last.any((p) => p.card.isKingOfHearts), isTrue);
      }
    });

    test('last and generale always play 8 tricks', () {
      for (final m in [GameMode.last, GameMode.generale]) {
        final r = Random(5);
        final g = GameEngine(random: r);
        playRound(g, r, m);
        expect(g.pastTricks, hasLength(8));
      }
    });

    test('illegal actions are refused', () {
      final g = oneSuitEach(chooser: 0);
      expect(
        () => g.playCard(0, g.hands[0].first),
        throwsA(isA<IllegalMove>()),
      );
      expect(() => g.chooseMode(1, GameMode.king), throwsA(isA<IllegalMove>()));
      g.chooseMode(0, GameMode.king);
      expect(
        () => g.playCard(1, g.hands[1].first),
        throwsA(isA<IllegalMove>()),
      );
      expect(
        () => g.playCard(0, g.hands[1].first),
        throwsA(isA<IllegalMove>()),
      );
      expect(g.collectTrick, throwsA(isA<IllegalMove>()));
      expect(g.nextRound, throwsA(isA<IllegalMove>()));
    });
  });

  test(
    '300 full games: 20 rounds, each mode once per player, points add up',
    () {
      for (var seed = 0; seed < 300; seed++) {
        final r = Random(seed);
        var g = GameEngine(random: r);
        while (g.phase != Phase.gameDone) {
          final left = g.modesLeft(g.chooser);
          playRound(g, r, left[r.nextInt(left.length)]);
          final last = g.history.last;
          final base = switch (last.mode) {
            GameMode.dineri => 80,
            GameMode.king => 75,
            GameMode.dames || GameMode.last => 100,
            GameMode.generale => 355,
          };
          // Undo the chooser's doubling, then nothing may be lost or added.
          final sum = last.points.reduce((a, b) => a + b);
          expect(sum - last.points[last.chooser] ~/ 2, base);
          if (g.phase == Phase.roundDone) g.nextRound();
          // Saving and loading at any point changes nothing.
          final text = jsonEncode(g.toJson());
          g = GameEngine.fromJson(
            jsonDecode(text) as Map<String, dynamic>,
            random: r,
          );
          expect(jsonEncode(g.toJson()), text);
        }
        expect(g.history, hasLength(20));
        for (var s = 0; s < 4; s++) {
          expect(g.modesLeft(s), isEmpty);
        }
        final v = g.viewFor(0);
        expect(v.liveScores, g.scores);
        expect(v.winners, isNotEmpty);
      }
    },
  );

  test('a view never contains another hand', () {
    final g = GameEngine(random: Random(2));
    for (var s = 0; s < 4; s++) {
      final json = g.viewFor(s).toJson();
      expect(json['hand'], [for (final x in g.hands[s]) x.id]);
      expect(json.containsKey('hands'), isFalse);
      final back = GameView.fromJson(
        jsonDecode(jsonEncode(json)) as Map<String, dynamic>,
      );
      expect(jsonEncode(back.toJson()), jsonEncode(json));
    }
  });
}
