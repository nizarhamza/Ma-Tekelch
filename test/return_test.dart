import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yakel/device_key.dart';
import 'package:yakel/game/bot.dart';
import 'package:yakel/game/engine.dart';
import 'package:yakel/session/session.dart';
import 'package:yakel/settings.dart';
import 'package:yakel/steady.dart';

import 'session_test.dart' show Hub, HubTransport, autoPlay, quickMove;

/// The ways back into a game: with a new phone, with a wrong clock, without
/// internet, and on a phone that got the data of another one.
void main() {
  late Hub hub;
  late FakeAsync time;
  final live = <Room>[];

  Room open(GameSession session) {
    final room = Room(session);
    live.add(room);
    return room;
  }

  Room host({
    HubTransport? via,
    void Function(Map<String, dynamic>?)? onSave,
    Map<String, dynamic>? saved,
  }) {
    final wire = via ?? HubTransport(hub);
    final s = saved == null
        ? HostSession.online(
            name: 'Host',
            code: 'ABCDE',
            id: 'h',
            transport: wire,
            think: quickMove,
            onSave: onSave,
          )
        : HostSession.resume(
            saved,
            transport: wire,
            think: quickMove,
            onSave: onSave,
          );
    unawaited(s.connect());
    return open(s);
  }

  Room guest(String id, {String? name, HubTransport? via}) {
    final s = GuestSession(
      code: 'ABCDE',
      name: name ?? 'Guest $id',
      id: id,
      transport: via ?? HubTransport(hub),
      think: quickMove,
    );
    unawaited(s.connect());
    return open(s);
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

  void play(List<Room> people, int rounds) {
    for (var i = 0; i < 4000; i++) {
      if (people.every((p) => (p.view?.history.length ?? 0) >= rounds)) return;
      people.forEach(autoPlay);
      wait(1);
    }
    fail('stuck: ${people.map((p) => p.view?.history.length)}');
  }

  void close(Room room) {
    live.remove(room);
    room.dispose();
  }

  group('a friend with a new phone', () {
    /// Four people, and the one in seat 1 is gone.
    (Room, List<Room>) table() {
      final h = host();
      wait(1);
      final a = guest('a', name: 'Sami');
      wait(2);
      final others = [guest('b'), guest('c')];
      wait(3);
      h.start();
      play([h, a, ...others], 2);
      close(a);
      for (var i = 0; i < 40; i++) {
        [h, ...others].forEach(autoPlay);
        wait(1);
      }
      expect(h.seats[1].online, isFalse);
      return (h, others);
    }

    test(
      'gets the old seat back, when the host agrees',
      () => run(() {
        final (h, others) = table();
        final again = guest('new', name: 'Sami');
        wait(30);
        expect(again.status, SessionStatus.asking);
        expect(h.requests.single.name, 'Sami');
        expect(h.freeSeats, [1]);
        final points = h.view!.liveScores[1];
        h.answer(h.requests.single, 1);
        wait(1);
        expect(h.requests, isEmpty);
        expect((again.status, again.seat), (SessionStatus.playing, 1));
        expect(again.view!.liveScores[1], points);
        expect(h.seatOf('a'), isNull);
        play([h, again, ...others], 5);
        expect(again.view!.liveScores, h.view!.liveScores);
      }),
    );

    test(
      'or stays outside, when the host does not',
      () => run(() {
        final (h, _) = table();
        final stranger = guest('x', name: 'Nobody');
        wait(3);
        h.answer(h.requests.single, null);
        wait(1);
        expect(stranger.status, SessionStatus.declined);
        final again = guest('x', name: 'Sami');
        wait(3);
        expect(again.status, SessionStatus.declined);
        expect(h.requests, isEmpty);
        expect(h.seats[1].online, isFalse);
      }),
    );

    test(
      'is forgotten when they give up, and nobody can crowd the door',
      () => run(() {
        final (h, _) = table();
        final crowd = [for (var i = 0; i < 6; i++) guest('x$i')];
        wait(3);
        expect(h.requests, hasLength(3));
        final request = h.requests.first;
        crowd.forEach(close);
        wait(25);
        expect(h.requests, isEmpty);
        h.answer(request, 1); // Too late.
        expect(h.seats[1].id, 'a');
      }),
    );

    test(
      'finds it taken, when the old phone was faster',
      () => run(() {
        final (h, _) = table();
        final again = guest('new', name: 'Sami');
        wait(3);
        final request = h.requests.single;
        final old = guest('a', name: 'Sami');
        wait(3);
        expect(old.seat, 1);
        expect(h.freeSeats, isEmpty);
        h.answer(request, 1);
        expect(h.seats[1].id, 'a');
        wait(3);
        expect(again.status, SessionStatus.roomFull);
      }),
    );

    test(
      'is asked about only when it matters',
      () => run(() {
        final h = host();
        wait(1);
        final a = guest('a', name: 'Sami'), b = guest('b');
        wait(3);
        h.start();
        wait(1);
        close(a);
        for (var i = 0; i < 40; i++) {
          [h, b].forEach(autoPlay);
          wait(1);
        }
        // There is a bot to replace, and nobody of that name is missing.
        final late = guest('d', name: 'Leila');
        wait(3);
        expect(late.seat, 3);
        // This one could be the player who is missing.
        final again = guest('new', name: 'sami');
        wait(3);
        expect(again.status, SessionStatus.asking);
        h.answer(h.requests.single, 1);
        wait(1);
        expect(again.seat, 1);
      }),
    );
  });

  group('the clock of the phone', () {
    var shift = Duration.zero;

    /// The clock that people see jumps by [shift], the real time does not.
    void runWithClock(void Function() body) => run(() {
      final real = time.getClock(DateTime(2026, 12, 23));
      shift = Duration.zero;
      steadyInTest = real.now;
      try {
        withClock(Clock(() => real.now().add(shift)), body);
      } finally {
        steadyInTest = null;
      }
    });

    for (final (name, jump) in [
      ('back', const Duration(hours: -1)),
      ('forward', const Duration(hours: 1)),
    ]) {
      test(
        'set $name in the middle of a game changes nothing',
        () => runWithClock(() {
          final h = host();
          wait(1);
          final a = guest('a'), b = guest('b');
          wait(3);
          h.start();
          play([h, a, b], 1);
          shift = jump;
          wait(9);
          expect(h.seats.take(3).every((s) => s.online), isTrue);
          expect(a.waitingForHost, isFalse);
          a.say('still here');
          wait(2);
          expect(h.chat.last.text, 'still here');
          // Somebody who vanishes is noticed as fast as ever.
          close(a);
          wait(30);
          expect(h.seats[1].online, isFalse);
          play([h, b], 3);
        }),
      );

      test(
        'set $name while the host is closed: friends follow it',
        () => runWithClock(() {
          Map<String, dynamic>? saved;
          final h = host(onSave: (j) => saved = j);
          wait(1);
          final a = guest('a');
          wait(3);
          h.start();
          play([h, a], 2);
          final kept = jsonDecode(jsonEncode(saved)) as Map<String, dynamic>;
          close(h);
          wait(5);
          shift = jump;
          final back = host(saved: kept);
          wait(3);
          play([back, a], 4);
          expect(a.view!.liveScores, back.view!.liveScores);
        }),
      );
    }

    test('does not measure time, outside of tests', () {
      final before = steadyNow();
      expect(steadyNow().isBefore(before), isFalse);
      expect(steadyNow().difference(before), lessThan(turnLimit));
    });
  });

  group('two phones run the same game', () {
    /// [a] and then [b] went on without the host, unaware of each other.
    (Room, Room, Room, HubTransport, HubTransport) split() {
      final h = host();
      wait(1);
      final wa = HubTransport(hub), wb = HubTransport(hub);
      final a = guest('a', via: wa);
      wait(1);
      final b = guest('b', via: wb);
      wait(1);
      final c = guest('c');
      wait(3);
      h.start();
      play([h, a, b, c], 1);
      close(h);
      wb.offline = true;
      wait(60);
      a.takeOver();
      expect(a.isHost, isTrue);
      wait(1);
      wa.offline = true;
      wb.comeBack();
      wait(60);
      b.takeOver();
      expect(b.isHost, isTrue);
      wait(60);
      return (a, b, c, wa, wb);
    }

    test(
      'the one that is followed keeps it',
      () => run(() {
        final (a, b, c, wa, _) = split();
        wait(60);
        wa.comeBack();
        wait(40);
        expect([a, b, c].where((p) => p.isHost), hasLength(1));
        play([a, b, c], 4);
        expect(a.view!.liveScores, b.view!.liveScores);
        expect(c.view!.liveScores, b.view!.liveScores);
      }),
    );

    test(
      'and both give way at the same moment: the game is not lost',
      () => run(() {
        final (a, b, c, wa, _) = split();
        final rounds = b.view!.history.length;
        // Each hears that the other one runs the game, just before it stops.
        final wire = HubTransport(hub);
        unawaited(wire.open('ABCDE'));
        wait(1);
        for (final id in ['a', 'b']) {
          wire.send({'id': id, 't': 'beat', 'term': 9, 'rev': 0, 'run': 0});
        }
        wa.comeBack();
        for (final id in ['a', 'b']) {
          wire.send({'id': id, 't': 'beat', 'term': 9, 'rev': 0, 'run': 0});
        }
        wait(40);
        expect([a, b, c].where((p) => p.isHost), hasLength(1));
        play([a, b, c], rounds + 2);
        expect(a.view!.liveScores, b.view!.liveScores);
        expect(c.view!.liveScores, b.view!.liveScores);
      }),
    );
  });

  group('without internet', () {
    Map<String, dynamic> savedGame() {
      Map<String, dynamic>? saved;
      final h = host(onSave: (j) => saved = j);
      wait(1);
      final a = guest('a', name: 'Sami');
      wait(3);
      h.setLevel(2, BotLevel.hell);
      h.start();
      play([h, a], 2);
      final kept = jsonDecode(jsonEncode(saved)) as Map<String, dynamic>;
      close(h);
      close(a);
      return kept;
    }

    test(
      'the host tries again, and the friends are still welcome',
      () => run(() {
        final kept = savedGame();
        final wire = HubTransport(hub)..offline = true;
        final h = host(saved: kept, via: wire);
        wait(1);
        expect(h.status, SessionStatus.noConnection);
        h.retry();
        wait(1);
        expect(h.status, SessionStatus.noConnection);
        wire.offline = false;
        h.retry();
        h.retry(); // A double tap.
        wait(1);
        expect(h.status, SessionStatus.playing);
        expect(h.canPlayAlone, isFalse);
        final a = guest('a', name: 'Sami');
        wait(3);
        expect(a.seat, 1);
        play([h, a], 4);
      }),
    );

    test(
      'the host goes on with bots, and the same scores',
      () => run(() {
        final kept = savedGame();
        final history = jsonEncode((kept['engine'] as Map)['history']);
        Map<String, dynamic>? saved;
        final h = host(
          saved: kept,
          via: HubTransport(hub)..offline = true,
          onSave: (j) => saved = j,
        );
        h.playAlone(); // Still connecting.
        expect(h.transport, isNotNull);
        wait(1);
        expect(h.canPlayAlone, isTrue);
        h.playAlone();
        wait(1);
        expect(h.status, SessionStatus.playing);
        expect((h.code, h.transport, h.timeLeft), (null, null, null));
        expect(h.seats[1].kind, SeatKind.bot);
        expect(h.seats[1].name, 'Sami');
        expect(h.seats[1].level, BotLevel.medium);
        expect(h.seats[2].level, BotLevel.hell);
        expect(jsonEncode((saved!['engine'] as Map)['history']), history);
        expect(HostSession.readSave(jsonEncode(saved)), isNotNull);
        expect(saved!['code'], isNull);
        play([h], 20);
        expect(h.view!.phase, Phase.gameDone);
      }),
    );

    test(
      'a new room and a guest can only try again',
      () => run(() {
        final wire = HubTransport(hub)..offline = true;
        final other = HubTransport(hub)..offline = true;
        final h = host(via: wire), a = guest('a', via: other);
        wait(1);
        for (final s in [h, a]) {
          expect(s.status, SessionStatus.noConnection);
          expect(s.canPlayAlone, isFalse);
        }
        wire.offline = other.offline = false;
        h.retry();
        wait(1);
        a.retry();
        wait(1);
        expect(h.status, SessionStatus.lobby);
        expect(a.status, SessionStatus.lobby);
      }),
    );
  });

  group('the key of the phone', () {
    const channel = MethodChannel('matekelch/device');

    testWidgets('is kept apart from what Android copies', (tester) async {
      String? stored;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async => stored ??= call.arguments as String,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      // Version 0.8.0 had it in the settings: the phone stays the same.
      SharedPreferences.setMockInitialValues({'deviceKey': 'old', 'name': 'S'});
      final prefs = await SharedPreferences.getInstance();
      final settings = Settings(prefs, deviceKey: await loadDeviceKey(prefs));
      expect(settings.deviceKey, 'old');
      expect(prefs.containsKey('deviceKey'), isFalse);
      expect(settings.name, 'S');

      final again = Settings(prefs, deviceKey: await loadDeviceKey(prefs));
      expect(again.deviceKey, 'old');

      // Another phone, with a copy of the settings.
      stored = null;
      final copy = Settings(prefs, deviceKey: await loadDeviceKey(prefs));
      expect(copy.name, 'S');
      expect(copy.deviceKey, isNot('old'));
      expect(copy.deviceKey, hasLength(52));
    });

    testWidgets('stays with the settings when it cannot be kept elsewhere', (
      tester,
    ) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (_) => throw PlatformException(code: 'key'),
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final settings = Settings(prefs, deviceKey: await loadDeviceKey(prefs));
      expect(settings.deviceKey, hasLength(52));
      expect(Settings(prefs).deviceKey, settings.deviceKey);
    });
  });
}
