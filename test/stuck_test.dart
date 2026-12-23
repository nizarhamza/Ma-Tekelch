import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yakel/game/cards.dart';
import 'package:yakel/game/engine.dart';
import 'package:yakel/session/session.dart';
import 'package:yakel/settings.dart';

import 'session_test.dart' show Hub, HubTransport, autoPlay, quickMove;

/// Nobody has to wait forever: not for an idle player, not for a host that is
/// gone, and not for an app that cannot read its saved game.
void main() {
  late Hub hub;
  late FakeAsync time;
  final live = <Room>[];
  final wires = <Room, HubTransport>{};

  Room open(HubTransport wire, GameSession session) {
    final room = Room(session);
    live.add(room);
    wires[room] = wire;
    return room;
  }

  Room host({void Function(Map<String, dynamic>?)? onSave}) {
    final wire = HubTransport(hub);
    final s = HostSession.online(
      name: 'Host',
      code: 'ABCDE',
      id: 'h',
      transport: wire,
      think: quickMove,
      onSave: onSave,
    );
    unawaited(s.connect());
    return open(wire, s);
  }

  Room guest(String id, {void Function(Map<String, dynamic>?)? onSave}) {
    final wire = HubTransport(hub);
    final s = GuestSession(
      code: 'ABCDE',
      name: 'Guest $id',
      id: id,
      transport: wire,
      think: quickMove,
      onSave: onSave,
    );
    unawaited(s.connect());
    return open(wire, s);
  }

  void run(void Function() body) => fakeAsync((t) {
    time = t;
    hub = Hub();
    live.clear();
    body();
    for (final s in live) {
      s.dispose();
    }
    t.elapse(const Duration(seconds: 1));
    expect(t.pendingTimers.where((x) => x.isPeriodic), isEmpty);
  });

  void wait(int seconds) => time.elapse(Duration(seconds: seconds));

  /// [people] act until they have seen [rounds] rounds.
  void play(List<Room> people, int rounds) {
    for (var i = 0; i < 4000; i++) {
      if (people.every((p) => (p.view?.history.length ?? 0) >= rounds)) return;
      people.forEach(autoPlay);
      wait(1);
    }
    fail('stuck: ${people.map((p) => p.view?.history.length)}');
  }

  /// The app was closed without a word.
  void kill(Room room) {
    live.remove(room);
    room.dispose();
  }

  group('idle', () {
    test(
      'a guest or a host that does nothing does not stop the others',
      () => run(() {
        final h = host();
        wait(1);
        final a = guest('a'), b = guest('b');
        wait(3);
        h.start();
        play([h, b], 3); // a does nothing.
        play([a, b], 6); // The host does nothing, not even the next round.
        expect(h.seats[1].kind, SeatKind.human);
        expect(h.seats[1].online, isTrue);
        // Whoever plays again has all the time again.
        play([h, a, b], 8);
        expect(a.view!.liveScores, h.view!.liveScores);
      }),
    );

    test(
      'the time is the same on every phone, and shorter for who is absent',
      () => run(() {
        final h = host();
        wait(1);
        final a = guest('a');
        wait(3);
        h.start();
        wait(1);
        bool waitsFor(int seat) =>
            h.timeLeft != null &&
            (h.view!.phase == Phase.playing && h.view!.turn == seat ||
                h.view!.phase == Phase.choosing && h.view!.chooser == seat);
        while (!waitsFor(1)) {
          autoPlay(h);
          time.elapse(const Duration(milliseconds: 100));
        }
        time.elapse(const Duration(milliseconds: 100));
        expect(h.timeLeft!.inSeconds, closeTo(turnLimit.inSeconds - 1, 1));
        expect(a.timeLeft!.inSeconds, closeTo(h.timeLeft!.inSeconds, 1));
        // Chatting neither helps nor harms.
        wait(20);
        a.say('wait');
        h.say('hurry');
        wait(5);
        expect(h.timeLeft!.inSeconds, closeTo(turnLimit.inSeconds - 26, 1));
        final step = h.view!.step;
        wait(turnLimit.inSeconds - 28);
        expect(h.view!.step, step);
        wait(4);
        expect(h.view!.step, greaterThan(step));
        while (!waitsFor(1)) {
          autoPlay(h);
          time.elapse(const Duration(milliseconds: 100));
        }
        expect(h.timeLeft, lessThanOrEqualTo(absentLimit));
      }),
    );

    test(
      'alone there is no limit, neither with bots nor in an empty room',
      () => run(() {
        final s = Room(HostSession.offline(name: 'Me', think: quickMove));
        live.add(s);
        final h = host();
        wait(1);
        h.start();
        wait(3600);
        expect(s.timeLeft, isNull);
        expect(h.timeLeft, isNull);
        for (final x in [s, h]) {
          expect(x.view!.myTurn || x.view!.myChoice, isTrue);
          expect(x.view!.history, isEmpty);
        }
      }),
    );
  });

  group('the host is gone', () {
    test(
      'without a word: a friend continues, with the same scores',
      () => run(() {
        final h = host();
        wait(1);
        Map<String, dynamic>? saved;
        final a = guest('a', onSave: (j) => saved = j);
        final b = guest('b');
        wait(3);
        h.start();
        play([h, a, b], 4);
        final scores = a.view!.history.length;
        final before = [for (final r in a.view!.history) r.points];
        kill(h);
        wait(32);
        expect(a.waitingForHost, isTrue);
        expect(a.canTakeOver, isFalse, reason: 'the host may come back');
        wait(20);
        expect(a.canTakeOver && b.canTakeOver, isTrue);
        b.takeOver();
        wait(3);
        expect(b.isHost, isTrue);
        expect(a.isHost, isFalse);
        expect(a.waitingForHost, isFalse);
        expect(a.canTakeOver, isFalse);
        expect((a.seat, b.seat), (1, 2));
        expect([
          for (final r in a.view!.history.take(scores)) r.points,
        ], before);
        play([a, b], 20);
        expect(a.view!.phase, Phase.gameDone);
        expect(a.view!.liveScores, b.view!.liveScores);
        expect(saved, isNull);
      }),
    );

    test(
      'on purpose: friends may continue at once, and a bot sits there',
      () => run(() {
        final h = host();
        wait(1);
        final a = guest('a');
        wait(3);
        h.start();
        play([h, a], 1);
        unawaited(h.leave());
        wait(1);
        expect(a.status, SessionStatus.playing);
        expect((a.hostLeft, a.canTakeOver), (true, true));
        a.takeOver();
        wait(1);
        expect((a.hostLeft, a.canTakeOver), (false, false));
        expect(a.seats[0].kind, SeatKind.bot);
        play([a], 3);
      }),
    );

    test(
      'and comes back later: it follows the friend, in its own seat',
      () => run(() {
        Map<String, dynamic>? saved;
        final h = host(onSave: (j) => saved = j);
        wait(1);
        final a = guest('a'), b = guest('b');
        wait(3);
        h.start();
        play([h, a, b], 2);
        final kept = jsonEncode(saved);
        kill(h);
        wait(50);
        a.takeOver();
        play([a, b], 5);
        final wire = HubTransport(hub);
        final resumed = HostSession.resume(
          jsonDecode(kept) as Map<String, dynamic>,
          transport: wire,
          think: quickMove,
          onSave: (j) => saved = j,
        );
        unawaited(resumed.connect());
        final back = open(wire, resumed);
        wait(12);
        expect(back.isHost, isFalse);
        expect(back.seat, 0);
        expect(a.isHost, isTrue);
        expect(b.hostSeat, 1);
        expect(back.view!.history.length, greaterThanOrEqualTo(5));
        play([a, b, back], 9);
        // Kept for a while, in case the friend had just stopped as well.
        expect(saved, isNull, reason: 'the old game is no longer its own');
        expect(back.view!.liveScores, a.view!.liveScores);
        // The new host can go as well.
        kill(a);
        wait(60);
        back.takeOver();
        play([back, b], 11);
        expect(b.hostSeat, 0);
      }),
    );

    test(
      'only cut off for some minutes: one game goes on, not two',
      () => run(() {
        final h = host();
        wait(1);
        final a = guest('a'), b = guest('b');
        wait(3);
        h.start();
        play([h, a, b], 2);
        wires[h]!.offline = true;
        wait(60);
        a.takeOver();
        wait(200);
        wires[h]!.comeBack();
        wait(15);
        expect([h, a, b].where((s) => s.isHost), hasLength(1));
        play([h, a, b], 6);
        expect(h.view!.liveScores, a.view!.liveScores);
        expect(h.view!.liveScores, b.view!.liveScores);
      }),
    );

    test(
      'not really: a guest that was cut off cannot take the game along',
      () => run(() {
        final h = host();
        wait(1);
        final a = guest('a'), b = guest('b');
        wait(3);
        h.start();
        play([h, a, b], 2);
        wait(100);
        // Hears nobody, although the server is there.
        final lonely = wires[a]!;
        hub.rooms['ABCDE']!.remove(lonely);
        wait(60);
        expect(a.canTakeOver, isTrue);
        a.takeOver();
        wait(5);
        expect(a.isHost, isTrue);
        hub.rooms['ABCDE']!.add(lonely);
        wait(15);
        expect(h.isHost, isTrue);
        expect(a.isHost, isFalse);
        play([h, a, b], 5);
        expect(a.view!.liveScores, h.view!.liveScores);
      }),
    );

    test(
      'two friends continue at the same moment: one of them hosts',
      () => run(() {
        final h = host();
        wait(1);
        final a = guest('a'), b = guest('b'), c = guest('c');
        wait(3);
        h.start();
        play([h, a, b, c], 1);
        kill(h);
        wait(60);
        c.takeOver();
        b.takeOver();
        wait(15);
        expect([a, b, c].where((s) => s.isHost), [b]);
        play([a, b, c], 4);
        for (final s in [a, c]) {
          expect(s.view!.liveScores, b.view!.liveScores);
        }
      }),
    );

    test(
      'in the lobby: a friend opens it again for the others',
      () => run(() {
        final h = host();
        wait(1);
        final a = guest('a'), b = guest('b');
        wait(3);
        kill(h);
        wait(60);
        a.takeOver();
        wait(5);
        expect((a.isHost, a.status), (true, SessionStatus.lobby));
        expect(b.waitingForHost, isFalse);
        a.start();
        play([a, b], 1);
      }),
    );
  });

  group('a saved game', () {
    Future<Settings> open(String text) async {
      SharedPreferences.setMockInitialValues({'game': text});
      return Settings(await SharedPreferences.getInstance());
    }

    late Map<String, dynamic> good;
    setUp(() {
      final s = HostSession.offline(
        name: 'Me',
        think: quickMove,
        onSave: (j) => good = jsonDecode(jsonEncode(j)) as Map<String, dynamic>,
      );
      s.dispose();
    });

    testWidgets('that cannot be read is dropped, and the app opens', (
      tester,
    ) async {
      Map<String, dynamic> engine(Map<String, dynamic> change) => {
        ...good,
        'engine': {...good['engine'] as Map<String, dynamic>, ...change},
      };
      final hands = (good['engine'] as Map)['hands'] as List;
      for (final bad in <Object?>[
        null,
        <int>[],
        <String, int>{},
        7,
        {...good, 'v': saveVersion + 1},
        {...good}..remove('engine'),
        {...good}..remove('seats'),
        {...good, 'seats': <int>[]},
        {...good, 'seats': (good['seats'] as List).skip(1).toList()},
        {...good, 'revision': 'x'},
        {...good, 'code': 5},
        engine({'phase': 77}),
        engine({'phase': Phase.playing.index}),
        engine({'phase': Phase.trickDone.index, 'mode': 0}),
        engine({'chooser': 4}),
        engine({'turn': -1}),
        engine({'mode': 9}),
        engine({'hands': hands.take(3).toList()}),
        engine({
          'hands': [hands[0], hands[0], hands[2], hands[3]],
        }),
        engine({
          'history': [
            for (var i = 0; i < 20; i++)
              RoundResult(0, GameMode.king, const [0, 0, 0, 0]).toJson(),
          ],
        }),
      ]) {
        final settings = await open(jsonEncode(bad));
        expect(settings.savedGame, isNull, reason: jsonEncode(bad));
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.containsKey('game'), isFalse);
      }
      expect((await open('{"code": nu')).savedGame, isNull);
      expect((await open('')).savedGame, isNull);
    });

    testWidgets('is kept when it is good, also from version 0.7.0', (
      tester,
    ) async {
      expect((await open(jsonEncode(good))).savedGame, good);
      final old = {...good}
        ..remove('v')
        ..remove('id')
        ..remove('run')
        ..remove('term')
        ..remove('banned');
      final settings = await open(jsonEncode(old));
      expect(settings.savedGame, old);
      final s = HostSession.resume(settings.savedGame!, think: quickMove);
      expect(s.view!.hand, HostSession.savedView(old).hand);
      s.dispose();
    });

    test(
      'is good at every moment of a game',
      () => run(() {
        var seen = 0;
        void check(Map<String, dynamic>? j) {
          if (j == null) return;
          seen++;
          expect(HostSession.readSave(jsonEncode(j)), isNotNull);
        }

        final s = Room(
          HostSession.offline(name: 'Me', think: quickMove, onSave: check),
        );
        live.add(s);
        play([s], 20);
        expect(seen, greaterThan(500));
      }),
    );
  });
}
