import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yakel/game/cards.dart';
import 'package:yakel/ui/mode_icon.dart';
import 'package:yakel/ui/strings.dart';
import 'package:yakel/ui/theme.dart';

import 'support.dart';

void main() {
  setUpAll(loadFonts);

  Widget page(Brightness brightness, Widget child) => RepaintBoundary(
    key: shotKey,
    child: StringsScope(
      strings: const Strings(AppLanguage.french),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(brightness),
        home: Scaffold(body: child),
      ),
    ),
  );

  for (final brightness in Brightness.values) {
    testWidgets('every mode has a picture and a move: ${brightness.name}', (
      tester,
    ) async {
      phone(tester, size: const Size(1080, 800));
      await tester.pumpWidget(
        page(
          brightness,
          Column(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              for (final m in GameMode.values)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final size in [28.0, 36.0, 44.0, 80.0])
                      ModeIcon(m, size: size),
                    for (final at in [0.0, 0.12, 0.25, 0.4, 0.6, 0.8])
                      ModeIcon(m, size: 100, at: at),
                  ],
                ),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      await shoot(tester, 'modes-${brightness.name}');
    });
  }

  testWidgets('a live picture moves once each time it is shown', (
    tester,
  ) async {
    phone(tester);
    Future<void> show(bool active) => tester.pumpWidget(
      page(
        Brightness.dark,
        LiveModeIcon(GameMode.last, size: 80, active: active),
      ),
    );
    double at() => tester.widget<ModeIcon>(find.byType(ModeIcon)).at;
    await show(false);
    expect(at(), 1);
    expect(tester.hasRunningAnimations, isFalse);
    for (var i = 0; i < 2; i++) {
      await show(true);
      await tester.pump(const Duration(milliseconds: 400));
      expect(at(), inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(at(), 1);
      await show(false);
    }
    calm(tester);
    await show(true);
    await tester.pump(const Duration(milliseconds: 100));
    expect(at(), 1);
  });
}
