import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yakel/invite.dart';
import 'package:yakel/notices.dart';
import 'package:yakel/settings.dart';
import 'package:yakel/social.dart';

import 'friends_support.dart';

class Phone {
  Phone(this.settings, this.cloud, this.notices)
    : social = Social(settings, cloud, notices);
  final Settings settings;
  final FakeSocialCloud cloud;
  final FakeNotices notices;
  final Social social;
  final news = <News>[];

  static Future<Phone> of(FakeServer server, [String? user]) async {
    SharedPreferences.setMockInitialValues({'language': 'english'});
    final phone = Phone(
      Settings(await SharedPreferences.getInstance()),
      FakeSocialCloud(server, user),
      FakeNotices(),
    );
    phone.social.news.listen(phone.news.add);
    await phone.social.start();
    addTearDown(phone.social.dispose);
    return phone;
  }
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeServer server;
  setUp(() {
    server = FakeServer();
    for (final (id, name) in [('a', 'Ali'), ('b', 'Bibi'), ('c', 'Chiraz')]) {
      server.names[id] = name;
    }
  });

  test('nothing leaves the phone before the player starts', () async {
    final p = await Phone.of(server);
    expect(p.social.state, SocialState.off);
    expect(server.called, isEmpty);
    await p.social.begin('Hamma');
    expect(p.social.state, SocialState.on);
    expect(p.social.me!.name, 'Hamma');
    expect(p.notices.asked, 1);
    expect(
      p.notices.watching!.values['asks'],
      '{name} wants to be your friend',
    );
  });

  test('says when the server is not ready for friends', () async {
    final p = await Phone.of(server);
    p.cloud.ready = false;
    await expectLater(
      p.social.begin('Hamma'),
      throwsA(
        isA<SocialException>().having(
          (e) => e.problem,
          'problem',
          SocialProblem.notSetUp,
        ),
      ),
    );
    expect(p.social.state, SocialState.off);
  });

  test('asking, accepting and writing', () async {
    final ali = await Phone.of(server, 'a'), bibi = await Phone.of(server, 'b');
    expect(await ali.social.ask('NOTACODE'), 'unknown');
    expect(await ali.social.ask(bibi.social.code), 'asked');
    await settle();
    expect(bibi.social.waiting, 1);
    expect(bibi.news.single.kind, NewsKind.asks);
    await bibi.social.answer(bibi.social.asking.single, yes: true);
    await settle();
    expect(ali.news.single.kind, NewsKind.accepted);
    expect(bibi.news, hasLength(1), reason: 'who said yes knows it');

    final chat = ali.social.chats.single;
    expect(ali.social.title(chat), 'Bibi');
    await ali.social.write(chat.id, '  Ija \n\n\n\n nal3bou  ');
    await settle();
    expect(ali.social.letters(chat.id).single.body, 'Ija\n\nnal3bou');
    expect(ali.social.letters(chat.id).single.sent, isTrue);
    expect(bibi.social.waiting, 1);
    expect(bibi.news.last.body, 'Ija\n\nnal3bou');

    bibi.social.openChat(chat.id);
    await settle();
    expect(bibi.social.waiting, 0);
    await ali.social.write(chat.id, 'Win?');
    await settle();
    expect(bibi.social.waiting, 0);
    expect(bibi.news, hasLength(2), reason: 'the open chat needs no banner');
    // Nobody reads it while a game lies over it.
    bibi.social.cover(covered: true);
    await ali.social.write(chat.id, 'Hey');
    await settle();
    expect(bibi.social.waiting, 1);
    bibi.social.cover(covered: false);
    expect(bibi.social.waiting, 0);
  });

  test('messages wait for the connection, once and in order', () async {
    server.addFriends('a', 'b');
    final ali = await Phone.of(server, 'a');
    final chat = ali.social.chats.single.id;
    ali.cloud.offline = true;
    await ali.social.write(chat, 'one');
    await ali.social.write(chat, 'two');
    expect(ali.social.letters(chat).map((l) => l.sent), [false, false]);
    expect(server.letters, isEmpty);
    ali.cloud
      ..offline = false
      // The first arrives, but the phone does not hear of it.
      ..lose = 2;
    await ali.social.sync();
    await ali.social.sync();
    await settle();
    expect(server.letters.map((l) => l['body']), ['one', 'two']);
    expect(ali.social.letters(chat).map((l) => l.body), ['one', 'two']);
    expect(ali.social.letters(chat).every((l) => l.sent), isTrue);
  });

  test('a message the server refuses does not stay', () async {
    server.addFriends('a', 'b');
    final ali = await Phone.of(server, 'a');
    final chat = ali.social.chats.single.id;
    server.chats.clear();
    await expectLater(
      ali.social.write(chat, 'hello?'),
      throwsA(isA<SocialException>()),
    );
    await ali.social.sync();
    expect(ali.social.chats, isEmpty);
    expect(ali.social.letters(chat), isEmpty);
  });

  test('the phone tells what happens while the app is away', () async {
    server.addFriends('a', 'b');
    final ali = await Phone.of(server, 'a');
    final chat = ali.social.chats.single.id;
    ali.social.openChat(chat);
    void life(AppLifecycleState state) =>
        ali.social.didChangeAppLifecycleState(state);
    life(AppLifecycleState.inactive);
    life(AppLifecycleState.hidden);
    life(AppLifecycleState.paused);
    server.say(chat, 'b', 'Ija!');
    server.say(chat, 'b', 'ABCDE', kind: 'game', guests: ['a']);
    server.say(chat, 'b', '', kind: 'game', guests: ['c']);
    await settle();
    expect(ali.notices.shown.map((n) => n.kind), [
      NewsKind.text,
      NewsKind.game,
    ]);
    expect(ali.notices.shown.last.toJson()['body'], 'ABCDE');
    expect(ali.news, isEmpty);
    expect(ali.social.waiting, 3, reason: 'nobody has read them');
    life(AppLifecycleState.resumed);
    await settle();
    expect(ali.social.waiting, 0);
    expect(ali.notices.cleared, contains(chat));
    expect(ali.notices.last, server.seq);

    ali.settings.setNotifications(false);
    await settle();
    expect(ali.notices.watching, isNull);
    life(AppLifecycleState.paused);
    server.say(chat, 'b', 'Quiet');
    await settle();
    expect(ali.notices.shown, hasLength(2));
  });

  test('the friends come along into the Google account', () async {
    final p = await Phone.of(server);
    await p.social.begin('Hamma');
    server.addFriends(p.cloud.userId!, 'b');
    await p.social.sync();
    await p.social.prepareMove();
    expect(p.settings.moveSecret, isNotNull);
    p.cloud.offline = true;
    p.cloud.become('google', google: true);
    await settle();
    expect(p.social.state, SocialState.loading);
    expect(p.settings.moveSecret, isNotNull, reason: 'tried again later');
    p.cloud.offline = false;
    await p.social.sync();
    expect(p.social.friends.single.name, 'Bibi');
    expect(p.social.anonymous, isFalse);
    expect(p.settings.moveSecret, isNull);

    p.cloud.become(null);
    await settle();
    expect(p.social.state, SocialState.off);
    expect(p.social.friends, isEmpty);
    expect(p.notices.watching, isNull);
  });

  test('a new name reaches the friends, and quitting erases it', () async {
    final p = await Phone.of(server);
    await p.social.begin('Hamma');
    final id = p.cloud.userId!;
    p.settings
      ..setName('Ham')
      ..setName('Hamza');
    await Future<void>.delayed(const Duration(milliseconds: 2100));
    expect(server.names[id], 'Hamza');
    expect(server.called.where((c) => c == 'social_start'), hasLength(2));
    await p.social.quit();
    expect(server.names[id], isNull);
    expect(p.social.state, SocialState.off);
    expect(p.cloud.userId, isNull);
  });

  test('links tell rooms, friends and chats apart', () {
    final room = Uri.parse('matekelch://join/AB2CD');
    final friend = Uri.parse('matekelch://friend/ABCDEFGH');
    expect(codeFromLink(room), 'AB2CD');
    expect(friendFromLink(room), isNull);
    expect(friendFromLink(friend), 'ABCDEFGH');
    expect(codeFromLink(friend), isNull);
    final page = Uri.parse(inviteLink('ABCDEFGH'));
    expect(friendFromLink(page), 'ABCDEFGH');
    expect(codeFromLink(page), isNull);
    expect(friendFromText(' abcdefgh '), 'ABCDEFGH');
    expect(friendFromText('hello'), isNull);
    expect(chatFromLink(Uri.parse('matekelch://chat/12-3')), '12-3');
    expect(chatFromLink(Uri.parse('matekelch://friends')), '');
    expect(chatFromLink(room), isNull);
  });

  test('long messages are cut as the server counts', () {
    expect(cleanLetter('x' * 600), hasLength(500));
    final family = cleanLetter('👨‍👩‍👧' * 200);
    expect(family.runes.length, 500);
    expect(newNonce(), matches(RegExp(r'^[0-9a-f-]{36}$')));
    expect(newNonce(), isNot(newNonce()));
  });
}
