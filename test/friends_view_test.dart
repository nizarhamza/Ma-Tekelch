import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yakel/main.dart';
import 'package:yakel/settings.dart';
import 'package:yakel/social.dart';
import 'package:yakel/ui/friends_view.dart';
import 'package:yakel/ui/strings.dart';

import 'friends_support.dart';
import 'support.dart';

void main() {
  setUpAll(loadFonts);

  late FakeServer server;
  late Social social;
  late Settings settings;
  final links = StreamController<Uri>.broadcast();

  Future<void> open(
    WidgetTester tester, {
    String? user = 'me',
    AppLanguage language = AppLanguage.english,
  }) async {
    calm(tester);
    SharedPreferences.setMockInitialValues({'language': language.name});
    settings = Settings(await SharedPreferences.getInstance());
    social = Social(settings, FakeSocialCloud(server, user), FakeNotices());
    await tester.pumpWidget(
      RepaintBoundary(
        key: shotKey,
        child: YakelApp(settings, social: social, links: links.stream),
      ),
    );
    await social.start();
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    social.dispose(); // Its timer must not outlive the test.
  }

  /// Friends, a group, messages of every kind, and two requests.
  void fill() {
    server = FakeServer();
    for (final (id, name) in [
      ('me', 'Hamma'),
      ('a', 'Ali'),
      ('b', 'Bibi'),
      ('c', 'Maximiliano 14'),
      ('d', 'Dali'),
      ('e', 'Emna'),
    ]) {
      server.names[id] = name;
    }
    server
      ..addFriends('me', 'a')
      ..addFriends('b', 'me')
      ..addFriends('me', 'c')
      ..links[('d', 'me')] = (yes: false, seq: ++server.seq)
      ..links[('me', 'e')] = (yes: false, seq: ++server.seq)
      ..chats['g'] = FakeChat(['me', 'a', 'b', 'c', 'd'], 'Friday night cards')
      ..say('ab', 'a', 'x')
      ..say('g', 'me', 'x', kind: 'added', guests: ['a', 'b'])
      ..say('g', 'a', 'Who plays tonight?')
      ..say('g', 'a', 'After dinner, around nine')
      ..say('g', 'me', 'Me! Give me ten minutes, I am still on the bus.')
      ..say('g', 'b', 'ABCDE', kind: 'game', guests: ['me', 'a'])
      ..say('mea', 'a', 'Win enti?');
  }

  testWidgets('starting with a name, and a problem on the way', (tester) async {
    phone(tester);
    server = FakeServer();
    await open(tester, user: null);
    await tester.tap(find.text('Friends'));
    await tester.pumpAndSettle();
    await shoot(tester, 'friends-welcome');
    FilledButton button() =>
        tester.widget(find.widgetWithText(FilledButton, 'Get started'));
    expect(button().onPressed, isNull);
    await tester.enterText(find.byType(TextField).first, 'Hamma');
    await tester.pump();
    final cloud = server.phones.single..ready = false;
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    expect(find.textContaining('not set up on the server'), findsOneWidget);
    cloud.ready = true;
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    expect(find.text('Add a friend'), findsOneWidget);
    expect(find.textContaining('No friends here yet'), findsOneWidget);
    expect(settings.name, 'Hamma');
    await close(tester);
  });

  testWidgets('requests, chats and groups by touch', (tester) async {
    phone(tester);
    fill();
    await open(tester);
    // One who asks, and three messages of others.
    expect(find.text('5'), findsOneWidget);
    await tester.tap(find.text('Friends'));
    await tester.pumpAndSettle();
    await shoot(tester, 'friends-list');
    await tester.tap(find.byTooltip('Accept'));
    await tester.pumpAndSettle();
    expect(social.friends, hasLength(4));

    final group = find.text('Friday night cards');
    await tester.scrollUntilVisible(
      group,
      80,
      scrollable: find
          .descendant(
            of: find.byType(FriendsView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(group);
    await tester.pumpAndSettle();
    expect(find.text('Bibi invited Ali and you to a game'), findsOneWidget);
    expect(find.text('Join'), findsOneWidget);
    await shoot(tester, 'friends-group-chat');
    await tester.enterText(find.byType(TextField), 'On my way');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(server.letters.last['body'], 'On my way');
    expect(find.text('On my way'), findsOneWidget);

    // Four others, and only three seats.
    await tester.tap(find.byTooltip('Start a game'));
    await tester.pumpAndSettle();
    for (final name in ['Ali', 'Bibi', 'Dali']) {
      await tester.tap(find.widgetWithText(CheckboxListTile, name));
      await tester.pump();
    }
    await shoot(tester, 'friends-guests');
    final last = tester.widget<CheckboxListTile>(
      find.widgetWithText(CheckboxListTile, 'Maximiliano 14'),
    );
    expect(last.onChanged, isNull);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Members'));
    await tester.pumpAndSettle();
    await shoot(tester, 'friends-members');
    await tester.tap(find.byTooltip('Remove Dali'));
    await tester.pumpAndSettle();
    expect(server.chats['g']!.members, isNot(contains('d')));
    await tester.tap(find.text('Leave the group'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    // The chat is closed with it.
    expect(find.byTooltip('Send'), findsNothing);
    await shoot(tester, 'friends-left');
    expect(find.text('Maximiliano 14'), findsWidgets);
    expect(group, findsNothing);
    await close(tester);
  });

  testWidgets('a new group opens its chat', (tester) async {
    phone(tester);
    fill();
    await open(tester);
    await tester.tap(find.text('Friends'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New group'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Tarot');
    await tester.tap(find.text('Bibi'));
    await tester.pump();
    await shoot(tester, 'friends-new-group');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(find.text('You added Bibi'), findsOneWidget);
    expect(find.text('Tarot'), findsOneWidget);
    await close(tester);
  });

  testWidgets('links and news open the right place', (tester) async {
    phone(tester);
    fill();
    await open(tester);
    links.add(Uri.parse('matekelch://chat/mea'));
    await tester.pumpAndSettle();
    expect(find.text('Win enti?'), findsWidgets);
    expect(find.byTooltip('Send'), findsOneWidget);
    // News of another chat, over this one.
    server.say('g', 'a', 'Come on');
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Ali (Friday night cards): Come on'), findsOneWidget);
    await shoot(tester, 'friends-banner');
    // The message can still be written under it.
    expect(
      tester.getBottomLeft(find.byType(SnackBar)).dy,
      lessThanOrEqualTo(tester.getTopLeft(find.byType(TextField)).dy),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Friday night cards'), findsWidgets);
    expect(find.text('Come on'), findsWidgets);

    links.add(Uri.parse('matekelch://friend/ABCDEFGH'));
    await tester.pumpAndSettle();
    expect(find.text('ABCDEFGH'), findsOneWidget);
    await shoot(tester, 'friends-add');
    await tester.tap(find.text('Send request'));
    await tester.pumpAndSettle();
    expect(find.text('Nobody has this code.'), findsOneWidget);
    // The text a friend shares holds more than the code.
    await tester.enterText(
      find.byType(TextField).last,
      const Strings(AppLanguage.english).friendText(
        'CADEXXXA',
        'https://nizarhamza.github.io/Ma-Tekelch/#CADEXXXA',
      ),
    );
    await tester.pump();
    expect(find.text('CADEXXXA'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a friend who leaves takes the open chat along', (tester) async {
    phone(tester);
    fill();
    await open(tester);
    links.add(Uri.parse('matekelch://chat/mea'));
    await tester.pumpAndSettle();
    server.answer('a', 'social_unfriend', {'p_person': 'me'});
    await tester.pumpAndSettle();
    expect(find.byTooltip('Send'), findsNothing);
    expect(find.text('Add a friend'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a request needs no banner over the list of friends', (
    tester,
  ) async {
    phone(tester);
    fill();
    server.names['f'] = 'Fares';
    server.names['h'] = 'Hedi';
    await open(tester);
    server.answer('f', 'social_ask', {'p_code': server.codeOf('me')});
    await tester.pumpAndSettle();
    expect(find.text('Fares wants to be your friend'), findsOneWidget);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Fares'), findsOneWidget);
    server.answer('h', 'social_ask', {'p_code': server.codeOf('me')});
    await tester.pumpAndSettle();
    expect(find.text('Hedi'), findsOneWidget);
    expect(find.text('Hedi wants to be your friend'), findsNothing);
    await close(tester);
  });

  for (final (size, text) in [
    (const Size(320, 568), 1.0),
    (const Size(360, 720), 2.0),
  ]) {
    for (final language in AppLanguage.values) {
      testWidgets('everything fits: ${size.width}, $text, ${language.name}', (
        tester,
      ) async {
        phone(tester, size: size);
        tester.platformDispatcher.textScaleFactorTestValue = text;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        fill();
        await open(tester, language: language);
        final s = Strings(language);
        final tag = '${size.width.toInt()}-${language.name}';
        await tester.tap(find.text(s.friendsTab).last);
        await tester.pumpAndSettle();
        await shoot(tester, 'friends-$tag-list');
        links.add(Uri.parse('matekelch://chat/g'));
        await tester.pumpAndSettle();
        await shoot(tester, 'friends-$tag-chat');
        await tester.tap(find.byTooltip(s.startGame));
        await tester.pumpAndSettle();
        await shoot(tester, 'friends-$tag-guests');
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(s.members));
        await tester.pumpAndSettle();
        links.add(Uri.parse('matekelch://friend/ABCDEFGH'));
        await tester.pumpAndSettle();
        await shoot(tester, 'friends-$tag-add');
        expect(tester.takeException(), isNull);
        await close(tester);
      });
    }
  }
}
