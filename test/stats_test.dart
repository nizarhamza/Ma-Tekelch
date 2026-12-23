import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yakel/game/cards.dart';
import 'package:yakel/game/engine.dart';
import 'package:yakel/main.dart';
import 'package:yakel/session/session.dart';
import 'package:yakel/settings.dart';
import 'package:yakel/stats.dart';

import 'support.dart';

GameEngine finishedGame(int seed) {
  final e = GameEngine(random: Random(seed));
  while (e.phase != Phase.gameDone) {
    switch (e.phase) {
      case Phase.choosing:
        e.chooseMode(e.chooser, e.modesLeft(e.chooser).first);
      case Phase.playing:
        e.playCard(e.turn, e.viewFor(e.turn).playable.first);
      case Phase.trickDone:
        e.collectTrick();
      default:
        e.nextRound();
    }
  }
  return e;
}

GameRecord record(int seed, {int seat = 0}) => GameRecord.of(
  finishedGame(seed).viewFor(seat),
  online: seed.isOdd,
  date: DateTime(2026, 12, 1 + seed),
);

Future<Settings> settingsWith(int games, {String language = 'french'}) async {
  SharedPreferences.setMockInitialValues({
    'language': language,
    'name': 'Sami',
  });
  final settings = Settings(await SharedPreferences.getInstance());
  for (var i = 0; i < games; i++) {
    settings.addGame(record(i, seat: i % 4));
  }
  return settings;
}

void main() {
  setUpAll(loadFonts);

  test('a record matches the game it comes from', () {
    final e = finishedGame(3);
    final records = [for (var s = 0; s < 4; s++) record(3, seat: s)];
    for (var s = 0; s < 4; s++) {
      expect(records[s].score, e.scores[s]);
      expect(records[s].eatenByMode.reduce((a, b) => a + b), e.scores[s]);
      expect(records[s].won, e.viewFor(s).winners.contains(s));
    }
    expect(records.where((r) => r.won), isNotEmpty);
  });

  test('statistics survive a restart, and a game counts once', () async {
    final settings = await settingsWith(5);
    settings.addGame(record(2, seat: 2));
    expect(settings.stats.played, 5);
    final again = Settings(await SharedPreferences.getInstance()).stats;
    expect(again.played, 5);
    expect(again.average, settings.stats.average);
    expect(again.best, again.games.map((g) => g.score).reduce(min));
    expect(again.places.reduce((a, b) => a + b), 5);
    for (final m in GameMode.values) {
      expect(again.averageIn(m), settings.stats.averageIn(m));
    }
    settings.clearGames();
    expect(Settings(await SharedPreferences.getInstance()).stats.isEmpty, true);
  });

  test('unreadable statistics do not stop the app', () async {
    SharedPreferences.setMockInitialValues({'games': '[{"date":"x"}]'});
    expect(Settings(await SharedPreferences.getInstance()).stats.isEmpty, true);
  });

  testWidgets('finishing a game in the app adds it once', (tester) async {
    phone(tester);
    calm(tester);
    // One tap away from the end: the last trick is on the table.
    final e = GameEngine(random: Random(5));
    Map<String, dynamic>? last;
    while (e.phase != Phase.gameDone) {
      switch (e.phase) {
        case Phase.choosing:
          e.chooseMode(e.chooser, e.modesLeft(e.chooser).first);
        case Phase.playing:
          e.playCard(e.turn, e.viewFor(e.turn).playable.first);
        case Phase.trickDone:
          last = e.toJson();
          e.collectTrick();
        default:
          e.nextRound();
      }
    }
    final settings = await settingsWith(0);
    settings.saveGame({
      'code': null,
      'revision': 1,
      'seats': [
        Seat(SeatKind.human, 'Sami').toJson(),
        for (final n in botNames.take(3)) Seat(SeatKind.bot, n).toJson(),
      ],
      'engine': last,
    });
    await tester.pumpWidget(
      RepaintBoundary(key: shotKey, child: YakelApp(settings)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reprendre la partie'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(settings.stats.played, 1);
    expect(settings.stats.games.single.score, e.scores[0]);
    await tester.tap(find.text('Accueil').last);
    await tester.pumpAndSettle();
    expect(settings.stats.played, 1);
    expect(settings.savedGame, isNull);
    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('Score moyen'), findsOneWidget);
    expect(find.text('Aucune partie terminée'), findsNothing);
  });

  for (final (name, size, text, language) in [
    ('360', const Size(360, 780), 1.0, 'french'),
    ('430', const Size(430, 932), 1.0, 'english'),
    ('320', const Size(320, 568), 1.0, 'tunisian'),
    ('large-text', const Size(360, 780), 2.0, 'french'),
  ]) {
    testWidgets('every tab fits: $name', (tester) async {
      phone(tester, size: size);
      calm(tester);
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final semantics = tester.ensureSemantics();
      final settings = await settingsWith(9, language: language);
      await tester.pumpWidget(
        RepaintBoundary(key: shotKey, child: YakelApp(settings)),
      );
      await tester.pumpAndSettle();
      Future<void> look(String tab, IconData? icon) async {
        if (icon != null) {
          await tester.tap(find.byIcon(icon).last);
          await tester.pumpAndSettle();
        }
        await shoot(tester, 'tabs-$name-$tab-1');
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        for (var i = 2; i < 5; i++) {
          await tester.dragFrom(
            Offset(size.width / 2, size.height * 0.7),
            Offset(0, -size.height * 0.6),
          );
          await tester.pumpAndSettle();
          await shoot(tester, 'tabs-$name-$tab-$i');
        }
      }

      await look('home', null);
      await look('stats', Icons.bar_chart_rounded);
      await look('rules', Icons.auto_stories_outlined);
      await look('settings', Icons.tune_rounded);
      semantics.dispose();
    });
  }
}
