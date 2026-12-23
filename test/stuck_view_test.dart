import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yakel/game/engine.dart';
import 'package:yakel/session/session.dart';
import 'package:yakel/ui/strings.dart';
import 'package:yakel/ui/table_view.dart';

import 'session_test.dart' show Hub, HubTransport;
import 'support.dart';

/// What people see when somebody is idle, gone, or not welcome.
void main() {
  setUpAll(loadFonts);

  for (final (name, size, text, language) in [
    ('360', const Size(360, 720), 1.0, AppLanguage.french),
    ('320', const Size(320, 568), 1.0, AppLanguage.tunisian),
    ('large-text', const Size(360, 780), 2.0, AppLanguage.english),
  ]) {
    testWidgets('idle, removed and continued: $name', (tester) async {
      phone(tester, size: size);
      final semantics = tester.ensureSemantics();
      final hub = Hub(), s = Strings(language);
      const pace = Pace(
        choose: Duration(milliseconds: 200),
        reveal: Duration.zero,
        play: Duration(milliseconds: 200),
        showTrick: Duration(milliseconds: 200),
      );
      Map<String, dynamic>? saved;
      final hostWire = HubTransport(hub);
      final host = Room(
        HostSession.online(
          name: 'Hamma',
          code: 'WXMWK',
          id: 'h',
          transport: hostWire,
          think: quickMove,
          pace: pace,
        )..connect(),
      );
      Room guest(String id, String name) => Room(
        GuestSession(
          code: 'WXMWK',
          name: name,
          id: id,
          transport: HubTransport(hub),
          think: quickMove,
          pace: pace,
          onSave: id == 'c' ? (j) => saved = j : null,
        )..connect(),
      );
      Future<void> pass(int seconds) async {
        for (var t = 0; t < seconds * 4; t++) {
          await tester.pump(const Duration(milliseconds: 250));
        }
      }

      Future<void> check(String part) async {
        expect(tester.takeException(), isNull);
        await shoot(tester, 'stuck-$name-$part');
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }

      await tester.pumpWidget(table(host, language, text: text));
      await pass(1);
      final a = guest('a', 'Samira'), b = guest('b', 'Inconnu');
      await pass(2);

      // The host sends somebody away in the lobby.
      await check('lobby');
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
      await pass(1);
      await tester.tap(find.byIcon(Icons.person_remove_outlined).last);
      await pass(1);
      expect(find.text(s.removeTitle('Inconnu')), findsOneWidget);
      await check('remove');
      await tester.tap(find.text(s.removeButton));
      await pass(1);
      expect(b.status, SessionStatus.removed);
      expect(host.seats.where((x) => x.kind == SeatKind.human), hasLength(2));

      final c = guest('c', 'Leila');
      await pass(2);
      host.start();
      // Until somebody idle holds up the game for long.
      bool hurry() =>
          host.timeLeft != null &&
          host.timeLeft!.inSeconds < 12 &&
          host.view!.phase != Phase.roundDone;
      for (var i = 0; i < 300 && !hurry(); i++) {
        await pass(1);
      }
      expect(find.byIcon(Icons.timer_outlined), findsOneWidget);
      await check('countdown');

      // And away from the table.
      // Left, across, right: the one on the left is a bot.
      await tester.tap(find.byType(PlayerBadge).at(1));
      await pass(1);
      expect(find.text(s.removeBody), findsOneWidget);
      await tester.tap(find.text(s.cancel));
      await pass(1);
      expect(host.seats.where((x) => x.kind == SeatKind.human), hasLength(3));

      for (var i = 0; i < 900 && host.view!.phase != Phase.roundDone; i++) {
        await pass(1);
      }
      expect(find.textContaining(RegExp(r'\d+ s$')), findsOneWidget);
      await check('round');

      // The host is gone. Its friend sees it, and goes on.
      await tester.pumpWidget(table(c, language, text: text));
      host.dispose();
      await pass(60);
      expect(find.text(s.goOn), findsOneWidget);
      await check('gone');
      await tester.tap(find.text(s.goOn));
      await pass(2);
      expect(c.isHost, isTrue);
      expect(find.text(s.goOn), findsNothing);
      expect(a.hostSeat, c.seat);
      expect(c.view!.hand, isEmpty, reason: 'the round is over');
      expect(HostSession.readSave(jsonEncode(saved)), isNotNull);
      await check('continued');

      await tester.pumpWidget(table(b, language, text: text));
      await pass(1);
      expect(find.text(s.removed), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      a.dispose();
      b.dispose();
      c.dispose();
      await tester.pump(const Duration(seconds: 1));
      semantics.dispose();
      unawaited(hostWire.close());
    });
  }
}
