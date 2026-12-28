import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'game/bot.dart';
import 'session/session.dart';
import 'stats.dart';
import 'ui/strings.dart';

/// What the phone remembers between two launches.
class Settings extends ChangeNotifier {
  /// [deviceKey] when it is kept elsewhere. See [loadDeviceKey].
  Settings(this._prefs, {String? deviceKey})
    : language =
          AppLanguage.values.asNameMap()[_prefs.getString('language')] ??
          AppLanguage.forDevice(
            WidgetsBinding.instance.platformDispatcher.locale,
          ),
      themeMode =
          ThemeMode.values.asNameMap()[_prefs.getString('theme')] ??
          ThemeMode.system,
      pureBlack = _prefs.getBool('pureBlack') ?? false,
      sounds = _prefs.getBool('sounds') ?? true,
      music = _prefs.getBool('music') ?? true,
      autoTake = _prefs.getBool('autoTake') ?? false,
      autoPlay = _prefs.getBool('autoPlay') ?? true,
      notifications = _prefs.getBool('notifications') ?? true,
      moveSecret = _prefs.getString('moveSecret'),
      name = _prefs.getString('name') ?? '',
      botLevels = _readLevels(_prefs.getStringList('botLevels')),
      lastCode = _prefs.getString('lastCode') ?? '',
      owner = _prefs.getString('owner'),
      erasedAt = _prefs.getInt('erasedAt') ?? 0 {
    var key = deviceKey ?? _prefs.getString('deviceKey');
    if (deviceKey != null) _prefs.remove('deviceKey');
    if (key == null) {
      key = randomCode(52);
      _prefs
        ..setString('deviceKey', key)
        // Older versions showed this one to everybody in the room.
        ..remove('deviceId');
    }
    this.deviceKey = key;
    final saved = _prefs.getString('game');
    if (saved != null) {
      savedGame = HostSession.readSave(saved);
      if (savedGame == null) _prefs.remove('game');
    }
    final games = _prefs.getString('games');
    if (games != null) {
      try {
        _games = [
          for (final g in jsonDecode(games) as List)
            GameRecord.fromJson((g as Map).cast<String, dynamic>()),
        ];
      } catch (_) {
        // Unreadable statistics must not keep the app from opening.
        _prefs.remove('games');
      }
    }
  }

  /// Enough for years of play, small enough to load at once.
  static const maxGames = 500;

  final SharedPreferences _prefs;
  AppLanguage language;

  /// Light, dark, or whatever the phone uses.
  ThemeMode themeMode;

  /// Whether the dark theme is black instead of midnight blue.
  bool pureBlack;

  /// Whether the cards and signals of the game are heard, and its music.
  bool sounds, music;

  /// Whether the rest is picked up without a tap once nothing can be avoided.
  bool autoTake;

  /// Whether a card is played without a tap when it is the only one allowed.
  bool autoPlay;

  /// Whether the phone tells about messages and invitations of friends.
  bool notifications;

  /// Brings the friends of this phone into the Google account.
  String? moveSecret;
  String name;

  /// Of the three bots in the next game, in the order of play.
  List<BotLevel> botLevels;
  String lastCode;

  /// The account the statistics on this phone belong to, if any.
  String? owner;

  /// When the statistics were last erased, in milliseconds.
  int erasedAt;

  /// Secret. Lets a player get the same seat back, and nobody else.
  late final String deviceKey;
  Map<String, dynamic>? savedGame;
  List<GameRecord> _games = const [];

  Stats get stats => Stats(_games);

  void addGame(GameRecord game) {
    if (_games.any((g) => g.signature == game.signature)) return;
    final all = [..._games, game];
    _games = all.length > maxGames ? all.sublist(all.length - maxGames) : all;
    _saveGames();
    notifyListeners();
  }

  void _saveGames() => _prefs.setString(
    'games',
    jsonEncode([for (final g in _games) g.toJson()]),
  );

  void clearGames() {
    _games = const [];
    _prefs.remove('games');
    // Also for the copies in the account and on other phones.
    erasedAt = clock.now().millisecondsSinceEpoch;
    _prefs.setInt('erasedAt', erasedAt);
    notifyListeners();
  }

  /// Takes over what the account and this phone have together.
  void adopt({
    required String owner,
    required String name,
    required List<GameRecord> games,
    required int erasedAt,
  }) {
    this.owner = owner;
    this.name = name;
    this.erasedAt = erasedAt;
    _games = List.unmodifiable(games);
    _prefs
      ..setString('owner', owner)
      ..setString('name', name)
      ..setInt('erasedAt', erasedAt);
    _saveGames();
    notifyListeners();
  }

  /// After signing out: the games are safe in the account.
  void leaveAccount() {
    owner = null;
    erasedAt = 0;
    _games = const [];
    _prefs
      ..remove('owner')
      ..remove('erasedAt')
      ..remove('games');
    notifyListeners();
  }

  void setLanguage(AppLanguage value) {
    language = value;
    _prefs.setString('language', value.name);
    notifyListeners();
  }

  void setThemeMode(ThemeMode value) {
    themeMode = value;
    _prefs.setString('theme', value.name);
    notifyListeners();
  }

  void setPureBlack(bool value) {
    pureBlack = value;
    _prefs.setBool('pureBlack', value);
    notifyListeners();
  }

  void setSounds(bool value) {
    sounds = value;
    _prefs.setBool('sounds', value);
    notifyListeners();
  }

  void setMusic(bool value) {
    music = value;
    _prefs.setBool('music', value);
    notifyListeners();
  }

  void setAutoTake(bool value) {
    autoTake = value;
    _prefs.setBool('autoTake', value);
    notifyListeners();
  }

  void setAutoPlay(bool value) {
    autoPlay = value;
    _prefs.setBool('autoPlay', value);
    notifyListeners();
  }

  void setNotifications(bool value) {
    notifications = value;
    _prefs.setBool('notifications', value);
    notifyListeners();
  }

  void setMoveSecret(String? value) {
    moveSecret = value;
    if (value == null) {
      _prefs.remove('moveSecret');
    } else {
      _prefs.setString('moveSecret', value);
    }
  }

  void setName(String value) {
    name = value;
    _prefs.setString('name', value);
    notifyListeners();
  }

  static List<BotLevel> _readLevels(List<String>? names) => [
    for (var i = 0; i < 3; i++)
      BotLevel.values.asNameMap()[names?.elementAtOrNull(i)] ?? BotLevel.medium,
  ];

  void setBotLevel(int bot, BotLevel level) {
    botLevels = List.of(botLevels)..[bot] = level;
    _prefs.setStringList('botLevels', [for (final l in botLevels) l.name]);
    notifyListeners();
  }

  void setLastCode(String value) {
    lastCode = value;
    _prefs.setString('lastCode', value);
  }

  void saveGame(Map<String, dynamic>? game) {
    savedGame = game;
    if (game == null) {
      _prefs.remove('game');
    } else {
      _prefs.setString('game', jsonEncode(game));
    }
  }
}
