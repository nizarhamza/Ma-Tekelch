import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yakel/game/engine.dart';
import 'package:yakel/session/session.dart';
import 'package:yakel/settings.dart';
import 'package:yakel/ui/card_widgets.dart';
import 'package:yakel/ui/game_screen.dart';
import 'package:yakel/ui/strings.dart';
import 'package:yakel/ui/theme.dart';

Future<int> quickMove(BotTask task) async {
  final v = task.view;
  return v.phase == Phase.choosing
      ? v.modesLeft(v.seat).first.index
      : v.playable.first.id;
}

/// Real fonts, so overflows and screenshots match a phone.
Future<void> loadFonts() async {
  final root = File(Platform.resolvedExecutable).parent.path;
  var dir = Directory(root);
  while (!Directory('${dir.path}/material_fonts').existsSync()) {
    if (dir.parent.path == dir.path) return;
    dir = dir.parent;
  }
  Future<ByteData> read(String name) async => ByteData.sublistView(
    File('${dir.path}/material_fonts/$name').readAsBytesSync(),
  );
  final roboto = FontLoader('Roboto');
  for (final w in ['Regular', 'Medium', 'Bold', 'Black']) {
    roboto.addFont(read('Roboto-$w.ttf'));
  }
  await roboto.load();
  for (final (family, files) in [
    ('Figtree', ['Figtree-Regular', 'Figtree-Medium', 'Figtree-Bold']),
    ('SourceSerif4', ['SourceSerif4-Regular', 'SourceSerif4-SemiBold']),
  ]) {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(
        Future.value(
          ByteData.sublistView(File('assets/fonts/$f.ttf').readAsBytesSync()),
        ),
      );
    }
    await loader.load();
  }
  await (FontLoader(
    'MaterialIcons',
  )..addFont(read('MaterialIcons-Regular.otf'))).load();
}

final shotKey = GlobalKey();

Future<void> shoot(WidgetTester tester, String name) async {
  await tester.runAsync(() async {
    final boundary =
        shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.5);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File('build/shots/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(data!.buffer.asUint8List());
  });
}

/// Pictures only load in real time. The first table must be on screen.
Future<void> loadLogo(WidgetTester tester) => tester.runAsync(
  () => precacheImage(
    const AssetImage('assets/logo.png'),
    tester.element(find.byType(GameScreen)),
  ),
);

void phone(WidgetTester tester, {Size size = const Size(360, 720)}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

Widget table(
  GameSession session,
  AppLanguage language, {
  double text = 1,
  Brightness brightness = Brightness.dark,
  bool pureBlack = false,
  Settings? settings,
}) => RepaintBoundary(
  key: shotKey,
  child: StringsScope(
    strings: Strings(language),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(brightness, pureBlack),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(text)),
        child: child!,
      ),
      home: GameScreen(session, settings: settings),
    ),
  ),
);

/// As on a phone set to reduce motion. The home picture never comes to rest,
/// so without this nothing settles there.
void calm(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

/// Until the cards of a new round are dealt.
Future<void> dealt(WidgetTester tester) async {
  for (var i = 0; i < 24; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A game where this phone chooses first.
HostSession myGame({void Function(Map<String, dynamic>?)? onSave}) {
  for (var seed = 0; ; seed++) {
    if (GameEngine(random: Random(seed)).chooser == 0) {
      return HostSession.offline(
        name: 'Hamma',
        think: quickMove,
        random: Random(seed),
        onSave: onSave,
      );
    }
  }
}

Future<void> tapFirstLegal(WidgetTester tester, GameSession s) async {
  final card = s.view!.playable.first;
  final face = find.byWidgetPredicate((w) => w is CardFace && w.card == card);
  // Cards overlap, so touch the corner that stays visible.
  await tester.tapAt(tester.getTopLeft(face) + const Offset(10, 30));
}

/// Plays the 20 rounds through the real screens.
void fullGameByTouch(AppLanguage language) {
  setUpAll(loadFonts);
  testWidgets('full game by touch in ${language.name}', (tester) async {
    phone(tester);
    final s = myGame();
    await tester.pumpWidget(table(s, language));
    await dealt(tester);
    final tag = language.name;
    final strings = Strings(language);
    await shoot(tester, '$tag-1-choose');
    var steps = 0;
    var shotTrick = false, shotRound = false, shotMine = false;
    while (s.view!.phase != Phase.gameDone && steps++ < 3000) {
      final v = s.view!;
      if (v.myChoice && v.modesLeft(0).length == 1) {
        // The last one needs no tap.
        for (var i = 0; i < 40 && s.view!.myChoice; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(s.view!.myChoice, isFalse);
      } else if (v.myChoice) {
        await dealt(tester);
        final mode = find.text(strings.mode(v.modesLeft(0).last));
        await tester.ensureVisible(mode);
        await tester.tap(mode);
      } else if (v.myTurn) {
        await tester.pump(const Duration(milliseconds: 300));
        if (!shotMine && v.trick.length == 2 && v.playable.length < 4) {
          shotMine = true;
          await shoot(tester, '$tag-2-turn');
        }
        await tapFirstLegal(tester, s);
      } else if (v.phase == Phase.trickDone && !shotTrick) {
        shotTrick = true;
        await tester.pump(const Duration(milliseconds: 400));
        await shoot(tester, '$tag-3-trick');
      } else if (v.phase == Phase.roundDone) {
        await tester.pump(const Duration(milliseconds: 400));
        if (!shotRound) {
          shotRound = true;
          await shoot(tester, '$tag-4-round');
        }
        final next = find.text(strings.nextRound);
        await tester.ensureVisible(next);
        await tester.tap(next);
      }
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(s.view!.phase, Phase.gameDone);
    await tester.pump(const Duration(milliseconds: 400));
    await shoot(tester, '$tag-5-end');
    await tester.tap(find.byIcon(Icons.leaderboard_rounded));
    await tester.pumpAndSettle();
    await shoot(tester, '$tag-6-scores');
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  });
}
