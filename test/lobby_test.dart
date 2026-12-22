import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
    expect(find.text('Hedi'), findsOneWidget);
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
}
