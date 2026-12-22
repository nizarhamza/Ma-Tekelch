/// Order also decides how a hand is sorted on screen (colours alternate).
enum Suit { hearts, spades, diamonds, clubs }

/// Lowest to highest. The 10 beats the king, only the ace beats the 10.
enum Rank { seven, eight, nine, jack, queen, king, ten, ace }

/// One of the 32 cards, identified by a single number so it is cheap to
/// store and to send over the network.
extension type const PlayingCard._(int id) {
  PlayingCard(Suit suit, Rank rank) : id = suit.index * 8 + rank.index;

  factory PlayingCard.fromId(int id) {
    if (id < 0 || id > 31) throw FormatException('Not a card: $id');
    return PlayingCard._(id);
  }

  Suit get suit => Suit.values[id >> 3];
  Rank get rank => Rank.values[id & 7];

  bool get isDiamond => suit == Suit.diamonds;
  bool get isQueen => rank == Rank.queen;
  bool get isKingOfHearts => id == 5;

  static const sevenOfHearts = PlayingCard._(0);
  static const kingOfHearts = PlayingCard._(5);

  static List<PlayingCard> deck() => [
    for (var i = 0; i < 32; i++) PlayingCard._(i),
  ];
}

enum GameMode { dineri, king, dames, last, generale }

/// Seats are numbered in playing order: seat + 1 sits to the right of seat.
int nextSeat(int seat) => (seat + 1) % 4;

class PlayedCard {
  const PlayedCard(this.seat, this.card);

  factory PlayedCard.fromJson(List<dynamic> json) =>
      PlayedCard(json[0] as int, PlayingCard.fromId(json[1] as int));

  final int seat;
  final PlayingCard card;

  List<int> toJson() => [seat, card.id];
}

/// Seat that "yakel" the trick: the highest card of the suit that was led.
int trickWinner(List<PlayedCard> trick) {
  var best = trick.first;
  for (final played in trick.skip(1)) {
    if (played.card.suit == best.card.suit &&
        played.card.rank.index > best.card.rank.index) {
      best = played;
    }
  }
  return best.seat;
}

/// Cards of [hand] that may be played on [trick].
List<PlayingCard> legalCards(List<PlayingCard> hand, List<PlayedCard> trick) {
  if (trick.isEmpty) return hand;
  final led = trick.first.card.suit;
  final following = [
    for (final c in hand)
      if (c.suit == led) c,
  ];
  return following.isEmpty ? hand : following;
}

/// Points for eating [cards] in [mode], before the chooser's doubling.
int trickPoints(
  GameMode mode,
  Iterable<PlayingCard> cards, {
  required bool isLastTrick,
}) {
  final all = mode == GameMode.generale;
  var points = 0;
  for (final c in cards) {
    if ((all || mode == GameMode.dineri) && c.isDiamond) points += 10;
    if ((all || mode == GameMode.king) && c.isKingOfHearts) points += 75;
    if ((all || mode == GameMode.dames) && c.isQueen) points += 25;
  }
  if ((all || mode == GameMode.last) && isLastTrick) points += 100;
  return points;
}

/// True once no remaining trick can change the score of the round.
bool roundIsDecided(
  GameMode mode,
  Iterable<PlayingCard> eaten,
  int tricksPlayed,
) {
  if (tricksPlayed == 8) return true;
  return switch (mode) {
    GameMode.dineri => eaten.where((c) => c.isDiamond).length == 8,
    GameMode.king => eaten.any((c) => c.isKingOfHearts),
    GameMode.dames => eaten.where((c) => c.isQueen).length == 4,
    GameMode.last || GameMode.generale => false,
  };
}
