// Uses the real Supabase project, so it is not part of `flutter test`. Run:
// flutter test test_live --dart-define-from-file=supabase.json
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase/supabase.dart';
import 'package:yakel/game/engine.dart';
import 'package:yakel/session/session.dart';
import 'package:yakel/session/transport.dart';

/// Joins a room opened in the real app instead of opening one here.
const roomToJoin = String.fromEnvironment('ROOM');

SupabaseClient client() => SupabaseClient(OnlineConfig.url, OnlineConfig.key);

Future<int> quickMove(GameView v) async => v.phase == Phase.choosing
    ? v.modesLeft(v.seat).first.index
    : v.playable.first.id;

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
    'three rounds with two guests',
    () async {
      expect(OnlineConfig.isReady, isTrue, reason: 'supabase.json is empty');
      final clients = [client(), client(), client()];
      final code = randomCode();
      final host = HostSession.online(
        name: 'Host',
        code: code,
        transport: SupabaseTransport(clients[0]),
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
      final guests = [
        for (var i = 1; i < 3; i++)
          GuestSession(
            code: code,
            name: 'Guest $i',
            id: randomCode(20),
            transport: SupabaseTransport(clients[i]),
          ),
      ];
      for (final g in guests) {
        await g.connect();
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
        () => guests.every((g) => g.status == SessionStatus.hostGone),
        'guests told that the host left',
      );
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
      final guest = GuestSession(
        code: roomToJoin,
        name: 'Sami',
        id: randomCode(20),
        transport: SupabaseTransport(c),
      );
      await guest.connect();
      await until(() => guest.status == SessionStatus.lobby, 'the lobby');
      // ignore: avoid_print
      print('in the lobby');
      await until(() => guest.view != null, 'the start', seconds: 60);
      final watch = Stopwatch()..start();
      var played = 0;
      guest.addListener(() {
        final v = guest.view;
        if (v != null) played = 8 - v.handCounts[v.seat];
      });
      while (watch.elapsed.inSeconds < 35) {
        autoPlay(guest);
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      // ignore: avoid_print
      print('guest played $played cards, round ${guest.view!.roundNumber}');
      await guest.leave();
      await c.dispose();
    },
    skip: roomToJoin == '',
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
