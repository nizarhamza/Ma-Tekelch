import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase/supabase.dart';
import 'package:yakel/game/engine.dart';
import 'package:yakel/session/session.dart';
import 'package:yakel/session/transport.dart';

/// Speaks just enough of the Supabase Realtime protocol to relay broadcasts.
/// It stands in for the real service, which needs an account.
class LocalRealtime {
  late final HttpServer _server;
  final topics = <WebSocket, Set<String>>{};
  String get url => 'http://127.0.0.1:${_server.port}';

  Future<void> start() async {
    _server = await HttpServer.bind('127.0.0.1', 0);
    _server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      topics[socket] = {};
      socket.listen((raw) {
        final frame = jsonDecode(raw as String) as List;
        final [joinRef, ref, topic as String, event, payload] = frame;
        void reply() => socket.add(
          jsonEncode([
            joinRef,
            ref,
            topic,
            'phx_reply',
            {'status': 'ok', 'response': <String, dynamic>{}},
          ]),
        );
        switch (event) {
          case 'phx_join':
            topics[socket]!.add(topic);
            reply();
          case 'broadcast':
            for (final other in topics.keys) {
              if (other == socket || !topics[other]!.contains(topic)) continue;
              other.add(jsonEncode([null, null, topic, 'broadcast', payload]));
            }
          case 'phx_leave':
            topics[socket]!.remove(topic);
            reply();
          default:
            reply();
        }
      }, onDone: () => topics.remove(socket));
    });
  }

  Future<void> stop() => _server.close(force: true);
}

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

Future<void> until(bool Function() ready, String what) async {
  final watch = Stopwatch()..start();
  while (!ready()) {
    if (watch.elapsed > const Duration(seconds: 20)) fail('Timed out: $what');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  test('a full online game through the real Supabase client', () async {
    final server = LocalRealtime();
    await server.start();
    final clients = [
      for (var i = 0; i < 3; i++) SupabaseClient(server.url, 'test-key'),
    ];
    final host = HostSession.online(
      name: 'Host',
      code: 'ABCDE',
      transport: SupabaseTransport(clients[0]),
      pace: Pace.instant,
      think: quickMove,
    );
    await host.connect();
    expect(host.status, SessionStatus.lobby);
    final guests = [
      for (var i = 1; i < 3; i++)
        GuestSession(
          code: 'ABCDE',
          name: 'Guest $i',
          id: 'guest$i',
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
    await until(() {
      all.forEach(autoPlay);
      return all.every((p) => p.view?.phase == Phase.gameDone);
    }, 'the end of the game');
    expect(host.view!.history, hasLength(20));
    for (final g in guests) {
      expect(g.view!.liveScores, host.view!.liveScores);
    }
    await host.leave();
    await until(
      () => guests.every((g) => g.status == SessionStatus.hostGone),
      'guests told that the host left',
    );
    for (final s in all) {
      s.dispose();
    }
    for (final c in clients) {
      await c.dispose();
    }
    await server.stop();
  });

  test('no server gives a clear state instead of hanging', () async {
    final client = SupabaseClient('http://127.0.0.1:9', 'test-key');
    final guest = GuestSession(
      code: 'ABCDE',
      name: 'G',
      id: 'g',
      transport: SupabaseTransport(client),
    );
    await guest.connect();
    expect(guest.status, SessionStatus.noConnection);
    guest.dispose();
    await client.dispose();
  });
}
