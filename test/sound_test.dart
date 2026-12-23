import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yakel/game/cards.dart';
import 'package:yakel/game/engine.dart';
import 'package:yakel/main.dart';
import 'package:yakel/session/session.dart';
import 'package:yakel/session/voice.dart';
import 'package:yakel/settings.dart';
import 'package:yakel/sound.dart';
import 'package:yakel/ui/card_widgets.dart';
import 'package:yakel/ui/game_screen.dart';
import 'package:yakel/ui/strings.dart';
import 'package:yakel/ui/theme.dart';

import 'session_test.dart' show Hub, HubTransport;
import 'single_card_test.dart' show afterClub, oneClub, twoClubs;
import 'social_test.dart' show FakeEngine;
import 'support.dart';
import 'take_all_test.dart' show aces, game, saved;

class FakeSpeaker implements Speaker {
  final heard = <String>[];
  bool music = false, others = false;

  @override
  bool hasMusic = true;

  late void Function(bool) quiet;

  /// What was heard since the last call, without the number of the recording.
  List<String> take() {
    final names = [for (final n in heard) n.replaceAll(RegExp(r'\d'), '')];
    heard.clear();
    return names;
  }

  @override
  Future<void> open(void Function(bool) onQuiet) async {
    quiet = onQuiet;
    onQuiet(false);
  }

  @override
  void play(String name, double volume) => heard.add(name);
  @override
  void startMusic() => music = true;
  @override
  void stopMusic() => music = false;
  @override
  Future<bool> othersPlaying() async => others;
}

void main() {
  late Settings settings;
  late FakeSpeaker speaker;
  late Sounds sounds;

  Future<void> begin(WidgetTester tester) async {
    phone(tester);
    SharedPreferences.setMockInitialValues({'language': 'english'});
    settings = Settings(await SharedPreferences.getInstance());
    speaker = FakeSpeaker();
    sounds = Sounds(settings, speaker);
    addTearDown(sounds.dispose);
  }

  Future<void> show(
    WidgetTester tester,
    GameSession session, {
    VoiceRoom? voice,
  }) => tester.pumpWidget(
    StringsScope(
      strings: const Strings(AppLanguage.english),
      child: SoundScope(
        sounds: sounds,
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: GameScreen(session, voice: voice),
        ),
      ),
    ),
  );

  Future<void> pass(WidgetTester tester, int milliseconds) async {
    for (var t = 0; t < milliseconds; t += 50) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> close(WidgetTester tester, GameSession s) async {
    await tester.pumpWidget(const SizedBox());
    s.dispose();
    await tester.pump(const Duration(seconds: 1));
    expect(speaker.music, isFalse, reason: 'no music outside the game');
  }

  Future<void> tap(WidgetTester tester, PlayingCard card) async {
    final face = find.byWidgetPredicate((w) => w is CardFace && w.card == card);
    await tester.tapAt(tester.getTopLeft(face) + const Offset(10, 30));
    await tester.pump();
  }

  test('every sound has its file, small enough to be ready at once', () {
    for (final name in [for (final s in Sound.values) ...s.names]) {
      final file = File('assets/sounds/$name.ogg');
      expect(file.existsSync(), isTrue, reason: name);
      expect(file.lengthSync(), lessThan(60000));
    }
  });

  testWidgets('a round from the deal to the first trick', (tester) async {
    await begin(tester);
    final s = myGame();
    await show(tester, s);
    await tester.pump();
    expect(speaker.take(), ['deal']);
    expect(speaker.music, isTrue);
    await dealt(tester);
    expect(speaker.take(), ['turn'], reason: 'the mode is mine to choose');

    s.chooseMode(GameMode.generale);
    await tester.pump();
    expect(speaker.take(), ['reveal']);
    await pass(tester, 3000);
    expect(speaker.take(), ['turn']);

    s.playCard(s.view!.playable.first);
    await tester.pump();
    expect(speaker.take(), ['card']);
    while (s.view!.phase != Phase.trickDone) {
      await pass(tester, 50);
    }
    expect(speaker.take(), ['card', 'card', 'card']);
    await pass(tester, 1350);
    expect(speaker.take().first, 'take');
    await close(tester, s);
  });

  testWidgets('no signal for a card that plays itself', (tester) async {
    await begin(tester);
    for (final (hand, signals) in [
      (oneClub, <String>[]),
      (twoClubs, ['turn']),
    ]) {
      final s = HostSession.resume(saved(afterClub(hand)), think: quickMove);
      await show(tester, s);
      await pass(tester, 300);
      expect(speaker.take(), signals);
      await close(tester, s);
      speaker.take();
    }
  });

  testWidgets('a card that may not be played', (tester) async {
    await begin(tester);
    final s = HostSession.resume(saved(afterClub(twoClubs)), think: quickMove);
    await show(tester, s);
    await pass(tester, 300);
    speaker.take();
    await tap(tester, twoClubs.last);
    expect(speaker.take(), ['refuse']);
    await tester.pump(const Duration(seconds: 3));
    await close(tester, s);
  });

  testWidgets('the end of a round, and of the game', (tester) async {
    await begin(tester);
    // The others have 100 points for each round, so eating the rest is a win.
    // With 100 points for this player instead, it is not.
    for (final (rounds, mine, sound) in [
      (0, 0, 'round'),
      (19, 0, 'win'),
      (19, 100, 'lose'),
    ]) {
      final json = game(aces, mode: GameMode.dames);
      json['history'] = [
        for (var i = 0; i < rounds; i++)
          RoundResult(i % 4, GameMode.values[i ~/ 4], [
            mine,
            for (var o = 0; o < 3; o++) 100 - mine,
          ]).toJson(),
      ];
      final s = HostSession.resume(saved(json), think: quickMove);
      await show(tester, s);
      await pass(tester, 300);
      speaker.take();
      s.takeAll();
      await tester.pump();
      expect(speaker.take(), [sound]);
      await close(tester, s);
    }
  });

  testWidgets('the switches, silent mode and leaving the app', (tester) async {
    await begin(tester);
    final s = myGame();
    await show(tester, s);
    await tester.pump();
    expect(speaker.music, isTrue);
    speaker.take();

    void check(void Function(bool on) change, {bool alsoSounds = true}) {
      change(false);
      sounds.play(Sound.card);
      expect(speaker.take(), alsoSounds ? isEmpty : ['card']);
      expect(speaker.music, isFalse);
      change(true);
    }

    check((on) => speaker.quiet(!on));
    await tester.pump();
    expect(speaker.music, isTrue);

    check(settings.setMusic, alsoSounds: false);
    await tester.pump();
    expect(speaker.music, isTrue);

    check(
      (on) => sounds.didChangeAppLifecycleState(
        on ? AppLifecycleState.resumed : AppLifecycleState.paused,
      ),
    );
    await tester.pump();
    expect(speaker.music, isTrue);

    settings.setSounds(false);
    sounds.play(Sound.card);
    expect(speaker.take(), isEmpty);
    expect(speaker.music, isTrue, reason: 'it has its own switch');
    await close(tester, s);
    final again = Settings(await SharedPreferences.getInstance());
    expect((again.sounds, again.music), (false, true));
  });

  testWidgets('no music over that of another app', (tester) async {
    await begin(tester);
    speaker.others = true;
    final s = myGame();
    await show(tester, s);
    await tester.pump();
    expect(speaker.music, isFalse);
    expect(speaker.take(), ['deal']);
    await close(tester, s);
  });

  testWidgets('no switch for music while there is no track', (tester) async {
    await begin(tester);
    calm(tester);
    speaker.hasMusic = false;
    await tester.pumpWidget(YakelApp(settings, sounds: sounds));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.dragUntilVisible(
      find.text('Sound effects'),
      find.byType(ListView).last,
      const Offset(0, -100),
    );
    expect(find.text('Music'), findsNothing);
    sounds.music = true;
    await tester.pump();
    expect(speaker.music, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('not the same recording twice in a row', (tester) async {
    await begin(tester);
    await tester.pump();
    for (var i = 0; i < 200; i++) {
      sounds.play(Sound.card);
    }
    expect(speaker.heard.toSet(), {'card1', 'card2', 'card3', 'card4'});
    for (var i = 1; i < 200; i++) {
      expect(speaker.heard[i], isNot(speaker.heard[i - 1]));
    }
  });

  testWidgets('in a room: joining, messages and talking', (tester) async {
    await begin(tester);
    final hub = Hub();
    final host = HostSession.online(
      name: 'Host',
      code: 'ABCDE',
      transport: HubTransport(hub),
      think: quickMove,
    );
    final voice = VoiceRoom(host.transport!, FakeEngine(), () => host.seat);
    unawaited(host.connect());
    await show(tester, host, voice: voice);
    await pass(tester, 500);
    expect(speaker.take(), isEmpty);
    expect(speaker.music, isFalse, reason: 'not before the game');

    final guest = GuestSession(
      code: 'ABCDE',
      name: 'Guest',
      id: 'a',
      transport: HubTransport(hub),
    );
    unawaited(guest.connect());
    await pass(tester, 1000);
    expect(speaker.take(), ['join']);
    guest.say('Salem');
    await pass(tester, 1000);
    expect(speaker.take(), ['message']);
    host.say('Ahla');
    await pass(tester, 1000);
    expect(speaker.take(), isEmpty, reason: 'my own message');

    host.start();
    await pass(tester, 200);
    expect(speaker.music, isTrue);
    await voice.toggleMic();
    await pass(tester, 200);
    expect(speaker.music, isFalse);
    await voice.toggleMic();
    await pass(tester, 200);
    expect(speaker.music, isTrue);

    await tester.pumpWidget(const SizedBox());
    voice.dispose();
    guest.dispose();
    host.dispose();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the switches in the settings', (tester) async {
    await begin(tester);
    calm(tester);
    await loadFonts();
    await tester.pumpWidget(
      RepaintBoundary(
        key: shotKey,
        child: YakelApp(settings, sounds: sounds),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.dragUntilVisible(
      find.text('Music'),
      find.byType(ListView).last,
      const Offset(0, -100),
    );
    await tester.pumpAndSettle();
    await shoot(tester, 'settings-sound');
    await tester.tap(find.text('Music'));
    await tester.tap(find.text('Sound effects'));
    await tester.pumpAndSettle();
    expect((settings.sounds, settings.music), (false, false));
    await tester.pumpWidget(const SizedBox());
  });
}
