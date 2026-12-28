import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yakel/game/cards.dart';
import 'package:yakel/game/engine.dart';
import 'package:yakel/session/session.dart';
import 'package:yakel/settings.dart';
import 'package:yakel/ui/strings.dart';
import 'package:yakel/ui/table_view.dart';

import 'session_test.dart' show Hub, HubTransport;
import 'single_card_test.dart' show afterClub, oneClub;
import 'support.dart';
import 'take_all_test.dart' show aces, c, game, h, saved, t;

/// [json] with everybody one seat further, so that a guest in seat 1 is next.
Map<String, dynamic> forGuest(Map<String, dynamic> json) {
  json['hands'] = [
    for (var s = 0; s < 4; s++) (json['hands'] as List)[(s + 3) % 4],
  ];
  json['trick'] = [
    for (final x in json['trick'] as List)
      [((x as List)[0] as int) == 3 ? 0 : (x[0] as int) + 1, x[1]],
  ];
  json['turn'] = 1;
  return json;
}

void main() {
  late Settings settings;

  Future<void> begin([Map<String, Object> kept = const {}]) async {
    SharedPreferences.setMockInitialValues(kept);
    settings = Settings(await SharedPreferences.getInstance());
  }

  test('as before until somebody changes them, and remembered then', () async {
    await begin();
    expect((settings.autoTake, settings.autoPlay), (false, true));
    settings
      ..setAutoTake(true)
      ..setAutoPlay(false);
    final again = Settings(await SharedPreferences.getInstance());
    expect((again.autoTake, again.autoPlay), (true, false));
  });

  group('at the table', () {
    setUpAll(loadFonts);

    Future<HostSession> show(
      WidgetTester tester,
      Map<String, dynamic> json, {
      AppLanguage language = AppLanguage.english,
      Size size = const Size(360, 720),
      double text = 1,
    }) async {
      phone(tester, size: size);
      final s = HostSession.resume(saved(json), think: quickMove);
      await tester.pumpWidget(
        table(s, language, text: text, settings: settings),
      );
      await tester.pump(const Duration(milliseconds: 500));
      return s;
    }

    Future<void> close(WidgetTester tester, GameSession s) async {
      await tester.pumpWidget(const SizedBox());
      s.dispose();
    }

    testWidgets('the rest is picked up without a tap', (tester) async {
      await begin({'autoTake': true});
      final s = await show(tester, game(aces));
      expect(s.view!.phase, Phase.playing);
      expect(find.text('You pick up all the rest'), findsOneWidget);
      await tester.pump(TableView.takeDelay);
      expect(s.view!.phase, Phase.roundDone);
      await close(tester, s);
    });

    testWidgets('not while it is switched off', (tester) async {
      await begin();
      final s = await show(tester, game(aces));
      await tester.pump(const Duration(seconds: 20));
      expect(s.view!.phase, Phase.playing);
      await close(tester, s);
    });

    testWidgets('never when a card can be avoided', (tester) async {
      await begin({'autoTake': true});
      final hand = [...aces.skip(1), c(t, Rank.king)];
      final s = await show(tester, game(hand, gone: [c(h, Rank.queen)]));
      await tester.pump(const Duration(seconds: 20));
      expect(s.view!.phase, Phase.playing);
      expect(s.view!.hand, hasLength(6));
      await close(tester, s);
    });

    testWidgets('a card played in the meantime counts', (tester) async {
      await begin({'autoTake': true});
      final s = await show(tester, game(aces));
      s.playCard(s.view!.playable.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1100));
      expect(s.view!.phase, Phase.playing);
      expect(s.view!.hand, hasLength(5));
      await close(tester, s);
    });

    testWidgets('leaving the table stops it', (tester) async {
      await begin({'autoTake': true});
      final s = await show(tester, game(aces));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
      expect(s.view!.phase, Phase.playing);
      s.dispose();
    });

    testWidgets('switched on at the table, it waits for the page to close', (
      tester,
    ) async {
      await begin();
      final s = await show(tester, game(aces));
      await loadLogo(tester);
      await tester.pump();
      await shoot(tester, 'table-settings-button');
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sound effects'));
      await tester.tap(find.text('Pick up all automatically'));
      await tester.tap(find.text('Play a single card automatically'));
      await tester.pumpAndSettle();
      await shoot(tester, 'table-settings');
      expect(
        (settings.sounds, settings.autoTake, settings.autoPlay),
        (false, true, false),
      );
      expect(s.autoPlay, isFalse);
      await tester.pump(const Duration(seconds: 10));
      expect(s.view!.phase, Phase.playing);
      await tester.tapAt(const Offset(180, 20));
      await tester.pumpAndSettle();
      await tester.pump(TableView.takeDelay);
      expect(s.view!.phase, Phase.roundDone);
      await close(tester, s);
    });

    testWidgets('a single card waits for a tap', (tester) async {
      await begin({'autoPlay': false});
      final s = await show(tester, afterClub(oneClub));
      await tester.pump(const Duration(seconds: 20));
      expect(s.view!.hand, hasLength(6));
      expect(find.text('Pick up all'), findsOneWidget);
      await tapFirstLegal(tester, s);
      await tester.pump();
      expect(s.view!.hand, hasLength(5));
      await close(tester, s);
    });

    testWidgets('a single card is played once it is switched on', (
      tester,
    ) async {
      await begin({'autoPlay': false});
      final s = await show(tester, afterClub(oneClub));
      await tester.pump(const Duration(seconds: 5));
      settings.setAutoPlay(true);
      await tester.pump();
      expect(find.text('Pick up all'), findsNothing);
      await tester.pump(const Pace().play);
      expect(s.view!.hand, hasLength(5));
      await close(tester, s);
    });

    testWidgets('the header has room for every mode and the code', (
      tester,
    ) async {
      await begin();
      phone(tester);
      for (final language in AppLanguage.values) {
        for (final mode in GameMode.values) {
          final s = HostSession.resume(
            saved(game(aces, mode: mode), code: 'WMWMW'),
            transport: HubTransport(Hub()),
            think: quickMove,
          );
          unawaited(s.connect());
          await tester.pumpWidget(table(s, language, settings: settings));
          await tester.pump(const Duration(milliseconds: 300));
          final code = tester.renderObject<RenderParagraph>(
            find.descendant(
              of: find.textContaining('WMWMW'),
              matching: find.byType(RichText),
            ),
          );
          final room = code.constraints.maxWidth;
          // Later rounds have a digit more.
          expect(
            code.getMaxIntrinsicWidth(double.infinity) + 7,
            lessThanOrEqualTo(room),
          );
          final title = tester.getSize(find.text(Strings(language).mode(mode)));
          expect(title.width * 0.85, lessThan(room), reason: 'still readable');
          await close(tester, s);
          await tester.pump(const Duration(seconds: 1));
        }
      }
    });

    for (final language in AppLanguage.values) {
      testWidgets('fits a small phone in ${language.name}', (tester) async {
        await begin();
        for (final text in [1.0, 1.5]) {
          final s = await show(
            tester,
            game(aces),
            language: language,
            size: const Size(320, 568),
            text: text,
          );
          await shoot(tester, 'table-small-${language.name}-$text');
          await tester.tap(find.byTooltip(Strings(language).settings));
          await tester.pumpAndSettle();
          await shoot(tester, 'table-settings-small-${language.name}-$text');
          await close(tester, s);
        }
      });
    }
  });

  group('in a room', () {
    void room(
      void Function(
        FakeAsync time,
        HostSession host,
        GuestSession guest,
        Hub hub,
      )
      check, {
      bool autoPlay = false,
    }) => fakeAsync((time) {
      final hub = Hub();
      final host = HostSession.resume(
        saved(forGuest(afterClub(oneClub)), code: 'ABCDE'),
        transport: HubTransport(hub),
        think: quickMove,
      );
      final guest = GuestSession(
        code: 'ABCDE',
        name: 'Guest',
        id: 'a',
        transport: HubTransport(hub),
      )..autoPlay = autoPlay;
      unawaited(host.connect());
      time.flushMicrotasks();
      unawaited(guest.connect());
      time.elapse(const Duration(milliseconds: 500));
      check(time, host, guest, hub);
      host.dispose();
      guest.dispose();
      time.flushMicrotasks();
    });

    test('the host leaves the single card to a guest who wants that', () {
      room((time, host, guest, _) {
        time.elapse(const Duration(seconds: 10));
        expect(guest.view!.hand, hasLength(6));
        expect(guest.timeLeft, isNotNull, reason: 'nobody waits forever');
        guest.playCard(oneClub.first);
        time.elapse(const Duration(milliseconds: 100));
        expect(host.view!.trick[1].card, oneClub.first);
      });
    });

    test('a bot plays it when the time is over', () {
      room((time, host, guest, _) {
        time.elapse(turnLimit + const Duration(seconds: 1));
        expect(guest.view!.hand, hasLength(5));
      });
    });

    test('a guest changes it in the middle, even on a bad line', () {
      room((time, host, guest, hub) {
        time.elapse(const Duration(seconds: 1));
        hub.loss = 1;
        guest.autoPlay = true;
        time.elapse(const Duration(seconds: 1));
        expect(host.seats[1].autoPlay, isFalse);
        hub.loss = 0;
        time.elapse(heartbeat + const Duration(seconds: 1));
        expect(host.seats[1].autoPlay, isTrue);
        expect(guest.view!.hand, hasLength(5));
      });
    });

    test('the choice of the host is not that of a guest', () {
      room(autoPlay: true, (time, host, guest, _) {
        host.autoPlay = false;
        time.elapse(const Duration(seconds: 1));
        expect(guest.view!.hand, hasLength(5));
      });
    });

    test('every phone knows it, for whoever runs the game next', () {
      room((time, host, guest, _) {
        expect(guest.seats[1].autoPlay, isFalse);
        expect(Seat.fromJson(host.seats[1].toJson()).autoPlay, isFalse);
        expect(Seat.fromJson(host.seats[2].toJson()).autoPlay, isTrue);
      });
    });

    test('kept by the phone that goes on without the host', () {
      fakeAsync((time) {
        final hub = Hub();
        final host = HostSession.resume(
          saved(forGuest(afterClub(oneClub)), code: 'ABCDE'),
          transport: HubTransport(hub),
          think: quickMove,
        );
        final guest = Room(
          GuestSession(
            code: 'ABCDE',
            name: 'Guest',
            id: 'a',
            transport: HubTransport(hub),
            think: quickMove,
          )..autoPlay = false,
        );
        unawaited(host.connect());
        time.flushMicrotasks();
        unawaited((guest.current as GuestSession).connect());
        time.elapse(const Duration(milliseconds: 500));
        host.dispose();
        time.elapse(takeOverAfter + const Duration(seconds: 20));
        expect(guest.canTakeOver, isTrue);
        guest.takeOver();
        time.flushMicrotasks();
        expect(guest.isHost, isTrue);
        expect(guest.autoPlay, isFalse);
        guest.dispose();
        time.flushMicrotasks();
      });
    });
  });
}
