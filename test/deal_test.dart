import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yakel/game/engine.dart';
import 'package:yakel/ui/strings.dart';

import 'support.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('the cards are dealt in every round', (tester) async {
    phone(tester);
    final s = myGame();
    await tester.pumpWidget(table(s, AppLanguage.english));
    for (var round = 1; round <= 3; round++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(s.view!.roundNumber, round);
      expect(find.text('Dealing...'), findsOneWidget, reason: 'round $round');
      for (var i = 0; i < 2000 && s.view!.phase != Phase.roundDone; i++) {
        final v = s.view!;
        if (v.myChoice) s.chooseMode(v.modesLeft(0).first);
        if (v.myTurn) s.playCard(v.playable.first);
        await tester.pump(const Duration(milliseconds: 100));
      }
      s.nextRound();
      await tester.pump();
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  });
}
