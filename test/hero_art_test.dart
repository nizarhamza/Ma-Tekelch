import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yakel/game/cards.dart';
import 'package:yakel/ui/card_widgets.dart';
import 'package:yakel/ui/hero_art.dart';
import 'package:yakel/ui/mode_icon.dart';
import 'package:yakel/ui/strings.dart';
import 'package:yakel/ui/theme.dart';

import 'support.dart';

Widget _scene(Widget child, [Brightness brightness = Brightness.dark]) =>
    RepaintBoundary(
      key: shotKey,
      child: StringsScope(
        strings: const Strings(AppLanguage.english),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(brightness),
          home: Scaffold(body: Center(child: child)),
        ),
      ),
    );

void main() {
  setUpAll(loadFonts);

  testWidgets('every 30 seconds the picture spins into the next mode', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(_scene(const HeroArt(width: 300)));
    GameMode shown() => tester.widget<ModeIcon>(find.byType(ModeIcon)).mode;
    await tester.pump(const Duration(seconds: 5));
    final seen = [shown()];
    for (var i = 0; i < HeroArt.modes.length; i++) {
      // Still there shortly before.
      await tester.pump(const Duration(seconds: 23));
      expect(shown(), seen.last);
      await tester.pump(const Duration(milliseconds: 1250));
      expect(find.byType(CardBack), findsOneWidget);
      if (i == 0) await shoot(tester, 'hero-spin');
      await tester.pump(const Duration(milliseconds: 5750));
      seen.add(shown());
    }
    expect(seen, [...HeroArt.modes, HeroArt.modes.first]);
    expect(seen.toSet(), GameMode.values.toSet());
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the king stays with reduced motion', (tester) async {
    calm(tester);
    await tester.pumpWidget(_scene(const HeroArt(width: 300)));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 1));
    final icon = tester.widget<ModeIcon>(find.byType(ModeIcon));
    expect(icon.mode, GameMode.king);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('each picture makes its own move again and again', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(_scene(const HeroArt(width: 300)));
    double at() => tester.widget<ModeIcon>(find.byType(ModeIcon)).at;
    await tester.pump();
    for (var second = 0; second < 60; second += 5) {
      await tester.pump(const Duration(seconds: 1));
      expect(at(), inExclusiveRange(0, 1), reason: 'at ${second + 1} s');
      await tester.pump(const Duration(seconds: 2));
      expect(at(), 1, reason: 'at ${second + 3} s');
      await tester.pump(const Duration(seconds: 2));
    }
    await tester.pumpWidget(const SizedBox());
  });

  for (final brightness in Brightness.values) {
    testWidgets('the five pictures in the ring, ${brightness.name}', (
      tester,
    ) async {
      phone(tester);
      await tester.pumpWidget(_scene(const HeroArt(width: 212), brightness));
      await tester.pump();
      for (final mode in HeroArt.modes) {
        // In the middle of a move, then at rest.
        await tester.pump(const Duration(milliseconds: 5600));
        await shoot(tester, 'hero-${mode.name}-${brightness.name}-move');
        await tester.pump(const Duration(milliseconds: 3400));
        await shoot(tester, 'hero-${mode.name}-${brightness.name}-rest');
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 21));
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
}
