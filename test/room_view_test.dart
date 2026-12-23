import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yakel/account.dart';
import 'package:yakel/main.dart';
import 'package:yakel/session/session.dart';
import 'package:yakel/session/voice.dart';
import 'package:yakel/settings.dart';
import 'package:yakel/ui/game_screen.dart';
import 'package:yakel/ui/room_tools.dart';
import 'package:yakel/ui/strings.dart';
import 'package:yakel/ui/theme.dart';
import 'package:yakel/updater.dart';

import 'account_test.dart' show FakeCloud;
import 'session_test.dart' show Hub, HubTransport;
import 'social_test.dart' show FakeEngine;
import 'support.dart';

void main() {
  setUpAll(loadFonts);

  for (final (name, size, text, language) in [
    ('360', const Size(360, 720), 1.0, AppLanguage.french),
    ('320', const Size(320, 568), 1.0, AppLanguage.tunisian),
    ('large-text', const Size(360, 780), 2.0, AppLanguage.english),
  ]) {
    testWidgets('room with voice and messages: $name', (tester) async {
      phone(tester, size: size);
      final semantics = tester.ensureSemantics();
      final hub = Hub();
      final host = HostSession.online(
        name: 'Hamma',
        code: 'WXMWK',
        transport: HubTransport(hub),
        think: quickMove,
        // The bots wait, so the table stands still.
        pace: const Pace(
          choose: Duration(hours: 1),
          play: Duration(hours: 1),
          showTrick: Duration(hours: 1),
        ),
      );
      final guest = GuestSession(
        code: 'WXMWK',
        name: 'Samira',
        id: 'x',
        transport: HubTransport(hub),
      );
      final engine = FakeEngine();
      final mine = VoiceRoom(host.transport!, engine, () => host.seat);
      final hers = VoiceRoom(guest.transport, FakeEngine(), () => guest.seat);
      unawaited(host.connect());
      Widget app() => RepaintBoundary(
        key: shotKey,
        child: StringsScope(
          strings: Strings(language),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(text)),
              child: child!,
            ),
            home: GameScreen(host, voice: mine),
          ),
        ),
      );
      Future<void> pass(int milliseconds) async {
        for (var t = 0; t < milliseconds; t += 100) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      final s = Strings(language);
      await tester.pumpWidget(app());
      unawaited(guest.connect());
      await pass(600);
      expect(find.text(s.start), findsOneWidget);
      unawaited(hers.toggleMic());
      await pass(600);
      await shoot(tester, 'room-$name-lobby');
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      await tester.tap(find.byIcon(Icons.mic_off_rounded));
      await pass(500);
      expect(mine.micOn, isTrue);
      expect(engine.open, isTrue);

      await tester.tap(find.text(s.start));
      await pass(600);
      guest.say('Yalla, let us play! I will not eat a single card today.');
      await pass(600);
      expect(find.textContaining('Yalla'), findsOneWidget);
      expect(find.text('1'), findsWidgets);
      await shoot(tester, 'room-$name-table');
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      await tester.tap(find.byType(ChatButton));
      await pass(800);
      await tester.enterText(find.byType(TextField), 'We will see');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await pass(400);
      expect(guest.chat.last.text, 'We will see');
      await shoot(tester, 'room-$name-chat');
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      // The phone shows another app: nobody may keep listening.
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await pass(300);
      expect(mine.micOn, isFalse);
      expect(engine.open, isFalse);
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);

      await tester.pumpWidget(const SizedBox());
      mine.dispose();
      hers.dispose();
      host.dispose();
      guest.dispose();
      semantics.dispose();
      await pass(200);
    });

    testWidgets('account and update: $name', (tester) async {
      phone(tester, size: size);
      calm(tester);
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      SharedPreferences.setMockInitialValues({'language': language.name});
      final settings = Settings(await SharedPreferences.getInstance());
      final cloud = FakeCloud({})..ready = false;
      final account = Account(settings, cloud);
      final updater = Updater(supported: false)
        ..release = Release('0.4.0', Uri.parse('https://x'), 26000000, '')
        ..state = UpdateState.available;
      await tester.pumpWidget(
        RepaintBoundary(
          key: shotKey,
          child: YakelApp(settings, account: account, updater: updater),
        ),
      );
      await account.start();
      await tester.pumpAndSettle();
      final s = Strings(language);
      expect(find.text(s.updateTitle('0.4.0')), findsOneWidget);
      await shoot(tester, 'account-$name-update');
      await tester.tap(find.byIcon(Icons.tune_rounded));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(s.signInGoogle));
      await tester.tap(find.text(s.signInGoogle));
      await tester.pumpAndSettle();
      expect(find.text(s.googleNotSetUp), findsOneWidget);
      await shoot(tester, 'account-$name-signin');
      cloud.become(
        const CloudUser('1', email: 'a.very.long.address@example.com'),
      );
      await tester.pumpAndSettle();
      // The account takes less room than the button it replaces.
      await tester.ensureVisible(find.text(s.saved, skipOffstage: false));
      await tester.pumpAndSettle();
      expect(find.text(s.saved), findsOneWidget);
      await shoot(tester, 'account-$name-signedin');
      account.dispose();
      await tester.pumpWidget(const SizedBox());
    });
  }
}
