import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yakel/session/session.dart';
import 'package:yakel/ui/strings.dart';

import 'session_test.dart' show Hub, HubTransport, autoPlay;
import 'support.dart';

/// What people see when a friend returns with a new phone, and when there is
/// no internet.
void main() {
  setUpAll(loadFonts);

  for (final (name, size, text, language) in [
    ('360', const Size(360, 720), 1.0, AppLanguage.french),
    ('320', const Size(320, 568), 1.0, AppLanguage.tunisian),
    ('large-text', const Size(360, 780), 2.0, AppLanguage.english),
  ]) {
    testWidgets('returning and offline: $name', (tester) async {
      phone(tester, size: size);
      final semantics = tester.ensureSemantics();
      final hub = Hub(), s = Strings(language);
      Map<String, dynamic>? saved;
      final host = Room(
        HostSession.online(
          name: 'Hamma',
          code: 'WXMWK',
          id: 'h',
          transport: HubTransport(hub),
          think: quickMove,
          onSave: (j) => saved = j,
        )..connect(),
      );
      Room guest(String id, String name) => Room(
        GuestSession(
          code: 'WXMWK',
          name: name,
          id: id,
          transport: HubTransport(hub),
          think: quickMove,
        )..connect(),
      );
      Future<void> pass(int seconds) async {
        for (var t = 0; t < seconds * 4; t++) {
          await tester.pump(const Duration(milliseconds: 250));
        }
      }

      Future<void> check(String part) async {
        expect(tester.takeException(), isNull);
        await shoot(tester, 'return-$name-$part');
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }

      await tester.pumpWidget(table(host, language, text: text));
      await pass(1);
      final a = guest('a', 'Samira');
      await pass(3);
      host.start();
      a.dispose();
      for (var i = 0; i < 40; i++) {
        autoPlay(host);
        await pass(1);
      }
      final again = guest('new', 'Samira');
      await pass(3);
      expect(find.text(s.wantsIn('Samira')), findsOneWidget);
      await check('asks');
      await tester.tap(find.text(s.answer));
      await pass(1);
      expect(find.text(s.seatOf('Samira')), findsOneWidget);
      await check('answer');
      await tester.ensureVisible(find.text(s.seatOf('Samira')));
      await tester.tap(find.text(s.seatOf('Samira')));
      await pass(1);
      expect(again.seat, 1);
      expect(find.text(s.answer), findsNothing);

      // Later, without internet.
      final kept = saved!;
      again.dispose();
      await tester.pumpWidget(const SizedBox());
      host.dispose();
      final back = Room(
        HostSession.resume(
          kept,
          transport: HubTransport(hub)..offline = true,
          think: quickMove,
        )..connect(),
      );
      await tester.pumpWidget(table(back, language, text: text));
      await pass(1);
      expect(find.text(s.retry), findsOneWidget);
      await check('offline');
      await tester.tap(find.text(s.retry));
      await pass(1);
      await tester.ensureVisible(find.text(s.playAlone));
      await tester.tap(find.text(s.playAlone));
      await pass(3);
      expect(back.status, SessionStatus.playing);
      // At the table, and on a wide enough screen next to the points.
      expect(find.text('Samira'), findsWidgets);
      await check('alone');
      await tester.pumpWidget(const SizedBox());
      back.dispose();
      await tester.pump(const Duration(seconds: 1));
      semantics.dispose();
    });
  }
}
