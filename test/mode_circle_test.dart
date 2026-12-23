import 'dart:async';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yakel/game/cards.dart';
import 'package:yakel/game/engine.dart';
import 'package:yakel/session/session.dart';
import 'package:yakel/ui/mode_circle.dart';
import 'package:yakel/ui/mode_icon.dart';
import 'package:yakel/ui/strings.dart';
import 'package:yakel/ui/table_view.dart';

import 'session_test.dart' show Hub, HubTransport;
import 'support.dart';

void main() {
  setUpAll(loadFonts);

  Finder icon(GameMode m) => find.descendant(
    of: find.byType(ModeCircle),
    matching: find.byWidgetPredicate((w) => w is ModeIcon && w.mode == m),
  );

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

  for (final (name, size, text, brightness, language) in [
    ('320', const Size(320, 568), 1.0, Brightness.light, AppLanguage.french),
    ('360', const Size(360, 720), 1.0, Brightness.dark, AppLanguage.english),
    ('large', const Size(360, 720), 2.0, Brightness.dark, AppLanguage.french),
    ('430', const Size(430, 932), 1.0, Brightness.light, AppLanguage.tunisian),
  ]) {
    testWidgets('five modes on a circle: $name', (tester) async {
      phone(tester, size: size);
      final s = myGame();
      await tester.pumpWidget(
        table(s, language, text: text, brightness: brightness),
      );
      await pass(tester, 2300);
      await shoot(tester, 'circle-$name-0');
      await pass(tester, 1100);
      await shoot(tester, 'circle-$name-1');
      final rule = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.byType(ModeCircle),
          matching: find.text(Strings(language).modeHint(GameMode.dineri)),
        ),
      );
      expect(rule.didExceedMaxLines, isFalse);
      await pass(tester, 2600);
      await shoot(tester, 'circle-$name-2');

      final places = [
        for (final m in GameMode.values) tester.getCenter(icon(m)),
      ];
      final middle = places.reduce((a, b) => a + b) / 5;
      final radius = (places.first - middle).distance;
      for (final p in places) {
        expect((p - middle).distance, closeTo(radius, 1));
      }
      // Nothing covers anything else, and nothing leaves the table.
      final all = tester.getRect(find.byType(ModeCircle)).inflate(5);
      final taken = [
        for (final m in GameMode.values) ...[
          tester.getRect(icon(m)),
          tester.getRect(find.text(Strings(language).mode(m))),
        ],
        tester.getRect(find.text(Strings(language).chooseMode)),
      ];
      for (final (i, a) in taken.indexed) {
        expect(all.expandToInclude(a), all);
        for (final b in taken.skip(i + 1)) {
          final shared = a.intersect(b);
          expect(
            min(shared.width, shared.height),
            lessThanOrEqualTo(8),
            reason: '$a $b',
          );
        }
      }
      await close(tester, s);
    });
  }

  testWidgets('the tapped icon goes to the middle by itself', (tester) async {
    phone(tester);
    final s = myGame();
    await tester.pumpWidget(table(s, AppLanguage.english));
    await pass(tester, 3300);
    final from = tester.getCenter(icon(GameMode.last));
    await tester.tap(icon(GameMode.last));
    await tester.pump();
    expect(s.view!.mode, GameMode.last);
    final flying = find.descendant(
      of: find.byType(ModeReveal),
      matching: find.byType(ModeIcon),
    );
    expect((tester.getCenter(flying) - from).distance, lessThan(2));
    for (final t in [100, 300, 700]) {
      await pass(tester, t);
      await shoot(tester, 'circle-tap-$t');
    }
    await close(tester, s);
  });

  /// A new round in which [chooser] has only [left] to choose from.
  Map<String, dynamic> lateRound(
    List<GameMode> left, {
    int chooser = 0,
    String? code,
  }) => {
    'code': code,
    'revision': 1,
    'seats': [
      Seat(SeatKind.human, 'Me').toJson(withId: true),
      if (code == null)
        Seat(SeatKind.bot, 'Ali').toJson(withId: true)
      else
        Seat(SeatKind.human, 'Guest', id: 'a').toJson(withId: true),
      Seat(SeatKind.bot, 'Amor').toJson(withId: true),
      Seat(SeatKind.bot, 'Nejib').toJson(withId: true),
    ],
    'engine': GameEngine(random: Random(1)).toJson()
      ..['chooser'] = chooser
      ..['turn'] = chooser
      ..['history'] = [
        for (final m in GameMode.values)
          if (!left.contains(m)) RoundResult(chooser, m, [0, 0, 0, 0]).toJson(),
      ],
  };

  for (final left in [
    [GameMode.dineri, GameMode.king, GameMode.last, GameMode.generale],
    [GameMode.king, GameMode.dames, GameMode.generale],
    [GameMode.dames, GameMode.last],
  ]) {
    for (final size in [const Size(320, 568), const Size(360, 720)]) {
      testWidgets('only the ${left.length} modes left: ${size.width.toInt()}', (
        tester,
      ) async {
        phone(tester, size: size);
        final s = HostSession.resume(lateRound(left), think: quickMove);
        await tester.pumpWidget(table(s, AppLanguage.french));
        await pass(tester, 3400);
        await shoot(tester, 'circle-left-${left.length}-${size.width.toInt()}');
        const strings = Strings(AppLanguage.french);
        for (final m in GameMode.values) {
          final n = left.contains(m) ? findsOneWidget : findsNothing;
          expect(icon(m), n);
          expect(find.text(strings.mode(m)), n);
        }
        final title = tester.getRect(find.text(strings.chooseMode));
        final all = tester.getRect(find.byType(ModeCircle)).inflate(5);
        for (final m in left) {
          for (final part in [icon(m), find.text(strings.mode(m))]) {
            final r = tester.getRect(part);
            expect(all.expandToInclude(r), all);
            expect(r.overlaps(title), isFalse);
          }
        }
        // It waits for a tap, however long.
        await pass(tester, 5000);
        expect(s.view!.myChoice, isTrue);
        await tester.tap(icon(left.last));
        await tester.pump();
        expect(s.view!.mode, left.last);
        await close(tester, s);
      });
    }
  }

  testWidgets('the last mode is chosen without a tap', (tester) async {
    phone(tester);
    final s = HostSession.resume(lateRound([GameMode.dames]), think: quickMove);
    await tester.pumpWidget(table(s, AppLanguage.english));
    await pass(tester, 2900);
    expect(s.view!.myChoice, isTrue);
    expect(find.text('Your last mode'), findsOneWidget);
    await shoot(tester, 'circle-left-1');
    final from = tester.getCenter(icon(GameMode.dames));
    for (var i = 0; i < 20 && s.view!.myChoice; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(s.view!.mode, GameMode.dames);
    final flying = find.descendant(
      of: find.byType(ModeReveal),
      matching: find.byType(ModeIcon),
    );
    expect((tester.getCenter(flying) - from).distance, lessThan(30));
    await pass(tester, 1000);
    await shoot(tester, 'circle-left-1-reveal');
    expect(find.byType(ModeReveal), findsOneWidget);
    await pass(tester, 2000);
    expect(s.view!.myTurn, isTrue);
    expect(s.view!.trick, isEmpty);
    await close(tester, s);
  });

  test('the last mode of a guest is chosen too', () {
    fakeAsync((time) {
      final hub = Hub();
      final host = HostSession.resume(
        lateRound([GameMode.last], chooser: 1, code: 'ABCDE'),
        transport: HubTransport(hub),
        think: quickMove,
      );
      final guest = GuestSession(
        code: 'ABCDE',
        name: 'Guest',
        id: 'a',
        transport: HubTransport(hub),
      );
      unawaited(host.connect());
      time.flushMicrotasks();
      unawaited(guest.connect());
      time.elapse(const Duration(seconds: 1));
      expect(guest.view!.myChoice, isTrue);
      time.elapse(const Duration(seconds: 4));
      expect(guest.view!.mode, GameMode.last);
      expect(guest.view!.myTurn, isTrue);
      host.dispose();
      guest.dispose();
      time.flushMicrotasks();
    });
  });

  testWidgets('the others only watch', (tester) async {
    phone(tester);
    late HostSession s;
    for (var seed = 0; ; seed++) {
      if (GameEngine(random: Random(seed)).chooser == 0) continue;
      s = HostSession.offline(
        name: 'Hamma',
        think: quickMove,
        random: Random(seed),
      );
      break;
    }
    await tester.pumpWidget(table(s, AppLanguage.english));
    await pass(tester, 3000);
    await shoot(tester, 'circle-watch');
    expect(find.textContaining('is choosing'), findsNWidgets(2));
    await tester.tap(icon(GameMode.king), warnIfMissed: false);
    await tester.pump();
    expect(s.view!.phase, Phase.choosing);
    await close(tester, s);
  });

  testWidgets('with reduced motion nothing flies', (tester) async {
    phone(tester);
    calm(tester);
    final s = myGame();
    await tester.pumpWidget(table(s, AppLanguage.english));
    await pass(tester, 300);
    final before = tester.getCenter(icon(GameMode.king));
    expect(tester.widget<ModeIcon>(icon(GameMode.dineri)).at, 1);
    await pass(tester, 1000);
    expect(tester.getCenter(icon(GameMode.king)), before);
    await tester.tap(icon(GameMode.king));
    expect(s.view!.mode, GameMode.king);
    await close(tester, s);
  });
}
