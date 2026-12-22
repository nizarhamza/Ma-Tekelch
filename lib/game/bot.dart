import 'dart:math';

import 'cards.dart';
import 'engine.dart';

/// A computer player. It only ever sees a [GameView], so it cannot cheat.
///
/// It imagines many ways the hidden cards could be dealt, plays each one to
/// the end with the quick habits of an experienced player, and keeps the
/// choice that costs least.
class Bot {
  Bot({
    Random? random,
    this.samples = 200,
    this.budget = const Duration(milliseconds: 200),
  }) : _random = random ?? Random();

  final Random _random;

  /// Deals to imagine for one decision, fewer if [budget] runs out first.
  final int samples;
  final Duration budget;

  PlayingCard chooseCard(GameView view) {
    final options = view.playable;
    if (options.isEmpty) throw StateError('Not this bot\'s turn');
    if (options.length == 1) return options.single;

    final now = _Table.fromView(view);
    final table = _Table();
    final costs = List.filled(options.length, 0.0);
    _imagine(_Dealer(view, _random), (hands) {
      for (var o = 0; o < options.length; o++) {
        table
          ..copy(now)
          ..setHands(hands)
          ..play(options[o].id);
        costs[o] += table.finish(view.seat);
      }
    });
    return options[_lowest(costs)];
  }

  GameMode chooseMode(GameView view) {
    final options = view.modesLeft(view.seat);
    if (options.length == 1) return options.single;

    final table = _Table();
    final costs = List.filled(options.length, 0.0);
    final deals = _imagine(_Dealer(view, _random), (hands) {
      for (var o = 0; o < options.length; o++) {
        table
          ..start(options[o], view.seat)
          ..setHands(hands);
        costs[o] += table.finish(view.seat);
      }
    });
    // Every mode has to be played once, so add what the others will cost
    // later. Otherwise the expensive ones would always be postponed.
    final all = options.fold(0, (set, m) => set | 1 << m.index);
    for (var o = 0; o < options.length; o++) {
      costs[o] = costs[o] / deals + _laterCost[all & ~(1 << options[o].index)];
    }
    return options[_lowest(costs)];
  }

  int _imagine(_Dealer dealer, void Function(List<int> hands) visit) {
    final clock = Stopwatch()..start();
    var done = 0;
    while (done < samples) {
      visit(dealer.deal());
      done++;
      if (done % 16 == 0 && clock.elapsed > budget) break;
    }
    return done;
  }

  static int _lowest(List<double> costs) {
    var best = 0;
    for (var i = 1; i < costs.length; i++) {
      if (costs[i] < costs[best]) best = i;
    }
    return best;
  }
}

/// Average cost of a set of modes that a player still has to choose, when it
/// always picks the best one for its hand. Measured over 6000 random hands.
/// The index is a bit set of [GameMode] indices.
const _laterCost = <double>[
  0,
  34,
  33,
  55,
  45,
  69,
  69,
  86,
  22,
  45,
  44,
  62,
  57,
  76,
  75,
  90,
  162,
  156,
  155,
  155,
  170,
  171,
  172,
  174,
  142,
  144,
  142,
  146,
  158,
  162,
  162,
  167,
];

/// How much a quick player likes a card, as weights for its properties. Found
/// by letting thousands of variants play against each other.
class _Habits {
  const _Habits({
    required this.lead,
    required this.follow,
    required this.discard,
  });

  /// Rank, value, higher and lower cards still out, cards of the suit in hand,
  /// dangerous suit, rank in a dangerous suit, no lower card is out.
  final List<double> lead, discard;

  /// Staying under: rank, value. Going over: rank, rank when last to play,
  /// value, points on the table, last to play on a trick without points.
  final List<double> follow;
}

const _habits = <_Habits>[
  // dineri
  _Habits(
    lead: [-1.3, -0.9, 1.6, 3.7, -1.1, 3.3, -0.8, 2.6],
    follow: [4.5, 7.3, -2, 1.1, -14.5, -0.6, 5.2],
    discard: [2.4, 21.1, 0.5, 1.6, -2.9, 0.4, -1.6, -25.8],
  ),
  // king
  _Habits(
    lead: [-1.4, -3.8, 1.5, 2.1, -2.1, 3.9, -1.7, 4.9],
    follow: [2.9, 13, -0.5, 1.8, -19.6, -5.2, -1.4],
    discard: [1, 25.7, 0.1, 0.8, -2.9, -1.4, 0.4, -6.1],
  ),
  // dames
  _Habits(
    lead: [-0.6, -0.8, 3.8, -0.6, -1.6, 3.3, 0.5, 0.3],
    follow: [2.6, 13.1, -1.2, 1.8, -16.6, 1.9, 3.4],
    discard: [1.4, 16.5, -0.7, 2, -4.2, 4.1, -0.6, -8.6],
  ),
  // last
  _Habits(
    lead: [-1.9, -11.1, -1.6, 2.4, -0.1, 3.3, 0, -2.9],
    follow: [1.7, 5, 1.2, 1.1, -15.6, 3.7, 4.4],
    discard: [0.1, 27.4, -0.7, 1.2, -2, 6, -1.5, -7.5],
  ),
  // generale
  _Habits(
    lead: [-0.8, 0.1, 1.7, 2.8, -3.5, 2.2, -0.6, -0.3],
    follow: [2.8, 12.4, -1.2, 2.8, -16, 1.9, -3.4],
    discard: [2.8, 15.1, -1.5, 5.7, -2.6, -0.8, -0.4, -5.6],
  ),
];

/// Points of each card for each mode.
final _points = [
  for (final mode in GameMode.values)
    [
      for (final c in PlayingCard.deck())
        trickPoints(mode, [c], isLastTrick: false),
    ],
];

/// How many bits are set in a byte.
final _bits = [
  for (var i = 0; i < 256; i++)
    [for (var b = 0; b < 8; b++) i >> b & 1].fold(0, (a, b) => a + b),
];

int _set(Iterable<PlayingCard> cards) =>
    cards.fold(0, (set, c) => set | 1 << c.id);

/// Deals the unseen cards at random, respecting hand sizes and the suits each
/// player has shown they no longer hold. Hands are bit sets of card ids.
class _Dealer {
  _Dealer(GameView view, this._random)
    : _seat = view.seat,
      _own = _set(view.hand),
      _counts = view.handCounts {
    var seen = _own;
    for (final trick in [...view.pastTricks, view.trick]) {
      for (final p in trick) {
        seen |= 1 << p.card.id;
        final led = trick.first.card.suit;
        if (p.card.suit != led) _missing[p.seat] |= 1 << led.index;
      }
    }
    for (var c = 0; c < 32; c++) {
      if (seen & (1 << c) == 0) _unseen.add(c);
    }
  }

  final Random _random;
  final int _seat, _own;
  final List<int> _counts;
  final _unseen = <int>[];
  final _missing = List.filled(4, 0);
  final _hands = List.filled(4, 0);
  final _room = List.filled(4, 0);

  /// The returned list is reused by the next call.
  List<int> deal() {
    for (var i = 0; i < 40; i++) {
      if (_attempt(strict: true)) return _hands;
    }
    _attempt(strict: false);
    return _hands;
  }

  bool _canHold(int seat, int card) =>
      seat != _seat && _missing[seat] & (1 << (card >> 3)) == 0;

  int _holders(int card) {
    var n = 0;
    for (var s = 0; s < 4; s++) {
      if (_canHold(s, card)) n++;
    }
    return n;
  }

  bool _attempt({required bool strict}) {
    _unseen.shuffle(_random);
    for (var s = 0; s < 4; s++) {
      _hands[s] = s == _seat ? _own : 0;
      _room[s] = s == _seat ? 0 : _counts[s];
    }
    // Cards that fewer players can hold are placed first.
    for (var holders = strict ? 0 : 3; holders <= 3; holders++) {
      for (final card in _unseen) {
        if (strict && _holders(card) != holders) continue;
        // Weighted by free places, so every deal is about equally likely.
        var places = 0;
        for (var s = 0; s < 4; s++) {
          if (!strict || _canHold(s, card)) places += _room[s];
        }
        if (places == 0) return false;
        var pick = _random.nextInt(places);
        for (var s = 0; s < 4; s++) {
          if (strict && !_canHold(s, card)) continue;
          pick -= _room[s];
          if (pick < 0) {
            _hands[s] |= 1 << card;
            _room[s]--;
            break;
          }
        }
      }
    }
    return true;
  }
}

/// A quick imagined playout of the rest of a round. Sets of cards are bit
/// sets, which makes hundreds of playouts per move possible on a phone.
class _Table {
  _Table();

  factory _Table.fromView(GameView view) {
    final table = _Table()..start(view.mode!, view.chooser);
    for (final trick in view.pastTricks) {
      table._eaten |= _set([for (final p in trick) p.card]);
    }
    table
      .._played = table._eaten
      .._tricks = view.pastTricks.length
      .._cost.setAll(0, view.roundPoints);
    for (final p in view.trick) {
      table
        .._turn = p.seat
        ..play(p.card.id);
    }
    return table.._turn = view.turn;
  }

  static const _diamonds = 0x00FF0000, _queens = 0x10101010, _king = 1 << 5;

  GameMode _mode = GameMode.dineri;
  int _chooser = 0;
  int _turn = 0;

  // The trick on the table.
  int _count = 0, _led = -1, _highRank = -1, _winner = 0, _value = 0;

  /// Sets of cards: played so far, and those of finished tricks.
  int _played = 0, _eaten = 0;
  int _tricks = 0;
  final _hands = List.filled(4, 0);
  final _cost = List.filled(4, 0);

  void start(GameMode mode, int chooser) {
    _mode = mode;
    _chooser = _turn = chooser;
    _played = _eaten = _tricks = 0;
    _cost.fillRange(0, 4, 0);
    _clearTrick();
  }

  void _clearTrick() {
    _count = _value = 0;
    _led = _highRank = -1;
  }

  void copy(_Table o) {
    _mode = o._mode;
    _chooser = o._chooser;
    _turn = o._turn;
    _count = o._count;
    _led = o._led;
    _highRank = o._highRank;
    _winner = o._winner;
    _value = o._value;
    _played = o._played;
    _eaten = o._eaten;
    _tricks = o._tricks;
    _cost.setAll(0, o._cost);
  }

  void setHands(List<int> hands) => _hands.setAll(0, hands);

  /// Same rule as [roundIsDecided].
  bool get _done =>
      _tricks == 8 ||
      switch (_mode) {
        GameMode.dineri => _eaten & _diamonds == _diamonds,
        GameMode.king => _eaten & _king != 0,
        GameMode.dames => _eaten & _queens == _queens,
        GameMode.last || GameMode.generale => false,
      };

  void play(int card) {
    final suit = card >> 3, rank = card & 7;
    _hands[_turn] &= ~(1 << card);
    _played |= 1 << card;
    if (_led < 0) _led = suit;
    if (suit == _led && rank > _highRank) {
      _highRank = rank;
      _winner = _turn;
    }
    _value += _points[_mode.index][card];
    _turn = nextSeat(_turn);
    if (++_count < 4) return;

    _tricks++;
    if (_tricks == 8 &&
        (_mode == GameMode.last || _mode == GameMode.generale)) {
      _value += 100;
    }
    _cost[_winner] += _winner == _chooser ? _value * 2 : _value;
    _eaten = _played;
    _turn = _winner;
    _clearTrick();
  }

  /// Plays to the end. Returns what the round cost [seat], with a small bonus
  /// for points that land on the opponents.
  double finish(int seat) {
    while (!_done) {
      play(_quickMove());
    }
    final others = _cost.fold(0, (a, b) => a + b) - _cost[seat];
    return _cost[seat] - others / 12;
  }

  int _quickMove() {
    final hand = _hands[_turn];
    var options = hand;
    var follows = false;
    if (_led >= 0) {
      final same = hand & (255 << (_led * 8));
      if (same != 0) {
        options = same;
        follows = true;
      }
    }
    if (options & (options - 1) == 0) return options.bitLength - 1;

    final habits = _habits[_mode.index];
    var best = -1;
    var bestScore = double.negativeInfinity;
    for (var card = 0; card < 32; card++) {
      if (options & (1 << card) == 0) continue;
      final score = follows
          ? _scoreFollow(habits.follow, card)
          : _scoreFree(_led < 0 ? habits.lead : habits.discard, hand, card);
      if (score > bestScore) {
        best = card;
        bestScore = score;
      }
    }
    return best;
  }

  double _worth(int card) {
    final p = _points[_mode.index][card];
    return p == 0 ? 0 : (p >= 75 ? 3 : 1);
  }

  double _scoreFollow(List<double> w, int card) {
    final rank = card & 7;
    final worth = _worth(card);
    // Staying under the highest card is always preferred.
    if (rank < _highRank) return 1000 + w[0] * rank + w[1] * worth;
    final last = _count == 3;
    return (last ? w[3] : w[2]) * rank +
        w[4] * worth +
        w[5] * _value / 25 +
        (last && _value == 0 && worth == 0 ? w[6] : 0);
  }

  double _scoreFree(List<double> w, int hand, int card) {
    final suit = card >> 3, rank = card & 7;
    final own = hand >> (suit * 8) & 255;
    final out = 255 & ~own & ~(_played >> (suit * 8) & 255);
    final lower = _bits[out & ((1 << rank) - 1)];
    final all = _mode == GameMode.generale;
    final dangerous =
        suit == Suit.diamonds.index && (all || _mode == GameMode.dineri) ||
        suit == Suit.hearts.index && (all || _mode == GameMode.king);
    return w[0] * rank +
        w[1] * _worth(card) +
        w[2] * _bits[out >> (rank + 1)] +
        w[3] * lower +
        w[4] * _bits[own] +
        (dangerous ? w[5] + w[6] * rank : 0) +
        (lower == 0 ? w[7] : 0);
  }
}
