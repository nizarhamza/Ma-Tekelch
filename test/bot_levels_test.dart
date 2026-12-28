import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yakel/game/bot.dart';
import 'package:yakel/game/cards.dart';
import 'package:yakel/game/engine.dart';
import 'package:yakel/main.dart';
import 'package:yakel/session/session.dart';
import 'package:yakel/session/transport.dart';
import 'package:yakel/settings.dart';
import 'package:yakel/ui/bot_levels.dart';
import 'package:yakel/ui/create_table.dart';
import 'package:yakel/ui/strings.dart';

import 'support.dart';

/// Remembers what was sent.
class QuietTransport implements RoomTransport {
  final incoming = StreamController<Message>.broadcast();
  final sent = <Message>[];
  @override
  Stream<Message> get messages => incoming.stream;
  @override
  bool get connected => true;
  @override
  Stream<void> get reconnected => const Stream.empty();
  @override
  Future<void> open(String code) async {}
  @override
  void send(Message message) => sent.add(message);
  @override
  Future<void> close() => incoming.close();
}

/// Average points of each seat when [bots] play [games] games. The same every
/// time, since no decision is cut short by the clock.
List<double> averages(List<Bot> Function(Random random) bots, int games) {
  final totals = List.filled(4, 0.0);
  for (var seed = 0; seed < games; seed++) {
    final seats = bots(Random(seed));
    final g = GameEngine(random: Random(seed));
    while (g.phase != Phase.gameDone) {
      switch (g.phase) {
        case Phase.choosing:
          final view = g.viewFor(g.chooser);
          g.chooseMode(g.chooser, seats[g.chooser].chooseMode(view));
        case Phase.playing:
          g.playCard(g.turn, seats[g.turn].chooseCard(g.viewFor(g.turn)));
        case Phase.trickDone:
          g.collectTrick();
        case Phase.roundDone:
          g.nextRound();
        case Phase.gameDone:
          break;
      }
    }
    for (var s = 0; s < 4; s++) {
      totals[s] += g.scores[s] / games;
    }
  }
  return totals;
}

Bot bot(BotLevel level, Random random, {List<int> people = const []}) => Bot(
  level: level,
  people: people,
  random: random,
  samples: level == BotLevel.easy ? null : 60,
  budget: const Duration(minutes: 1),
);

void main() {
  setUpAll(loadFonts);

  test('easy bots eat far more than a medium one', () {
    final points = averages(
      (r) => [
        bot(BotLevel.medium, r),
        for (var i = 0; i < 3; i++) bot(BotLevel.easy, r),
      ],
      16,
    );
    expect(points[0] + 200, lessThan((points[1] + points[2] + points[3]) / 3));
  });

  test('hell bots make a person eat more than medium ones do', () {
    double person(BotLevel level) => averages(
      (r) => [
        bot(BotLevel.medium, r),
        for (var i = 0; i < 3; i++) bot(level, r, people: const [0]),
      ],
      16,
    ).first;
    expect(person(BotLevel.hell), greaterThan(person(BotLevel.medium) + 50));
  });

  test('every level answers quickly with a legal move', () {
    for (final level in BotLevel.values) {
      final g = GameEngine(random: Random(3));
      while (g.phase != Phase.roundDone) {
        if (g.phase == Phase.trickDone) {
          g.collectTrick();
          continue;
        }
        final seat = g.phase == Phase.choosing ? g.chooser : g.turn;
        final watch = Stopwatch()..start();
        final move = botMove((
          view: g.viewFor(seat),
          level: level,
          people: const [0, 2],
        ));
        expect(watch.elapsedMilliseconds, lessThan(1000));
        // Throws when it is not legal.
        if (g.phase == Phase.choosing) {
          g.chooseMode(seat, GameMode.values[move]);
        } else {
          g.playCard(seat, PlayingCard.fromId(move));
        }
      }
    }
  });

  group('session', () {
    const chosen = [BotLevel.easy, BotLevel.hell, BotLevel.medium];
    List<BotLevel> levels(GameSession s) => [
      for (final seat in s.seats.skip(1)) seat.level,
    ];

    testWidgets('each bot is asked with its own level', (tester) async {
      final asked = <int, BotLevel>{};
      final people = <String>{};
      final s = HostSession.offline(
        name: 'Hamma',
        levels: chosen,
        pace: Pace.instant,
        think: (task) {
          asked[task.view.seat] = task.level;
          people.add('${task.people}');
          return quickMove(task);
        },
      );
      for (var i = 0; i < 200 && asked.length < 3; i++) {
        final v = s.view!;
        if (v.myChoice) s.chooseMode(v.modesLeft(0).first);
        if (v.myTurn) s.playCard(v.playable.first);
        if (v.phase == Phase.roundDone) s.nextRound();
        await tester.pump(const Duration(milliseconds: 1));
      }
      expect(asked, {1: chosen[0], 2: chosen[1], 3: chosen[2]});
      expect(people, {'[0]'});
      s.dispose();
    });

    test('a stored game keeps the levels, an older one is medium', () {
      late Map<String, dynamic> saved;
      HostSession.offline(
        name: 'Hamma',
        levels: chosen,
        think: quickMove,
        onSave: (json) => saved = json!,
      ).dispose();
      final text = jsonEncode(saved);
      final again = HostSession.resume(HostSession.readSave(text)!);
      expect(levels(again), chosen);
      again.dispose();

      final old = jsonDecode(text) as Map<String, dynamic>;
      for (final seat in old['seats'] as List) {
        (seat as Map).remove('level');
      }
      final older = HostSession.resume(HostSession.readSave(jsonEncode(old))!);
      expect(levels(older), mediumBots);
      older.dispose();
    });

    testWidgets('online: the host decides, a covering bot is medium', (
      tester,
    ) async {
      final wire = QuietTransport();
      final asked = <int, BotLevel>{};
      final host = HostSession.online(
        name: 'Hamma',
        code: 'WXMWK',
        transport: wire,
        levels: const [BotLevel.hell, BotLevel.hell, BotLevel.hell],
        pace: Pace.instant,
        think: (task) {
          asked[task.view.seat] = task.level;
          return quickMove(task);
        },
      );
      await host.connect();
      host.setLevel(2, BotLevel.easy);
      host.setLevel(0, BotLevel.easy); // A person sits there.
      expect(host.seats[0].level, BotLevel.medium);
      expect(((wire.sent.last['seats'] as List)[2] as Map)['level'], 'easy');
      // The level goes with the seat.
      host.moveSeat(2, 3);
      expect(levels(host), [BotLevel.hell, BotLevel.hell, BotLevel.easy]);

      wire.incoming.add({
        't': 'join',
        'v': protocolVersion,
        'id': 'x',
        'name': 'Sami',
      });
      await tester.pump();
      expect(host.seats[1].name, 'Sami');
      host.start();
      host.setLevel(3, BotLevel.hell); // Too late.
      expect(host.seats[2].level, BotLevel.hell);
      expect(host.seats[3].level, BotLevel.easy);

      // Sami goes away for good: a medium bot takes over.
      host.remove(1);
      expect(host.seats[1].kind, SeatKind.bot);
      for (var i = 0; i < 200 && asked.length < 3; i++) {
        final v = host.view!;
        if (v.myChoice) host.chooseMode(v.modesLeft(v.seat).first);
        if (v.myTurn) host.playCard(v.playable.first);
        if (v.phase == Phase.roundDone) host.nextRound();
        await tester.pump(const Duration(milliseconds: 1));
      }
      expect(asked, {1: BotLevel.medium, 2: BotLevel.hell, 3: BotLevel.easy});
      host.dispose();
    });
  });

  testWidgets('new table: each bot gets its own level, which is remembered', (
    tester,
  ) async {
    phone(tester);
    calm(tester);
    SharedPreferences.setMockInitialValues({'language': 'english'});
    final prefs = await SharedPreferences.getInstance();
    final settings = Settings(prefs);
    await tester.pumpWidget(
      RepaintBoundary(key: shotKey, child: YakelApp(settings)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Opponents), findsNothing);
    await tester.tap(find.text('Play'));
    await tester.pumpAndSettle();
    expect(find.text('Medium'), findsNWidgets(3));

    Future<void> choose(String place, String level) async {
      await tester.ensureVisible(find.text(place));
      await tester.pumpAndSettle();
      await tester.tap(find.text(place));
      await tester.pumpAndSettle();
      if (level == 'Hell') await shoot(tester, 'levels-menu');
      await tester.tap(find.text(level).last);
      await tester.pumpAndSettle();
    }

    await choose('Right', 'Hell');
    await choose('Left', 'Easy');
    await shoot(tester, 'levels-new-table');
    const chosen = [BotLevel.hell, BotLevel.medium, BotLevel.easy];
    expect(settings.botLevels, chosen);
    expect(Settings(prefs).botLevels, chosen);

    // Going back keeps them too.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play'));
    await tester.pumpAndSettle();
    expect(find.text('Hell'), findsOneWidget);
    await tester.tap(find.text('Start'));
    await tester.pump();
    await dealt(tester);
    await shoot(tester, 'levels-table');
    expect(
      [
        for (final seat in (settings.savedGame!['seats'] as List).skip(1))
          (seat as Map)['level'],
      ],
      ['hell', 'medium', 'easy'],
    );
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Leave').last);
    await tester.pumpAndSettle();
    // Home, not the page the game was started from.
    expect(find.byType(CreateTableScreen), findsNothing);
    expect(find.text('Resume game'), findsOneWidget);

    // Another game asks first, and staying keeps the page.
    await tester.tap(find.byTooltip('New game'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(CreateTableScreen), findsOneWidget);
    expect(settings.savedGame, isNotNull);
  });

  testWidgets('unknown stored levels are medium', (tester) async {
    SharedPreferences.setMockInitialValues({
      'botLevels': ['hell', 'nightmare'],
    });
    final settings = Settings(await SharedPreferences.getInstance());
    expect(settings.botLevels, [
      BotLevel.hell,
      BotLevel.medium,
      BotLevel.medium,
    ]);
  });

  for (final (size, text) in [
    (const Size(320, 568), 1.0),
    (const Size(360, 720), 1.0),
    (const Size(360, 720), 2.0),
  ]) {
    testWidgets('lobby, home and new table fit: ${size.width}, text $text', (
      tester,
    ) async {
      phone(tester, size: size);
      calm(tester);
      final tag = '${size.width.toInt()}-${text.toInt()}';
      for (final language in AppLanguage.values) {
        final host = HostSession.online(
          name: 'Hamma',
          code: 'WXMWK',
          transport: QuietTransport(),
          levels: const [BotLevel.easy, BotLevel.medium, BotLevel.hell],
          think: quickMove,
        );
        await host.connect();
        await tester.pumpWidget(table(host, language, text: text));
        await tester.pump();
        final s = Strings(language);
        final last = find.text(s.level(BotLevel.hell));
        await tester.scrollUntilVisible(
          last,
          80,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();
        await shoot(tester, 'levels-lobby-$tag-${language.name}');
        await tester.tap(last);
        await tester.pumpAndSettle();
        await tester.tap(find.text(s.levelHint(BotLevel.easy)));
        await tester.pumpAndSettle();
        expect(host.seats[3].level, BotLevel.easy);

        await tester.pumpWidget(const SizedBox());
        host.dispose();

        SharedPreferences.setMockInitialValues({'language': language.name});
        final settings = Settings(await SharedPreferences.getInstance());
        tester.platformDispatcher.textScaleFactorTestValue = text;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(
          RepaintBoundary(key: shotKey, child: YakelApp(settings)),
        );
        await tester.pump();
        await shoot(tester, 'levels-home-$tag-${language.name}');
        await tester.scrollUntilVisible(
          find.text(s.joinRoom),
          80,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();
        await shoot(tester, 'levels-join-$tag-${language.name}');
        await tester.scrollUntilVisible(
          find.text(s.play),
          -80,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(s.play));
        await tester.pumpAndSettle();
        expect(find.text(s.start).hitTestable(), findsOneWidget);
        await shoot(tester, 'levels-new-$tag-${language.name}');
        await tester.pumpWidget(const SizedBox());
      }
    });
  }
}
