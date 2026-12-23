import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yakel/game/engine.dart';
import 'package:yakel/session/session.dart';
import 'package:yakel/session/transport.dart';
import 'package:yakel/ui/strings.dart';

import 'support.dart';

/// Lets the test speak as the other phones.
class ScriptedTransport implements RoomTransport {
  final incoming = StreamController<Message>.broadcast();

  @override
  Stream<Message> get messages => incoming.stream;
  @override
  bool get connected => true;
  @override
  Stream<void> get reconnected => const Stream.empty();
  @override
  Future<void> open(String code) async {}
  @override
  void send(Message message) {}
  @override
  Future<void> close() => incoming.close();
}

void main() {
  setUpAll(loadFonts);

  testWidgets('host lobby: friend joins, bots fill, game starts', (
    tester,
  ) async {
    phone(tester);
    final wire = ScriptedTransport();
    final host = HostSession.online(
      name: 'Hamma',
      code: 'WXMWK',
      transport: wire,
      think: quickMove,
    );
    unawaited(host.connect());
    await tester.pumpWidget(table(host, AppLanguage.tunisian));
    await tester.pump();
    expect(find.text('WXMWK'), findsOneWidget);
    expect(find.text('Blasa fergha'), findsNWidgets(3));
    wire.incoming.add({
      't': 'join',
      'v': protocolVersion,
      'id': 'x',
      'name': 'Sami',
    });
    await tester.pump();
    await tester.pump();
    expect(find.text('Sami'), findsOneWidget);
    await shoot(tester, 'lobby-host');
    await tester.tap(find.text('Ebda'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await shoot(tester, 'lobby-started');
    expect(find.text('Sami'), findsOneWidget);
    final bots = host.seats.where((s) => s.kind == SeatKind.bot);
    expect(bots, hasLength(2));
    for (final bot in bots) {
      expect(find.text(bot.name), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox());
    host.dispose();
  });

  testWidgets('guest sees why it could not join', (tester) async {
    phone(tester);
    final guest = GuestSession(
      code: 'WXMWK',
      name: 'Sami',
      id: 'x',
      transport: ScriptedTransport(),
    );
    unawaited(guest.connect());
    await tester.pumpWidget(table(guest, AppLanguage.french));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(seconds: 21));
    await tester.pump();
    expect(find.text('Aucune table avec ce code.'), findsOneWidget);
    await shoot(tester, 'lobby-notfound');
    await tester.pumpWidget(const SizedBox());
    guest.dispose();
  });

  testWidgets('host drags a friend to another seat, plays, plays again', (
    tester,
  ) async {
    phone(tester, size: const Size(390, 844));
    final wire = ScriptedTransport();
    final host = HostSession.online(
      name: 'Hamma',
      code: 'WXMWK',
      transport: wire,
      think: quickMove,
      pace: const Pace(
        choose: Duration(milliseconds: 2200),
        reveal: Duration.zero,
        play: Duration.zero,
        showTrick: Duration.zero,
      ),
    );
    unawaited(host.connect());
    await tester.pumpWidget(table(host, AppLanguage.english));
    await tester.pump();
    for (final (id, name) in [('x', 'Sami'), ('y', 'Leila')]) {
      wire.incoming.add({
        't': 'join',
        'v': protocolVersion,
        'id': id,
        'name': name,
      });
    }
    await tester.pumpAndSettle();
    expect(host.seats.map((s) => s.name), ['Hamma', 'Sami', 'Leila', '']);
    final handles = find.byIcon(Icons.drag_handle_rounded);
    expect(handles, findsNWidgets(4));
    final drag = await tester.startGesture(tester.getCenter(handles.at(2)));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 8; i++) {
      await drag.moveBy(const Offset(0, -10));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await shoot(tester, 'lobby-drag');
    await drag.up();
    await tester.pumpAndSettle();
    expect(host.seats.map((s) => s.name), ['Hamma', 'Leila', 'Sami', '']);
    await shoot(tester, 'lobby-dragged');

    await tester.tap(find.text('Start'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    expect(find.text('Dealing...'), findsOneWidget);
    await shoot(tester, 'deal');
    // The friends stay silent, so bots take over after a while.
    for (var i = 0; i < 9000 && host.view!.phase != Phase.gameDone; i++) {
      final v = host.view!;
      if (v.myChoice) host.chooseMode(v.modesLeft(v.seat).first);
      if (v.myTurn) host.playCard(v.playable.first);
      if (v.phase == Phase.roundDone) host.nextRound();
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(host.view!.phase, Phase.gameDone);
    await tester.pump(const Duration(milliseconds: 500));
    await shoot(tester, 'play-again');
    // The scores are open while the room returns.
    await tester.tap(find.byIcon(Icons.leaderboard_rounded));
    await tester.pumpAndSettle();
    host.playAgain();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('WXMWK'), findsOneWidget);
    expect(find.text('Scores'), findsNothing);
    expect(find.text('Leila'), findsOneWidget);
    expect(find.text('Open seat'), findsOneWidget);
    await tester.tap(find.text('Start'));
    await tester.pump();
    expect(host.view!.history, isEmpty);
    await tester.pumpWidget(const SizedBox());
    host.dispose();
    await tester.pump(const Duration(seconds: 1));
  });
}
