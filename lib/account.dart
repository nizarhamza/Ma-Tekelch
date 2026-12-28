import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'invite.dart';
import 'session/transport.dart';
import 'settings.dart';
import 'stats.dart';

class CloudUser {
  const CloudUser(this.id, {this.email = '', this.name = ''});
  final String id, email, name;
}

/// What an account keeps for its player.
class CloudData {
  const CloudData({required this.name, required this.games, this.erasedAt = 0});
  final String name;
  final List<GameRecord> games;

  /// Milliseconds. Older games were erased on purpose.
  final int erasedAt;
}

/// The service behind the sign-in button.
abstract class Cloud {
  CloudUser? get user;
  Stream<void> get changes;
  Future<void> start();

  /// Opens Google's page. False when the project has no Google sign-in yet.
  Future<bool> signIn();
  Future<void> signOut();
  Future<CloudData?> load();
  Future<void> save(CloudData data);
}

enum AccountProblem { notSetUp, failed }

/// Optional: signing in keeps the name and statistics on every phone of the
/// player. Without an account they stay on this phone, as before.
class Account extends ChangeNotifier {
  Account(this._settings, this._cloud);

  final Settings _settings;
  final Cloud _cloud;
  StreamSubscription<void>? _changes;
  Timer? _soon;
  bool _busy = false, _again = false;
  String _saved = '';
  int _settingsVersion = 0;
  AccountProblem? problem;

  /// Runs before the player leaves for Google's page.
  Future<void> Function()? beforeSignIn;

  CloudUser? get user => _cloud.user;
  bool get busy => _busy;

  Future<void> start() async {
    _changes = _cloud.changes.listen((_) {
      notifyListeners();
      unawaited(sync());
    });
    _settings.addListener(_settingsChanged);
    try {
      await _cloud.start();
    } catch (_) {
      return; // Without a connection the app works as without an account.
    }
    notifyListeners();
    await sync();
  }

  Future<void> signIn() async {
    problem = null;
    notifyListeners();
    try {
      await beforeSignIn?.call();
      if (!await _cloud.signIn()) problem = AccountProblem.notSetUp;
    } catch (_) {
      problem = AccountProblem.failed;
    }
    notifyListeners();
  }

  /// The statistics move out with the account, once they are safe there.
  Future<void> signOut() async {
    final safe = await sync();
    if (safe) _settings.leaveAccount();
    try {
      await _cloud.signOut();
    } catch (_) {
      problem = AccountProblem.failed;
    }
    notifyListeners();
  }

  String _describe(String name, List<GameRecord> games, int erasedAt) =>
      '$name|$erasedAt|${games.map((g) => g.signature.hashCode).join(',')}';

  void _settingsChanged() {
    _settingsVersion++;
    if (user == null) return;
    final now = _describe(
      _settings.name,
      _settings.stats.games,
      _settings.erasedAt,
    );
    if (now == _saved) return;
    _soon?.cancel();
    _soon = Timer(const Duration(seconds: 3), () => unawaited(sync()));
  }

  /// Joins what is on this phone with what is in the account. True when both
  /// are the same afterwards.
  Future<bool> sync() async {
    final user = _cloud.user;
    if (user == null) return false;
    if (_busy) {
      _again = true;
      return false;
    }
    _busy = true;
    problem = null;
    notifyListeners();
    var done = false;
    try {
      final remote = await _cloud.load();
      if (_cloud.user?.id != user.id) return false;
      // What another account left on this phone is not this player's.
      final foreign = _settings.owner != null && _settings.owner != user.id;
      final erasedAt = max(
        foreign ? 0 : _settings.erasedAt,
        remote?.erasedAt ?? 0,
      );
      final games = mergeGames([
        if (!foreign) ..._settings.stats.games,
        ...?remote?.games,
      ], erasedAt);
      final version = _settingsVersion;
      var name = foreign ? '' : _settings.name.trim();
      if (name.isEmpty) name = remote?.name ?? '';
      if (name.isEmpty) name = user.name.split(' ').first;
      if (name.length > 14) name = name.substring(0, 14);
      final merged = _describe(name, games, erasedAt);
      if (remote == null ||
          merged != _describe(remote.name, remote.games, remote.erasedAt)) {
        await _cloud.save(
          CloudData(name: name, games: games, erasedAt: erasedAt),
        );
      }
      if (_cloud.user?.id != user.id) return false;
      if (_settingsVersion != version) {
        _again = true; // The player changed something in the meantime.
        return false;
      }
      _saved = merged;
      _settings.adopt(
        owner: user.id,
        name: name,
        games: games,
        erasedAt: erasedAt,
      );
      done = true;
    } catch (_) {
      problem = AccountProblem.failed; // Tried again at the next change.
    } finally {
      _busy = false;
      if (_again) {
        _again = false;
        _soon?.cancel();
        _soon = Timer(const Duration(seconds: 1), () => unawaited(sync()));
      }
      notifyListeners();
    }
    return done;
  }

  @override
  void dispose() {
    _soon?.cancel();
    unawaited(_changes?.cancel());
    _settings.removeListener(_settingsChanged);
    super.dispose();
  }
}

/// One of each game, oldest first, without those erased.
List<GameRecord> mergeGames(Iterable<GameRecord> all, int erasedAt) {
  final bySignature = <String, GameRecord>{};
  for (final g in all) {
    if (g.date.millisecondsSinceEpoch <= erasedAt) continue;
    final known = bySignature[g.signature];
    if (known == null || g.date.isBefore(known.date)) {
      bySignature[g.signature] = g;
    }
  }
  final games = bySignature.values.toList()
    ..sort((a, b) => a.date.compareTo(b.date));
  return games.length > Settings.maxGames
      ? games.sublist(games.length - Settings.maxGames)
      : games;
}

/// Google sign-in and storage with Supabase, see supabase/setup.sql.
class SupabaseCloud implements Cloud {
  SupabaseClient get _client => Supabase.instance.client;

  /// Opens the session of this phone, once for everybody who needs it.
  static final Future<void> ready = () async {
    final storage = await PhoneStorage.open();
    await Supabase.initialize(
      url: OnlineConfig.url,
      publishableKey: OnlineConfig.key,
      authOptions: FlutterAuthClientOptions(localStorage: storage),
    );
  }();

  bool _started = false;
  final _changes = StreamController<void>.broadcast();

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<void> start() async {
    await ready;
    _started = true;
    String? last = user?.id;
    _client.auth.onAuthStateChange.listen((_) {
      if (user?.id == last) return;
      last = user?.id;
      _changes.add(null);
    }, onError: (_) {});
  }

  @override
  CloudUser? get user {
    final u = _started ? _client.auth.currentUser : null;
    // With friends but without Google, there is a user without an account.
    if (u == null || u.isAnonymous) return null;
    final meta = u.userMetadata ?? const {};
    return CloudUser(
      u.id,
      email: u.email ?? '',
      name: '${meta['given_name'] ?? meta['full_name'] ?? meta['name'] ?? ''}',
    );
  }

  @override
  Future<bool> signIn() async {
    final answer = await http
        .get(
          Uri.parse('${OnlineConfig.url}/auth/v1/settings'),
          headers: {'apikey': OnlineConfig.key},
        )
        .timeout(const Duration(seconds: 15));
    final external = (jsonDecode(answer.body) as Map)['external'] as Map;
    if (external['google'] != true) return false;
    final opened = await _client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: kIsWeb ? null : signInLink,
      authScreenLaunchMode: LaunchMode.externalApplication,
    );
    if (!opened) throw StateError('No browser');
    return true;
  }

  @override
  Future<void> signOut() => _client.auth.signOut(scope: SignOutScope.local);

  @override
  Future<CloudData?> load() async {
    final row = await _client
        .from('players')
        .select('name, games, erased_at')
        .eq('id', user!.id)
        .maybeSingle()
        .timeout(const Duration(seconds: 20));
    if (row == null) return null;
    return CloudData(
      name: row['name'] as String,
      games: [
        for (final g in row['games'] as List)
          GameRecord.fromJson((g as Map).cast<String, dynamic>()),
      ],
      erasedAt: row['erased_at'] as int,
    );
  }

  @override
  Future<void> save(CloudData data) => _client
      .from('players')
      .upsert({
        'id': user!.id,
        'name': data.name,
        'games': [for (final g in data.games) g.toJson()],
        'erased_at': data.erasedAt,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      })
      .timeout(const Duration(seconds: 30));
}

/// Keeps the session where Android copies nothing from. Two phones with one
/// session would throw each other out, and with it the friends of a player who
/// has no account to sign in to again.
class PhoneStorage extends LocalStorage {
  const PhoneStorage._();
  static const _channel = MethodChannel('matekelch/device');

  /// Null where there is no such place, for the usual one.
  static Future<LocalStorage?> open() async {
    try {
      await _channel.invokeMethod<String>('session');
      return const PhoneStorage._();
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> initialize() async {}
  @override
  Future<String?> accessToken() => _channel.invokeMethod<String>('session');
  @override
  Future<bool> hasAccessToken() async => await accessToken() != null;
  @override
  Future<void> persistSession(String persistSessionString) =>
      _channel.invokeMethod('setSession', persistSessionString);
  @override
  Future<void> removePersistedSession() =>
      _channel.invokeMethod('setSession', null);
}
