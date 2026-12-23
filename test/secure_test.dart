import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yakel/game/engine.dart';
import 'package:yakel/session/secure.dart';
import 'package:yakel/session/session.dart';
import 'package:yakel/session/transport.dart';

import 'session_test.dart' show Hub, HubTransport, autoPlay, quickMove;

/// At once, since other threads do not follow the clock of a test.
Future<R> here<M, R>(Future<R> Function(M) work, M message) => work(message);

void main() {
  late Hub hub;
  late FakeAsync time;
  final live = <GameSession>[];
  late Map<String, RoomKey> keys;

  setUpAll(() async {
    keys = {
      for (final who in ['host', 'a', 'b', 'c', 'rogue'])
        who: await RoomKey.of('secret of $who', 'ABCDE'),
    };
  });

  RoomTransport wire(String who) =>
      SecureTransport(HubTransport(hub), keys[who]!, worker: here);

  HostSession host({RoomTransport? via}) {
    final s = HostSession.online(
      name: 'Host',
      code: 'ABCDE',
      id: keys['host']!.id,
      transport: via ?? wire('host'),
      think: quickMove,
    );
    live.add(s);
    unawaited(s.connect());
    return s;
  }

  GuestSession guest(String who, {RoomTransport? via}) {
    final s = GuestSession(
      code: 'ABCDE',
      name: 'Guest $who',
      id: keys[who]!.id,
      transport: via ?? wire(who),
      think: quickMove,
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
    t.elapse(const Duration(seconds: 1));
    expect(t.pendingTimers.where((x) => x.isPeriodic), isEmpty);
  });

  void wait(int seconds) => time.elapse(Duration(seconds: seconds));

  /// Listens to everything in the room, like a modified app.
  (HubTransport, List<Message>) spy() {
    final raw = HubTransport(hub);
    final heard = <Message>[];
    raw.messages.listen(heard.add);
    unawaited(raw.open('ABCDE'));
    return (raw, heard);
  }

  test(
    'a phone has the same name in a room, and another one elsewhere',
    () async {
      final again = await RoomKey.of('secret of a', 'ABCDE');
      final other = await RoomKey.of('secret of a', 'FGHJK');
      expect(again.id, keys['a']!.id);
      expect(other.id, isNot(keys['a']!.id));
    },
  );

  test(
    'a round between people, and nobody else can read a hand',
    () => run(() {
      final (_, heard) = spy();
      final h = host();
      wait(1);
      final a = guest('a'), b = guest('b');
      wait(3);
      expect(a.status, SessionStatus.lobby);
      h.start();
      wait(1);
      expect(a.view!.hand, isNotEmpty);
      expect({
        ...h.view!.hand,
        ...a.view!.hand,
        ...b.view!.hand,
      }, hasLength(24));
      final hands = [
        for (final m in heard)
          if (jsonDecode(m['text'] as String) case {'private': final Map p})
            ...p.values,
      ];
      expect(hands, isNotEmpty);
      expect(hands, everyElement(isA<String>()), reason: 'locked');
      for (var i = 0; i < 100 && h.view!.history.isEmpty; i++) {
        [h, a, b].forEach(autoPlay);
        wait(1);
      }
      wait(2);
      expect(h.view!.history, hasLength(1));
      expect(a.view!.history.single.points, h.view!.history.single.points);
    }),
  );

  test(
    'a stranger cannot play, end the game, or repeat what was said',
    () => run(() {
      final (raw, heard) = spy();
      final h = host();
      wait(1);
      final a = guest('a');
      wait(3);
      h.start();
      wait(1);
      while (!h.view!.myTurn && h.view!.turn != a.seat ||
          h.view!.phase != Phase.playing) {
        [h, a].forEach(autoPlay);
        wait(1);
      }
      wait(30);
      final before = h.view!.step;
      final id = keys['a']!.id, hostId = keys['host']!.id;
      // Not signed, in the way of older versions.
      for (final m in <Message>[
        {'t': 'closed', 'id': hostId, 'term': 0},
        {'t': 'leave', 'id': id},
        {'t': 'state', 'id': hostId, 'term': 9, 'run': 99, 'rev': 9},
      ]) {
        raw.send(m);
      }
      // Signed by somebody else.
      final rogue = wire('rogue');
      unawaited(rogue.open('ABCDE'));
      rogue
        ..send({'t': 'closed', 'id': hostId, 'term': 0})
        ..send({'t': 'leave', 'id': id})
        ..send({'t': 'state', 'term': 9, 'run': 99, 'rev': 9});
      // A true message whose text or signature was changed.
      final leave = heard.lastWhere((m) => m['text'] is String);
      raw
        ..send({...leave, 'text': '${leave['text']} '})
        ..send({'text': 7, 'sign': 'x'})
        ..send({'text': '[]', 'sign': ''})
        ..send({'text': 'x' * 100, 'sign': '!'});
      time.elapse(const Duration(milliseconds: 500));
      expect(a.status, SessionStatus.playing);
      expect(a.waitingForHost, isFalse);
      expect(h.seats[1].kind, SeatKind.human);
      expect(h.view!.step, before);

      // Everything once more, as it was.
      final chats = h.chat.length;
      [...heard].forEach(raw.send);
      time.elapse(const Duration(milliseconds: 500));
      expect(h.seats[1].kind, SeatKind.human);
      expect(h.view!.step, before);
      expect(h.chat, hasLength(chats));
      expect(a.status, SessionStatus.playing);
      unawaited(rogue.close());
    }),
  );

  test(
    'the host sends a player away, who cannot come back',
    () => run(() {
      final h = host();
      wait(1);
      final a = guest('a'), rogue = guest('rogue');
      wait(3);
      expect(h.seats[2].name, 'Guest rogue');
      a.remove(2); // Only the host can.
      h.remove(0); // Not itself.
      wait(1);
      expect(rogue.status, SessionStatus.lobby);
      h.remove(2);
      wait(1);
      expect(rogue.status, SessionStatus.removed);
      expect(h.seats[2].kind, SeatKind.open);
      final again = guest('rogue');
      wait(3);
      expect(again.status, SessionStatus.removed);
      expect(h.seats[2].kind, SeatKind.open);
      h.start();
      wait(1);
      h.remove(1);
      wait(1);
      expect(a.status, SessionStatus.removed);
      expect(h.seats[1].kind, SeatKind.bot);
    }),
  );

  test(
    'phones with an older version are told to update, in both directions',
    () => run(() {
      final (raw, heard) = spy();
      final h = host();
      wait(1);
      raw.send({'t': 'join', 'v': 1, 'id': 'old', 'name': 'Old'});
      wait(1);
      expect(heard.last, containsPair('why', 'version'));
      expect(heard.last, containsPair('to', 'old'));
      expect(h.seats[1].kind, SeatKind.open);
      h.dispose();
      live.remove(h);

      final a = guest('a');
      time.elapse(const Duration(milliseconds: 100));
      raw.send({'t': 'refused', 'to': keys['a']!.id, 'why': 'version'});
      wait(1);
      expect(a.status, SessionStatus.wrongVersion);
    }),
  );

  test(
    'a goodbye still goes out when the room is closed right after it',
    () => run(() {
      final h = host();
      wait(1);
      final a = guest('a');
      wait(3);
      unawaited(h.leave());
      wait(1);
      expect(a.status, SessionStatus.hostGone);
    }),
  );

  test('works on other threads as well', () async {
    hub = Hub();
    final h = SecureTransport(HubTransport(hub), keys['host']!);
    final a = SecureTransport(HubTransport(hub), keys['a']!);
    await h.open('ABCDE');
    await a.open('ABCDE');
    final first = a.messages.first, back = h.messages.first;
    a.send({'t': 'join'});
    expect((await back)['id'], keys['a']!.id);
    h.send({
      't': 'state',
      'private': {
        keys['a']!.id: [1, 2],
        keys['b']!.id: [3],
      },
    });
    expect((await first)['private'], {
      keys['a']!.id: [1, 2],
    });
    await h.close();
    await a.close();
  });
}
