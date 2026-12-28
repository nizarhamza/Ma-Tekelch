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
import 'take_all_test.dart' show c, d, game, h, p, saved, t;

/// Seat 3 leads a club and seat 0 is next, with [hand].
Map<String, dynamic> afterClub(List<PlayingCard> hand) {
  final json = game(hand);
  final hands = (json['hands'] as List).cast<List<int>>();
  final club = c(t, Rank.seven).id;
  // Seat 3 gets the club from whoever holds it, or from the cards played.
  final other = hands[3].first;
  for (final list in [...hands, ...(json['eaten'] as List).cast<List<int>>()]) {
    final at = list.indexOf(club);
    if (at >= 0) list[at] = other;
  }
  for (final trick in json['past'] as List) {
    for (final played in trick as List) {
      if ((played as List)[1] == club) played[1] = other;
    }
  }
  hands[3].removeAt(0);
  json['trick'] = [
    [3, club],
  ];
  return json;
}

final oneClub = [
  c(t, Rank.king),
  c(h, Rank.seven),
  c(h, Rank.eight),
  c(p, Rank.seven),
  c(p, Rank.eight),
  c(d, Rank.seven),
];
final twoClubs = [c(t, Rank.eight), ...oneClub.take(5)];

void main() {
  const pace = Pace();

  test('the only card that follows suit is played after a moment', () {
    fakeAsync((time) {
      final s = HostSession.resume(saved(afterClub(oneClub)), think: quickMove);
      expect(s.view!.playable, [oneClub.first]);
      time.elapse(pace.play - const Duration(milliseconds: 1));
      expect(s.view!.myTurn, isTrue);
      time.elapse(const Duration(milliseconds: 1));
      expect(s.view!.trick.last.card, oneClub.first);
      expect(s.view!.hand, hasLength(5));
      s.dispose();
      time.flushMicrotasks();
    });
  });

  test('two cards wait for the player', () {
    fakeAsync((time) {
      final s = HostSession.resume(
        saved(afterClub(twoClubs)),
        think: quickMove,
      );
      time.elapse(const Duration(minutes: 1));
      expect(s.view!.myTurn, isTrue);
      expect(s.view!.hand, hasLength(6));
      s.dispose();
      time.flushMicrotasks();
    });
  });

  test('a tap before that plays the card once', () {
    fakeAsync((time) {
      final s = HostSession.resume(saved(afterClub(oneClub)), think: quickMove);
      time.elapse(const Duration(milliseconds: 300));
      s.playCard(oneClub.first);
      expect(s.view!.hand, hasLength(5));
      time.elapse(const Duration(milliseconds: 600));
      expect(s.view!.hand, hasLength(5));
      s.dispose();
      time.flushMicrotasks();
    });
  });

  test('nobody taps in the last trick', () {
    fakeAsync((time) {
      final s = HostSession.offline(
        name: 'Me',
        think: quickMove,
        random: Random(3),
      );
      var lastTricks = 0;
      for (var i = 0; i < 2000 && s.view!.phase != Phase.gameDone; i++) {
        final v = s.view!;
        if (v.myChoice) s.chooseMode(v.modesLeft(v.seat).last);
        if (v.playable.length > 1) s.playCard(v.playable.last);
        if (v.phase == Phase.roundDone) {
          if (v.pastTricks.length == 8) lastTricks++;
          s.nextRound();
        }
        time.elapse(const Duration(seconds: 1));
      }
      expect(s.view!.phase, Phase.gameDone);
      expect(lastTricks, greaterThan(0));
      s.dispose();
      time.flushMicrotasks();
    });
  });

  test('a guest does not tap either', () {
    fakeAsync((time) {
      final hub = Hub();
      final json = afterClub(oneClub);
      // The guest sits after the host, who has just played the club.
      int moved(int seat) => (seat + 1) % 4;
      json['hands'] = [
        for (var s = 0; s < 4; s++) (json['hands'] as List)[(s + 3) % 4],
      ];
      json['trick'] = [
        for (final x in json['trick'] as List)
          [moved((x as List)[0] as int), x[1]],
      ];
      json['turn'] = 1;
      final host = HostSession.resume(
        saved(json, code: 'ABCDE'),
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
      expect(host.seats[1].online, isTrue);
      expect(guest.view!.playable, [oneClub.first]);
      time.elapse(const Duration(seconds: 1));
      expect(guest.view!.hand, hasLength(5));
      expect(guest.view!.trick[1].card, oneClub.first);
      host.dispose();
      guest.dispose();
      time.flushMicrotasks();
    });
  });

  testWidgets('no Pick up all for a card that is played by itself', (
    tester,
  ) async {
    phone(tester);
    for (final (hand, found) in [
      (oneClub, findsNothing),
      (twoClubs, findsOneWidget),
    ]) {
      final s = HostSession.resume(saved(afterClub(hand)), think: quickMove);
      await tester.pumpWidget(table(s, AppLanguage.english));
      await tester.pump(const Duration(milliseconds: 300));
      expect(s.view!.myTurn, isTrue);
      expect(find.text('Pick up all'), found);
      await tester.pumpWidget(const SizedBox());
      s.dispose();
    }
  });
}
