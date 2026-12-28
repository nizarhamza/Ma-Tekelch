import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yakel/game/engine.dart';
import 'package:yakel/main.dart';
import 'package:yakel/settings.dart';
import 'package:yakel/ui/card_widgets.dart';
import 'package:yakel/ui/home_screen.dart';
import 'package:yakel/ui/strings.dart';
import 'package:yakel/ui/theme.dart';

import 'support.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('home: start against bots, leave, resume', (tester) async {
    phone(tester);
    calm(tester);
    SharedPreferences.setMockInitialValues({'language': 'tunisian'});
    final settings = Settings(await SharedPreferences.getInstance());
    await tester.pumpWidget(
      RepaintBoundary(key: shotKey, child: YakelApp(settings)),
    );
    expect(find.text('Ma Tekelch'), findsOneWidget);
    await tester.pumpAndSettle();
    await shoot(tester, 'home');
    await tester.tap(find.text('Réglages'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Hamma');
    await shoot(tester, 'settings');
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Hamma'), findsOneWidget);
    await tester.tap(find.text('El3ab'));
    await tester.pumpAndSettle();
    expect(find.text('A3mel room'), findsOneWidget);
    await tester.tap(find.text('Ebda'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(settings.savedGame, isNotNull);
    final bots = [
      for (final seat in (settings.savedGame!['seats'] as List).skip(1))
        (seat as Map)['name'] as String,
    ];
    expect(bots.toSet(), hasLength(3));
    for (final bot in bots) {
      expect(find.text(bot), findsOneWidget);
    }

    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Okhrej'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Kammel el partie'), findsOneWidget);
    await shoot(tester, 'home-saved');
    await tester.tap(find.textContaining('Kammel el partie'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    // The same opponents are still there.
    for (final bot in bots) {
      expect(find.text(bot), findsOneWidget);
    }
    // Leave as a player would, which also stops the bots' timers.
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Okhrej'));
    await tester.pumpAndSettle();
  });

  testWidgets('the king never stands still, except with reduced motion', (
    tester,
  ) async {
    phone(tester);
    SharedPreferences.setMockInitialValues({'language': 'english'});
    final settings = Settings(await SharedPreferences.getInstance());
    await tester.pumpWidget(
      RepaintBoundary(key: shotKey, child: YakelApp(settings)),
    );
    await tester.pump(const Duration(seconds: 2));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 1500));
      expect(tester.hasRunningAnimations, isTrue);
      await shoot(tester, 'king-$i');
    }
    await tester.tap(find.text('Rules'));
    await tester.pumpAndSettle(); // Another tab is shown: nothing moves.
    await tester.tap(find.text('Home'));
    await tester.pump();
    calm(tester);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('joining offers to scan the QR code', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      StringsScope(
        strings: const Strings(AppLanguage.french),
        child: MaterialApp(
          theme: buildTheme(),
          home: const RepaintBoundary(
            child: Scaffold(body: CodeDialog('AB2CD')),
          ),
        ),
      ),
    );
    expect(find.text('Scanner le QR code'), findsOneWidget);
    expect(find.text('AB2CD'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('illegal card is refused with a hint', (tester) async {
    phone(tester);
    final s = myGame();
    await tester.pumpWidget(table(s, AppLanguage.french));
    await dealt(tester);
    await tester.tap(find.text('Dames'));
    var tested = false;
    for (var i = 0; i < 400 && !tested; i++) {
      await tester.pump(const Duration(milliseconds: 250));
      final v = s.view!;
      if (v.phase == Phase.roundDone) s.nextRound();
      if (v.myChoice) s.chooseMode(v.modesLeft(0).first);
      if (!v.myTurn) continue;
      final illegal = v.hand.where((c) => !v.playable.contains(c));
      if (illegal.isEmpty) {
        s.playCard(v.playable.first);
        continue;
      }
      final face = find.byWidgetPredicate(
        (w) => w is CardFace && w.card == illegal.first,
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tapAt(tester.getTopLeft(face) + const Offset(10, 40));
      await tester.pump();
      expect(find.textContaining('Tu dois jouer'), findsOneWidget);
      expect(s.view!.hand.length, v.hand.length);
      tested = true;
    }
    expect(tested, isTrue);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('small phone, large text, tall phone, and rules', (tester) async {
    for (final (size, text) in [
      (const Size(320, 568), 1.0),
      (const Size(360, 720), 2.0),
      (const Size(430, 932), 1.3),
    ]) {
      phone(tester, size: size);
      final s = myGame();
      await tester.pumpWidget(table(s, AppLanguage.french, text: text));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await shoot(tester, 'size-${size.width.toInt()}-deal');
      await dealt(tester);
      await shoot(tester, 'size-${size.width.toInt()}-choose');
      s.chooseMode(s.view!.modesLeft(0).first);
      await tester.pump(const Duration(milliseconds: 400));
      s.playCard(s.view!.playable.first);
      for (var i = 0; i < 9; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      await shoot(tester, 'size-${size.width.toInt()}-trick');
      await tester.tap(find.byIcon(Icons.menu_book_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await shoot(tester, 'size-${size.width.toInt()}-rules');
      await tester.pumpWidget(const SizedBox());
      s.dispose();
    }
  });

  testWidgets('saved game is valid json', (tester) async {
    Map<String, dynamic>? saved;
    final s = myGame(onSave: (j) => saved = j);
    s.chooseMode(s.view!.modesLeft(0).first);
    expect(jsonDecode(jsonEncode(saved)), isA<Map<String, dynamic>>());
    s.dispose();
  });
}
