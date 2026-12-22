import 'dart:math';

import 'game/cards.dart';
import 'game/engine.dart';

/// One finished game, as this player lived it.
class GameRecord {
  const GameRecord({
    required this.date,
    required this.signature,
    required this.score,
    required this.place,
    required this.online,
    required this.eatenByMode,
  });

  /// [view] must be a finished game.
  factory GameRecord.of(
    GameView view, {
    required bool online,
    required DateTime date,
  }) {
    final totals = view.liveScores;
    final eaten = List.filled(GameMode.values.length, 0);
    for (final r in view.history) {
      eaten[r.mode.index] += r.points[view.seat];
    }
    return GameRecord(
      date: date,
      signature: view.history.map((r) => r.points.join(',')).join(';'),
      score: totals[view.seat],
      // Equal totals share the better place.
      place: 1 + totals.where((t) => t < totals[view.seat]).length,
      online: online,
      eatenByMode: eaten,
    );
  }

  factory GameRecord.fromJson(Map<String, dynamic> json) => GameRecord(
    date: DateTime.fromMillisecondsSinceEpoch(json['date'] as int),
    signature: json['sig'] as String,
    score: json['score'] as int,
    place: json['place'] as int,
    online: json['online'] as bool,
    eatenByMode: (json['modes'] as List).cast<int>().toList(),
  );

  final DateTime date;

  /// Every score of the game. Tells whether two records are the same game, for
  /// a guest who comes back to a table that has already finished.
  final String signature;
  final int score;

  /// 1 to 4.
  final int place;
  final bool online;

  /// Points eaten in each [GameMode], by index.
  final List<int> eatenByMode;

  bool get won => place == 1;

  Map<String, dynamic> toJson() => {
    'date': date.millisecondsSinceEpoch,
    'sig': signature,
    'score': score,
    'place': place,
    'online': online,
    'modes': eatenByMode,
  };
}

/// Figures over the finished games, oldest first.
class Stats {
  const Stats(this.games);
  final List<GameRecord> games;

  bool get isEmpty => games.isEmpty;
  int get played => games.length;
  int get wins => games.where((g) => g.won).length;

  /// 0 to 100.
  int get winRate => isEmpty ? 0 : (100 * wins / played).round();
  int get average =>
      isEmpty ? 0 : (games.fold(0, (sum, g) => sum + g.score) / played).round();

  /// The lowest total, since points are bad.
  int get best => isEmpty ? 0 : games.map((g) => g.score).reduce(min);

  /// How many games ended in 1st, 2nd, 3rd and 4th place.
  List<int> get places => [
    for (var p = 1; p <= 4; p++) games.where((g) => g.place == p).length,
  ];

  /// Average points eaten per game in [mode].
  int averageIn(GameMode mode) => isEmpty
      ? 0
      : (games.fold(0, (sum, g) => sum + g.eatenByMode[mode.index]) / played)
            .round();

  List<GameRecord> latest(int count) =>
      games.sublist(max(0, games.length - count));
}
