import 'dart:async';

import 'package:supabase/supabase.dart';

typedef Message = Map<String, dynamic>;

/// Carries messages between the phones that share a room code.
abstract class RoomTransport {
  /// Messages sent by the other devices, never our own.
  Stream<Message> get messages;

  /// False while the connection is lost. It is restored automatically.
  bool get connected;

  /// Fires each time a lost connection is back.
  Stream<void> get reconnected;

  /// Completes once connected, throws if the server cannot be reached.
  Future<void> open(String code);

  void send(Message message);

  Future<void> close();
}

/// Values come from supabase.json, see README.md.
class OnlineConfig {
  static const url = String.fromEnvironment('SUPABASE_URL');
  static const key = String.fromEnvironment('SUPABASE_KEY');
  static bool get isReady => url.startsWith('https://') && key.isNotEmpty;
}

/// Uses Supabase Realtime broadcast. No table or database rule is needed.
class SupabaseTransport implements RoomTransport {
  SupabaseTransport([
    this._ownClient,
    this.patience = const Duration(seconds: 15),
  ]);

  /// How long to keep trying to connect.
  final Duration patience;

  /// One connection for the whole app, unless a test brings its own.
  static SupabaseClient? _shared;
  final SupabaseClient? _ownClient;
  SupabaseClient get _client =>
      _ownClient ??
      (_shared ??= SupabaseClient(OnlineConfig.url, OnlineConfig.key)
        // The default of 25 s notices a dead connection far too late.
        ..realtime.heartbeatIntervalMs = 10000);

  final _messages = StreamController<Message>.broadcast();
  final _reconnected = StreamController<void>.broadcast();
  RealtimeChannel? _channel;
  bool _connected = false;

  /// Somebody waits in [open].
  Completer<void>? _first;

  @override
  Stream<Message> get messages => _messages.stream;

  @override
  bool get connected => _connected;

  @override
  Stream<void> get reconnected => _reconnected.stream;

  @override
  Future<void> open(String code) async {
    // The client goes on trying after an attempt that took too long.
    if (_channel != null) return _online(patience);
    final channel = _client.channel('yakel-$code');
    _channel = channel;
    channel
        .onBroadcast(
          event: 'm',
          callback: (raw) {
            final inner = raw['payload'];
            if (_messages.isClosed) return;
            _messages.add(inner is Map ? inner.cast<String, dynamic>() : raw);
          },
        )
        .subscribe((status, error) {
          if (_channel != channel) return;
          _connected = status == RealtimeSubscribeStatus.subscribed;
          final first = _first;
          if (_connected) {
            if (first != null && !first.isCompleted) {
              first.complete();
            } else if (!_reconnected.isClosed) {
              _reconnected.add(null);
            }
          } else if (status == RealtimeSubscribeStatus.closed) {
            // This one is over. The next attempt opens another.
            _channel = null;
            if (first != null && !first.isCompleted) {
              first.completeError(StateError(status.name));
            }
          }
          // After any other error the client tries again by itself.
        });
    await _online(patience);
  }

  /// Waits for the connection.
  Future<void> _online(Duration patience) {
    if (_connected) return Future.value();
    return (_first = Completer<void>()).future.timeout(patience);
  }

  @override
  void send(Message message) {
    // A lost message is repaired by the heartbeat, so errors are not fatal.
    _channel
        ?.sendBroadcastMessage(event: 'm', payload: message)
        .then<void>((_) {}, onError: (_) {});
  }

  @override
  Future<void> close() async {
    final channel = _channel;
    _channel = null;
    _connected = false;
    unawaited(_messages.close());
    unawaited(_reconnected.close());
    if (channel != null) await _client.removeChannel(channel);
  }
}
