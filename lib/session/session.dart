import 'dart:async';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

import '../game/bot.dart';
import '../game/cards.dart';
import '../game/engine.dart';
import 'transport.dart';

/// Increase when the messages change, so mismatched app versions say so.
const protocolVersion = 1;

const heartbeat = Duration(seconds: 8);
const offlineAfter = Duration(seconds: 20);

/// A move that got no answer is sent again.
const resendAfter = Duration(seconds: 2);

/// How long the host, when its own connection is lost, keeps the seats of the
/// guests free before bots play for them.
const hostOutage = Duration(seconds: 60);

enum SeatKind { open, human, bot }

class Seat {
  Seat(this.kind, this.name, {this.id, this.online = true});

  factory Seat.fromJson(Map<String, dynamic> json) => Seat(
    SeatKind.values[json['kind'] as int],
    json['name'] as String,
    id: json['id'] as String?,
    online: json['online'] as bool,
  );

  SeatKind kind;
  String name;

  /// Private id of a guest's device. Null for the host, bots and open seats.
  String? id;
  bool online;
  DateTime lastSeen = clock.now();

  /// A bot plays this seat, for good or until the person reconnects.
  bool get automatic => kind == SeatKind.bot || !online;

  Map<String, dynamic> toJson({bool withId = false}) => {
    'kind': kind.index,
    'name': name,
    'online': online,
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
  closed,
}

/// What the screens talk to, whether the game runs here or on another phone.
abstract class GameSession extends ChangeNotifier {
  SessionStatus status = SessionStatus.connecting;
  List<Seat> seats = [];
  GameView? view;

  String? get code;
  bool get isHost;

  /// True while the host cannot be heard. The game continues when it returns.
  bool get waitingForHost => false;

  /// True while this phone has no connection of its own.
  bool get reconnecting => false;

  void chooseMode(GameMode mode);
  void playCard(PlayingCard card);
  void nextRound();

  /// Leaves for good. The seat goes to a bot, or the room closes for the host.
  Future<void> leave();
}

typedef BotMove = Future<int> Function(GameView view);

/// Runs the bot away from the UI thread so animations stay smooth.
Future<int> backgroundBotMove(GameView view) => compute(botMove, view);

/// A card id while playing, a mode index while choosing.
int botMove(GameView view) => view.phase == Phase.choosing
    ? Bot().chooseMode(view).index
    : Bot().chooseCard(view).id;

class Pace {
  const Pace({
    this.choose = const Duration(milliseconds: 1400),
    this.play = const Duration(milliseconds: 750),
    this.showTrick = const Duration(milliseconds: 1300),
  });

  static const instant = Pace(
    choose: Duration.zero,
    play: Duration.zero,
    showTrick: Duration.zero,
  );

  final Duration choose, play, showTrick;
}

const botNames = ['Aziza', 'Hedi', 'Mongi', 'Zohra'];

/// Runs the game on this phone, alone with bots or for an online room.
class HostSession extends GameSession {
  HostSession._({
    required this.code,
    required this.transport,
    required this.pace,
    required this.think,
    required this.onSave,
  });

  /// This phone against three bots.
  factory HostSession.offline({
    required String name,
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
    s.seats = [
      Seat(SeatKind.human, name),
      for (var i = 0; i < 3; i++) Seat(SeatKind.bot, botNames[i]),
    ];
    s._engine = GameEngine(random: random);
    s.status = SessionStatus.playing;
    s._changed();
    return s;
  }

  /// Opens a room and waits in the lobby. Call [connect] next.
  factory HostSession.online({
    required String name,
    required String code,
    required RoomTransport transport,
    Pace pace = const Pace(),
    BotMove think = backgroundBotMove,
    void Function(Map<String, dynamic>?)? onSave,
  }) {
    final s = HostSession._(
      code: code,
      transport: transport,
      pace: pace,
      think: think,
      onSave: onSave,
    );
    s.seats = [
      Seat(SeatKind.human, name),
      for (var i = 0; i < 3; i++) Seat(SeatKind.open, ''),
    ];
    return s;
  }

  /// Continues a game stored by [onSave].
  factory HostSession.resume(
    Map<String, dynamic> saved, {
    RoomTransport? transport,
    Pace pace = const Pace(),
    BotMove think = backgroundBotMove,
    void Function(Map<String, dynamic>?)? onSave,
  }) {
    final s = HostSession._(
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
    // Guests are away until they answer again.
    for (final seat in s.seats) {
      if (seat.id != null) seat.online = false;
    }
    s._revision = (saved['revision'] as int) + 1;
    s._engine = GameEngine.fromJson(
      (saved['engine'] as Map).cast<String, dynamic>(),
    );
    if (transport == null) {
      s.status = SessionStatus.playing;
      s._changed();
    }
    return s;
  }

  static const mySeat = 0;

  @override
  final String? code;
  final RoomTransport? transport;
  final Pace pace;
  final BotMove think;
  final void Function(Map<String, dynamic>?)? onSave;

  GameEngine? _engine;
  int _revision = 0;
  Timer? _next;
  Timer? _beat;
  StreamSubscription<Message>? _incoming;
  StreamSubscription<void>? _back;
  bool _ended = false;
  DateTime _lastBeat = clock.now();
  DateTime? _lostAt;

  /// Lets guests tell this run of the app from an earlier one, whose revision
  /// numbers may overlap.
  final int _run = clock.now().millisecondsSinceEpoch;

  @override
  bool get isHost => true;

  @override
  bool get reconnecting => _lostAt != null;

  Future<void> connect() async {
    status = SessionStatus.connecting;
    notifyListeners();
    _incoming ??= transport!.messages.listen(_receive);
    _back ??= transport!.reconnected.listen((_) => _online());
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
    _lastBeat = clock.now();
    _beat = Timer.periodic(heartbeat, (_) => _heartbeat());
    _changed();
  }

  void _online() {
    if (_ended || status == SessionStatus.connecting) return;
    _lostAt = null;
    _forgiveSilence();
    _sendState();
    notifyListeners();
  }

  /// Nobody could be heard, which says nothing about the guests.
  void _forgiveSilence() {
    for (final seat in seats) {
      seat.lastSeen = clock.now();
    }
  }

  /// Bots take every seat nobody joined.
  void start() {
    if (status != SessionStatus.lobby) return;
    for (var i = 1; i < 4; i++) {
      if (seats[i].kind == SeatKind.open) seats[i] = _botSeat(i);
    }
    _engine = GameEngine();
    status = SessionStatus.playing;
    _changed();
  }

  Seat _botSeat(int seat) => Seat(SeatKind.bot, botNames[seat - 1]);

  @override
  void chooseMode(GameMode mode) =>
      _act(() => _engine!.chooseMode(mySeat, mode));

  @override
  void playCard(PlayingCard card) =>
      _act(() => _engine!.playCard(mySeat, card));

  @override
  void nextRound() => _act(() => _engine!.nextRound());

  void _act(void Function() move) {
    if (_ended || _engine == null) return;
    try {
      move();
    } on IllegalMove {
      return; // A double tap or a late message. The state is unchanged.
    }
    _changed();
  }

  /// Everything that follows a change: tell people, save, plan what is next.
  void _changed() {
    if (_ended) return;
    _revision++;
    final engine = _engine;
    if (engine != null) {
      view = engine.viewFor(mySeat);
      onSave?.call(
        engine.phase == Phase.gameDone
            ? null
            : {
                'code': code,
                'revision': _revision,
                'seats': [for (final s in seats) s.toJson(withId: true)],
                'engine': engine.toJson(),
              },
      );
      _plan(engine);
    }
    _sendState();
    notifyListeners();
  }

  void _plan(GameEngine engine) {
    _next?.cancel();
    final planned = _revision;
    void after(Duration delay, void Function() run) {
      _next = Timer(delay, () {
        if (!_ended && planned == _revision) run();
      });
    }

    switch (engine.phase) {
      case Phase.choosing when seats[engine.chooser].automatic:
        after(pace.choose, () => _botTurn(engine, engine.chooser));
      case Phase.playing when seats[engine.turn].automatic:
        after(pace.play, () => _botTurn(engine, engine.turn));
      case Phase.trickDone:
        after(pace.showTrick, () => _act(engine.collectTrick));
      default:
        break;
    }
  }

  Future<void> _botTurn(GameEngine engine, int seat) async {
    final planned = _revision;
    final move = await think(engine.viewFor(seat));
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

  // Network

  void _sendState() {
    if (transport == null || status == SessionStatus.connecting) return;
    final engine = _engine;
    transport!.send({
      't': 'state',
      'v': protocolVersion,
      'run': _run,
      'rev': _revision,
      'seats': [for (final s in seats) s.toJson()],
      'seatOf': {
        for (var i = 0; i < 4; i++)
          if (seats[i].id != null) seats[i].id!: i,
      },
      if (engine != null) ...{
        // One message for everybody: the table once, then each guest's hand.
        'table': (engine.viewFor(mySeat).toJson())
          ..remove('hand')
          ..remove('seat'),
        'hands': {
          for (var i = 0; i < 4; i++)
            if (seats[i].id != null)
              seats[i].id!: [for (final c in engine.hands[i]) c.id],
        },
      },
    });
  }

  void _heartbeat() {
    transport!.send({'t': 'beat', 'rev': _revision, 'run': _run});
    final now = clock.now();
    // The phone slept or showed another app: the timer was late.
    final slept = now.difference(_lastBeat) > heartbeat * 2;
    _lastBeat = now;
    if (slept) _forgiveSilence();
    if (transport!.connected) {
      if (_lostAt != null) _online();
    } else {
      if (_lostAt == null || slept) {
        _lostAt = now;
        notifyListeners();
      }
      if (now.difference(_lostAt!) < hostOutage) return;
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

    if (m['t'] == 'join') {
      _join(id, m, index);
      return;
    }
    if (index < 0) return;
    final seat = seats[index]..lastSeen = clock.now();
    if (m['t'] == 'leave') {
      seats[index] = _engine == null
          ? Seat(SeatKind.open, '')
          : _botSeat(index);
      _changed();
      return;
    }
    if (!seat.online) {
      seat.online = true;
      _changed();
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
        _sendState();
      case 'mode'
          when _engine != null &&
              value is int &&
              value >= 0 &&
              value < GameMode.values.length:
        _act(() => _engine!.chooseMode(index, GameMode.values[value]));
      case 'card'
          when _engine != null && value is int && value >= 0 && value < 32:
        _act(() => _engine!.playCard(index, PlayingCard.fromId(value)));
    }
  }

  void _join(String id, Message m, int known) {
    if (m['v'] != protocolVersion) {
      transport!.send({'t': 'refused', 'to': id, 'why': 'version'});
      return;
    }
    final name = cleanName('${m['name']}');
    if (known >= 0) {
      seats[known]
        ..online = true
        ..lastSeen = clock.now()
        ..name = name;
      _changed();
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
      transport!.send({'t': 'refused', 'to': id, 'why': 'full'});
      return;
    }
    seats[free] = Seat(SeatKind.human, name, id: id);
    _changed();
  }

  @override
  Future<void> leave() async {
    if (_ended) return;
    transport?.send({'t': 'closed'});
    onSave?.call(null);
    await _stop();
  }

  Future<void> _stop() async {
    _ended = true;
    _next?.cancel();
    _beat?.cancel();
    unawaited(_back?.cancel());
    // Without a signal this can take long, and nobody needs to wait for it.
    if (transport != null) unawaited(transport!.close());
    unawaited(_incoming?.cancel());
  }

  /// Without [leave] first, the saved game stays available to resume.
  @override
  void dispose() {
    if (!_ended) unawaited(_stop());
    super.dispose();
  }
}

/// Plays in a room that runs on somebody else's phone.
class GuestSession extends GameSession {
  GuestSession({
    required this.code,
    required this.name,
    required this.id,
    required this.transport,
  });

  @override
  final String code;
  final String name;
  final String id;
  final RoomTransport transport;

  int _revision = -1;
  int _run = 0;
  DateTime _lastHeard = clock.now();
  Timer? _beat;
  Timer? _joining;
  Timer? _resend;
  StreamSubscription<Message>? _incoming;
  StreamSubscription<void>? _back;

  /// The table as the host last described it, without the moves in [_moves].
  GameView? _confirmed;

  /// Own moves that the host has not confirmed yet. They are already shown.
  final _moves = <({int at, String type, int value})>[];
  bool _ended = false;
  bool _waiting = false;

  @override
  bool get isHost => false;

  @override
  bool get waitingForHost => _waiting;

  @override
  bool get reconnecting => _waiting && !transport.connected;

  Future<void> connect() async {
    status = SessionStatus.connecting;
    notifyListeners();
    _incoming ??= transport.messages.listen(_receive);
    _back ??= transport.reconnected.listen((_) {
      if (_ended || _revision < 0) return;
      _ping();
      _sendMoves();
    });
    try {
      await transport.open(code);
    } catch (_) {
      if (!_ended) _finish(SessionStatus.noConnection);
      return;
    }
    if (_ended) return;
    var tries = 0;
    _join();
    _joining = Timer.periodic(const Duration(seconds: 2), (_) {
      if (++tries >= 10) {
        // In case the host heard us but its answers were lost.
        transport.send({'t': 'leave', 'id': id});
        _finish(SessionStatus.roomNotFound);
      } else {
        _join();
      }
    });
  }

  void _join() => transport.send({
    't': 'join',
    'v': protocolVersion,
    'id': id,
    'name': name,
  });

  void _receive(Message m) {
    if (_ended) return;
    switch (m['t']) {
      case 'state':
        _heard();
        _readState(m);
      case 'beat':
        _heard();
        if (m['rev'] != _revision || (m['run'] ?? 0) != _run) _ping();
      case 'refused' when m['to'] == id:
        _finish(
          m['why'] == 'full'
              ? SessionStatus.roomFull
              : SessionStatus.wrongVersion,
        );
      case 'closed' when _revision >= 0:
        _finish(SessionStatus.hostGone);
    }
  }

  void _heard() {
    _lastHeard = clock.now();
    if (_waiting) {
      _waiting = false;
      notifyListeners();
    }
  }

  void _readState(Message m) {
    final run = m['run'] as int? ?? 0;
    final revision = m['rev'] as int;
    // On a slow connection an old message can arrive after a newer one.
    if (run < _run || run == _run && revision < _revision) return;
    final mine = (m['seatOf'] as Map)[id];
    if (mine is! int) {
      // Before the first answer: the host has not seen our join yet. Later:
      // our seat is gone, so ask for one again.
      if (_revision >= 0) _join();
      return;
    }
    _joining?.cancel();
    _beat ??= Timer.periodic(heartbeat, (_) {
      _ping();
      if (!_waiting && clock.now().difference(_lastHeard) > offlineAfter) {
        _waiting = true;
        notifyListeners();
      }
    });
    _run = run;
    _revision = revision;
    seats = [
      for (final s in m['seats'] as List)
        Seat.fromJson((s as Map).cast<String, dynamic>()),
    ];
    final table = m['table'];
    if (table is Map) {
      _confirmed = GameView.fromJson({
        ...table.cast<String, dynamic>(),
        'seat': mine,
        'hand': (m['hands'] as Map)[id],
      });
      _showMoves();
      status = SessionStatus.playing;
    } else {
      status = SessionStatus.lobby;
    }
    notifyListeners();
  }

  void _ping() => transport.send({
    't': 'ping',
    'id': id,
    'rev': _revision,
    if (_run != 0) 'run': _run,
  });

  /// Adds the unconfirmed moves to what the host said, and forgets those that
  /// it has dealt with or that no longer apply.
  void _showMoves() {
    var shown = _confirmed!;
    final kept = <({int at, String type, int value})>[];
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
      transport.send({
        't': move.type,
        'id': id,
        'value': move.value,
        'at': move.at,
        'rev': _revision,
      });
    }
  }

  void _move(String type, int value) {
    final before = view;
    if (_ended || before == null) return;
    _moves.add((at: before.step, type: type, value: value));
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

  /// Only the host moves on to the next round.
  @override
  void nextRound() {}

  void _finish(SessionStatus reason) {
    status = reason;
    unawaited(_stop());
    notifyListeners();
  }

  @override
  Future<void> leave() async {
    if (_ended) return;
    transport.send({'t': 'leave', 'id': id});
    await _stop();
  }

  Future<void> _stop() async {
    _ended = true;
    _beat?.cancel();
    _joining?.cancel();
    _resend?.cancel();
    unawaited(_back?.cancel());
    // Without a signal this can take long, and nobody needs to wait for it.
    unawaited(transport.close());
    unawaited(_incoming?.cancel());
  }

  @override
  void dispose() {
    if (!_ended) unawaited(_stop());
    super.dispose();
  }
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
