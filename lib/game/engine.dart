import 'dart:math';

import 'cards.dart';

enum Phase { choosing, playing, trickDone, roundDone, gameDone }

class RoundResult {
  const RoundResult(this.chooser, this.mode, this.points);

  factory RoundResult.fromJson(Map<String, dynamic> json) => RoundResult(
    json['chooser'] as int,
    GameMode.values[json['mode'] as int],
    (json['points'] as List).cast<int>(),
  );

  final int chooser;
  final GameMode mode;
  final List<int> points;

  Map<String, dynamic> toJson() => {
    'chooser': chooser,
    'mode': mode.index,
    'points': points,
  };
}

class IllegalMove implements Exception {
  const IllegalMove(this.message);
  final String message;
  @override
  String toString() => 'IllegalMove: $message';
}

/// The whole game with every hand visible. Only the device that runs the game
/// holds one of these. Players and bots get a [GameView] instead.
class GameEngine {
  GameEngine({Random? random}) : _random = random ?? Random.secure() {
    _deal();
    chooser = hands.indexWhere((h) => h.contains(PlayingCard.sevenOfHearts));
    turn = chooser;
  }

  GameEngine.fromJson(Map<String, dynamic> json, {Random? random})
    : _random = random ?? Random.secure(),
      hands = _cardLists(json['hands']),
      eaten = _cardLists(json['eaten']),
      phase = Phase.values[json['phase'] as int],
      chooser = json['chooser'] as int,
      turn = json['turn'] as int,
      mode = json['mode'] == null ? null : GameMode.values[json['mode'] as int],
      trick = _played(json['trick']),
      pastTricks = [for (final t in json['past'] as List) _played(t)],
      roundPoints = (json['roundPoints'] as List).cast<int>().toList(),
      history = [
        for (final r in json['history'] as List)
          RoundResult.fromJson((r as Map).cast<String, dynamic>()),
      ];

  /// Goes on from what a player saw, when the phone that ran the game is gone.
  /// Nobody knows every hand then, so a round that was not over is dealt again.
  GameEngine.continuing(GameView view, {Random? random})
    : _random = random ?? Random.secure() {
    _deal();
    history = List.of(view.history);
    chooser = view.chooser;
    turn = chooser;
    if (view.phase == Phase.roundDone || view.phase == Phase.gameDone) {
      phase = view.phase;
      mode = view.mode;
      roundPoints = List.of(view.roundPoints);
      // Nobody holds a card until the next round. Who ate which no longer
      // matters.
      eaten[chooser] = PlayingCard.deck();
      hands = [for (var s = 0; s < 4; s++) <PlayingCard>[]];
    }
  }

  static const totalRounds = 20;

  /// Whether this can be a real game. A stored one may be damaged, or come from
  /// a version of the app that wrote it in another way.
  bool get isSound {
    bool seat(int s) => s >= 0 && s < 4;
    final done = phase == Phase.roundDone;
    final cards = [
      for (final h in hands) ...h,
      for (final e in eaten) ...e,
      for (final p in trick) p.card,
    ];
    return hands.length == 4 &&
        eaten.length == 4 &&
        seat(chooser) &&
        seat(turn) &&
        cards.length == 32 &&
        cards.toSet().length == 32 &&
        roundPoints.length == 4 &&
        trick.every((p) => seat(p.seat)) &&
        pastTricks.length <= 8 &&
        pastTricks.every(
          (t) => t.length == 4 && t.every((p) => seat(p.seat)),
        ) &&
        history.length < totalRounds &&
        history.every((r) => seat(r.chooser) && r.points.length == 4) &&
        (done ? history.isNotEmpty : modesLeft(chooser).isNotEmpty) &&
        (mode == null) == (phase == Phase.choosing) &&
        switch (phase) {
          Phase.choosing => trick.isEmpty && hands.every((h) => h.length == 8),
          Phase.playing => trick.length < 4 && hands[turn].isNotEmpty,
          Phase.trickDone => trick.length == 4,
          Phase.roundDone => trick.isEmpty,
          Phase.gameDone => false,
        };
  }

  final Random _random;

  List<List<PlayingCard>> hands = [];
  List<List<PlayingCard>> eaten = [];
  Phase phase = Phase.choosing;
  int chooser = 0;
  int turn = 0;
  GameMode? mode;
  List<PlayedCard> trick = [];
  List<List<PlayedCard>> pastTricks = [];
  List<int> roundPoints = [0, 0, 0, 0];
  List<RoundResult> history = [];

  /// Totals of the finished rounds.
  List<int> get scores => [
    for (var s = 0; s < 4; s++) history.fold(0, (sum, r) => sum + r.points[s]),
  ];

  List<GameMode> modesLeft(int seat) => [
    for (final m in GameMode.values)
      if (!history.any((r) => r.chooser == seat && r.mode == m)) m,
  ];

  /// What the player whose turn it is may play.
  List<PlayingCard> get playable => legalCards(hands[turn], trick);

  void _deal() {
    final deck = PlayingCard.deck()..shuffle(_random);
    hands = [
      for (var s = 0; s < 4; s++)
        deck.sublist(s * 8, s * 8 + 8)..sort((a, b) => a.id.compareTo(b.id)),
    ];
    eaten = [for (var s = 0; s < 4; s++) <PlayingCard>[]];
    trick = [];
    pastTricks = [];
    roundPoints = [0, 0, 0, 0];
    mode = null;
    phase = Phase.choosing;
  }

  void chooseMode(int seat, GameMode choice) {
    if (phase != Phase.choosing) throw const IllegalMove('not choosing');
    if (seat != chooser) throw const IllegalMove('not your choice');
    if (!modesLeft(seat).contains(choice)) {
      throw const IllegalMove('mode already used');
    }
    mode = choice;
    turn = chooser;
    phase = Phase.playing;
  }

  void playCard(int seat, PlayingCard card) {
    if (phase != Phase.playing) throw const IllegalMove('not playing');
    if (seat != turn) throw const IllegalMove('not your turn');
    if (!hands[seat].contains(card)) throw const IllegalMove('not your card');
    if (!legalCards(hands[seat], trick).contains(card)) {
      throw const IllegalMove('must follow suit');
    }
    hands[seat].remove(card);
    trick.add(PlayedCard(seat, card));
    if (trick.length == 4) {
      phase = Phase.trickDone;
    } else {
      turn = nextSeat(seat);
    }
  }

  /// Gives the finished trick to its winner. Kept apart from [playCard] so the
  /// fourth card stays on the table long enough to be seen.
  void collectTrick() {
    if (phase != Phase.trickDone) throw const IllegalMove('trick not done');
    final winner = trickWinner(trick);
    final cards = [for (final p in trick) p.card];
    pastTricks.add(trick);
    eaten[winner].addAll(cards);
    final points = trickPoints(
      mode!,
      cards,
      isLastTrick: pastTricks.length == 8,
    );
    roundPoints[winner] += winner == chooser ? points * 2 : points;
    trick = [];
    turn = winner;

    if (roundIsDecided(mode!, eaten.expand((e) => e), pastTricks.length)) {
      _endRound();
    } else {
      phase = Phase.playing;
    }
  }

  /// Ends the round: every card that is left goes to [seat], whose turn it is.
  void takeAll(int seat) {
    if (phase != Phase.playing) throw const IllegalMove('not playing');
    if (seat != turn) throw const IllegalMove('not your turn');
    roundPoints[seat] += viewFor(seat).pointsLeft;
    eaten[seat].addAll([
      for (final p in trick) p.card,
      for (final h in hands) ...h,
    ]);
    hands = [for (var s = 0; s < 4; s++) <PlayingCard>[]];
    trick = [];
    _endRound();
  }

  void _endRound() {
    history.add(RoundResult(chooser, mode!, List.of(roundPoints)));
    phase = history.length == totalRounds ? Phase.gameDone : Phase.roundDone;
  }

  void nextRound() {
    if (phase != Phase.roundDone) throw const IllegalMove('round not done');
    chooser = nextSeat(chooser);
    turn = chooser;
    _deal();
  }

  GameView viewFor(int seat) => GameView(
    seat: seat,
    hand: List.of(hands[seat]),
    handCounts: [for (final h in hands) h.length],
    phase: phase,
    chooser: chooser,
    turn: turn,
    mode: mode,
    trick: List.of(trick),
    pastTricks: List.of(pastTricks),
    roundPoints: List.of(roundPoints),
    history: List.of(history),
  );

  Map<String, dynamic> toJson() => {
    'hands': [for (final h in hands) _ids(h)],
    'eaten': [for (final e in eaten) _ids(e)],
    'phase': phase.index,
    'chooser': chooser,
    'turn': turn,
    'mode': mode?.index,
    'trick': [for (final p in trick) p.toJson()],
    'past': [
      for (final t in pastTricks) [for (final p in t) p.toJson()],
    ],
    'roundPoints': roundPoints,
    'history': [for (final r in history) r.toJson()],
  };
}

/// What one seat is allowed to know: its own hand plus everything that was
/// shown on the table.
class GameView {
  const GameView({
    required this.seat,
    required this.hand,
    required this.handCounts,
    required this.phase,
    required this.chooser,
    required this.turn,
    required this.mode,
    required this.trick,
    required this.pastTricks,
    required this.roundPoints,
    required this.history,
  });

  factory GameView.fromJson(Map<String, dynamic> json) => GameView(
    seat: json['seat'] as int,
    hand: _cards(json['hand']),
    handCounts: (json['counts'] as List).cast<int>(),
    phase: Phase.values[json['phase'] as int],
    chooser: json['chooser'] as int,
    turn: json['turn'] as int,
    mode: json['mode'] == null ? null : GameMode.values[json['mode'] as int],
    trick: _played(json['trick']),
    pastTricks: [for (final t in json['past'] as List) _played(t)],
    roundPoints: (json['roundPoints'] as List).cast<int>(),
    history: [
      for (final r in json['history'] as List)
        RoundResult.fromJson((r as Map).cast<String, dynamic>()),
    ],
  );

  final int seat;
  final List<PlayingCard> hand;
  final List<int> handCounts;
  final Phase phase;
  final int chooser;
  final int turn;
  final GameMode? mode;
  final List<PlayedCard> trick;
  final List<List<PlayedCard>> pastTricks;
  final List<int> roundPoints;
  final List<RoundResult> history;

  bool get myChoice => phase == Phase.choosing && chooser == seat;
  bool get myTurn => phase == Phase.playing && turn == seat;

  /// 1 to 20.
  int get roundNumber => phase == Phase.roundDone || phase == Phase.gameDone
      ? history.length
      : history.length + 1;

  List<PlayingCard> get playable => myTurn ? legalCards(hand, trick) : const [];

  /// True when this player is to play and must take every trick that is left,
  /// whatever anybody plays. Decided only from the cards this player has seen.
  bool get takesAll {
    if (!myTurn) return false;
    final seen = {
      ...hand,
      for (final p in trick) p.card,
      for (final t in pastTricks)
        for (final p in t) p.card,
    };
    bool beatenBy(PlayingCard card, PlayingCard other) =>
        other.suit == card.suit && other.rank.index > card.rank.index;
    final hidden = PlayingCard.deck().where((c) => !seen.contains(c));
    if (hand.any((c) => hidden.any((h) => beatenBy(c, h)))) return false;
    // The trick on the table has to be taken too.
    return trick.isEmpty ||
        playable.every(
          (c) =>
              c.suit == trick.first.card.suit &&
              !trick.any((p) => beatenBy(c, p.card)),
        );
  }

  /// What this player gets for eating every card that is left, doubled for the
  /// chooser.
  int get pointsLeft {
    if (mode == null) return 0;
    final past = {
      for (final t in pastTricks)
        for (final p in t) p.card,
    };
    final points = trickPoints(
      mode!,
      PlayingCard.deck().where((c) => !past.contains(c)),
      isLastTrick: true,
    );
    return seat == chooser ? points * 2 : points;
  }

  /// Grows with every choice and card, so two views of a game can be ordered.
  int get step =>
      history.length * 64 +
      (phase == Phase.choosing ? 0 : 1 + pastTricks.length * 4 + trick.length);

  /// This view just after this player chose [choice].
  GameView afterMode(GameMode choice) =>
      _copy(phase: Phase.playing, mode: choice, turn: seat);

  /// This view just after this player put [card] on the table.
  GameView afterCard(PlayingCard card) {
    final table = [...trick, PlayedCard(seat, card)];
    return _copy(
      hand: [
        for (final c in hand)
          if (c != card) c,
      ],
      handCounts: [
        for (var s = 0; s < 4; s++) handCounts[s] - (s == seat ? 1 : 0),
      ],
      trick: table,
      phase: table.length == 4 ? Phase.trickDone : Phase.playing,
      turn: table.length == 4 ? seat : nextSeat(seat),
    );
  }

  GameView _copy({
    List<PlayingCard>? hand,
    List<int>? handCounts,
    Phase? phase,
    int? turn,
    GameMode? mode,
    List<PlayedCard>? trick,
  }) => GameView(
    seat: seat,
    hand: hand ?? this.hand,
    handCounts: handCounts ?? this.handCounts,
    phase: phase ?? this.phase,
    chooser: chooser,
    turn: turn ?? this.turn,
    mode: mode ?? this.mode,
    trick: trick ?? this.trick,
    pastTricks: pastTricks,
    roundPoints: roundPoints,
    history: history,
  );

  List<GameMode> modesLeft(int seat) => [
    for (final m in GameMode.values)
      if (!history.any((r) => r.chooser == seat && r.mode == m)) m,
  ];

  /// Totals including the round being played.
  List<int> get liveScores {
    final running = phase == Phase.playing || phase == Phase.trickDone;
    return [
      for (var s = 0; s < 4; s++)
        history.fold(0, (sum, r) => sum + r.points[s]) +
            (running ? roundPoints[s] : 0),
    ];
  }

  /// Lowest total wins. A tie has several winners.
  List<int> get winners {
    final totals = liveScores;
    final best = totals.reduce(min);
    return [
      for (var s = 0; s < 4; s++)
        if (totals[s] == best) s,
    ];
  }

  Map<String, dynamic> toJson() => {
    'seat': seat,
    'hand': _ids(hand),
    'counts': handCounts,
    'phase': phase.index,
    'chooser': chooser,
    'turn': turn,
    'mode': mode?.index,
    'trick': [for (final p in trick) p.toJson()],
    'past': [
      for (final t in pastTricks) [for (final p in t) p.toJson()],
    ],
    'roundPoints': roundPoints,
    'history': [for (final r in history) r.toJson()],
  };
}

List<int> _ids(List<PlayingCard> cards) => [for (final c in cards) c.id];

List<PlayingCard> _cards(dynamic json) => [
  for (final id in json as List) PlayingCard.fromId(id as int),
];

List<List<PlayingCard>> _cardLists(dynamic json) => [
  for (final list in json as List) _cards(list),
];

List<PlayedCard> _played(dynamic json) => [
  for (final p in json as List) PlayedCard.fromJson(p as List),
];
