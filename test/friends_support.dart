import 'dart:async';

import 'package:clock/clock.dart';
import 'package:yakel/notices.dart';
import 'package:yakel/social.dart';

/// Stands in for friends.sql, whose own test is in supabase/test. All phones of
/// a test share it.
class FakeServer {
  final names = <String, String>{};

  /// Who asked whom, and whether they said yes.
  final links = <(String, String), ({bool yes, int seq})>{};
  final chats = <String, FakeChat>{};
  final letters = <Map<String, Object?>>[];
  final claims = <String, String>{};
  final phones = <FakeSocialCloud>{};
  final called = <String>[];
  int seq = 0, users = 0;

  String codeOf(String id) => 'CADE${id.toUpperCase().padLeft(4, 'X')}';

  void nudge() {
    for (final p in phones) {
      if (p.listening && !p.offline) p._nudges.add(null);
    }
  }

  void addFriends(String a, String b) {
    links[(a, b)] = (yes: true, seq: ++seq);
    chats['$a$b'] = FakeChat([a, b]);
  }

  void say(
    String chat,
    String from,
    String body, {
    String kind = 'text',
    List<String> guests = const [],
    String? nonce,
    Duration age = Duration.zero,
  }) {
    if (letters.any((l) => l['nonce'] == nonce && nonce != null)) return;
    letters.add({
      'id': ++seq,
      'chat': chat,
      'sender': from,
      'kind': kind,
      'name': names[from],
      'body': body,
      'guests': [
        for (final g in guests) {'id': g, 'name': names[g]},
      ],
      'nonce': nonce ?? 'nonce $seq',
      'at': clock.now().subtract(age),
    });
    nudge();
  }

  Object? answer(String me, String f, Map<String, Object?> a) {
    called.add(f);
    switch (f) {
      case 'social_start':
        names[me] = a['p_name']! as String;
      case 'social_sync':
        if (names[me] == null) return null;
        final after = a['p_after']! as int;
        return {
          'me': {'id': me, 'name': names[me], 'code': codeOf(me)},
          'friends': [
            for (final MapEntry(key: (from, to), value: link) in links.entries)
              if (from == me || to == me)
                {
                  'id': from == me ? to : from,
                  'name': names[from == me ? to : from],
                  'seq': link.seq,
                  'state': link.yes
                      ? 'friend'
                      : from == me
                      ? 'asked'
                      : 'asks',
                },
          ],
          'chats': [
            for (final MapEntry(key: id, value: c) in chats.entries)
              if (c.members.contains(me))
                {
                  'id': id,
                  'name': c.name ?? '',
                  'group': c.name != null,
                  'mine': c.name != null && c.members.first == me,
                  'owner': null,
                  'read': c.read[me] ?? 0,
                  'unread': letters
                      .where(
                        (l) =>
                            l['chat'] == id &&
                            l['sender'] != me &&
                            (l['id']! as int) > (c.read[me] ?? 0),
                      )
                      .length,
                  'members': [
                    for (final m in c.members) {'id': m, 'name': names[m]},
                  ],
                },
          ],
          'messages': [
            for (final l in letters)
              if ((after == 0 || (l['id']! as int) > after - 100) &&
                  (chats[l['chat']]?.members.contains(me) ?? false))
                {
                  ...l,
                  'at': null,
                  'age': clock.now().difference(l['at']! as DateTime).inSeconds,
                },
          ],
          'more': false,
        };
      case 'social_ask':
        final to = names.keys
            .where((id) => codeOf(id) == a['p_code'])
            .firstOrNull;
        if (to == null) return 'unknown';
        links[(me, to)] = (yes: false, seq: ++seq);
        nudge();
        return 'asked';
      case 'social_answer':
        final from = a['p_person']! as String;
        links.remove((from, me));
        if (a['p_yes']! as bool) addFriends(from, me);
        nudge();
      case 'social_unfriend':
        final other = a['p_person']! as String;
        links.removeWhere((k, _) => k == (me, other) || k == (other, me));
        chats.removeWhere(
          (_, c) =>
              c.name == null &&
              c.members.contains(me) &&
              c.members.contains(other),
        );
        nudge();
      case 'social_send' || 'social_invite':
        final chat = a['p_chat']! as String;
        if (!(chats[chat]?.members.contains(me) ?? false)) {
          throw const SocialException(SocialProblem.gone);
        }
        say(
          chat,
          me,
          (a['p_text'] ?? a['p_code'])! as String,
          kind: f == 'social_send' ? 'text' : 'game',
          guests: (a['p_guests'] as List?)?.cast<String>() ?? const [],
          nonce: a['p_nonce']! as String,
        );
      case 'social_read':
        chats[a['p_chat']]!.read[me] = a['p_id']! as int;
      case 'social_group':
        final id = 'group ${++seq}';
        final members = (a['p_people']! as List).cast<String>();
        chats[id] = FakeChat([me, ...members], a['p_name']! as String);
        say(id, me, 'x', kind: 'added', guests: members);
        return id;
      case 'social_group_remove':
        chats[a['p_chat']]!.members.remove(a['p_person']);
        nudge();
      case 'social_group_rename':
        chats[a['p_chat']]!.name = a['p_name']! as String;
        nudge();
      case 'social_group_add':
        chats[a['p_chat']]!.members.addAll(
          (a['p_people']! as List).cast<String>(),
        );
        nudge();
      case 'social_quit':
        names.remove(me);
        links.removeWhere((k, _) => k.$1 == me || k.$2 == me);
        chats.removeWhere((_, c) => c.members.contains(me));
      case 'social_claim':
        claims['secret of $me'] = me;
        return 'secret of $me';
      case 'social_take':
        final old = claims.remove(a['p_secret']);
        if (old == null) return false;
        names[me] = names.remove(old)!;
        for (final c in chats.values) {
          final i = c.members.indexOf(old);
          if (i >= 0) c.members[i] = me;
        }
        for (final MapEntry(key: k, :value) in links.entries.toList()) {
          if (k.$1 != old && k.$2 != old) continue;
          links
            ..remove(k)
            ..[(k.$1 == old ? me : k.$1, k.$2 == old ? me : k.$2)] = value;
        }
        return true;
    }
    return null;
  }
}

class FakeChat {
  FakeChat(this.members, [this.name]);
  final List<String> members;
  String? name;
  final read = <String, int>{};
}

/// One phone.
class FakeSocialCloud implements SocialCloud {
  FakeSocialCloud(this.server, [this.userId]) {
    server.phones.add(this);
  }
  final FakeServer server;
  final _changes = StreamController<void>.broadcast();
  final _nudges = StreamController<void>.broadcast();
  bool offline = false, ready = true;

  /// Answers that got lost on the way back.
  int lose = 0;

  @override
  String? userId;
  @override
  bool anonymous = true;
  @override
  bool listening = true;
  @override
  Stream<void> get changes => _changes.stream;
  @override
  Stream<void> get nudges => _nudges.stream;
  @override
  Future<void> start() async {}

  void become(String? id, {bool google = false}) {
    userId = id;
    anonymous = !google;
    _changes.add(null);
  }

  @override
  Future<void> signIn() async {
    if (!ready) throw const SocialException(SocialProblem.notSetUp);
    if (offline) throw const SocialException(SocialProblem.offline);
    become('u${++server.users}');
  }

  @override
  Future<void> signOut() async => become(null);

  @override
  Future<Object?> call(
    String function, [
    Map<String, Object?> args = const {},
  ]) async {
    await null;
    if (offline) throw const SocialException(SocialProblem.offline);
    final answer = server.answer(userId ?? '', function, args);
    if (lose > 0) {
      lose--;
      throw const SocialException(SocialProblem.offline);
    }
    return answer;
  }
}

class FakeNotices implements Notices {
  final shown = <News>[], cleared = <String>[];
  NoticeTexts? watching;
  int last = 0, asked = 0;
  bool allowed = true;

  @override
  Future<bool> ask() async {
    asked++;
    return allowed;
  }

  @override
  Future<void> watch(NoticeTexts? texts) async => watching = texts;
  @override
  Future<void> seen(int seq) async => last = seq;
  @override
  Future<void> show(List<News> news) async => shown.addAll(news);
  @override
  Future<void> clear(String chat) async => cleared.add(chat);
}
