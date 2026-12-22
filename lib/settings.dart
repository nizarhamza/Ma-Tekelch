import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'session/session.dart';
import 'ui/strings.dart';

/// What the phone remembers between two launches.
class Settings extends ChangeNotifier {
  Settings(this._prefs)
    : language =
          AppLanguage.values.asNameMap()[_prefs.getString('language')] ??
          AppLanguage.forDevice(
            WidgetsBinding.instance.platformDispatcher.locale,
          ),
      name = _prefs.getString('name') ?? '',
      lastCode = _prefs.getString('lastCode') ?? '' {
    var id = _prefs.getString('deviceId');
    if (id == null) {
      id = randomCode(20);
      _prefs.setString('deviceId', id);
    }
    deviceId = id;
    final saved = _prefs.getString('game');
    if (saved != null) {
      try {
        savedGame = jsonDecode(saved) as Map<String, dynamic>;
      } on FormatException {
        _prefs.remove('game');
      }
    }
  }

  final SharedPreferences _prefs;
  AppLanguage language;
  String name;
  String lastCode;

  /// Lets a guest get the same seat back after a disconnection.
  late final String deviceId;
  Map<String, dynamic>? savedGame;

  void setLanguage(AppLanguage value) {
    language = value;
    _prefs.setString('language', value.name);
    notifyListeners();
  }

  void setName(String value) {
    name = value;
    _prefs.setString('name', value);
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
