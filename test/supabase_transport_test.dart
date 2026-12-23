import 'dart:async';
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

  Future<void> start([int port = 0]) async {
    _server = await HttpServer.bind('127.0.0.1', port);
    _server.listen((request) async {
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        // The client's fallback while it is disconnected. Lost here.
        request.response.statusCode = 503;
        await request.response.close();
        return;
      }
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
              final text = jsonEncode([
                null,
                null,
                topic,
                'broadcast',
                payload,
              ]);
              Timer(delay, () {
                if (topics.containsKey(other)) other.add(text);
              });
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

  /// Delay added to every relayed message.
  Duration delay = Duration.zero;

  /// Drops every connection, like a phone that changes network.
  void cutAll() {
    for (final socket in topics.keys.toList()) {
      socket.close();
    }
    topics.clear();
  }
}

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

  test('a slow connection that is cut in the middle of the game', () async {
    final server = LocalRealtime();
    await server.start();
    final clients = [
      for (var i = 0; i < 2; i++) SupabaseClient(server.url, 'test-key'),
    ];
    final host = HostSession.online(
      name: 'Host',
      code: 'ABCDE',
      transport: SupabaseTransport(clients[0]),
      pace: Pace.instant,
      think: quickMove,
    );
    await host.connect();
    final guest = GuestSession(
      code: 'ABCDE',
      name: 'Guest',
      id: 'guest',
      transport: SupabaseTransport(clients[1]),
    );
    await guest.connect();
    await until(() => guest.status == SessionStatus.lobby, 'the lobby');
    server.delay = const Duration(milliseconds: 150);
    host.start();
    void play() {
      if (host.view!.history.length >= 3) return;
      autoPlay(host);
      autoPlay(guest);
    }

    await until(() {
      play();
      return host.view!.history.length == 1;
    }, 'the first round');
    server.cutAll();
    await until(() => !host.transport!.connected, 'the host to notice');
    final watch = Stopwatch()..start();
    await until(() => host.transport!.connected, 'the host to reconnect');
    await until(() => guest.transport.connected, 'the guest to reconnect');
    // ignore: avoid_print
    print('back after ${watch.elapsedMilliseconds} ms');
    await until(() {
      play();
      return host.view!.history.length == 3 && guest.view!.history.length == 3;
    }, 'two more rounds');
    expect(guest.view!.liveScores, host.view!.liveScores);
    expect(host.seats[1].online, isTrue);
    host.dispose();
    guest.dispose();
    for (final c in clients) {
      await c.dispose();
    }
    await server.stop();
  });

  test('trying again after the server could not be reached', () async {
    // Finds a free port, and leaves it closed at first.
    final probe = await HttpServer.bind('127.0.0.1', 0);
    final port = probe.port;
    await probe.close();
    final clients = [
      for (var i = 0; i < 2; i++)
        SupabaseClient('http://127.0.0.1:$port', 'test-key'),
    ];
    const patience = Duration(seconds: 2);
    final host = HostSession.online(
      name: 'Host',
      code: 'ABCDE',
      transport: SupabaseTransport(clients[0], patience),
      think: quickMove,
    );
    final guest = GuestSession(
      code: 'ABCDE',
      name: 'Guest',
      id: 'guest',
      transport: SupabaseTransport(clients[1], patience),
    );
    await Future.wait([host.connect(), guest.connect()]);
    expect(host.status, SessionStatus.noConnection);
    expect(guest.status, SessionStatus.noConnection);
    host.retry(); // Too early.
    expect(host.status, SessionStatus.connecting);
    await until(
      () => host.status == SessionStatus.noConnection,
      'the second attempt to fail',
    );

    final server = LocalRealtime();
    await server.start(port);
    void again() {
      host.retry();
      guest.retry();
    }

    await until(() {
      again();
      return host.status == SessionStatus.lobby &&
          guest.status == SessionStatus.lobby;
    }, 'both in the room');
    expect(host.seats[1].name, 'Guest');
    host.dispose();
    guest.dispose();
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
      transport: SupabaseTransport(client, const Duration(seconds: 2)),
    );
    await guest.connect();
    expect(guest.status, SessionStatus.noConnection);
    guest.dispose();
    await client.dispose();
  });
}
