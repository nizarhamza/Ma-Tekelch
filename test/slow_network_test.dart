import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yakel/game/engine.dart';
import 'package:yakel/session/session.dart';
import 'package:yakel/session/transport.dart';

import 'session_test.dart' show Hub, HubTransport, autoPlay, quickMove;

/// Answers nothing when asked to close, like a phone that lost its signal.
class StuckTransport extends HubTransport {
  StuckTransport(super.hub);
  @override
  Future<void> close() async {
    await Future<void>.delayed(const Duration(seconds: 10));
    await super.close();
  }
}

void main() {
  late Hub hub;
  late FakeAsync time;
  final live = <GameSession>[];

  HostSession host({
    HubTransport? via,
    void Function(Map<String, dynamic>?)? onSave,
  }) {
    final s = HostSession.online(
      name: 'Host',
      code: 'ABCDE',
      transport: via ?? HubTransport(hub),
      think: quickMove,
      onSave: onSave,
    );
    live.add(s);
    unawaited(s.connect());
    return s;
  }

  GuestSession guest(String id, {HubTransport? via}) {
    final s = GuestSession(
      code: 'ABCDE',
      name: 'Guest $id',
      id: id,
      transport: via ?? HubTransport(hub),
    );
    live.add(s);
    unawaited(s.connect());
    return s;
  }

  void run(void Function() body) => fakeAsync((t) {
    time = t;
    hub = Hub();
    live.clear();
    body();
    for (final s in live) {
      s.dispose();
    }
    t.elapse(const Duration(seconds: 11));
    expect(t.pendingTimers.where((x) => x.isPeriodic), isEmpty);
  });

  void wait(num seconds) =>
      time.elapse(Duration(milliseconds: (seconds * 1000).round()));

  /// Plays until [guest] has to play a card and has a real choice.
  void untilTurnOf(GameSession guest, List<GameSession> others) {
    for (var i = 0; i < 4000; i++) {
      final v = guest.view;
      if (v != null && v.myTurn && v.playable.length > 1) return;
      if (v != null && v.myTurn) guest.playCard(v.playable.single);
      if (v != null && v.myChoice) guest.chooseMode(v.modesLeft(v.seat).last);
      others.forEach(autoPlay);
      wait(0.25);
    }
    fail('Never the turn of the guest');
  }

  test(
    'a tapped card leaves the hand at once, whatever the delay',
    () => run(() {
      final h = host();
      final a = guest('a');
      wait(3);
      h.start();
      wait(1);
      untilTurnOf(a, [h]);
      hub.delay = const Duration(seconds: 2);
      final [first, second, ...] = a.view!.playable;
      a.playCard(first);
      expect(a.view!.hand, isNot(contains(first)));
      expect(a.view!.trick.last.card, first);
      expect(a.view!.myTurn, isFalse);
      a.playCard(second); // An impatient second tap changes nothing.
      expect(a.view!.hand, contains(second));
    }),
  );

  test(
    'one tap is enough when the message is lost',
    () => run(() {
      final h = host();
      final a = guest('a');
      wait(3);
      h.start();
      wait(1);
      untilTurnOf(a, [h]);
      final card = a.view!.playable.first;
      final before = h.view!.handCounts[1];
      hub.loss = 1;
      a.playCard(card);
      wait(1);
      expect(h.view!.handCounts[1], before);
      hub.loss = 0;
      wait(3);
      final played = [
        ...h.view!.trick,
        for (final t in h.view!.pastTricks) ...t,
      ];
      expect(played.map((p) => p.card), contains(card));
    }),
  );

  test(
    'an old message that arrives late does not turn the game back',
    () => run(() {
      final h = host();
      final a = guest('a');
      final spy = HubTransport(hub);
      Message? old;
      spy.messages.listen((m) {
        if (m['t'] == 'state' && m['table'] != null) old ??= m;
      });
      unawaited(spy.open('ABCDE'));
      wait(3);
      h.start();
      wait(1);
      for (var i = 0; i < 60; i++) {
        autoPlay(h);
        autoPlay(a);
        wait(1);
      }
      wait(2);
      int cardsSeen() =>
          a.view!.history.length * 32 +
          a.view!.pastTricks.length * 4 +
          a.view!.trick.length;
      final before = cardsSeen();
      spy.send(old!);
      time.elapse(const Duration(milliseconds: 50));
      expect(cardsSeen(), greaterThanOrEqualTo(before));
    }),
  );

  test(
    'bots do not take over because the host looked at another app',
    () => run(() {
      final h = host();
      final wire = HubTransport(hub);
      final a = guest('a', via: wire);
      wait(3);
      h.start();
      wait(1);
      untilTurnOf(a, [h]);
      final cards = h.view!.handCounts[1];
      time.elapseBlocking(const Duration(seconds: 60));
      wire.offline = true; // The next sign of life takes a few seconds.
      wait(5);
      wire.offline = false;
      expect(h.seats[1].online, isTrue);
      expect(h.view!.handCounts[1], cards);
    }),
  );

  test(
    'the host loses its connection: guests keep their seats and see the rest',
    () => run(() {
      final wire = HubTransport(hub);
      final h = host(via: wire);
      final a = guest('a');
      wait(3);
      h.start();
      wait(1);
      untilTurnOf(a, [h]);
      final card = a.view!.playable.first;
      final cards = h.view!.handCounts[1];
      wire.offline = true;
      a.playCard(card);
      wait(40);
      expect(h.reconnecting, isTrue);
      expect(a.waitingForHost, isTrue);
      expect(h.view!.handCounts[1], cards);
      wire.comeBack();
      wait(3);
      expect(h.reconnecting, isFalse);
      expect(h.seats[1].online, isTrue);
      expect(h.view!.hand, isNotEmpty);
      final played = [
        ...h.view!.trick,
        for (final t in h.view!.pastTricks) ...t,
      ];
      expect(played.map((p) => p.card), contains(card));

      // Gone for longer, the host plays on with bots.
      wire.offline = true;
      wait(100);
      expect(h.seats[1].online, isFalse);
    }),
  );

  test(
    'choosing a mode and leading a card works before any answer',
    () => run(() {
      final h = host();
      final a = guest('a');
      wait(3);
      h.start();
      wait(1);
      for (var i = 0; i < 4000 && !(a.view?.myChoice ?? false); i++) {
        autoPlay(h);
        if (a.view!.myTurn) autoPlay(a);
        wait(0.25);
      }
      final round = h.view!.history.length;
      final mode = a.view!.modesLeft(1).first;
      hub.loss = 1;
      a.chooseMode(mode);
      expect(a.view!.myTurn, isTrue);
      final card = a.view!.playable.first;
      a.playCard(card);
      wait(1);
      expect(h.view!.phase, Phase.choosing);
      hub.loss = 0;
      wait(3);
      expect(h.view!.history, hasLength(round));
      expect(h.view!.mode, mode);
      final first = [
        for (final t in h.view!.pastTricks) ...t,
        ...h.view!.trick,
      ].first;
      expect((first.seat, first.card), (1, card));
    }),
  );

  test(
    'leaving is immediate without a signal',
    () => run(() {
      final h = host();
      final a = guest('a', via: StuckTransport(hub));
      wait(3);
      expect(h.seats[1].kind, SeatKind.human);
      var left = false;
      unawaited(a.leave().then((_) => left = true));
      wait(1);
      expect(left, isTrue);
      expect(h.seats[1].kind, SeatKind.open);
    }),
  );

  test(
    'friends who vanished from the lobby do not fill the room',
    () => run(() {
      final h = host();
      wait(1);
      final wires = [for (var i = 0; i < 3; i++) HubTransport(hub)];
      final gone = [for (var i = 0; i < 3; i++) guest('g$i', via: wires[i])];
      wait(3);
      for (final w in wires) {
        w.offline = true;
      }
      wait(40);
      final d = guest('d');
      wait(3);
      expect(d.status, SessionStatus.lobby);
      // One of them returns after its seat was given away.
      wires[0].offline = false;
      wires[1].offline = false;
      wait(30);
      final names = {for (final s in h.seats) s.id};
      expect(names, containsAll(['d', 'g0', 'g1']));
      expect(gone[0].status, SessionStatus.lobby);
    }),
  );

  test(
    'joining works with 6 seconds of delay each way',
    () => run(() {
      hub.delay = const Duration(seconds: 6);
      final h = host();
      wait(1);
      final a = guest('a');
      wait(25);
      expect(a.status, SessionStatus.lobby);
      expect(h.seats[1].id, 'a');
    }),
  );

  test(
    'a guest missing from the resumed game gets a seat again',
    () => run(() {
      Map<String, dynamic>? saved;
      final h = host(onSave: (j) => saved = j);
      wait(1);
      h.start();
      wait(1);
      final before = jsonDecode(jsonEncode(saved)) as Map<String, dynamic>;
      final a = guest('a');
      wait(3);
      expect(a.status, SessionStatus.playing);
      live.remove(h);
      h.dispose(); // Killed before the last save reached the disk.
      final back = HostSession.resume(
        before,
        transport: HubTransport(hub),
        think: quickMove,
      );
      live.add(back);
      unawaited(back.connect());
      wait(20);
      expect(back.seats.any((s) => s.id == 'a'), isTrue);
      expect(a.waitingForHost, isFalse);
      expect(a.view!.handCounts, back.view!.handCounts);
    }),
  );

  for (final (name, delay, jitter, loss) in [
    ('good', 60, 40, 0.0),
    ('3G', 400, 400, 0.02),
    ('bad 2G', 1500, 1500, 0.1),
    ('nearly dead', 2500, 3000, 0.25),
  ]) {
    test(
      'full game on a $name network, each move tapped once',
      () => run(() {
        final h = host();
        wait(1);
        final guests = [guest('a'), guest('b')];
        wait(4);
        h.start();
        hub
          ..delay = Duration(milliseconds: delay)
          ..jitter = Duration(milliseconds: jitter)
          ..loss = loss;
        // Unlike autoPlay, a person taps once and then waits for the others.
        final tapped = <GuestSession, Set<String>>{
          for (final g in guests) g: {},
        };
        var longestStall = 0, stall = 0, seconds = 0;
        var last = '';
        while (h.view?.phase != Phase.gameDone && seconds < 20000) {
          autoPlay(h);
          for (final g in guests) {
            final v = g.view;
            if (v == null || !(v.myTurn || v.myChoice)) continue;
            final at = '${v.phase} ${v.history.length} ${v.hand.length}';
            if (tapped[g]!.add(at)) autoPlay(g);
          }
          wait(1);
          seconds++;
          final v = h.view!;
          final now = '${v.phase}${v.history.length}${v.handCounts}';
          stall = now == last ? stall + 1 : 0;
          last = now;
          if (stall > longestStall) longestStall = stall;
        }
        // ignore: avoid_print
        print('$name: $seconds s of play, longest wait $longestStall s');
        expect(h.view!.phase, Phase.gameDone);
        expect(longestStall, lessThan(45));
        hub.loss = 0;
        wait(30);
        for (final g in guests) {
          expect(g.view!.liveScores, h.view!.liveScores);
        }
      }),
    );
  }
}
