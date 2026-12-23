import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yakel/game/cards.dart';
import 'package:yakel/game/engine.dart';
import 'package:yakel/session/session.dart';
import 'package:yakel/ui/mode_icon.dart';
import 'package:yakel/ui/strings.dart';
import 'package:yakel/ui/table_view.dart';

import 'support.dart';

/// A game where the bot at [seat] chooses first.
HostSession botGame(int seat) {
  for (var seed = 0; ; seed++) {
    if (GameEngine(random: Random(seed)).chooser == seat) {
      return HostSession.offline(
        name: 'Hamma',
        think: quickMove,
        random: Random(seed),
      );
    }
  }
}

void main() {
  setUpAll(loadFonts);

  final reveal = find.byType(ModeReveal);

  Future<void> pass(WidgetTester tester, int milliseconds) async {
    for (var t = 0; t < milliseconds; t += 50) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> close(WidgetTester tester, GameSession s) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  }

  testWidgets('my mode is shown before I can play', (tester) async {
    phone(tester);
    final s = myGame();
    await tester.pumpWidget(table(s, AppLanguage.english));
    await loadLogo(tester);
    await dealt(tester);
    expect(reveal, findsNothing);
    await tester.tap(find.text('Queens'));
    await tester.pump();
    expect(reveal, findsOneWidget);
    expect(find.text('You chose: Queens'), findsOneWidget);
    for (var t = 0; t < 2800; t += 200) {
      await shoot(tester, 'reveal-mine-${'$t'.padLeft(4, '0')}');
      if (t == 1000) {
        await tapFirstLegal(tester, s);
        expect(s.view!.trick, isEmpty);
      }
      await pass(tester, 200);
    }
    await pass(tester, 50);
    expect(reveal, findsNothing);
    expect(find.text('Your turn'), findsOneWidget);
    expect(find.text('Queens'), findsOneWidget);
    await pass(tester, 200);
    await tapFirstLegal(tester, s);
    expect(s.view!.trick, hasLength(1));
    await close(tester, s);
  });

  testWidgets('a bot shows its mode, then waits to play', (tester) async {
    phone(tester);
    final s = botGame(1);
    await tester.pumpWidget(table(s, AppLanguage.french));
    await loadLogo(tester);
    for (var i = 0; i < 100 && s.view!.phase == Phase.choosing; i++) {
      await pass(tester, 50);
    }
    expect(reveal, findsOneWidget);
    expect(find.text('${s.seats[1].name} a choisi : Carreaux'), findsOneWidget);
    for (var t = 0; t < 2800; t += 200) {
      expect(reveal, findsOneWidget);
      expect(s.view!.trick, isEmpty);
      await shoot(tester, 'reveal-bot-${'$t'.padLeft(4, '0')}');
      await pass(tester, 200);
    }
    await pass(tester, 100);
    expect(reveal, findsNothing);
    expect(s.view!.trick, isEmpty);
    await pass(tester, 1000);
    expect(s.view!.trick, isNotEmpty);
    await close(tester, s);
  });

  testWidgets('it ends when somebody already played, and comes once', (
    tester,
  ) async {
    phone(tester);
    final s = myGame();
    await tester.pumpWidget(table(s, AppLanguage.english));
    await dealt(tester);
    s.chooseMode(GameMode.king);
    await pass(tester, 300);
    expect(reveal, findsOneWidget);
    s.playCard(s.view!.playable.first);
    await tester.pump();
    expect(reveal, findsNothing);
    var shown = 0;
    for (var i = 0; i < 2000 && s.view!.phase != Phase.roundDone; i++) {
      if (s.view!.myTurn) s.playCard(s.view!.playable.first);
      await pass(tester, 50);
      shown += reveal.evaluate().length;
    }
    expect(s.view!.phase, Phase.roundDone);
    expect(shown, 0);
    await close(tester, s);
  });

  testWidgets('with reduced motion it stands still', (tester) async {
    phone(tester);
    calm(tester);
    final s = myGame();
    await tester.pumpWidget(table(s, AppLanguage.english));
    await loadLogo(tester);
    await tester.pump(const Duration(milliseconds: 300));
    s.chooseMode(GameMode.generale);
    await tester.pump();
    Rect icon() => tester.getRect(
      find.descendant(of: reveal, matching: find.byType(ModeIcon)),
    );
    await pass(tester, 500);
    final before = icon();
    await shoot(tester, 'reveal-calm');
    await pass(tester, 1800);
    expect(icon(), before);
    await pass(tester, 600);
    expect(reveal, findsNothing);
    await close(tester, s);
  });

  for (final (size, text, brightness) in [
    (const Size(320, 568), 1.0, Brightness.light),
    (const Size(360, 720), 2.0, Brightness.dark),
    (const Size(430, 932), 1.3, Brightness.light),
  ]) {
    testWidgets('it fits on ${size.width.toInt()}', (tester) async {
      phone(tester, size: size);
      final s = myGame();
      await tester.pumpWidget(
        table(s, AppLanguage.tunisian, text: text, brightness: brightness),
      );
      await loadLogo(tester);
      await dealt(tester);
      s.chooseMode(GameMode.king);
      await tester.pump();
      await pass(tester, 1100);
      await shoot(tester, 'reveal-size-${size.width.toInt()}');
      await close(tester, s);
    });
  }
}
