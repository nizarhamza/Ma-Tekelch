import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'session/session.dart' show randomCode;

/// The secret this phone is known by in the rooms, or null where it can only be
/// kept with the settings.
///
/// Android copies the settings to a new phone. Two phones with one key would
/// share a seat and its cards, so it is kept where nothing is copied from.
Future<String?> loadDeviceKey(SharedPreferences prefs) async {
  try {
    final key = await const MethodChannel('matekelch/device')
        // Version 0.8.0 had it in the settings.
        .invokeMethod<String>(
          'key',
          prefs.getString('deviceKey') ?? randomCode(52),
        );
    return key == null || key.isEmpty ? null : key;
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
}
