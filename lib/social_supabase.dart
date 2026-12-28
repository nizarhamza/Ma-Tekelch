import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'account.dart';
import 'social.dart';

/// Friends in the Supabase project, see supabase/friends.sql.
class SupabaseSocial implements SocialCloud {
  SupabaseSocial([this._ownClient]);

  /// Only a test brings its own.
  final SupabaseClient? _ownClient;
  SupabaseClient get _client => _ownClient ?? Supabase.instance.client;
  final _changes = StreamController<void>.broadcast();
  final _nudges = StreamController<void>.broadcast();
  bool _started = false;
  RealtimeChannel? _channel;
  String? _heard;

  @override
  bool listening = false;
  @override
  Stream<void> get changes => _changes.stream;
  @override
  Stream<void> get nudges => _nudges.stream;
  @override
  String? get userId => _started ? _client.auth.currentUser?.id : null;
  @override
  bool get anonymous => _client.auth.currentUser?.isAnonymous ?? false;

  @override
  Future<void> start() async {
    if (_ownClient == null) await SupabaseCloud.ready;
    _started = true;
    _client.auth.onAuthStateChange.listen((_) => _look(), onError: (_) {});
    _look();
  }

  void _look() {
    if (userId == _heard) return;
    _heard = userId;
    _changes.add(null);
    unawaited(_listen());
  }

  /// The channel only says that there is news. What it is, only the functions
  /// tell, to those who may know.
  Future<void> _listen() async {
    final old = _channel, id = userId;
    _channel = null;
    listening = false;
    if (old != null) await _client.removeChannel(old);
    if (id == null || id != userId || _channel != null) return;
    final channel = _client.channel(
      'social:$id',
      opts: const RealtimeChannelConfig(private: true),
    );
    _channel = channel;
    channel
        .onBroadcast(event: 'news', callback: (_) => _nudges.add(null))
        .subscribe((status, _) {
          if (_channel != channel) return;
          final now = status == RealtimeSubscribeStatus.subscribed;
          // Something may have happened in the meantime.
          if (now && !listening) _nudges.add(null);
          listening = now;
        });
  }

  @override
  Future<void> signIn() async {
    try {
      await _client.auth.signInAnonymously().timeout(
        const Duration(seconds: 20),
      );
    } on AuthException catch (e) {
      throw SocialException(switch (e.code) {
        'anonymous_provider_disabled' ||
        'signup_disabled' => SocialProblem.notSetUp,
        'over_request_rate_limit' => SocialProblem.tooFast,
        _ => SocialProblem.offline,
      });
    } on Exception {
      throw const SocialException(SocialProblem.offline);
    }
  }

  @override
  Future<void> signOut() => _client.auth.signOut(scope: SignOutScope.local);

  @override
  Future<Object?> call(
    String function, [
    Map<String, Object?> args = const {},
  ]) async {
    try {
      return await _client
          .rpc<Object?>(function, params: args)
          .timeout(const Duration(seconds: 20));
    } on PostgrestException catch (e) {
      throw SocialException(switch (e.message) {
        'social:slow' => SocialProblem.tooFast,
        'social:full' => SocialProblem.full,
        'social:stranger' => SocialProblem.notFriends,
        'social:gone' => SocialProblem.gone,
        // The function does not exist.
        _ when e.code == 'PGRST202' => SocialProblem.notSetUp,
        // The server is busy, or the session has to be renewed.
        _ when RegExp(r'^(5\d\d|401|PGRST[03]\d\d)$').hasMatch(e.code ?? '') =>
          SocialProblem.offline,
        // Anything else would be refused again.
        _ => SocialProblem.gone,
      });
    } on Exception {
      throw const SocialException(SocialProblem.offline);
    }
  }
}
