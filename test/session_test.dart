import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yakel/game/cards.dart';
import 'package:yakel/game/engine.dart';
import 'package:yakel/session/session.dart';
import 'package:yakel/session/transport.dart';

/// Stands in for the server: every message goes to the other devices.
class Hub {
  final rooms = <String, Set<HubTransport>>{};
  final random = Random(7);
  double loss = 0;
  Duration delay = const Duration(milliseconds: 40);

  /// Up to this much more, so messages can overtake each other.
  Duration jitter = Duration.zero;
  int sent = 0;
}

class HubTransport implements RoomTransport {
  HubTransport(this.hub);
  final Hub hub;
  final _messages = StreamController<Message>.broadcast();
  String? _code;
  final _reconnected = StreamController<void>.broadcast();
  bool offline = false;

  /// Like the real client, which tells when the connection is back.
  void comeBack() {
    offline = false;
    _reconnected.add(null);
  }

  @override
  bool get connected => !offline;

  @override
  Stream<void> get reconnected => _reconnected.stream;

  @override
  Stream<Message> get messages => _messages.stream;

  @override
  Future<void> open(String code) async {
    if (offline) throw StateError('offline');
    _code = code;
    hub.rooms.putIfAbsent(code, () => {}).add(this);
  }

  @override
  void send(Message message) {
    if (offline || _code == null) return;
    hub.sent++;
    final text = jsonEncode(message); // As on a real network.
    for (final other in hub.rooms[_code]!) {
      if (other == this || other.offline) continue;
      if (hub.random.nextDouble() < hub.loss) continue;
      final delay = hub.delay + hub.jitter * hub.random.nextDouble();
      Timer(delay, () {
        if (!other._messages.isClosed) {
          other._messages.add(jsonDecode(text) as Message);
        }
      });
    }
  }

  @override
  Future<void> close() async {
    hub.rooms[_code]?.remove(this);
    await _messages.close();
  }
}

/// Fast legal move, the real bot has its own tests.
Future<int> quickMove(BotTask task) async {
  final v = task.view;
  return v.phase == Phase.choosing
      ? v.modesLeft(v.seat).first.index
      : v.playable.first.id;
}

/// Acts for a person as soon as it is their turn.
void autoPlay(GameSession s) {
  final v = s.view;
  if (v == null) return;
  if (v.myChoice) s.chooseMode(v.modesLeft(v.seat).last);
  if (v.myTurn) s.playCard(v.playable.last);
  if (s.isHost && v.phase == Phase.roundDone) s.nextRound();
}

void main() {
  late Hub hub;
  late FakeAsync time;
  final live = <GameSession>[];

  HostSession host({
    String code = 'ABCDE',
    void Function(Map<String, dynamic>?)? onSave,
  }) {
    final s = HostSession.online(
      name: 'Host',
      code: code,
      transport: HubTransport(hub),
      think: quickMove,
      onSave: onSave,
    );
    live.add(s);
    unawaited(s.connect());
    return s;
  }

  GuestSession guest(String id, {String code = 'ABCDE', HubTransport? via}) {
    final s = GuestSession(
      code: code,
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
    t.flushMicrotasks();
    expect(t.pendingTimers.where((x) => x.isPeriodic), isEmpty);
  });

  void wait(int seconds) => time.elapse(Duration(seconds: seconds));

  /// Everybody keeps acting until the game ends.
  void playOut(List<GameSession> people, {int maxSeconds = 4000}) {
    for (var i = 0; i < maxSeconds; i++) {
      if (people.every((p) => p.view?.phase == Phase.gameDone)) return;
      people.forEach(autoPlay);
      time.elapse(const Duration(seconds: 1));
    }
    fail('The game did not finish');
  }

  test(
    'offline: a full game against 3 bots',
    () => run(() {
      Map<String, dynamic>? saved;
      final s = HostSession.offline(
        name: 'Me',
        think: quickMove,
        onSave: (j) => saved = j,
      );
      live.add(s);
      expect(saved, isNotNull);
      playOut([s]);
      expect(s.view!.history, hasLength(20));
      expect(saved, isNull, reason: 'a finished game is not resumable');
    }),
  );

  test(
    'offline: resume continues at the same point',
    () => run(() {
      Map<String, dynamic>? saved;
      final s = HostSession.offline(
        name: 'Me',
        think: quickMove,
        onSave: (j) => saved = j,
      );
      for (var i = 0; i < 60; i++) {
        autoPlay(s);
        wait(1);
      }
      s.dispose();
      final before = jsonEncode(saved!['engine']);
      final back = HostSession.resume(
        jsonDecode(jsonEncode(saved)) as Map<String, dynamic>,
        think: quickMove,
        onSave: (j) => saved = j,
      );
      live.add(back);
      expect(jsonEncode(saved!['engine']), before);
      playOut([back]);
    }),
  );

  test(
    'online: 4 people, and nobody sees another hand',
    () => run(() {
      final h = host();
      wait(1);
      final guests = [guest('a'), guest('b'), guest('c')];
      wait(1);
      expect(h.seats.every((s) => s.kind == SeatKind.human), isTrue);
      expect(guests.every((g) => g.status == SessionStatus.lobby), isTrue);
      h.start();
      wait(1);
      final all = <GameSession>[h, ...guests];
      expect({for (final p in all) p.view!.seat}, {0, 1, 2, 3});
      expect({for (final p in all) ...p.view!.hand}, hasLength(32));
      expect(guests.first.seats.every((s) => s.id == null), isTrue);
      playOut(all);
      for (final g in guests) {
        expect(g.view!.liveScores, h.view!.liveScores);
      }
      printOnFailure('messages: ${hub.sent}');
    }),
  );

  test(
    'online: bots fill the empty seats, a late friend replaces one',
    () => run(() {
      final h = host();
      wait(1);
      final a = guest('a');
      wait(1);
      h.start();
      wait(1);
      expect(h.seats.map((s) => s.kind), [
        SeatKind.human,
        SeatKind.human,
        SeatKind.bot,
        SeatKind.bot,
      ]);
      final late = guest('b');
      wait(1);
      expect(late.status, SessionStatus.playing);
      expect(late.view!.seat, 2);
      playOut([h, a, late]);
    }),
  );

  test(
    'online: a bot covers a lost player until they return',
    () => run(() {
      final h = host();
      wait(1);
      final wire = HubTransport(hub);
      final a = guest('a', via: wire);
      wait(1);
      h.start();
      wait(1);
      wire.offline = true;
      // One round. How long the bot needs depends on the cards.
      for (var i = 0; i < 60 || h.view!.history.isEmpty && i < 150; i++) {
        autoPlay(h);
        wait(1);
      }
      expect(h.seats[1].online, isFalse);
      expect(h.view!.history, isNotEmpty, reason: 'the game went on');
      expect(a.waitingForHost, isTrue);
      wire.offline = false;
      wait(10);
      expect(h.seats[1].online, isTrue);
      expect(a.waitingForHost, isFalse);
      playOut([h, a]);
    }),
  );

  test(
    'online: survives losing 20% of the messages',
    () => run(() {
      final h = host();
      wait(1);
      final a = guest('a');
      final b = guest('b');
      wait(6);
      h.start();
      hub.loss = 0.2;
      playOut([h, a, b], maxSeconds: 9000);
    }),
  );

  test(
    'online: host restarts its app and guests carry on',
    () => run(() {
      Map<String, dynamic>? saved;
      final h = host(onSave: (j) => saved = j);
      wait(1);
      final a = guest('a');
      wait(1);
      h.start();
      for (var i = 0; i < 40; i++) {
        autoPlay(h);
        autoPlay(a);
        wait(1);
      }
      live.remove(h);
      h.dispose();
      wait(30);
      expect(a.waitingForHost, isTrue);
      final back = HostSession.resume(
        jsonDecode(jsonEncode(saved)) as Map<String, dynamic>,
        transport: HubTransport(hub),
        think: quickMove,
      );
      live.add(back);
      unawaited(back.connect());
      wait(10);
      expect(back.seats[1].online, isTrue);
      playOut([back, a]);
    }),
  );

  test(
    'online: refusals and endings',
    () => run(() {
      final nobody = guest('z', code: 'WRONG');
      wait(25);
      expect(nobody.status, SessionStatus.roomNotFound);

      final h = host();
      wait(1);
      final a = guest('a');
      guest('b');
      final c = guest('c');
      wait(1);
      final extra = guest('d');
      wait(1);
      expect(extra.status, SessionStatus.roomFull);

      unawaited(c.leave());
      wait(1);
      expect(h.seats[3].kind, SeatKind.open);

      unawaited(h.leave());
      wait(1);
      expect(a.status, SessionStatus.hostGone);

      final cut = guest('e', via: HubTransport(hub)..offline = true);
      wait(1);
      expect(cut.status, SessionStatus.noConnection);
    }),
  );

  test(
    'online: a guest cannot play for someone else or break the host',
    () => run(() {
      final h = host();
      wait(1);
      guest('a');
      final rogue = HubTransport(hub);
      unawaited(rogue.open('ABCDE'));
      wait(1);
      h.start();
      wait(1);
      final cards = h.view!.handCounts;
      for (final m in <Message>[
        {'t': 'card', 'id': 'nobody', 'value': 3},
        {'t': 'card', 'id': 'a', 'value': 99},
        {'t': 'card', 'id': 'a', 'value': 'x'},
        {'t': 'mode', 'id': 'a', 'value': -1},
        {'t': 'join'},
        {'x': 1},
      ]) {
        rogue.send(m);
      }
      time.elapse(const Duration(milliseconds: 100));
      expect(h.view!.handCounts, cards);
    }),
  );

  test('names and codes', () {
    expect(cleanName('  '), 'Player');
    expect(cleanName('a  very long name indeed'), 'a very long na');
    expect(randomCode(), matches(RegExp(r'^[A-HJ-NP-Z2-9]{5}$')));
    expect(PlayingCard.deck(), hasLength(32));
  });

  test(
    'another game in the same room, with a new friend in the place of a bot',
    () => run(() {
      Map<String, dynamic>? saved;
      final h = host(onSave: (j) => saved = j);
      final a = guest('a');
      wait(3);
      h.start();
      wait(1);
      a.playAgain();
      h.playAgain(); // Too early: nothing happens.
      expect(h.status, SessionStatus.playing);
      playOut([h, a]);
      h.playAgain();
      wait(1);
      expect(h.code, 'ABCDE');
      for (final s in [h, a]) {
        expect(s.status, SessionStatus.lobby);
        expect(s.view, isNull);
        expect(s.seats.map((x) => x.kind), [
          SeatKind.human,
          SeatKind.human,
          SeatKind.open,
          SeatKind.open,
        ]);
      }
      expect(saved, isNull);
      final b = guest('b');
      wait(3);
      expect(b.seat, 2);
      h.start();
      wait(1);
      expect(saved, isNotNull);
      for (final s in [h, a, b]) {
        expect(s.status, SessionStatus.playing);
        expect(s.view!.history, isEmpty);
      }
      playOut([h, a, b]);
      expect(a.view!.liveScores, h.view!.liveScores);
      expect(b.view!.liveScores, h.view!.liveScores);
    }),
  );

  test('bots change from game to game and never share a name', () {
    final seen = <String>{};
    for (var i = 0; i < 40; i++) {
      // A player may have the name of a bot, in any case.
      final s = HostSession.offline(name: 'aziza', think: quickMove);
      final names = {for (final p in s.seats) p.name.toLowerCase()};
      expect(names, hasLength(4));
      seen.addAll(names);
      s.dispose();
    }
    expect(seen.length, greaterThan(10));
  });

  test(
    'offline: another game starts at once',
    () => run(() {
      final s = HostSession.offline(name: 'Me', think: quickMove);
      live.add(s);
      playOut([s]);
      Set<String> bots() => {for (final b in s.seats.skip(1)) b.name};
      final before = bots();
      s.playAgain();
      expect(s.seats.first.name, 'Me');
      expect(bots(), hasLength(3));
      expect(bots().intersection(before), isEmpty);
      expect(s.status, SessionStatus.playing);
      expect(s.view!.history, isEmpty);
      playOut([s]);
    }),
  );

  test(
    'the host arranges the players, itself included',
    () => run(() {
      Map<String, dynamic>? saved;
      final h = host(onSave: (j) => saved = j);
      final a = guest('a');
      wait(2);
      final b = guest('b');
      wait(2);
      a.say('from a');
      wait(1);
      h.say('from host');
      wait(1);
      h.moveSeat(0, 2); // a, b, host, open
      wait(1);
      expect((a.seat, b.seat, h.seat), (0, 1, 2));
      expect(b.seats.take(3).map((s) => s.name), [
        'Guest a',
        'Guest b',
        'Host',
      ]);
      expect(h.chat.map((m) => (m.seat, m.mine)), [(0, false), (2, true)]);
      expect(a.chat.first.mine, isTrue);
      h.moveSeat(3, 0); // open, a, b, host
      wait(1);
      expect((a.seat, b.seat, h.seat), (1, 2, 3));
      final late = guest('c'); // Takes the open seat, now the first one.
      wait(3);
      expect(late.seat, 0);
      unawaited(late.leave());
      wait(1);
      h.start();
      wait(1);
      expect(h.seats.first.kind, SeatKind.bot);
      expect({for (final s in h.seats) s.name}, hasLength(4));
      h.moveSeat(0, 1); // Too late.
      expect(h.seat, 3);
      expect(HostSession.savedView(saved!).hand, h.view!.hand);
      expect(HostSession.savedView(saved!).seat, 3);
      playOut([h, a, b]);
      expect(a.view!.liveScores, h.view!.liveScores);
    }),
  );
}
