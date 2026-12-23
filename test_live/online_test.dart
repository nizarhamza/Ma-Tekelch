// Uses the real Supabase project, so it is not part of `flutter test`. Run:
// flutter test test_live --dart-define-from-file=supabase.json
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase/supabase.dart';
import 'package:yakel/game/engine.dart';
import 'package:yakel/session/secure.dart';
import 'package:yakel/session/session.dart';
import 'package:yakel/session/transport.dart';

/// Joins a room opened in the real app instead of opening one here.
const roomToJoin = String.fromEnvironment('ROOM');

/// As the app does it, for a phone that was never here before.
Future<(RoomTransport, String)> enter(
  SupabaseClient client,
  String code,
) async {
  final key = await RoomKey.of(randomCode(52), code);
  return (SecureTransport(SupabaseTransport(client), key), key.id);
}

SupabaseClient client() => SupabaseClient(OnlineConfig.url, OnlineConfig.key);

Future<int> quickMove(BotTask task) async {
  final v = task.view;
  return v.phase == Phase.choosing
      ? v.modesLeft(v.seat).first.index
      : v.playable.first.id;
}

void autoPlay(GameSession s) {
  final v = s.view;
  if (v == null) return;
  if (v.myChoice) s.chooseMode(v.modesLeft(v.seat).last);
  if (v.myTurn) s.playCard(v.playable.last);
  if (s.isHost && v.phase == Phase.roundDone) s.nextRound();
}

Future<void> until(
  bool Function() ready,
  String what, {
  int seconds = 20,
}) async {
  final watch = Stopwatch()..start();
  while (!ready()) {
    if (watch.elapsed > Duration(seconds: seconds)) fail('Timed out: $what');
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

void main() {
  test(
    'three rounds with two guests, then one of them goes on as the host',
    () async {
      expect(OnlineConfig.isReady, isTrue, reason: 'supabase.json is empty');
      final clients = [client(), client(), client()];
      final code = randomCode();
      final (wire, id) = await enter(clients[0], code);
      final host = HostSession.online(
        name: 'Host',
        code: code,
        id: id,
        transport: wire,
        pace: const Pace(
          choose: Duration(milliseconds: 150),
          reveal: Duration.zero,
          play: Duration(milliseconds: 150),
          showTrick: Duration(milliseconds: 200),
        ),
        think: quickMove,
      );
      await host.connect();
      expect(host.status, SessionStatus.lobby);
      final guests = <Room>[];
      for (var i = 1; i < 3; i++) {
        final (wire, id) = await enter(clients[i], code);
        final guest = GuestSession(
          code: code,
          name: 'Guest $i',
          id: id,
          transport: wire,
          pace: host.pace,
          think: quickMove,
        );
        guests.add(Room(guest));
        await guest.connect();
      }
      await until(
        () => guests.every((g) => g.status == SessionStatus.lobby),
        'guests in the lobby',
      );
      host.start();
      final all = <GameSession>[host, ...guests];
      final watch = Stopwatch()..start();
      await until(
        () {
          if (host.view!.history.length < 3) all.forEach(autoPlay);
          return all.every((p) => (p.view?.history.length ?? 0) == 3);
        },
        'three rounds',
        seconds: 100,
      );
      // ignore: avoid_print
      print('3 rounds in ${watch.elapsed.inSeconds} s');
      for (final g in guests) {
        expect(g.view!.liveScores, host.view!.liveScores);
      }
      await host.leave();
      await until(
        () => guests.every((g) => g.canTakeOver),
        'guests told that the host left',
      );
      guests.last.takeOver();
      await until(
        () {
          if (guests.last.view!.history.length < 4) guests.forEach(autoPlay);
          return guests.every((g) => g.view!.history.length == 4);
        },
        'a round without the first host',
        seconds: 60,
      );
      expect(guests.map((g) => g.isHost), [false, true]);
      expect(guests.first.view!.liveScores, guests.last.view!.liveScores);
      for (final g in guests) {
        g.dispose();
      }
      for (final c in clients) {
        await c.dispose();
      }
    },
    skip: roomToJoin != '',
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'joins a room opened in the app',
    () async {
      final c = client();
      final (wire, id) = await enter(c, roomToJoin);
      final joined = GuestSession(
        code: roomToJoin,
        name: 'Sami',
        id: id,
        transport: wire,
      );
      final guest = Room(joined);
      await joined.connect();
      // The host may have to allow it.
      await until(() => guest.seat != null, 'a seat', seconds: 60);
      // ignore: avoid_print
      print('in the room');
      await until(() => guest.view != null, 'the start', seconds: 60);
      final watch = Stopwatch()..start();
      var played = 0;
      guest.addListener(() {
        final v = guest.view;
        if (v != null) played = 8 - v.handCounts[v.seat];
      });
      while (watch.elapsed.inSeconds <
          const int.fromEnvironment('FOR', defaultValue: 35)) {
        if (!const bool.fromEnvironment('IDLE')) autoPlay(guest);
        if (guest.canTakeOver) {
          // ignore: avoid_print
          print('goes on without the host after ${watch.elapsed.inSeconds} s');
          guest.takeOver();
        }
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      // ignore: avoid_print
      print(
        'guest played $played cards, round ${guest.view!.roundNumber}, '
        '${guest.view!.phase.name}, hands ${guest.view!.handCounts}',
      );
      await guest.leave();
      await c.dispose();
    },
    skip: roomToJoin == '',
    timeout: const Timeout(Duration(minutes: 6)),
  );
}
