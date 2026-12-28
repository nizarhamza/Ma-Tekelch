import 'dart:async';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yakel/game/cards.dart';
import 'package:yakel/game/engine.dart';
import 'package:yakel/session/session.dart';
import 'package:yakel/ui/strings.dart';

import 'session_test.dart' show Hub, HubTransport;
import 'support.dart';

const h = Suit.hearts, p = Suit.spades, d = Suit.diamonds, t = Suit.clubs;
PlayingCard c(Suit s, Rank r) => PlayingCard(s, r);

final aces = [
  for (final s in [h, p, d]) ...[c(s, Rank.ten), c(s, Rank.ace)],
];

/// A round after two tricks in which [seat] is to play [hand], and the others
/// hold what is left. The cards in [gone] were played before.
Map<String, dynamic> game(
  List<PlayingCard> hand, {
  int seat = 0,
  GameMode mode = GameMode.dames,
  List<PlayingCard> gone = const [],
  int chooser = 1,
}) {
  final rest = PlayingCard.deck()
      .where((x) => !hand.contains(x) && !gone.contains(x))
      .toList();
  final past = [...gone, ...rest.take(8 - gone.length)];
  rest.removeRange(0, 8 - gone.length);
  final json = GameEngine(random: Random(1)).toJson();
  json['hands'] = [
    for (var s = 0, i = 0; s < 4; s++)
      s == seat
          ? [for (final x in hand) x.id]
          : [for (final x in rest.skip(6 * i++).take(6)) x.id],
  ];
  json['past'] = [
    for (var i = 0; i < 2; i++)
      [
        for (var s = 0; s < 4; s++) [s, past[i * 4 + s].id],
      ],
  ];
  json['eaten'] = [
    [for (final x in past) x.id],
    <int>[],
    <int>[],
    <int>[],
  ];
  json['phase'] = Phase.playing.index;
  json['mode'] = mode.index;
  json['chooser'] = chooser;
  json['turn'] = seat;
  return json;
}

GameEngine engine(Map<String, dynamic> json) => GameEngine.fromJson(json);

Map<String, dynamic> saved(Map<String, dynamic> json, {String? code}) => {
  'code': code,
  'revision': 1,
  'seats': [
    Seat(SeatKind.human, 'Me').toJson(withId: true),
    if (code == null)
      Seat(SeatKind.bot, 'Ali').toJson(withId: true)
    else
      Seat(SeatKind.human, 'Guest', id: 'a').toJson(withId: true),
    Seat(SeatKind.bot, 'Amor').toJson(withId: true),
    Seat(SeatKind.bot, 'Nejib').toJson(withId: true),
  ],
  'engine': json,
};

void main() {
  group('when it is certain', () {
    test('only highest cards left', () {
      expect(engine(game(aces)).viewFor(0).takesAll, isTrue);
    });

    test('not for the others, nor out of turn', () {
      final g = engine(game(aces));
      for (var s = 1; s < 4; s++) {
        expect(g.viewFor(s).takesAll, isFalse);
      }
    });

    test('not when one card can lose', () {
      final hand = [...aces.skip(1), c(t, Rank.king)];
      expect(engine(game(hand)).viewFor(0).takesAll, isFalse);
    });

    test('a low card counts once the higher ones are gone', () {
      final hand = [...aces.skip(1), c(t, Rank.king)];
      final gone = [c(h, Rank.ten), c(t, Rank.ten), c(t, Rank.ace)];
      expect(engine(game(hand, gone: gone)).viewFor(0).takesAll, isTrue);
    });

    test('the trick on the table must be taken as well', () {
      final json = game(aces);
      GameView after(PlayingCard led) {
        final v = engine(json).viewFor(0).toJson();
        v['trick'] = [
          [3, led.id],
        ];
        return GameView.fromJson(v);
      }

      expect(after(c(h, Rank.nine)).takesAll, isTrue);
      expect(after(c(t, Rank.seven)).takesAll, isFalse);
    });

    test('whenever it says so, no play of anybody avoids it', () {
      final r = Random(5);
      var found = 0;
      for (var round = 0; round < 4000; round++) {
        final g = GameEngine(random: r);
        g.chooseMode(g.chooser, GameMode.generale);
        int? sure;
        while (g.phase == Phase.playing || g.phase == Phase.trickDone) {
          if (g.phase == Phase.trickDone) {
            g.collectTrick();
            if (sure != null) expect(g.turn, sure);
            continue;
          }
          if (sure == null && g.viewFor(g.turn).takesAll) {
            sure = g.turn;
            found++;
            // The points are those of any other way to play it.
            final quick = GameEngine.fromJson(g.toJson())..takeAll(sure);
            final slow = GameEngine.fromJson(g.toJson());
            while (slow.phase != Phase.roundDone) {
              if (slow.phase == Phase.trickDone) {
                slow.collectTrick();
              } else {
                final legal = legalCards(slow.hands[slow.turn], slow.trick);
                slow.playCard(slow.turn, legal[r.nextInt(legal.length)]);
              }
            }
            expect(quick.phase, Phase.roundDone);
            expect(quick.history.last.points, slow.history.last.points);
          }
          final legal = legalCards(g.hands[g.turn], g.trick);
          g.playCard(g.turn, legal[r.nextInt(legal.length)]);
        }
      }
      expect(found, greaterThan(50));
    });
  });

  group('when it is not certain', () {
    // The queens of spades, diamonds and clubs are left, and one was eaten.
    final hand = [...aces.skip(1), c(t, Rank.king)];
    final gone = [c(h, Rank.queen)];

    test('every card that is left counts', () {
      final g = engine(game(hand, gone: gone))..takeAll(0);
      expect(g.phase, Phase.roundDone);
      expect(g.history.last.points, [75, 0, 0, 0]);
      expect(g.eaten.expand((e) => e).toSet(), hasLength(32));
      g.nextRound();
      expect(g.phase, Phase.choosing);
      expect(g.hands.map((h) => h.length), everyElement(8));
    });

    test('the chooser pays double', () {
      final g = engine(game(hand, gone: gone, chooser: 0))..takeAll(0);
      expect(g.history.last.points, [150, 0, 0, 0]);
    });

    test('the last trick counts', () {
      final g = engine(game(hand, mode: GameMode.last))..takeAll(0);
      expect(g.history.last.points, [100, 0, 0, 0]);
    });

    test('refused out of turn', () {
      final g = engine(game(hand));
      expect(() => g.takeAll(1), throwsA(isA<IllegalMove>()));
      expect(g.phase, Phase.playing);
      expect(g.hands[0], hasLength(6));
    });
  });

  test('a guest takes all, even when the first message is lost', () {
    fakeAsync((time) {
      final hub = Hub();
      final host = HostSession.resume(
        saved(game(aces, seat: 1), code: 'ABCDE'),
        transport: HubTransport(hub),
        think: quickMove,
      );
      final guest = GuestSession(
        code: 'ABCDE',
        name: 'Guest',
        id: 'a',
        transport: HubTransport(hub),
      );
      unawaited(host.connect());
      time.flushMicrotasks();
      unawaited(guest.connect());
      time.elapse(const Duration(milliseconds: 500));
      expect(guest.view!.takesAll, isTrue);
      hub.loss = 1;
      guest.takeAll();
      expect(guest.view!.takesAll, isFalse, reason: 'shown as played');
      time.elapse(const Duration(milliseconds: 500));
      expect(host.view!.phase, Phase.playing);
      hub.loss = 0;
      time.elapse(const Duration(seconds: 3));
      expect(host.view!.phase, Phase.roundDone);
      expect(guest.view!.phase, Phase.roundDone);
      expect(guest.view!.history.last.points, host.view!.history.last.points);
      host.dispose();
      guest.dispose();
      time.flushMicrotasks();
    });
  });

  group('button', () {
    setUpAll(loadFonts);

    Future<HostSession> show(
      WidgetTester tester,
      Map<String, dynamic> json, {
      AppLanguage language = AppLanguage.english,
      Size size = const Size(360, 720),
      double text = 1,
    }) async {
      phone(tester, size: size);
      final s = HostSession.resume(saved(json), think: quickMove);
      await tester.pumpWidget(
        table(s, language, text: text, brightness: Brightness.light),
      );
      await tester.pump(const Duration(milliseconds: 500));
      return s;
    }

    testWidgets('ends the round with one tap', (tester) async {
      final s = await show(tester, game(aces));
      await loadLogo(tester);
      await tester.pump();
      await shoot(tester, 'take-all');
      await tester.tap(find.text('Pick up all'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(s.view!.phase, Phase.roundDone);
      expect(find.text('Pick up all'), findsNothing);
      expect(find.text('Next round'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      s.dispose();
    });

    testWidgets('asks first when a card can be avoided', (tester) async {
      final hand = [...aces.skip(1), c(t, Rank.king)];
      final json = game(hand, gone: [c(h, Rank.queen)]);
      final s = await show(tester, json);
      await loadLogo(tester);
      await tester.pump();
      await shoot(tester, 'take-all-uncertain');
      await tester.tap(find.text('Pick up all'));
      await tester.pumpAndSettle();
      expect(find.textContaining('+75 points'), findsOneWidget);
      await shoot(tester, 'take-all-confirm');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(s.view!.phase, Phase.playing);
      expect(s.view!.hand, hasLength(6));

      await tester.tap(find.text('Pick up all'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Pick up all'));
      await tester.pumpAndSettle();
      expect(s.view!.phase, Phase.roundDone);
      expect(s.view!.history.last.points, [75, 0, 0, 0]);
      await tester.pumpWidget(const SizedBox());
      s.dispose();
    });

    testWidgets('is absent out of turn', (tester) async {
      final s = await show(tester, game(aces, seat: 1));
      expect(s.view!.myTurn, isFalse);
      expect(find.text('Pick up all'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      s.dispose();
    });

    for (final language in AppLanguage.values) {
      testWidgets('fits a small phone in ${language.name}', (tester) async {
        final s = await show(
          tester,
          game(aces),
          language: language,
          size: const Size(320, 568),
          text: 1.5,
        );
        expect(find.text(Strings(language).takeAll), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        s.dispose();
      });
    }
  });
}
