import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

import '../game/bot.dart';
import '../game/cards.dart';
import '../game/engine.dart';
import '../steady.dart';
import 'transport.dart';

/// Increase when the messages change, so mismatched app versions say so.
const protocolVersion = 2;

/// Of a stored game. Increase when an older app could not read it.
const saveVersion = 2;

const heartbeat = Duration(seconds: 8);
const offlineAfter = Duration(seconds: 20);

/// A move that got no answer is sent again.
const resendAfter = Duration(seconds: 2);

/// How long the host, when its own connection is lost, keeps the seats of the
/// guests free before bots play for them.
const hostOutage = Duration(seconds: 60);

/// Without the host for this long, a friend may continue the game.
const takeOverAfter = Duration(seconds: 45);

/// When friends play together, a bot plays for somebody who takes longer.
const turnLimit = Duration(seconds: 45);

/// The same for somebody who already let the time run out.
const absentLimit = Duration(seconds: 10);

/// The next round starts by itself after this.
const roundLimit = Duration(seconds: 30);

enum SeatKind { open, human, bot }

class Seat {
  Seat(
    this.kind,
    this.name, {
    this.id,
    this.online = true,
    this.level = BotLevel.medium,
    this.autoPlay = true,
  });

  factory Seat.fromJson(Map<String, dynamic> json) => Seat(
    SeatKind.values[json['kind'] as int],
    json['name'] as String,
    id: json['id'] as String?,
    online: json['online'] as bool,
    // Unknown in games and rooms of older versions.
    level: BotLevel.values.asNameMap()[json['level']] ?? BotLevel.medium,
    autoPlay: json['single'] as bool? ?? true,
  );

  SeatKind kind;
  String name;

  /// Private id of a guest's device. Null for the host, bots and open seats.
  String? id;
  bool online;

  /// Of the bot that sits here, or will if nobody takes this open seat. A bot
  /// that covers for a person is always medium.
  BotLevel level;

  /// Of a guest: see [GameSession.autoPlay].
  bool autoPlay;
  DateTime lastSeen = steadyNow();

  /// A bot plays this seat, for good or until the person reconnects.
  bool get automatic => kind == SeatKind.bot || !online;

  Map<String, dynamic> toJson({bool withId = false}) => {
    'kind': kind.index,
    'name': name,
    'online': online,
    'level': level.name,
    if (!autoPlay) 'single': false,
    if (withId) 'id': id,
  };
}

enum SessionStatus {
  connecting,
  lobby,
  playing,
  roomNotFound,
  roomFull,
  wrongVersion,
  noConnection,
  hostGone,

  /// The host is asked whether this player may come in.
  asking,

  /// The host said no.
  declined,

  /// The host does not want this player in the room.
  removed,
  closed,
}

/// Something a player wrote to the room.
class ChatMessage {
  ChatMessage(
    this.seat,
    this.name,
    this.text, {
    required this.mine,
    this.sent = true,
  });

  /// Follows the writer when the host moves players.
  int seat;

  /// Written on this phone. The seat cannot tell, since players may move.
  final bool mine;

  /// Kept with the message, since the seat may change hands.
  final String name;
  final String text;

  /// False until the host has it.
  final bool sent;
}

const maxChatLength = 200;
const _chatKept = 50;

String cleanChat(String raw) => raw
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim()
    .characters
    .take(maxChatLength)
    .toString();

/// What the screens talk to, whether the game runs here or on another phone.
abstract class GameSession extends ChangeNotifier {
  SessionStatus get status;
  List<Seat> get seats;
  GameView? get view;

  /// Oldest first.
  List<ChatMessage> get chat;

  /// This player's seat, null before the host gave one.
  int? get seat;

  /// The seat of the player whose phone runs the game.
  int? get hostSeat;

  /// Where the player with this private or public [id] sits, or null for
  /// somebody who does not play here.
  int? seatOf(String id);

  /// The connection to the room, null when playing alone.
  RoomTransport? get transport;

  /// Writes to everybody in the room.
  void say(String text);

  String? get code;
  bool get isHost;

  /// The public name of this phone in the room.
  String get id;

  /// True while the host cannot be heard. The game continues when it returns.
  bool get waitingForHost => false;

  /// True while this phone has no connection of its own.
  bool get reconnecting => false;

  /// The host said goodbye, and will not come back.
  bool get hostLeft => false;

  /// True when this player may go on without the host. See [takeOver].
  bool get canTakeOver => false;

  /// Runs the game on this phone from now on. The scores stay, and a round that
  /// was not over is dealt again.
  void takeOver() {}

  /// How long the one whose turn it is still has before a bot plays for them,
  /// or the next round starts. Null when there is no limit.
  Duration? get timeLeft;

  /// Whether the card of this player is played for them when it is the only
  /// one allowed. A host with an older version of the app always does that.
  bool get autoPlay;
  set autoPlay(bool value);

  void chooseMode(GameMode mode);
  void playCard(PlayingCard card);

  /// Ends the round: this player, whose turn it is, eats every card that is
  /// left. They lose nothing by it when [GameView.takesAll].
  void takeAll();
  void nextRound();

  /// After the last round: everybody returns to the room, or a new game starts
  /// when playing alone. Only the host can do this.
  void playAgain();

  /// For the host in the lobby. Bots take every seat nobody joined.
  void start() {}

  /// Before the start, the host decides who sits where.
  void moveSeat(int from, int to) {}

  /// Before the start, the host decides how well the bot in an open seat plays.
  void setLevel(int seat, BotLevel level) {}

  /// The host sends the guest in [seat] away, who cannot come back.
  void remove(int seat) {}

  /// People who want to come in, but need the consent of the host. Somebody
  /// may have a new phone, and want their old seat back.
  List<JoinRequest> get requests => const [];

  /// The seats the host can give to one of [requests]: those of players who are
  /// away, and those of bots.
  List<int> get freeSeats => const [];

  /// Gives [seat] to the one who asked, or refuses when it is null.
  void answer(JoinRequest request, int? seat) {}

  /// Tries to connect again, after [SessionStatus.noConnection].
  void retry() {}

  /// Whether this game can go on without the friends. See [playAlone].
  bool get canPlayAlone => false;

  /// Goes on with the same game, and bots in the place of the friends.
  void playAlone() {}

  /// Leaves for good. The seat goes to a bot.
  Future<void> leave();

  /// What this session has become, when another phone runs the game from now
  /// on. This one has ended then. See [Room].
  GameSession? get replacement => null;
}

/// Somebody at the door of a running game.
class JoinRequest {
  JoinRequest(this.id, this.name);
  final String id;
  String name;
  DateTime lastSeen = steadyNow();
}

/// A session that keeps its own state.
abstract class _Session extends GameSession {
  @override
  SessionStatus status = SessionStatus.connecting;
  @override
  List<Seat> seats = [];
  @override
  GameView? view;
  @override
  GameSession? replacement;

  bool _autoPlay = true;

  @override
  bool get autoPlay => _autoPlay;

  DateTime? _deadline;

  @override
  Duration? get timeLeft {
    final left = _deadline?.difference(steadyNow());
    return left == null || left.isNegative
        ? _deadline == null
              ? null
              : Duration.zero
        : left;
  }
}

/// What a bot has to know for its move: the table as it sees it, how well it
/// plays, and in which seats people sit.
typedef BotTask = ({GameView view, BotLevel level, List<int> people});

typedef BotMove = Future<int> Function(BotTask task);

/// Runs the bot away from the UI thread so animations stay smooth.
Future<int> backgroundBotMove(BotTask task) => compute(botMove, task);

/// A card id while playing, a mode index while choosing.
int botMove(BotTask task) {
  final bot = Bot(level: task.level, people: task.people);
  return task.view.phase == Phase.choosing
      ? bot.chooseMode(task.view).index
      : bot.chooseCard(task.view).id;
}

/// Three of the level that bots have when nobody chose one.
const mediumBots = [BotLevel.medium, BotLevel.medium, BotLevel.medium];

class Pace {
  const Pace({
    this.choose = const Duration(milliseconds: 3200),
    this.reveal = const Duration(milliseconds: 3000),
    this.play = const Duration(milliseconds: 750),
    this.showTrick = const Duration(milliseconds: 1300),
  });

  static const instant = Pace(
    choose: Duration.zero,
    reveal: Duration.zero,
    play: Duration.zero,
    showTrick: Duration.zero,
  );

  /// [choose] includes the time the cards take to be dealt. [reveal] is how
  /// long the first card of a round waits while everybody sees the mode.
  final Duration choose, reveal, play, showTrick;
}

/// Bots take three of these for each game. Short, to fit above the cards.
const botNames = [
  'Ali',
  'Amor',
  'Aziza',
  'Béchir',
  'Chedly',
  'Dalila',
  'Fatma',
  'Habib',
  'Halima',
  'Hedi',
  'Jamila',
  'Khmais',
  'Latifa',
  'Lotfi',
  'Moncef',
  'Mongi',
  'Mounira',
  'Naima',
  'Nejib',
  'Radhia',
  'Ridha',
  'Saida',
  'Salah',
  'Souad',
  'Tahar',
  'Taoufik',
  'Wassila',
  'Zohra',
];

/// A name at random that nobody in [taken] has.
String pickBotName(Iterable<String> taken) {
  final used = {for (final name in taken) name.toLowerCase()};
  final free = [
    for (final name in botNames)
      if (!used.contains(name.toLowerCase())) name,
  ];
  return free[Random().nextInt(free.length)];
}

/// Runs the game on this phone, alone with bots or for an online room.
class HostSession extends _Session {
  HostSession._({
    required this.code,
    required this.transport,
    required this.pace,
    required this.think,
    required this.onSave,
    String? id,
  }) : id = id ?? randomCode(20);

  /// This phone against three bots, whose [levels] are in the order of play.
  factory HostSession.offline({
    required String name,
    List<BotLevel> levels = mediumBots,
    Pace pace = const Pace(),
    BotMove think = backgroundBotMove,
    void Function(Map<String, dynamic>?)? onSave,
    Random? random,
  }) {
    final s = HostSession._(
      code: null,
      transport: null,
      pace: pace,
      think: think,
      onSave: onSave,
    );
    s.seats = [Seat(SeatKind.human, name)];
    for (final level in levels) {
      s.seats.add(s._botSeat(level: level));
    }
    s._engine = GameEngine(random: random);
    s.status = SessionStatus.playing;
    s._changed();
    return s;
  }

  /// Opens a room and waits in the lobby. Call [connect] next. The [levels]
  /// are for bots in the seats that nobody takes.
  factory HostSession.online({
    required String name,
    required String code,
    required RoomTransport transport,
    List<BotLevel> levels = mediumBots,
    String? id,
    Pace pace = const Pace(),
    BotMove think = backgroundBotMove,
    void Function(Map<String, dynamic>?)? onSave,
  }) {
    final s = HostSession._(
      id: id,
      code: code,
      transport: transport,
      pace: pace,
      think: think,
      onSave: onSave,
    );
    s.seats = [
      Seat(SeatKind.human, name),
      for (final level in levels) Seat(SeatKind.open, '', level: level),
    ];
    return s;
  }

  /// Continues a game stored by [onSave].
  factory HostSession.resume(
    Map<String, dynamic> saved, {
    RoomTransport? transport,
    String? id,
    Pace pace = const Pace(),
    BotMove think = backgroundBotMove,
    void Function(Map<String, dynamic>?)? onSave,
  }) {
    final s = HostSession._(
      // The guests know this phone by it.
      id: id ?? saved['id'] as String?,
      code: saved['code'] as String?,
      transport: transport,
      pace: pace,
      think: think,
      onSave: onSave,
    );
    s.seats = [
      for (final j in saved['seats'] as List)
        Seat.fromJson((j as Map).cast<String, dynamic>()),
    ];
    final version = saved['v'] as int? ?? 1;
    for (final (i, seat) in s.seats.indexed) {
      if (seat.id == null) continue;
      // Guests are away until they answer again. With an older version of the
      // app they had another id, and cannot return to this seat.
      seat.online = false;
      if (version < 2) s.seats[i] = Seat(SeatKind.bot, seat.name);
    }
    s._revision = (saved['revision'] as int) + 1;
    s._run = (saved['run'] as int? ?? 0) + 1;
    s._term = saved['term'] as int? ?? 0;
    s._banned.addAll((saved['banned'] as List? ?? const []).cast<String>());
    s._engine = GameEngine.fromJson(
      (saved['engine'] as Map).cast<String, dynamic>(),
    );
    if (transport == null) {
      s.status = SessionStatus.playing;
      s._changed();
    }
    return s;
  }

  /// Goes on with the game of a host that is gone. [seats] are those that
  /// host described, with the ids of the guests.
  factory HostSession._continuing({
    required GuestSession from,
    required List<Seat> seats,
  }) {
    final s = HostSession._(
      id: from.id,
      code: from.code,
      transport: from.transport,
      pace: from.pace,
      think: from.think,
      onSave: from.onSave,
    );
    s
      ..seats = seats
      .._before = from._host
      .._term = from._term + 1;
    if (from._confirmed case final table?) {
      s
        .._engine = GameEngine.continuing(table)
        ..status = SessionStatus.playing;
    } else {
      s.status = SessionStatus.lobby;
    }
    s._listen();
    s._changed();
    return s;
  }

  /// Takes back the game [saved], which [from] had given away.
  factory HostSession._again(GuestSession from, Map<String, dynamic> saved) =>
      HostSession.resume(
          saved,
          id: from.id,
          transport: from.transport,
          pace: from.pace,
          think: from.think,
          onSave: from.onSave,
        )
        ..status = SessionStatus.playing
        .._listen()
        .._changed();

  /// The game stored as [text], or null when it cannot be continued.
  static Map<String, dynamic>? readSave(String text) {
    try {
      final saved = (jsonDecode(text) as Map).cast<String, dynamic>();
      if ((saved['v'] as int? ?? 1) > saveVersion) return null;
      if (saved['code'] is! String?) return null;
      final seats = [
        for (final j in saved['seats'] as List)
          Seat.fromJson((j as Map).cast<String, dynamic>()),
      ];
      final engine = GameEngine.fromJson(
        (saved['engine'] as Map).cast<String, dynamic>(),
      );
      if (seats.length != 4 || _hostSeat(seats) < 0 || !engine.isSound) {
        return null;
      }
      // Reads everything else, without starting anything.
      HostSession.resume(saved, transport: const _NoTransport()).dispose();
      return saved;
    } catch (_) {
      // Whatever is wrong with it, the app must open.
      return null;
    }
  }

  /// The host is the only person without an id.
  static int _hostSeat(List<Seat> seats) =>
      seats.indexWhere((s) => s.kind == SeatKind.human && s.id == null);

  /// The table of a saved game, as the host sees it.
  static GameView savedView(Map<String, dynamic> saved) =>
      GameEngine.fromJson(
        (saved['engine'] as Map).cast<String, dynamic>(),
      ).viewFor(
        _hostSeat([
          for (final j in saved['seats'] as List)
            Seat.fromJson((j as Map).cast<String, dynamic>()),
        ]),
      );

  @override
  final String? code;
  @override
  final RoomTransport? transport;
  final Pace pace;
  final BotMove think;
  final void Function(Map<String, dynamic>?)? onSave;

  @override
  final String id;

  @override
  int get seat => _hostSeat(seats);

  @override
  int get hostSeat => seat;

  @override
  int? seatOf(String id) {
    if (id == this.id) return seat;
    final index = seats.indexWhere((s) => s.id == id);
    return index < 0 ? null : index;
  }

  /// Guests who were sent away.
  final _banned = <String>{};

  /// Seats whose player let the time run out, and did not play since.
  final _absent = <Seat>{};

  /// Phones that were refused at the door. Until the game goes to another phone.
  final _declined = <String>{};

  @override
  List<JoinRequest> requests = const [];

  /// The moment of the game that [_deadline] is for.
  (int, Phase)? _limited;

  /// How often the game went to another phone. The highest one counts.
  int _term = 0;

  /// The host before this one, if any.
  String? _before;

  /// When somebody last spoke to another phone as the host, by that phone.
  final _otherHosts = <String, DateTime>{};

  /// Since when this phone is here without a break.
  DateTime _here = steadyNow();

  final _chat = <({int seq, String? from, int? n, ChatMessage message})>[];
  int _chatSeq = 0;

  /// Messages that were already taken, since guests repeat them.
  final _taken = <String>{};
  final _chatTimes = <String, List<DateTime>>{};

  @override
  List<ChatMessage> get chat => [for (final c in _chat) c.message];

  GameEngine? _engine;
  int _revision = 0;
  Timer? _next;
  Timer? _beat;
  StreamSubscription<Message>? _incoming;
  StreamSubscription<void>? _back;
  bool _ended = false;
  DateTime _lastBeat = steadyNow();
  DateTime? _lostAt;

  /// Lets guests tell this run of the app from an earlier one, whose revision
  /// numbers may overlap. Counted, since the clock of a phone may be changed.
  int _run = 1;

  @override
  bool get isHost => true;

  @override
  set autoPlay(bool value) {
    if (value == _autoPlay) return;
    _autoPlay = value;
    _replan(seat);
  }

  /// The player in [seat] wants something else than before.
  void _replan(int seat) {
    final engine = _engine;
    if (engine == null || status != SessionStatus.playing) return;
    if (engine.phase == Phase.playing && engine.turn == seat) _changed();
  }

  @override
  bool get reconnecting => _lostAt != null;

  Future<void> connect() async {
    status = SessionStatus.connecting;
    notifyListeners();
    _incoming ??= transport!.messages.listen(_receive);
    try {
      await transport!.open(code!);
    } catch (_) {
      if (_ended) return;
      status = SessionStatus.noConnection;
      notifyListeners();
      return;
    }
    if (_ended) return;
    status = _engine == null ? SessionStatus.lobby : SessionStatus.playing;
    _listen();
    _changed();
  }

  @override
  void retry() {
    if (!_ended && status == SessionStatus.noConnection) unawaited(connect());
  }

  @override
  bool get canPlayAlone =>
      !_ended && status == SessionStatus.noConnection && _engine != null;

  @override
  void playAlone() {
    if (!canPlayAlone) return;
    final next = HostSession._(
      id: id,
      code: null,
      transport: null,
      pace: pace,
      think: think,
      onSave: onSave,
    );
    next
      ..seats = [
        for (final s in seats)
          s.id == null
              ? Seat(s.kind, s.name, level: s.level)
              // The name stays: it is still their score.
              : Seat(SeatKind.bot, s.name),
      ]
      .._engine = _engine
      ..status = SessionStatus.playing
      .._changed();
    unawaited(_stop());
    replacement = next;
    notifyListeners();
  }

  void _listen() {
    _incoming ??= transport!.messages.listen(_receive);
    _back ??= transport!.reconnected.listen((_) => _online());
    _here = _lastBeat = steadyNow();
    _beat = Timer.periodic(heartbeat, (_) => _heartbeat());
  }

  void _online() {
    if (_ended || status == SessionStatus.connecting) return;
    _lostAt = null;
    _forgiveSilence();
    _changed();
  }

  /// Nobody could be heard, which says nothing about the guests.
  void _forgiveSilence() {
    _here = steadyNow();
    _limited = null;
    for (final seat in seats) {
      seat.lastSeen = steadyNow();
    }
  }

  @override
  void start() {
    if (status != SessionStatus.lobby) return;
    for (var i = 0; i < 4; i++) {
      if (seats[i].kind == SeatKind.open) {
        seats[i] = _botSeat(level: seats[i].level);
      }
    }
    _engine = GameEngine();
    status = SessionStatus.playing;
    _changed();
  }

  /// No two players share a name. The names in [before] are not used either.
  Seat _botSeat({
    Iterable<String> before = const [],
    BotLevel level = BotLevel.medium,
  }) => Seat(
    SeatKind.bot,
    pickBotName([...before, for (final s in seats) s.name]),
    level: level,
  );

  /// The player at [from] goes to [to], and those in between move up.
  @override
  void moveSeat(int from, int to) {
    if (_ended || status != SessionStatus.lobby || from == to) return;
    final before = List.of(seats);
    seats.insert(to, seats.removeAt(from));
    for (final c in _chat) {
      c.message.seat = seats.indexOf(before[c.message.seat]);
    }
    _changed();
  }

  @override
  void setLevel(int seat, BotLevel level) {
    if (_ended || status != SessionStatus.lobby) return;
    if (seats[seat].kind != SeatKind.open) return;
    seats[seat].level = level;
    _changed();
  }

  @override
  void remove(int seat) {
    final id = seats[seat].id;
    if (_ended || id == null) return;
    _banned.add(id);
    _tell({'t': 'refused', 'to': id, 'why': 'removed'});
    _vacate(seat);
    _changed();
  }

  void _vacate(int seat) {
    if (_engine == null) {
      _fill(seats[seat], SeatKind.open, '');
    } else {
      seats[seat] = _botSeat();
    }
  }

  @override
  void playAgain() {
    if (_ended || _engine?.phase != Phase.gameDone) return;
    if (transport == null) {
      // Other opponents sit down.
      final before = [for (final s in seats) s.name];
      for (final (i, s) in seats.indexed) {
        if (s.kind == SeatKind.bot) {
          seats[i] = _botSeat(before: before, level: s.level);
        }
      }
      _engine = GameEngine();
    } else {
      // Friends may take the places of the bots before the next start.
      for (final (i, s) in seats.indexed) {
        if (s.kind == SeatKind.bot) {
          seats[i] = Seat(SeatKind.open, '', level: s.level);
        }
      }
      _next?.cancel();
      _engine = null;
      view = null;
      status = SessionStatus.lobby;
    }
    _changed();
  }

  @override
  void chooseMode(GameMode mode) =>
      _act(() => _engine!.chooseMode(seat, mode), by: seat);

  @override
  void playCard(PlayingCard card) =>
      _act(() => _engine!.playCard(seat, card), by: seat);

  @override
  void takeAll() => _act(() => _engine!.takeAll(seat), by: seat);

  @override
  void nextRound() => _act(() => _engine!.nextRound());

  /// [by] is the seat of the person who did it, null for the app itself.
  void _act(void Function() move, {int? by}) {
    if (_ended || _engine == null) return;
    try {
      move();
    } on IllegalMove {
      return; // A double tap or a late message. The state is unchanged.
    }
    if (by != null) _absent.remove(seats[by]);
    _changed();
  }

  /// Everything that follows a change: tell people, save, plan what is next.
  void _changed() {
    if (_ended) return;
    _revision++;
    final engine = _engine;
    if (engine != null) {
      view = engine.viewFor(seat);
      onSave?.call(engine.phase == Phase.gameDone ? null : _save(engine));
      _plan(engine);
    }
    _sendState();
    notifyListeners();
  }

  Map<String, dynamic> _save(GameEngine engine) => {
    'v': saveVersion,
    'id': id,
    'code': code,
    'term': _term,
    'run': _run,
    'banned': [..._banned],
    'revision': _revision,
    'seats': [for (final s in seats) s.toJson(withId: true)],
    'engine': engine.toJson(),
  };

  /// Friends wait for one another, so nobody may take forever. Alone against
  /// bots there is all the time in the world.
  bool get _together => seats.any((s) => s.id != null && s.online);

  /// Starts the clock for whoever the game waits for, null for the next round.
  void _limit(GameEngine engine, int? waitsFor, void Function() then) {
    if (!_together) {
      _deadline = null;
      return;
    }
    final now = steadyNow();
    final moment = (engine.viewFor(0).step, engine.phase);
    if (_limited != moment || _deadline == null) {
      _limited = moment;
      _deadline = now.add(
        waitsFor == null
            ? roundLimit
            : _absent.contains(seats[waitsFor])
            ? absentLimit
            : turnLimit,
      );
    }
    final planned = _revision;
    final left = _deadline!.difference(now);
    _next = Timer(left.isNegative ? Duration.zero : left, () {
      if (_ended || planned != _revision) return;
      if (waitsFor != null) _absent.add(seats[waitsFor]);
      then();
    });
  }

  void _plan(GameEngine engine) {
    _next?.cancel();
    final planned = _revision;
    final waited = _deadline;
    _deadline = null;
    void after(Duration delay, void Function() run) {
      _next = Timer(delay, () {
        if (!_ended && planned == _revision) run();
      });
    }

    switch (engine.phase) {
      // Nothing to choose any more, for people neither.
      case Phase.choosing when engine.modesLeft(engine.chooser).length == 1:
        after(
          pace.choose,
          () => _act(
            () => engine.chooseMode(
              engine.chooser,
              engine.modesLeft(engine.chooser).single,
            ),
          ),
        );
      case Phase.choosing when seats[engine.chooser].automatic:
        after(pace.choose, () => _botTurn(engine, engine.chooser));
      case Phase.playing when seats[engine.turn].automatic:
        final first = engine.trick.isEmpty && engine.pastTricks.isEmpty;
        after(
          first ? pace.reveal + pace.play : pace.play,
          () => _botTurn(engine, engine.turn),
        );
      // Only one card may be played, and the player leaves that to the app. It
      // waits as long as a card of a bot, so that everybody sees the one before.
      case Phase.playing
          when engine.playable.length == 1 &&
              (engine.turn == seat ? autoPlay : seats[engine.turn].autoPlay):
        after(
          pace.play,
          () =>
              _act(() => engine.playCard(engine.turn, engine.playable.single)),
        );
      case Phase.trickDone:
        after(pace.showTrick, () => _act(engine.collectTrick));
      case Phase.choosing:
        _deadline = waited;
        _limit(engine, engine.chooser, () => _botTurn(engine, engine.chooser));
      case Phase.playing:
        _deadline = waited;
        _limit(engine, engine.turn, () => _botTurn(engine, engine.turn));
      case Phase.roundDone:
        _deadline = waited;
        _limit(engine, null, nextRound);
      case Phase.gameDone:
        break;
    }
  }

  Future<void> _botTurn(GameEngine engine, int seat) async {
    final planned = _revision;
    final player = seats[seat];
    final move = await think((
      view: engine.viewFor(seat),
      level: player.kind == SeatKind.bot ? player.level : BotLevel.medium,
      people: [
        for (final (i, s) in seats.indexed)
          if (s.kind == SeatKind.human) i,
      ],
    ));
    // The person may have come back while the bot was thinking.
    if (_ended || planned != _revision) return;
    _act(() {
      if (engine.phase == Phase.choosing) {
        engine.chooseMode(seat, GameMode.values[move]);
      } else {
        engine.playCard(seat, PlayingCard.fromId(move));
      }
    });
  }

  @override
  void say(String text) {
    if (_ended || transport == null) return;
    _addChat(seat, text);
  }

  void _addChat(int seat, String raw, {String? from, int? n}) {
    final text = cleanChat(raw);
    if (text.isEmpty) return;
    _chat.add((
      seq: ++_chatSeq,
      from: from,
      n: n,
      message: ChatMessage(seat, seats[seat].name, text, mine: from == null),
    ));
    if (_chat.length > _chatKept) _chat.removeAt(0);
    _sendChat(_chatSeq - 1);
    notifyListeners();
  }

  /// Everything after message number [after].
  void _sendChat(int after) => _tell({
    't': 'chats',
    'run': _run,
    'after': after,
    'list': [
      for (final c in _chat)
        if (c.seq > after)
          [c.seq, c.message.seat, c.message.name, c.message.text, c.n],
    ],
  });

  void _receiveChat(int seat, String id, Message m) {
    final text = m['text'], n = m['n'], seen = m['chat'];
    if (text is! String || n is! int) return;
    final key = '$id $n';
    if (_taken.contains(key)) {
      // Sent again because our answer was lost.
      if (seen is int && seen < _chatSeq) _sendChat(seen);
      return;
    }
    // A flood is slowed down: the guest repeats what was not taken.
    final now = steadyNow();
    final times = _chatTimes.putIfAbsent(id, () => [])
      ..removeWhere((t) => now.difference(t) > const Duration(seconds: 10));
    if (times.length >= 6) return;
    times.add(now);
    _taken.add(key);
    _addChat(seat, text, from: id, n: n);
  }

  // Network

  /// Says something to everybody in the room, as the host.
  void _tell(Message m) => transport!.send({'id': id, 'term': _term, ...m});

  void _sendState() {
    if (transport == null || status == SessionStatus.connecting) return;
    final engine = _engine;
    _tell({
      't': 'state',
      'v': protocolVersion,
      'run': _run,
      'rev': _revision,
      'host': seat,
      'left': ?timeLeft?.inMilliseconds,
      'seats': [for (final s in seats) s.toJson()],
      'seatOf': {
        for (var i = 0; i < 4; i++)
          if (seats[i].id != null) seats[i].id!: i,
      },
      if (engine != null) ...{
        // One message for everybody: the table once, then each guest's hand,
        // which [SecureTransport] locks for the others.
        'table': (engine.viewFor(seat).toJson())
          ..remove('hand')
          ..remove('seat'),
        'private': {
          for (var i = 0; i < 4; i++)
            if (seats[i].id != null)
              seats[i].id!: [for (final c in engine.hands[i]) c.id],
        },
      },
    });
  }

  void _heartbeat() {
    _tell({'t': 'beat', 'rev': _revision, 'run': _run});
    final now = steadyNow();
    // The phone slept or showed another app: the timer was late.
    final slept = now.difference(_lastBeat) > heartbeat * 2;
    _lastBeat = now;
    if (slept) {
      _forgiveSilence();
      if (_engine != null) _changed(); // Everybody has their full time again.
    }
    if (transport!.connected) {
      if (_lostAt != null) _online();
    } else {
      if (_lostAt == null || slept) {
        _lostAt = now;
        notifyListeners();
      }
      if (now.difference(_lostAt!) < hostOutage) return;
    }
    final here = [
      for (final r in requests)
        if (now.difference(r.lastSeen) < _patience) r,
    ];
    if (here.length < requests.length) {
      requests = here;
      notifyListeners();
    }
    var changed = false;
    for (final seat in seats) {
      if (seat.id == null || !seat.online) continue;
      if (now.difference(seat.lastSeen) > offlineAfter) {
        seat.online = false;
        changed = true;
      }
    }
    if (changed) _changed();
  }

  void _receive(Message m) {
    if (_ended || status == SessionStatus.connecting) return;
    final id = m['id'];
    if (id is! String) return;
    final index = seats.indexWhere((s) => s.id == id);

    if (m['t'] == 'state' || m['t'] == 'beat' || m['t'] == 'keep') {
      _hearHost(id, index, m);
      return;
    }
    if (m['t'] == 'moved') {
      // Its guests know it by this number, and now have to follow this phone.
      final term = m['term'];
      if (m['to'] == this.id && index >= 0 && term is int && term >= _term) {
        if (term > _term + 1000) return;
        _term = term + 1;
        _changed();
      }
      return;
    }
    // Meant for the phone that ran this game before or after.
    if (m['host'] case final String host when host != this.id) {
      if (index >= 0 && host != id) _otherHosts[host] = steadyNow();
      return;
    }
    if (m['t'] == 'join') {
      _join(id, m, index);
      return;
    }
    if (index < 0) return;
    final seat = seats[index]..lastSeen = steadyNow();
    _followed = true;
    final single = m['single'];
    if (single is bool && single != seat.autoPlay) {
      seat.autoPlay = single;
      _replan(index);
    }
    if (m['t'] == 'leave') {
      _vacate(index);
      _changed();
      return;
    }
    if (!seat.online) {
      seat.online = true;
      _changed();
    }
    if (m['t'] == 'chat') return _receiveChat(index, id, m);
    if (m['t'] == 'ping' && m['chat'] is int && m['chat'] as int < _chatSeq) {
      _sendChat(m['chat'] as int);
    }
    final value = m['value'];
    if (m['t'] == 'card' || m['t'] == 'mode') {
      // A repeated or outdated move. The guest may have missed the answer.
      if (m['at'] is int && m['at'] != view?.step) {
        if (m['rev'] != _revision) _sendState();
        return;
      }
    }
    switch (m['t']) {
      case 'ping'
          when m['rev'] != _revision || (m['run'] != null && m['run'] != _run):
        // The guest knows a later table than this phone, which was closed
        // before it could store it. This one counts.
        final run = m['run'], rev = m['rev'];
        if (run is int &&
            rev is int &&
            run < 0xFFFFFFFFFF &&
            (run > _run || run == _run && rev > _revision)) {
          _run = run + 1;
        }
        _sendState();
      case 'mode'
          when _engine != null &&
              value is int &&
              value >= 0 &&
              value < GameMode.values.length:
        _act(
          () => _engine!.chooseMode(index, GameMode.values[value]),
          by: index,
        );
      case 'card'
          when _engine != null && value is int && value >= 0 && value < 32:
        _act(
          () => m['all'] == true
              ? _engine!.takeAll(index)
              : _engine!.playCard(index, PlayingCard.fromId(value)),
          by: index,
        );
    }
  }

  /// Whether a guest has spoken to this host yet.
  bool _followed = false;

  /// Another phone says that it runs this game. That is right when this one was
  /// away and a friend went on. It is wrong when only that friend lost sight of
  /// this phone, or wants to seize the game.
  void _hearHost(String other, int index, Message m) {
    final term = m['term'];
    if (index < 0 || term is! int) return;
    final since = steadyNow().difference(_here);
    if (m['t'] == 'keep') {
      if (m['to'] != id) return;
      if (_loses(other, index, term)) {
        _yield(other, m);
      } else if (m['last'] != true) {
        _tell({'t': 'keep', 'to': other, 'last': true});
      }
      return;
    }
    if (term < _term) {
      _sendState();
      return;
    }
    final bool theirs;
    if (term == _term) {
      // Two friends went on at the same time. The lower seat keeps the game.
      theirs = _before != null && index < seat && since < takeOverAfter;
    } else {
      theirs = since < takeOverAfter * 2 || !_together;
    }
    if (theirs) {
      _yield(other, m);
    } else {
      _tell({'t': 'keep', 'to': other});
    }
  }

  /// Both phones run the game, and neither gave way by itself. Both decide this
  /// in the same way. Who is followed counts, not who says to be: nobody can
  /// speak for somebody else.
  bool _loses(String other, int index, int term) {
    final mine =
        _followed &&
        seats.any((s) => s.id != null && s.id != other && s.online);
    final heard = _otherHosts[other];
    final theirs =
        heard != null && steadyNow().difference(heard) <= offlineAfter;
    if (mine != theirs) return theirs;
    return term == _term ? index < seat : term > _term;
  }

  /// Plays on as a guest of [other].
  void _yield(String other, Message m) {
    _tell({'t': 'moved', 'to': other});
    final engine = _engine;
    if (engine == null) onSave?.call(null);
    final next = GuestSession(
      code: code!,
      name: seats[seat].name,
      id: id,
      transport: transport!,
      pace: pace,
      think: think,
      onSave: onSave,
    ).._follow(other, m['term'] as int);
    if (engine != null) {
      next._given = (
        save: _save(engine),
        lower: seat < seats.indexWhere((s) => s.id == other),
      );
    }
    _release();
    replacement = next;
    next
      .._listen()
      .._startJoining()
      .._receive(m);
    notifyListeners();
  }

  void _join(String id, Message m, int known) {
    if (m['v'] != protocolVersion) {
      _tell({'t': 'refused', 'to': id, 'why': 'version'});
      return;
    }
    if (_banned.contains(id)) {
      _tell({'t': 'refused', 'to': id, 'why': 'removed'});
      return;
    }
    if (_declined.contains(id)) {
      _tell({'t': 'refused', 'to': id, 'why': 'full', 'declined': true});
      return;
    }
    final name = cleanName('${m['name']}');
    if (known >= 0) {
      seats[known]
        ..online = true
        ..lastSeen = steadyNow()
        ..name = name
        ..autoPlay = m['single'] != false;
      _changed();
      return;
    }
    if (_mustAsk(name)) {
      _ask(id, name);
      return;
    }
    // Before the start: an open seat. After it: replace a bot.
    var free = seats.indexWhere(
      (s) => s.kind == (_engine == null ? SeatKind.open : SeatKind.bot),
    );
    if (free < 0 && _engine == null) {
      // Someone who left the lobby without a word.
      free = seats.indexWhere((s) => s.id != null && !s.online);
    }
    if (free < 0) {
      _tell({'t': 'refused', 'to': id, 'why': 'full'});
      return;
    }
    _fill(seats[free], SeatKind.human, name, id: id);
    seats[free].autoPlay = m['single'] != false;
    _changed();
  }

  /// Guests ask again every two seconds.
  static const _patience = Duration(seconds: 10);

  /// Only the players who are away.
  Iterable<Seat> get _away => seats.where((s) => s.id != null && !s.online);

  /// Somebody who lost their old phone, or reinstalled the app, is a stranger
  /// to this one. Only the host can tell whether the seat is theirs.
  bool _mustAsk(String name) =>
      _engine != null &&
      _away.isNotEmpty &&
      (seats.every((s) => s.kind != SeatKind.bot) ||
          _away.any((s) => s.name.toLowerCase() == name.toLowerCase()));

  void _ask(String id, String name) {
    final known = requests.where((r) => r.id == id).firstOrNull;
    if (known != null) {
      known
        ..name = name
        ..lastSeen = steadyNow();
    } else {
      if (requests.length >= 3) {
        _tell({'t': 'refused', 'to': id, 'why': 'full'});
        return;
      }
      requests = [...requests, JoinRequest(id, name)];
      notifyListeners();
    }
    _tell({'t': 'wait', 'to': id});
  }

  @override
  List<int> get freeSeats => [
    for (final (i, s) in seats.indexed)
      if (s.id != null && !s.online) i,
    for (final (i, s) in seats.indexed)
      if (s.kind == SeatKind.bot) i,
  ];

  @override
  void answer(JoinRequest request, int? seat) {
    if (_ended || !requests.contains(request)) return;
    // They may have come back, while the host was thinking.
    if (seat != null && !freeSeats.contains(seat)) return;
    requests = [...requests]..remove(request);
    if (seat == null) {
      _declined.add(request.id);
      _tell({
        't': 'refused',
        'to': request.id,
        'why': 'full',
        'declined': true,
      });
      notifyListeners();
      return;
    }
    _absent.remove(seats[seat]);
    _fill(seats[seat], SeatKind.human, request.name, id: request.id);
    _changed();
  }

  /// The seat stays the same object, since the host may be dragging it.
  void _fill(Seat seat, SeatKind kind, String name, {String? id}) => seat
    ..kind = kind
    ..name = name
    ..id = id
    ..online = true
    ..autoPlay = true
    ..lastSeen = steadyNow();

  @override
  Future<void> leave() async {
    if (_ended) return;
    if (transport != null) _tell({'t': 'closed'});
    onSave?.call(null);
    await _stop();
  }

  /// Ends this session, but leaves the connection to its [replacement].
  void _release() {
    _ended = true;
    _next?.cancel();
    _beat?.cancel();
    unawaited(_back?.cancel());
    unawaited(_incoming?.cancel());
  }

  Future<void> _stop() async {
    _release();
    // Without a signal this can take long, and nobody needs to wait for it.
    if (transport != null) unawaited(transport!.close());
  }

  /// Without [leave] first, the saved game stays available to resume.
  @override
  void dispose() {
    if (!_ended) unawaited(_stop());
    super.dispose();
  }
}

/// Plays in a room that runs on somebody else's phone.
class GuestSession extends _Session {
  GuestSession({
    required this.code,
    required this.name,
    required this.id,
    required this.transport,
    this.pace = const Pace(),
    this.think = backgroundBotMove,
    this.onSave,
  });

  /// For when this phone has to run the game. See [takeOver].
  final Pace pace;
  final BotMove think;
  final void Function(Map<String, dynamic>?)? onSave;

  @override
  final String code;
  final String name;
  @override
  final String id;
  @override
  final RoomTransport transport;

  @override
  int? seat;

  @override
  int? hostSeat;

  @override
  int? seatOf(String id) => id == _host ? hostSeat : _seatOf[id];

  /// The guests that the host described.
  Map<String, int> _seatOf = const {};

  /// The phone that runs the game, known since its first answer. Nobody else
  /// can speak for it, except a friend who takes over.
  String? _host;
  int _term = 0;

  /// The host itself named the one that follows it.
  String? _successor;

  /// When this phone began to follow [_host] after another one.
  DateTime? _followedAt;

  @override
  bool hostLeft = false;

  final _chat = <ChatMessage>[];
  final _unsent = <({int n, String text})>[];
  int _chatSeq = 0;
  int _chatRun = 0;
  int _lastChat = clock.now().millisecondsSinceEpoch;
  Timer? _resendChat;

  @override
  List<ChatMessage> get chat => [
    ..._chat,
    for (final m in _unsent)
      ChatMessage(seat ?? 0, cleanName(name), m.text, mine: true, sent: false),
  ];

  int _revision = -1;
  int _run = 0;
  DateTime _lastHeard = steadyNow();
  Timer? _beat;
  Timer? _joining;
  Timer? _resend;
  StreamSubscription<Message>? _incoming;
  StreamSubscription<void>? _back;

  /// The table as the host last described it, without the moves in [_moves].
  GameView? _confirmed;

  /// Own moves that the host has not confirmed yet. They are already shown.
  final _moves = <({int at, String type, int value, bool all})>[];
  bool _ended = false;
  bool _waiting = false;

  @override
  bool get isHost => false;

  @override
  set autoPlay(bool value) {
    if (value == _autoPlay) return;
    _autoPlay = value;
    if (!_ended && _revision >= 0) _ping();
  }

  @override
  bool get waitingForHost => _waiting;

  @override
  bool get reconnecting => _waiting && !transport.connected;

  @override
  Duration? get timeLeft => _waiting ? null : super.timeLeft;

  @override
  bool get canTakeOver =>
      !_ended &&
      _waiting &&
      seat != null &&
      transport.connected &&
      (hostLeft || steadyNow().difference(_lastHeard) >= takeOverAfter);

  @override
  void takeOver() {
    final mine = seat, theirs = hostSeat, host = _host;
    if (!canTakeOver || mine == null || theirs == null || host == null) return;
    final ids = {
      for (final MapEntry(:key, :value) in _seatOf.entries) value: key,
    };
    final next = HostSession._continuing(
      from: this,
      seats: [
        for (final (i, s) in seats.indexed)
          if (i == mine)
            Seat(SeatKind.human, s.name)
          else if (i != theirs)
            Seat(
              s.kind,
              s.name,
              id: ids[i],
              online: s.online,
              level: s.level,
              autoPlay: s.autoPlay,
            )
          else if (!hostLeft)
            Seat(SeatKind.human, s.name, id: host, online: false)
          else if (_confirmed == null)
            Seat(SeatKind.open, '')
          else
            Seat(SeatKind.bot, pickBotName([for (final s in seats) s.name])),
      ],
    );
    _release();
    replacement = next;
    notifyListeners();
  }

  /// The game this phone gave to the host, until that one surely has it, and
  /// whether this phone has the lower seat. The save of the app stays as long.
  ({Map<String, dynamic> save, bool lower})? _given;

  /// Longer than any message is on its way.
  static const _sure = Duration(seconds: 10);

  void _forgetGiven() {
    if (_given == null) return;
    _given = null;
    onSave?.call(null);
  }

  /// Two hosts gave way to each other at the same moment, so nobody runs the
  /// game. The lower seat takes it back. The other one hears that by itself.
  bool _takeBack(Message m) {
    final given = _given;
    if (given == null || m['id'] != _host || m['host'] != id) return false;
    if (!given.lower) return false;
    final next = HostSession._again(this, given.save);
    _release();
    replacement = next;
    notifyListeners();
    return true;
  }

  /// From now on [host] runs the game.
  void _follow(String host, int term) {
    _host = host;
    _term = term;
    _successor = null;
    _followedAt = steadyNow();
    _run = 0;
    _revision = -1;
    _chatRun = _chatSeq = 0;
    _moves.clear();
    hostLeft = false;
  }

  void _listen() {
    _incoming ??= transport.messages.listen(_receive);
    _back ??= transport.reconnected.listen((_) {
      if (_ended || _revision < 0) return;
      _ping();
      _sendMoves();
      _sendUnsent();
    });
  }

  Future<void> connect() async {
    status = SessionStatus.connecting;
    notifyListeners();
    _listen();
    try {
      await transport.open(code);
    } catch (_) {
      if (_ended) return;
      status = SessionStatus.noConnection;
      notifyListeners();
      return;
    }
    if (_ended) return;
    _startJoining();
  }

  @override
  void retry() {
    if (!_ended && status == SessionStatus.noConnection) unawaited(connect());
  }

  /// Attempts to join without an answer.
  int _tries = 0;

  void _startJoining() {
    _tries = 0;
    _join();
    _joining = Timer.periodic(const Duration(seconds: 2), (_) {
      if (++_tries >= 10) {
        // In case the host heard us but its answers were lost.
        _tell({'t': 'leave'});
        _finish(SessionStatus.roomNotFound);
      } else {
        _join();
      }
    });
  }

  /// Says something to the host, and to nobody who claims to be it.
  void _tell(Message m) => transport.send({'id': id, 'host': ?_host, ...m});

  void _join() => _tell({
    't': 'join',
    'v': protocolVersion,
    'name': name,
    'single': autoPlay,
  });

  /// Whether [m] comes from the host. The first one that answers is the host,
  /// and stays it until it is gone and somebody at the table takes over.
  bool _fromHost(Message m) {
    final from = m['id'], term = m['term'];
    if (from is! String) return false;
    final host = _host;
    if (host == null || from == host) return true;
    if (m['t'] != 'state' && m['t'] != 'beat') return false;
    if (term is! int || term < _term) return false;
    final theirSeat = _seatOf[from];
    if (theirSeat == null) return false;
    final followed = _followedAt;
    final follows = from == _successor
        ? true
        : term > _term
        ? _waiting
        // Two friends took over at the same time. The lower seat counts.
        : followed != null &&
              steadyNow().difference(followed) < takeOverAfter &&
              theirSeat < (hostSeat ?? 0);
    if (follows) _follow(from, term);
    return follows;
  }

  void _receive(Message m) {
    if (_ended) return;
    try {
      if (_takeBack(m)) return;
      // What a guest says is not for guests.
      if (m['host'] is String) return;
      if (_fromHost(m)) _read(m);
    } on TypeError {
      return; // Not a message of this app.
    } on RangeError {
      return;
    } on FormatException {
      return;
    }
  }

  void _read(Message m) {
    switch (m['t']) {
      case 'state':
        _readState(m);
      case 'beat' when _host != null:
        _heard();
        if (m['rev'] != _revision || (m['run'] ?? 0) != _run) _ping();
      case 'moved' when _host != null && m['to'] is String:
        _successor = m['to'] as String;
      case 'chats' when _revision >= 0:
        _heard();
        _readChat(m);
      case 'wait' when m['to'] == id && _revision < 0:
        _tries = 0;
        if (status != SessionStatus.asking) {
          status = SessionStatus.asking;
          notifyListeners();
        }
      case 'refused' when m['to'] == id:
        _finish(switch (m['why']) {
          // Version 0.8.0 only knows that the room is full.
          'full' when m['declined'] == true => SessionStatus.declined,
          'full' => SessionStatus.roomFull,
          'removed' => SessionStatus.removed,
          _ => SessionStatus.wrongVersion,
        });
      case 'closed' when _revision >= 0:
        // In the middle of a game the others may want to go on.
        if (view == null || view!.phase == Phase.gameDone) {
          _finish(SessionStatus.hostGone);
        } else {
          hostLeft = _waiting = true;
          notifyListeners();
        }
    }
  }

  void _heard() {
    _lastHeard = steadyNow();
    if (_followedAt case final since?
        when _given != null && _lastHeard.difference(since) > _sure) {
      _forgetGiven();
    }
    if (_waiting && !hostLeft) {
      _waiting = false;
      notifyListeners();
    }
  }

  void _readState(Message m) {
    final run = m['run'] as int? ?? 0;
    final revision = m['rev'] as int;
    final seatOf = (m['seatOf'] as Map).cast<String, int>();
    final mine = seatOf[id];
    if (mine == null) {
      // Before the first answer: the host has not seen our join yet. Later:
      // our seat is gone, so ask for one again.
      if (_revision >= 0) {
        _heard();
        _join();
      }
      return;
    }
    // On a slow connection an old message can arrive after a newer one.
    if (run < _run || run == _run && revision < _revision) return;
    // Everything is read before anything is changed.
    final chairs = [
      for (final s in m['seats'] as List)
        Seat.fromJson((s as Map).cast<String, dynamic>()),
    ];
    final table = m['table'], left = m['left'] as int?;
    final confirmed = table is Map
        ? GameView.fromJson({
            ...table.cast<String, dynamic>(),
            'seat': mine,
            'hand': (m['private'] as Map)[id],
          })
        : null;
    final theirs = m['host'] as int;
    if (chairs.length != 4 ||
        mine < 0 ||
        mine > 3 ||
        theirs < 0 ||
        theirs > 3) {
      return;
    }
    _host ??= m['id'] as String;
    _term = m['term'] as int;
    _seatOf = seatOf;
    hostSeat = theirs;
    _heard();
    _joining?.cancel();
    final first = _beat == null;
    _beat ??= Timer.periodic(heartbeat, (_) {
      _ping();
      final silent = steadyNow().difference(_lastHeard);
      // The second time to offer [takeOver].
      if (silent > offlineAfter) {
        _waiting = true;
        notifyListeners();
      }
    });
    _run = run;
    _revision = revision;
    seat = mine;
    seats = chairs;
    // The host may have let this player in without knowing it.
    if (first && chairs[mine].autoPlay != autoPlay) _ping();
    _deadline = left == null
        ? null
        : steadyNow().add(Duration(milliseconds: left));
    _confirmed = confirmed;
    if (confirmed != null) {
      _showMoves();
      status = SessionStatus.playing;
    } else {
      // Before the first game, or after one when the host wants another.
      _moves.clear();
      _resend?.cancel();
      _resend = null;
      view = null;
      status = SessionStatus.lobby;
    }
    notifyListeners();
  }

  @override
  void say(String text) {
    final clean = cleanChat(text);
    if (_ended || _revision < 0 || clean.isEmpty || _unsent.length >= 20) {
      return;
    }
    // Unique even after a restart of the app.
    final now = clock.now().millisecondsSinceEpoch;
    _lastChat = now > _lastChat ? now : _lastChat + 1;
    _unsent.add((n: _lastChat, text: clean));
    _sendUnsent(only: _lastChat);
    _resendChat ??= Timer.periodic(resendAfter, (_) => _sendUnsent());
    notifyListeners();
  }

  void _sendUnsent({int? only}) {
    for (final m in _unsent) {
      if (only != null && m.n != only) continue;
      _tell({'t': 'chat', 'n': m.n, 'text': m.text, 'chat': _chatSeq});
    }
  }

  void _readChat(Message m) {
    final run = m['run'] as int;
    final after = m['after'] as int;
    if (run < _chatRun) return;
    if (run > _chatRun) {
      // The host started again and counts from 1.
      _chatRun = run;
      _chatSeq = 0;
    }
    if (after > _chatSeq) {
      _ping(); // One in between was lost, so ask for all of them.
      return;
    }
    for (final entry in m['list'] as List) {
      final [seq as int, from as int, who as String, text as String, n] =
          entry as List;
      if (seq <= _chatSeq) continue;
      _chatSeq = seq;
      _chat.add(ChatMessage(from, who, text, mine: from == seat));
      if (_chat.length > _chatKept) _chat.removeAt(0);
      if (from == seat) _unsent.removeWhere((u) => u.n == n);
    }
    if (_unsent.isEmpty) {
      _resendChat?.cancel();
      _resendChat = null;
    }
    notifyListeners();
  }

  void _ping() => _tell({
    't': 'ping',
    'chat': _chatRun == _run || _chatRun == 0 ? _chatSeq : 0,
    'rev': _revision,
    'single': autoPlay,
    if (_run != 0) 'run': _run,
  });

  /// Adds the unconfirmed moves to what the host said, and forgets those that
  /// it has dealt with or that no longer apply.
  void _showMoves() {
    var shown = _confirmed!;
    final kept = <({int at, String type, int value, bool all})>[];
    for (final move in _moves) {
      if (move.at != shown.step) continue;
      if (move.type == 'mode') {
        final mode = GameMode.values[move.value];
        if (!shown.myChoice || !shown.modesLeft(shown.seat).contains(mode)) {
          continue;
        }
        shown = shown.afterMode(mode);
      } else {
        final card = PlayingCard.fromId(move.value);
        if (!shown.playable.contains(card)) continue;
        shown = shown.afterCard(card);
      }
      kept.add(move);
    }
    _moves
      ..clear()
      ..addAll(kept);
    view = shown;
    if (_moves.isEmpty) {
      _resend?.cancel();
      _resend = null;
    }
  }

  void _sendMoves() {
    for (final move in _moves) {
      _tell({
        't': move.type,
        'value': move.value,
        if (move.all) 'all': true,
        'at': move.at,
        'rev': _revision,
      });
    }
  }

  void _move(String type, int value, {bool all = false}) {
    final before = view;
    if (_ended || before == null) return;
    _moves.add((at: before.step, type: type, value: value, all: all));
    _showMoves();
    if (identical(view, before) || view!.step == before.step) return;
    _sendMoves();
    _resend ??= Timer.periodic(resendAfter, (_) => _sendMoves());
    notifyListeners();
  }

  @override
  void chooseMode(GameMode mode) => _move('mode', mode.index);

  @override
  void playCard(PlayingCard card) => _move('card', card.id);

  /// Goes out as a card with a note, so that a host with an older version of
  /// the app still plays the card.
  @override
  void takeAll() {
    final view = this.view;
    if (view == null || !view.myTurn) return;
    _move('card', view.playable.first.id, all: true);
  }

  /// Only the host moves on to the next round.
  @override
  void nextRound() {}

  @override
  void playAgain() {}

  void _finish(SessionStatus reason) {
    status = reason;
    unawaited(_stop());
    notifyListeners();
  }

  @override
  Future<void> leave() async {
    if (_ended) return;
    _tell({'t': 'leave'});
    _forgetGiven();
    await _stop();
  }

  /// Ends this session, but leaves the connection to its [replacement].
  void _release() {
    _ended = true;
    _beat?.cancel();
    _joining?.cancel();
    _resend?.cancel();
    _resendChat?.cancel();
    unawaited(_back?.cancel());
    unawaited(_incoming?.cancel());
  }

  Future<void> _stop() async {
    _release();
    // Without a signal this can take long, and nobody needs to wait for it.
    unawaited(transport.close());
  }

  @override
  void dispose() {
    if (!_ended) unawaited(_stop());
    super.dispose();
  }
}

/// Follows a game from one phone to another. The screens see one session,
/// whether this phone runs the game, is a guest, or changes from one to the
/// other in the middle.
class Room extends GameSession {
  Room(this._now) {
    _now.addListener(_changed);
  }

  GameSession _now;

  /// The one that is running.
  GameSession get current => _now;

  void _changed() {
    while (_now.replacement != null) {
      final old = _now..removeListener(_changed);
      _now = old.replacement!
        ..autoPlay = old.autoPlay
        ..addListener(_changed);
      // It is just telling its listeners, so not at once.
      scheduleMicrotask(old.dispose);
    }
    notifyListeners();
  }

  @override
  SessionStatus get status => _now.status;
  @override
  List<Seat> get seats => _now.seats;
  @override
  GameView? get view => _now.view;
  @override
  List<ChatMessage> get chat => _now.chat;
  @override
  int? get seat => _now.seat;
  @override
  int? get hostSeat => _now.hostSeat;
  @override
  int? seatOf(String id) => _now.seatOf(id);
  @override
  RoomTransport? get transport => _now.transport;
  @override
  String? get code => _now.code;
  @override
  bool get isHost => _now.isHost;
  @override
  String get id => _now.id;
  @override
  bool get waitingForHost => _now.waitingForHost;
  @override
  bool get reconnecting => _now.reconnecting;
  @override
  bool get hostLeft => _now.hostLeft;
  @override
  bool get canTakeOver => _now.canTakeOver;
  @override
  Duration? get timeLeft => _now.timeLeft;
  @override
  void say(String text) => _now.say(text);
  @override
  void takeOver() => _now.takeOver();
  @override
  bool get autoPlay => _now.autoPlay;
  @override
  set autoPlay(bool value) => _now.autoPlay = value;
  @override
  void chooseMode(GameMode mode) => _now.chooseMode(mode);
  @override
  void playCard(PlayingCard card) => _now.playCard(card);
  @override
  void takeAll() => _now.takeAll();
  @override
  void nextRound() => _now.nextRound();
  @override
  void playAgain() => _now.playAgain();
  @override
  void start() => _now.start();
  @override
  void moveSeat(int from, int to) => _now.moveSeat(from, to);
  @override
  void setLevel(int seat, BotLevel level) => _now.setLevel(seat, level);
  @override
  void remove(int seat) => _now.remove(seat);
  @override
  List<JoinRequest> get requests => _now.requests;
  @override
  List<int> get freeSeats => _now.freeSeats;
  @override
  void answer(JoinRequest request, int? seat) => _now.answer(request, seat);
  @override
  void retry() => _now.retry();
  @override
  bool get canPlayAlone => _now.canPlayAlone;
  @override
  void playAlone() => _now.playAlone();
  @override
  Future<void> leave() => _now.leave();

  @override
  void dispose() {
    _now
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }
}

/// Goes nowhere. For reading a stored game without playing it.
class _NoTransport implements RoomTransport {
  const _NoTransport();
  @override
  Stream<Message> get messages => const Stream.empty();
  @override
  bool get connected => false;
  @override
  Stream<void> get reconnected => const Stream.empty();
  @override
  Future<void> open(String code) async {}
  @override
  void send(Message message) {}
  @override
  Future<void> close() async {}
}

/// Letters and digits that cannot be mistaken for one another.
const _codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

String randomCode([int length = 5]) {
  final random = Random.secure();
  return [
    for (var i = 0; i < length; i++)
      _codeAlphabet[random.nextInt(_codeAlphabet.length)],
  ].join();
}

String cleanName(String raw) {
  final name = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (name.isEmpty) return 'Player';
  return name.characters.take(14).toString();
}
