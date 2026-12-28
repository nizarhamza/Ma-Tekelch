import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yakel/game/cards.dart';
import 'package:yakel/ui/card_widgets.dart';
import 'package:yakel/ui/hero_art.dart';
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

  testWidgets('every 30 seconds the card spins into the next mode', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(_scene(const HeroArt(width: 300)));
    GameMode shown() => tester.widget<LeafCard>(find.byType(LeafCard)).mode;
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
    expect(tester.widget<LeafCard>(find.byType(LeafCard)).mode, GameMode.king);
  });

  for (final brightness in Brightness.values) {
    testWidgets('the five cards, ${brightness.name}', (tester) async {
      phone(tester, size: const Size(760, 300));
      await tester.pumpWidget(
        _scene(
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [for (final m in HeroArt.modes) LeafCard(m, width: 130)],
          ),
          brightness,
        ),
      );
      await shoot(tester, 'hero-cards-${brightness.name}');
      expect(tester.takeException(), isNull);
    });
  }
}
