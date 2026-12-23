import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yakel/game/engine.dart';
import 'package:yakel/main.dart';
import 'package:yakel/settings.dart';
import 'package:yakel/stats.dart';
import 'package:yakel/ui/strings.dart';
import 'package:yakel/ui/theme.dart';

import 'support.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

GameRecord sampleGame(DateTime date, int i) => GameRecord(
  date: date,
  signature: 'game $i',
  score: 600 + 37 * (i * 5 % 8),
  place: 1 + i % 3,
  online: false,
  eatenByMode: const [100, 60, 90, 40, 210],
);

void main() {
  setUpAll(loadFonts);

  for (final (name, brightness, pureBlack) in [
    ('light', Brightness.light, false),
    ('dark', Brightness.dark, false),
    ('pure black', Brightness.dark, true),
  ]) {
    test('text can be read in $name mode', () {
      final theme = buildTheme(brightness, pureBlack);
      final c = theme.colorScheme;
      final t = theme.extension<AppTokens>()!;
      expect(c.brightness, brightness);
      void readable(String name, Color text, Color ground, [double min = 4.5]) {
        final ratio = contrast(text, ground);
        expect(ratio, greaterThanOrEqualTo(min), reason: '$name: $ratio');
      }

      for (final (ground, name) in [
        (c.surface, 'background'),
        (t.panelTop, 'panel'),
        (t.panelBottom, 'panel'),
        (c.surfaceContainer, 'dialog'),
        (c.surfaceContainerHigh, 'field'),
      ]) {
        readable('text on $name', c.onSurface, ground);
        readable('quiet text on $name', c.onSurfaceVariant, ground);
        readable('gold on $name', c.primary, ground);
        readable('error on $name', c.error, ground);
      }
      readable('text on table', c.onSurface, t.table);
      readable('text on table edge', c.onSurface, t.tableEdge);
      readable('my message', c.onSurface, c.primaryContainer);
      readable('on primary', c.onPrimary, c.primary);
      for (final ground in [t.lacquer, t.lacquerEdge, t.cardBack]) {
        readable('gold drawings', c.primary, ground);
      }
      // Shapes need less than text.
      readable('outline', c.outline, c.surface, 3);

      final label =
          theme.filledButtonTheme.style!.foregroundColor?.resolve({}) ??
          c.onPrimary;
      for (final gold in [t.goldLight, t.leaf, t.goldDeep]) {
        readable('main button', label, gold);
      }
      final segment = theme.segmentedButtonTheme.style!;
      const on = {WidgetState.selected};
      readable(
        'selected segment',
        segment.foregroundColor!.resolve(on)!,
        segment.backgroundColor!.resolve(on)!,
      );
    });
  }

  testWidgets('the theme follows the phone until one is chosen', (
    tester,
  ) async {
    phone(tester);
    calm(tester);
    SharedPreferences.setMockInitialValues({'language': 'english'});
    final prefs = await SharedPreferences.getInstance();
    final settings = Settings(prefs);
    final now = DateTime(2026, 12);
    for (var i = 0; i < 8; i++) {
      settings.addGame(sampleGame(now.add(Duration(days: i)), i));
    }
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpWidget(
      RepaintBoundary(key: shotKey, child: YakelApp(settings)),
    );
    await tester.pumpAndSettle();
    Brightness shown() =>
        Theme.of(tester.element(find.byType(Scaffold).first)).brightness;
    expect(settings.themeMode, ThemeMode.system);
    expect(shown(), Brightness.dark);
    await shoot(tester, 'theme-dark-home');

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expect(shown(), Brightness.light);
    // Dark icons, or the clock disappears on ivory.
    expect(SystemChrome.latestStyle!.statusBarIconBrightness, Brightness.dark);
    await shoot(tester, 'theme-light-home');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
    await tester.pumpAndSettle();
    await shoot(tester, 'theme-light-home-2');
    for (final tab in ['Stats', 'Rules']) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
      await shoot(tester, 'theme-light-$tab');
    }
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Dark'));
    await shoot(tester, 'theme-light-settings');

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(shown(), Brightness.dark);
    expect(SystemChrome.latestStyle!.statusBarIconBrightness, Brightness.light);
    await shoot(tester, 'theme-dark-settings');
    expect(Settings(prefs).themeMode, ThemeMode.dark);

    Color ground() => Theme.of(
      tester.element(find.byType(Scaffold).first),
    ).scaffoldBackgroundColor;
    const black = Color(0xFF000000);
    expect(ground(), isNot(black));
    await tester.ensureVisible(find.text('Pure black'));
    await tester.tap(find.text('Pure black'));
    await tester.pumpAndSettle();
    expect(ground(), black);
    expect(Settings(prefs).pureBlack, isTrue);
    await shoot(tester, 'theme-black-settings');
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    await shoot(tester, 'theme-black-home');
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    // It has no say in the light theme.
    await tester.ensureVisible(find.text('Light'));
    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();
    expect(shown(), Brightness.light);
    expect(ground(), isNot(black));
    expect(find.text('Pure black'), findsNothing);
  });

  testWidgets('the table on pure black', (tester) async {
    phone(tester);
    final s = myGame();
    await tester.pumpWidget(table(s, AppLanguage.french, pureBlack: true));
    await loadLogo(tester);
    await dealt(tester);
    await shoot(tester, 'theme-black-choose');
    s.chooseMode(s.view!.modesLeft(0).first);
    await tester.pump(const Duration(milliseconds: 400));
    s.playCard(s.view!.playable.first);
    await tester.pump(const Duration(milliseconds: 1000));
    await shoot(tester, 'theme-black-trick');
    await tester.pumpWidget(const SizedBox());
    s.dispose();
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('the table by day', (tester) async {
    phone(tester);
    final s = myGame();
    await tester.pumpWidget(
      table(s, AppLanguage.french, brightness: Brightness.light),
    );
    await loadLogo(tester);
    // While the cards fly, their backs are large enough to see.
    await tester.pump(const Duration(milliseconds: 700));
    await shoot(tester, 'theme-light-deal');
    await dealt(tester);
    await shoot(tester, 'theme-light-choose');
    s.chooseMode(s.view!.modesLeft(0).first);
    await tester.pump(const Duration(milliseconds: 400));
    s.playCard(s.view!.playable.first);
    for (var i = 0; i < 9; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await shoot(tester, 'theme-light-trick');
    for (var i = 0; i < 400 && s.view!.phase != Phase.roundDone; i++) {
      if (s.view!.myTurn) s.playCard(s.view!.playable.first);
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.pump(const Duration(milliseconds: 400));
    await shoot(tester, 'theme-light-round');
    await tester.tap(find.byIcon(Icons.leaderboard_rounded));
    await tester.pumpAndSettle();
    await shoot(tester, 'theme-light-scores');
    await tester.pumpWidget(const SizedBox());
    s.dispose();
    await tester.pump(const Duration(seconds: 3));
  });
}
