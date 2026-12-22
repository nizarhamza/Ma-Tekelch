import 'dart:async';

import 'package:supabase/supabase.dart';

typedef Message = Map<String, dynamic>;

/// Carries messages between the phones that share a room code.
abstract class RoomTransport {
  /// Messages sent by the other devices, never our own.
  Stream<Message> get messages;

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
  SupabaseTransport([this._ownClient]);

  /// One connection for the whole app, unless a test brings its own.
  static SupabaseClient? _shared;
  final SupabaseClient? _ownClient;
  SupabaseClient get _client =>
      _ownClient ??
      (_shared ??= SupabaseClient(OnlineConfig.url, OnlineConfig.key));

  final _messages = StreamController<Message>.broadcast();
  RealtimeChannel? _channel;

  @override
  Stream<Message> get messages => _messages.stream;

  @override
  Future<void> open(String code) async {
    final connected = Completer<void>();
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
          if (connected.isCompleted) return;
          if (status == RealtimeSubscribeStatus.subscribed) {
            connected.complete();
          } else {
            connected.completeError(error ?? StateError(status.name));
          }
        });
    await connected.future.timeout(const Duration(seconds: 12));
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
    if (channel != null) await _client.removeChannel(channel);
    await _messages.close();
  }
}
