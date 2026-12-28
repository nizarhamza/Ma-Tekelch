import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';

import 'notices.dart';
import 'settings.dart';
import 'ui/strings.dart';

/// A friend, somebody who wants to be one, or a member of a group.
class Person {
  const Person(this.id, this.name);
  Person.fromJson(Map<String, dynamic> j)
    : id = j['id'] as String,
      name = j['name'] as String;
  final String id, name;
}

enum Friendship {
  friend,

  /// This player asked, and waits for the answer.
  asked,

  /// The other one asked.
  asks,
}

class Friend extends Person {
  Friend.fromJson(super.j)
    : state = Friendship.values.byName(j['state'] as String),
      seq = j['seq'] as int,
      super.fromJson();
  final Friendship state;
  final int seq;
}

enum LetterKind { text, game, added }

/// One message of a chat.
class Letter {
  Letter({
    required this.id,
    required this.chat,
    required this.sender,
    required this.name,
    required this.kind,
    required this.body,
    required this.nonce,
    required this.at,
    this.guests = const [],
    this.sent = true,
  });

  Letter.fromJson(Map<String, dynamic> j)
    : id = j['id'] as int,
      chat = j['chat'] as String,
      sender = j['sender'] as String?,
      name = j['name'] as String,
      kind = LetterKind.values.byName(j['kind'] as String),
      body = j['body'] as String,
      nonce = j['nonce'] as String,
      guests = _people(j['guests']),
      // The age, because the clock of the phone may be wrong.
      at = clock.now().subtract(Duration(seconds: (j['age'] as num).toInt())),
      sent = true;

  /// Counts up over all chats.
  final int id;
  final String chat, name, body, nonce;

  /// Null once that person has left for good.
  final String? sender;
  final LetterKind kind;
  final List<Person> guests;
  final DateTime at;

  /// False until the server has it.
  bool sent;

  /// Afterwards there is probably nobody left in the room.
  bool get over => clock.now().difference(at) > const Duration(hours: 2);
}

/// With one friend, or a group.
class Chat {
  Chat.fromJson(Map<String, dynamic> j)
    : id = j['id'] as String,
      name = j['name'] as String,
      isGroup = j['group'] as bool,
      mine = j['mine'] as bool,
      read = j['read'] as int,
      unread = j['unread'] as int,
      members = _people(j['members']);
  final String id, name;

  /// [mine]: this player may rename the group and choose its members.
  final bool isGroup, mine;
  int read, unread;
  final List<Person> members;
}

List<Person> _people(Object? list) => [
  for (final p in list as List)
    Person.fromJson((p as Map).cast<String, dynamic>()),
];

/// Why the server said no, or could not be asked.
enum SocialProblem {
  /// friends.sql was not run, or anonymous sign-ins are off.
  notSetUp,
  offline,

  /// The chat or the group is not there any more.
  gone,
  tooFast,
  full,
  notFriends,
}

class SocialException implements Exception {
  const SocialException(this.problem);
  final SocialProblem problem;

  @override
  String toString() => 'SocialException: ${problem.name}';
}

/// The server behind the friends. See supabase/friends.sql.
abstract class SocialCloud {
  /// Of the session of this phone, with or without Google.
  String? get userId;
  bool get anonymous;

  /// Somebody else is signed in, or nobody.
  Stream<void> get changes;

  /// The server says that there is something new.
  Stream<void> get nudges;

  /// Whether [nudges] arrive at the moment.
  bool get listening;

  Future<void> start();

  /// A user without a name or address, for this phone only.
  Future<void> signIn();
  Future<void> signOut();

  /// Calls a function of friends.sql. Throws a [SocialException].
  Future<Object?> call(String function, [Map<String, Object?> args]);
}

enum SocialState {
  /// Did not start with friends on this phone.
  off,

  /// Has started before, but the friends are not here yet.
  loading,
  on,
}

/// The friends of this player, their chats and the invitations to a game.
class Social extends ChangeNotifier with WidgetsBindingObserver {
  Social(this._settings, this._cloud, this._notices);

  final Settings _settings;
  final SocialCloud _cloud;
  final Notices _notices;
  final _news = StreamController<News>.broadcast();
  final _subscriptions = <StreamSubscription<void>>[];
  final _letters = <String, List<Letter>>{};
  final _complete = <String>{};
  Timer? _poll, _rename;
  Future<void>? _syncing;
  bool _again = false, _loaded = false, _away = false, _disposed = false;
  String? _user;
  String _watched = '';
  int _cursor = 0;

  SocialState state = SocialState.off;

  /// Of the last try to load the friends.
  SocialProblem? problem;
  Person? me;

  /// Friends give it to each other to become friends.
  String code = '';
  List<Friend> people = const [];
  List<Chat> _chats = const [];

  /// The chat on the screen. What arrives there counts as read.
  String? _open;

  /// What is new, for a message inside the app.
  Stream<News> get news => _news.stream;

  /// Whether the friends would be lost with this phone.
  bool get anonymous => _cloud.anonymous;

  List<Friend> _in(Friendship state) => [
    for (final f in people)
      if (f.state == state) f,
  ];
  List<Friend> get friends =>
      _in(Friendship.friend)
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  List<Friend> get asking => _in(Friendship.asks);
  List<Friend> get asked => _in(Friendship.asked);

  /// The one with the latest message first.
  List<Chat> get chats => _chats;
  Chat? chat(String id) => _chats.where((c) => c.id == id).firstOrNull;

  /// The latest last.
  List<Letter> letters(String chat) => _letters[chat] ?? const [];

  /// Whether there may be older messages than those in [letters].
  bool hasOlder(String chat) =>
      !_complete.contains(chat) && letters(chat).any((l) => l.id < _waitingId);

  /// The name of the group, or of the friend.
  String title(Chat chat) =>
      chat.isGroup ? chat.name : others(chat).firstOrNull?.name ?? '';
  List<Person> others(Chat chat) => [
    for (final p in chat.members)
      if (p.id != me?.id) p,
  ];

  /// Shown on the tab: unread messages and people who wait for an answer.
  int get waiting =>
      asking.length + _chats.fold(0, (sum, chat) => sum + chat.unread);

  // ------------------------------------------------------------ Connection

  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    _settings.addListener(_settingsChanged);
    try {
      await _cloud.start();
    } catch (_) {
      return; // Friends stay off. The game does not need them.
    }
    if (_disposed) return;
    _subscriptions
      ..add(_cloud.changes.listen((_) => unawaited(_userChanged())))
      ..add(_cloud.nudges.listen((_) => unawaited(sync())));
    _poll = Timer.periodic(const Duration(minutes: 1), (_) {
      // Normally the server says when there is something new.
      final waits = _letters.values.any((l) => l.any((m) => !m.sent));
      if (state != SocialState.off &&
          !_away &&
          (!_cloud.listening || waits || problem != null)) {
        unawaited(sync());
      }
    });
    await _userChanged();
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _settings.removeListener(_settingsChanged);
    for (final s in _subscriptions) {
      unawaited(s.cancel());
    }
    _poll?.cancel();
    _rename?.cancel();
    unawaited(_news.close());
    super.dispose();
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _userChanged() async {
    if (_cloud.userId == _user) return;
    _user = _cloud.userId;
    _forget();
    _tell();
    if (_user != null) await sync();
  }

  void _forget() {
    state = _user == null ? SocialState.off : SocialState.loading;
    problem = null;
    me = null;
    code = '';
    people = const [];
    _chats = const [];
    _letters.clear();
    _complete.clear();
    _cursor = 0;
    _loaded = false;
    if (_user == null) _stopWatching();
  }

  void _stopWatching() {
    if (_watched.isEmpty) return;
    _watched = '';
    unawaited(_notices.watch(null));
    // The server must not keep news for a phone nobody is signed in on.
    unawaited(
      _cloud
          .call('social_unwatch', {'p_key': watchKey})
          .then<void>((_) {}, onError: (_) {}),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) return; // Still on the screen.
    final away = state != AppLifecycleState.resumed;
    if (away == _away) return;
    _away = away;
    if (away || this.state == SocialState.off) return;
    if (_open case final open?) unawaited(_notices.clear(open));
    unawaited(sync());
  }

  /// Lets this phone look for news without the session of the player, which
  /// two parts of an app cannot share. It cannot be used to find the other key.
  String get watchKey =>
      sha256.convert(utf8.encode('watch ${_settings.deviceKey}')).toString();

  void _settingsChanged() {
    if (state != SocialState.on) return;
    unawaited(_watch());
    final name = _settings.name.trim();
    if (name.isEmpty || name == me?.name) return;
    // Not for every letter.
    _rename?.cancel();
    _rename = Timer(const Duration(seconds: 2), () async {
      try {
        await _call('social_start', {'p_name': name});
      } on SocialException {
        // Sent again with the next change, or at the next start.
      }
    });
  }

  /// Looks for news also while the app is closed, if the player wants to know.
  Future<void> _watch() async {
    final wanted = _settings.notifications
        ? '$_user ${_settings.language.name}'
        : '-';
    if (wanted == _watched) return;
    _watched = wanted;
    try {
      if (_settings.notifications) {
        await _cloud.call('social_watch', {'p_key': watchKey});
        await _notices.watch(
          NoticeTexts.of(Strings(_settings.language), watchKey),
        );
      } else {
        await _notices.watch(null);
        await _cloud.call('social_unwatch', {'p_key': watchKey});
      }
    } on SocialException {
      _watched = ''; // At the next sync.
    }
  }

  /// Loads what is new. Calls that overlap share one more round.
  Future<void> sync() {
    if (_user == null || _disposed) return Future.value();
    if (_syncing case final running?) {
      _again = true;
      return running;
    }
    return _syncing = _syncAll();
  }

  Future<void> _syncAll() async {
    await null; // So that [_syncing] is set before this can end.
    do {
      _again = false;
      final user = _user;
      try {
        await _takeOver();
        final after = _loaded ? _cursor : 0;
        var all = await _cloud.call('social_sync', {'p_after': after});
        if (all is Map && all['more'] == true) {
          all = await _cloud.call('social_sync', {'p_after': 0});
          if (user == _user) {
            _letters.clear();
            _complete.clear();
          }
        }
        if (_disposed) break;
        if (user != _user) {
          _again = _user != null;
          continue;
        }
        problem = null;
        if (all == null) {
          // Signed in, but never started, or erased on another phone.
          _forget();
          _stopWatching();
          state = SocialState.off;
        } else {
          _take((all as Map).cast<String, dynamic>());
          unawaited(_watch());
        }
      } on SocialException catch (e) {
        if (user == _user) problem = e.problem;
      }
      _tell();
      try {
        await _sendWaiting();
      } on SocialException {
        // The message is gone, and [write] has told the player.
      }
    } while (_again && !_disposed);
    _syncing = null;
  }

  /// The friends made before signing in with Google come along.
  Future<void> _takeOver() async {
    final secret = _settings.moveSecret;
    if (secret == null || _cloud.anonymous) return;
    await _cloud.call('social_take', {'p_secret': secret});
    _settings.setMoveSecret(null);
  }

  /// Called before signing in with Google.
  Future<void> prepareMove() async {
    if (state == SocialState.off || !_cloud.anonymous) return;
    final secret = await _cloud.call('social_claim');
    if (secret is String) _settings.setMoveSecret(secret);
  }

  void _take(Map<String, dynamic> all) {
    final first = !_loaded;
    final before = _cursor;
    me = Person.fromJson((all['me'] as Map).cast<String, dynamic>());
    code = (all['me'] as Map)['code'] as String;
    people = [
      for (final f in all['friends'] as List)
        Friend.fromJson((f as Map).cast<String, dynamic>()),
    ];
    _chats = [
      for (final c in all['chats'] as List)
        Chat.fromJson((c as Map).cast<String, dynamic>()),
    ];
    _letters.removeWhere((id, _) => chat(id) == null);
    final fresh = <Letter>[];
    for (final m in all['messages'] as List) {
      final letter = Letter.fromJson((m as Map).cast<String, dynamic>());
      if (_add(letter)) fresh.add(letter);
      _cursor = max(_cursor, letter.id);
    }
    for (final f in people) {
      _cursor = max(_cursor, f.seq);
    }
    _sort();
    _loaded = true;
    state = SocialState.on;
    if (!_away) unawaited(_notices.seen(_cursor));
    if (_open case final open? when !_away && !_covered) _markRead(open);
    if (first) return;
    final news = [
      for (final f in people)
        if (f.seq > before && f.state != Friendship.asked)
          // Who said yes knows it already.
          if (f.state == Friendship.asks || !_accepted.remove(f.id))
            News(
              seq: f.seq,
              kind: f.state == Friendship.asks
                  ? NewsKind.asks
                  : NewsKind.accepted,
              name: f.name,
            ),
      for (final l in fresh)
        if (chat(l.chat) case final c?
            when l.sender != me!.id &&
                l.id > c.read &&
                (l.kind == LetterKind.text ||
                    l.guests.any((g) => g.id == me!.id)))
          News(
            seq: l.id,
            kind: NewsKind.values.byName(l.kind.name),
            name: l.name,
            chat: l.chat,
            body: l.body,
            group: c.isGroup ? c.name : '',
          ),
    ]..sort((a, b) => a.seq.compareTo(b.seq));
    if (news.isEmpty) return;
    if (_away) {
      if (_settings.notifications) unawaited(_notices.show(news));
    } else {
      news.forEach(_news.add);
    }
  }

  /// People this phone has just accepted.
  final _accepted = <String>{};

  /// False for a message that was there already.
  bool _add(Letter letter) {
    final list = _letters.putIfAbsent(letter.chat, () => []);
    if (list.any((l) => l.id == letter.id)) return false;
    list
      ..removeWhere((l) => l.nonce == letter.nonce)
      ..add(letter)
      // Those on their way come last, in the order they were written.
      ..sort((a, b) => a.id.compareTo(b.id));
    return true;
  }

  void _sort() {
    int last(Chat c) =>
        letters(c.id).lastOrNull?.id ??
        people
            .where((f) => !c.isGroup && others(c).any((o) => o.id == f.id))
            .firstOrNull
            ?.seq ??
        0;
    _chats = [..._chats]..sort((a, b) => last(b).compareTo(last(a)));
  }

  /// Asks the phone for the permission. False when the player refuses.
  Future<bool> mayNotify() => _notices.ask();

  // --------------------------------------------------------------- Friends

  Future<Object?> _call(String name, [Map<String, Object?> args = const {}]) =>
      _cloud.call(name, args).then((answer) async {
        await sync();
        return answer;
      });

  /// Starts with friends under this name.
  Future<void> begin(String name) async {
    if (_cloud.userId == null) await _cloud.signIn();
    _user = _cloud.userId;
    await _cloud.call('social_start', {'p_name': name});
    _loaded = false;
    await sync();
    if (state != SocialState.on) {
      throw SocialException(problem ?? SocialProblem.offline);
    }
    if (_settings.notifications) unawaited(_notices.ask());
  }

  /// Asks the owner of a code. 'asked', 'friends', 'unknown', 'self' or 'full'.
  Future<String> ask(String code) async =>
      await _call('social_ask', {'p_code': code}) as String;

  Future<void> answer(Friend friend, {required bool yes}) {
    if (yes) _accepted.add(friend.id);
    return _call('social_answer', {'p_person': friend.id, 'p_yes': yes});
  }

  /// Also takes back a question.
  Future<void> unfriend(String person) =>
      _call('social_unfriend', {'p_person': person});

  Future<void> newCode() => _call('social_new_code');

  /// Erases the player from the server, with friends and messages.
  Future<void> quit() async {
    await _cloud.call('social_quit');
    if (_cloud.anonymous) {
      await _cloud.signOut();
      await _userChanged();
    } else {
      await sync();
    }
  }

  // ----------------------------------------------------------------- Chats

  /// A chat came on the screen.
  void openChat(String id) {
    _open = id;
    unawaited(_notices.clear(id));
    // Not while the screen is being built.
    scheduleMicrotask(() {
      if (_open == id) _markRead(id);
    });
  }

  void closeChat(String id) {
    if (_open == id) _open = null;
  }

  /// Whether the player sees this chat.
  bool isOpen(String chat) => _open == chat && !_covered;

  /// A game lies over the chat, so nobody reads it.
  bool _covered = false;
  void cover({required bool covered}) {
    _covered = covered;
    if (_open case final open? when !covered) _markRead(open);
  }

  void _markRead(String id) {
    final c = chat(id);
    final last = letters(id).where((l) => l.id < _waitingId).lastOrNull;
    if (c == null || last == null || last.id <= c.read) return;
    c
      ..read = last.id
      ..unread = 0;
    unawaited(
      _cloud
          .call('social_read', {'p_chat': id, 'p_id': last.id})
          .then<void>((_) {}, onError: (_) {}),
    );
    _tell();
  }

  /// Shows at once, and is sent as soon as there is a connection. Throws when
  /// the server refuses it.
  Future<void> write(String chat, String text) async {
    final body = cleanLetter(text);
    if (body.isEmpty) return;
    final waiting = Letter(
      id: _waitingId + _written++,
      chat: chat,
      sender: me!.id,
      name: me!.name,
      kind: LetterKind.text,
      body: body,
      nonce: newNonce(),
      at: clock.now(),
      sent: false,
    );
    _letters.putIfAbsent(chat, () => []).add(waiting);
    _sort();
    _tell();
    // One after the other, to keep the order.
    await _sendWaiting();
  }

  /// Larger than every number of the server, but still exact on the web.
  static const _waitingId = 1000000000000000;
  int _written = 0;
  Future<void>? _sending;

  Future<void> _sendWaiting() => _sending ??= _sendAll();

  Future<void> _sendAll() async {
    await null; // So that [_sending] is set before this can end.
    var any = false;
    try {
      while (!_disposed) {
        final next = [
          for (final list in _letters.values)
            for (final l in list)
              if (!l.sent) l,
        ]..sort((a, b) => a.id.compareTo(b.id));
        if (next.isEmpty) break;
        final letter = next.first;
        try {
          await _cloud.call('social_send', {
            'p_chat': letter.chat,
            'p_text': letter.body,
            'p_nonce': letter.nonce,
          });
          letter.sent = true;
          any = true;
        } on SocialException catch (e) {
          if (e.problem == SocialProblem.offline) break; // Tried again later.
          _letters[letter.chat]?.remove(letter);
          _tell();
          rethrow;
        }
      }
    } finally {
      _sending = null;
      // Brings the real numbers of the messages.
      if (any) unawaited(sync());
    }
  }

  /// Loads messages from before those in [letters].
  Future<void> loadOlder(String chat) async {
    final oldest = letters(
      chat,
    ).where((l) => l.id < _waitingId).firstOrNull?.id;
    if (oldest == null) return;
    final older = await _cloud.call('social_history', {
      'p_chat': chat,
      'p_before': oldest,
    });
    for (final m in older! as List) {
      _add(Letter.fromJson((m as Map).cast<String, dynamic>()));
    }
    if ((older as List).length < 50) _complete.add(chat);
    _tell();
  }

  /// Invites members of a chat to the room [code].
  Future<void> invite(String chat, String code, List<String> guests) => _call(
    'social_invite',
    {'p_chat': chat, 'p_code': code, 'p_guests': guests, 'p_nonce': newNonce()},
  );

  Future<String> createGroup(String name, List<String> members) async =>
      await _call('social_group', {'p_name': name, 'p_people': members})
          as String;
  Future<void> addMembers(String chat, List<String> members) =>
      _call('social_group_add', {'p_chat': chat, 'p_people': members});
  Future<void> renameGroup(String chat, String name) =>
      _call('social_group_rename', {'p_chat': chat, 'p_name': name});

  /// Without a [person], this player leaves.
  Future<void> removeMember(String chat, [String? person]) => _call(
    'social_group_remove',
    {'p_chat': chat, 'p_person': person ?? me!.id},
  );
}

/// Members of a group, with the one who made it.
const maxGroup = 20;
const maxLetter = 500;

/// Keeps line breaks, unlike the short messages at the table.
String cleanLetter(String raw) => raw
    .split('\n')
    .map((line) => line.replaceAll(RegExp(r'\s+'), ' ').trim())
    .join('\n')
    .replaceAll(RegExp(r'\n{3,}'), '\n\n')
    .trim()
    .characters
    .toList()
    .fold('', (text, c) {
      // The server counts the parts of an emoji one by one.
      return '$text$c'.runes.length > maxLetter ? text : '$text$c';
    });

/// A random UUID.
String newNonce() {
  final random = Random.secure();
  final b = [for (var i = 0; i < 16; i++) random.nextInt(256)];
  b[6] = b[6] & 0x0f | 0x40;
  b[8] = b[8] & 0x3f | 0x80;
  final hex = [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
  return [
    hex.substring(0, 8),
    hex.substring(8, 12),
    hex.substring(12, 16),
    hex.substring(16, 20),
    hex.substring(20),
  ].join('-');
}
