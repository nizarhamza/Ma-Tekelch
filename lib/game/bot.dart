import 'dart:math';

import 'cards.dart';
import 'engine.dart';

/// A computer player. It only ever sees a [GameView], so it cannot cheat.
///
/// It imagines many ways the hidden cards could be dealt, plays each one to
/// the end with simple sensible moves, and keeps the choice that costs least.
class Bot {
  Bot({Random? random, this.samples = 40}) : _random = random ?? Random();

  final Random _random;
  final int samples;

  PlayingCard chooseCard(GameView view) {
    final options = view.playable;
    if (options.isEmpty) throw StateError('Not this bot\'s turn');
    if (options.length == 1) return options.single;

    final costs = List.filled(options.length, 0.0);
    for (var i = 0; i < samples; i++) {
      final hands = _imagineHands(view);
      for (var o = 0; o < options.length; o++) {
        final table = _Table.fromView(view, hands)..play(options[o]);
        costs[o] += table.finish(view.seat);
      }
    }
    return options[_lowest(costs)];
  }

  GameMode chooseMode(GameView view) {
    final options = view.modesLeft(view.seat);
    if (options.length == 1) return options.single;

    final costs = List.filled(options.length, 0.0);
    for (var i = 0; i < samples; i++) {
      final hands = _imagineHands(view);
      for (var o = 0; o < options.length; o++) {
        final table = _Table.start(options[o], view.seat, hands);
        // Compare with a typical result for that mode. Otherwise the bot would
        // always postpone the expensive modes, which it has to play anyway.
        costs[o] += table.finish(view.seat) / _typicalCost(options[o]);
      }
    }
    return options[_lowest(costs)];
  }

  static double _typicalCost(GameMode mode) => switch (mode) {
    GameMode.dineri => 80,
    GameMode.king => 75,
    GameMode.dames => 100,
    GameMode.last => 100,
    GameMode.generale => 355,
  };

  static int _lowest(List<double> costs) {
    var best = 0;
    for (var i = 1; i < costs.length; i++) {
      if (costs[i] < costs[best]) best = i;
    }
    return best;
  }

  /// Deals the unseen cards at random, respecting hand sizes and the suits
  /// each player has shown they no longer hold.
  List<List<PlayingCard>> _imagineHands(GameView view) {
    final seen = {...view.hand};
    final missing = [for (var s = 0; s < 4; s++) <Suit>{}];
    for (final trick in [...view.pastTricks, view.trick]) {
      for (final p in trick) {
        seen.add(p.card);
        final led = trick.first.card.suit;
        if (p.card.suit != led) missing[p.seat].add(led);
      }
    }
    final unseen = [
      for (final c in PlayingCard.deck())
        if (!seen.contains(c)) c,
    ];
    final others = [
      for (var s = 0; s < 4; s++)
        if (s != view.seat) s,
    ];

    List<List<PlayingCard>>? attempt({required bool strict}) {
      final hands = [for (var s = 0; s < 4; s++) <PlayingCard>[]];
      hands[view.seat].addAll(view.hand);
      final cards = List.of(unseen)..shuffle(_random);
      if (strict) {
        // Cards that fewer players can hold are placed first.
        int holders(PlayingCard c) =>
            others.where((s) => !missing[s].contains(c.suit)).length;
        cards.sort((a, b) => holders(a).compareTo(holders(b)));
      }
      for (final card in cards) {
        final open = [
          for (final s in others)
            if (hands[s].length < view.handCounts[s] &&
                !(strict && missing[s].contains(card.suit)))
              s,
        ];
        if (open.isEmpty) return null;
        // Weighted by free places, so every deal is about equally likely.
        var pick = _random.nextInt(
          open.fold(0, (n, s) => n + view.handCounts[s] - hands[s].length),
        );
        for (final s in open) {
          pick -= view.handCounts[s] - hands[s].length;
          if (pick < 0) {
            hands[s].add(card);
            break;
          }
        }
      }
      return hands;
    }

    for (var i = 0; i < 20; i++) {
      final hands = attempt(strict: true);
      if (hands != null) return hands;
    }
    return attempt(strict: false)!;
  }
}

/// A quick imagined playout of the rest of a round.
class _Table {
  _Table.start(this.mode, this.chooser, List<List<PlayingCard>> source)
    : hands = [for (final h in source) List.of(h)],
      turn = chooser,
      trick = [],
      eaten = [],
      tricksPlayed = 0,
      points = [0, 0, 0, 0];

  _Table.fromView(GameView view, List<List<PlayingCard>> source)
    : mode = view.mode!,
      chooser = view.chooser,
      hands = [for (final h in source) List.of(h)],
      turn = view.turn,
      trick = List.of(view.trick),
      eaten = [
        for (final t in view.pastTricks)
          for (final p in t) p.card,
      ],
      tricksPlayed = view.pastTricks.length,
      points = List.of(view.roundPoints);

  final GameMode mode;
  final int chooser;
  final List<List<PlayingCard>> hands;
  final List<PlayedCard> trick;
  final List<PlayingCard> eaten;
  final List<int> points;
  int turn;
  int tricksPlayed;

  bool get _done => roundIsDecided(mode, eaten, tricksPlayed);

  void play(PlayingCard card) {
    hands[turn].remove(card);
    trick.add(PlayedCard(turn, card));
    turn = nextSeat(turn);
    if (trick.length < 4) return;

    final winner = trickWinner(trick);
    final cards = [for (final p in trick) p.card];
    tricksPlayed++;
    eaten.addAll(cards);
    final p = trickPoints(mode, cards, isLastTrick: tricksPlayed == 8);
    points[winner] += winner == chooser ? p * 2 : p;
    trick.clear();
    turn = winner;
  }

  /// Plays to the end. Returns what the round cost [seat], with a small bonus
  /// for points that land on the opponents.
  double finish(int seat) {
    while (!_done) {
      play(_simpleMove());
    }
    final others = points.fold(0, (a, b) => a + b) - points[seat];
    return points[seat] - others / 12;
  }

  PlayingCard _simpleMove() {
    final options = legalCards(hands[turn], trick);
    if (options.length == 1) return options.single;
    if (trick.isEmpty) return _pick(options, (c) => -_leadRisk(c));

    final led = trick.first.card.suit;
    if (options.first.suit != led) return _pick(options, _wishToDump);

    var high = 0;
    for (final p in trick) {
      if (p.card.suit == led) high = max(high, p.card.rank.index);
    }
    final under = [
      for (final c in options)
        if (c.rank.index < high) c,
    ];
    if (under.isNotEmpty) return _pick(under, _wishToDump);
    // Forced over. Last to play: spend a high harmless card. Otherwise stay
    // low and hope someone goes higher.
    if (trick.length == 3) {
      return _pick(options, (c) => c.rank.index - 20 * _value(c));
    }
    return _pick(options, (c) => -c.rank.index - 20 * _value(c));
  }

  int _value(PlayingCard c) =>
      trickPoints(mode, [c], isLastTrick: false) > 0 ? 1 : 0;

  int _leadRisk(PlayingCard c) => c.rank.index + 6 * _value(c);

  int _wishToDump(PlayingCard c) =>
      c.rank.index + trickPoints(mode, [c], isLastTrick: false);

  static PlayingCard _pick(
    List<PlayingCard> cards,
    int Function(PlayingCard) score,
  ) {
    var best = cards.first;
    var bestScore = score(best);
    for (final c in cards.skip(1)) {
      final s = score(c);
      if (s > bestScore) {
        best = c;
        bestScore = s;
      }
    }
    return best;
  }
}
