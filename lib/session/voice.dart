import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import '../steady.dart';
import 'session.dart' show GameSession, randomCode;
import 'transport.dart';

/// One sound connection in one direction, from an open mic to a listener.
abstract class VoicePeer {
  /// True once sound can pass, false when the connection failed.
  void Function(bool connected)? onChange;

  Future<String> offer();
  Future<String> answer(String offer);
  Future<void> accept(String answer);
  Future<void> close();
}

/// The part that touches the microphone and the network.
abstract class VoiceEngine {
  /// Throws when the player refuses access to the microphone.
  Future<void> openMic();
  Future<void> closeMic();
  Future<VoicePeer> createPeer({required bool sending});
  Future<void> dispose();
}

/// Open microphones in a room.
///
/// The sound goes straight from phone to phone. The room channel only carries
/// the few messages needed to connect, and each of them is repeated until it
/// is answered: a talker announces itself (on), a listener asks for the sound
/// (want), the talker describes the connection (offer), the listener agrees
/// (answer).
class VoiceRoom extends ChangeNotifier {
  VoiceRoom(this._session, this._engine) : _transport = _session.transport! {
    _incoming = _transport.messages.listen(_receive);
  }

  static const announceEvery = Duration(seconds: 3);
  static const _forgetAfter = Duration(seconds: 15);
  static const _giveUpAfter = Duration(seconds: 20);

  final RoomTransport _transport;
  final VoiceEngine _engine;
  final GameSession _session;
  final _me = randomCode(10);
  late final StreamSubscription<Message> _incoming;
  Timer? _timer;
  bool _closed = false;
  int _lastId = clock.now().millisecondsSinceEpoch;

  /// The public name behind each connection that was heard of.
  final _names = <String, String>{};

  final _talkers = <String, _Talker>{};
  final _listeners = <String, _Listener>{};

  bool _micOn = false, _opening = false, _refused = false, _muted = false;

  /// This player's microphone is open.
  bool get micOn => _micOn;
  bool get opening => _opening;

  /// The last attempt failed, usually because access was refused.
  bool get refused => _refused;

  /// This player does not want to hear the others.
  bool get muted => _muted;

  /// Seats whose microphone is open.
  Set<int> get talking => {
    for (final t in _talkers.values) t.seat,
    if (_micOn) ?_session.seat,
  };

  /// Seats whose sound does not get through, even after several attempts.
  Set<int> get unreachable => {
    for (final t in _talkers.values)
      if (!t.connected && t.failures >= 2) t.seat,
  };

  Future<void> toggleMic() => _micOn ? closeMic() : _openMic();

  Future<void> _openMic() async {
    if (_opening || _closed) return;
    _opening = true;
    _refused = false;
    notifyListeners();
    try {
      await _engine.openMic();
      if (_closed) {
        await _engine.closeMic();
        return;
      }
      _micOn = true;
      _announce();
      _keepTime();
    } catch (_) {
      _refused = true;
    } finally {
      _opening = false;
      if (!_closed) notifyListeners();
    }
  }

  Future<void> closeMic() async {
    if (!_micOn) return;
    _micOn = false;
    _send({'k': 'off'});
    for (final l in _listeners.values) {
      _drop(l.peer);
    }
    _listeners.clear();
    if (!_closed) notifyListeners();
    await _engine.closeMic();
  }

  void toggleSound() {
    _muted = !_muted;
    for (final t in _talkers.values) {
      if (_muted) {
        _restart(t);
      } else {
        _want(t);
      }
    }
    notifyListeners();
  }

  /// Ends every connection. The room itself goes on.
  Future<void> hangUp() async {
    if (_closed) return;
    final mic = closeMic();
    _closed = true;
    _timer?.cancel();
    unawaited(_incoming.cancel());
    for (final t in _talkers.values) {
      _drop(t.peer);
    }
    _talkers.clear();
    await mic;
    await _engine.dispose();
  }

  @override
  void dispose() {
    unawaited(hangUp());
    super.dispose();
  }

  void _send(Message m) =>
      _transport.send({'t': 'voice', 'id': _session.id, 'from': _me, ...m});

  /// The description of a connection holds the address of this phone, so only
  /// the one it is for can read it.
  void _describe(String kind, String to, int id, String? sdp) {
    final name = _names[to];
    if (name == null) return;
    _send({
      'k': kind,
      'to': to,
      'link': id,
      'private': {name: sdp},
    });
  }

  void _announce() => _send({'k': 'on'});

  /// The host moved this player to another seat.
  void seatChanged() {
    if (_closed) return;
    if (_micOn) _announce();
    notifyListeners();
  }

  void _drop(VoicePeer? peer) {
    if (peer == null) return;
    peer.onChange = null;
    unawaited(peer.close());
  }

  void _keepTime() => _timer ??= Timer.periodic(announceEvery, (_) {
    if (_micOn) _announce();
    final now = steadyNow();
    bool left(String device) =>
        _session.seats.isNotEmpty &&
        _session.seatOf(_names[device] ?? '') == null;
    final gone = [
      for (final MapEntry(:key, value: t) in _talkers.entries)
        if (now.difference(t.heard) > _forgetAfter || left(key)) key,
    ];
    // Somebody who left, or was sent away, must not go on listening.
    for (final key in [..._listeners.keys.where(left)]) {
      _drop(_listeners.remove(key)?.peer);
    }
    for (final key in gone) {
      _drop(_talkers.remove(key)?.peer);
    }
    for (final t in _talkers.values) {
      if (t.connected || t.asked == null) continue;
      if (now.difference(t.asked!) > _giveUpAfter) {
        t.failures++;
        _restart(t);
        _want(t);
      }
    }
    if (gone.isNotEmpty) notifyListeners();
    if (!_micOn && _talkers.isEmpty) {
      _timer?.cancel();
      _timer = null;
    }
  });

  void _restart(_Talker t) {
    _drop(t.peer);
    t
      ..peer = null
      ..answer = null
      ..connected = false
      ..asked = null
      ..id = ++_lastId;
  }

  void _want(_Talker t) {
    if (_muted || t.connected) return;
    t.asked ??= steadyNow();
    _send({'k': 'want', 'to': t.device, 'link': t.id});
  }

  void _receive(Message m) {
    if (_closed || m['t'] != 'voice') return;
    final from = m['from'];
    final name = m['id'];
    if (from is! String || name is! String) return;
    // Only who plays here is heard, and can listen. Nobody can use the
    // connection of somebody else.
    final seat = _session.seatOf(name);
    if (seat == null || (_names[from] ?? name) != name) return;
    if (_names.length > 50) _names.clear();
    _names[from] = name;
    if (m['k'] == 'on') {
      _heardTalker(from, seat);
      return;
    }
    if (m['k'] == 'off') {
      final t = _talkers.remove(from);
      _drop(t?.peer);
      if (t != null) notifyListeners();
      return;
    }
    final id = m['link'], private = m['private'];
    if (m['to'] != _me || id is! int) return;
    final sdp = private is Map ? private[_session.id] : null;
    switch (m['k']) {
      case 'want' when _micOn:
        unawaited(_offerTo(from, id));
      case 'offer' when sdp is String:
        unawaited(_answer(from, id, sdp));
      case 'answer' when sdp is String:
        unawaited(_accept(from, id, sdp));
    }
  }

  void _heardTalker(String from, int seat) {
    var t = _talkers[from];
    if (t == null) {
      if (_talkers.length >= 6) return;
      t = _talkers[from] = _Talker(from, seat, ++_lastId);
      _keepTime();
      notifyListeners();
    } else if (t.seat != seat) {
      t.seat = seat;
      notifyListeners();
    }
    t.heard = steadyNow();
    _want(t);
  }

  Future<void> _offerTo(String to, int id) async {
    final known = _listeners[to];
    if (known != null && known.id >= id) {
      // Asked again: the offer may have been lost.
      if (known.id == id && known.offer != null && !known.accepted) {
        _describe('offer', to, id, known.offer);
      }
      return;
    }
    if (known == null && _listeners.length >= 6) return;
    _drop(known?.peer);
    final l = _listeners[to] = _Listener(id);
    bool current() => !_closed && identical(_listeners[to], l);
    try {
      final peer = await _engine.createPeer(sending: true);
      if (!current()) return _drop(peer);
      l.peer = peer;
      peer.onChange = (connected) {
        if (connected || !current()) return;
        // The listener notices as well, and asks again.
        _listeners.remove(to);
        _drop(peer);
      };
      l.offer = await peer.offer();
      if (current()) {
        _describe('offer', to, id, l.offer);
      }
    } catch (_) {
      if (current()) _listeners.remove(to);
      _drop(l.peer);
    }
  }

  Future<void> _answer(String from, int id, String offer) async {
    final t = _talkers[from];
    if (t == null || t.id != id || _muted) return;
    if (t.peer != null || t.creating == id) {
      if (t.answer != null && !t.connected) {
        _describe('answer', from, id, t.answer);
      }
      return;
    }
    t.creating = id;
    bool current() => !_closed && identical(_talkers[from], t) && t.id == id;
    VoicePeer? peer;
    try {
      peer = await _engine.createPeer(sending: false);
      if (!current()) return _drop(peer);
      t.peer = peer;
      peer.onChange = (connected) {
        if (!current()) return;
        if (connected) {
          t
            ..connected = true
            ..failures = 0;
        } else {
          if (!t.connected) t.failures++;
          _restart(t);
          _want(t);
        }
        notifyListeners();
      };
      final answer = await peer.answer(offer);
      if (!current()) return;
      t.answer = answer;
      _describe('answer', from, id, answer);
    } catch (_) {
      if (current()) {
        t.failures++;
        _restart(t); // The next announcement asks again.
      } else {
        _drop(peer);
      }
    }
  }

  Future<void> _accept(String from, int id, String answer) async {
    final l = _listeners[from];
    if (l == null || l.id != id || l.accepted || l.peer == null) return;
    l.accepted = true;
    try {
      await l.peer!.accept(answer);
    } catch (_) {
      if (identical(_listeners[from], l)) _listeners.remove(from);
      _drop(l.peer);
    }
  }
}

/// Somebody else's open microphone.
class _Talker {
  _Talker(this.device, this.seat, this.id);
  final String device;
  int seat;

  /// Of the current attempt to connect.
  int id;
  int? creating;
  int failures = 0;
  DateTime heard = steadyNow();
  DateTime? asked;
  VoicePeer? peer;
  String? answer;
  bool connected = false;
}

/// Somebody who hears this phone's microphone.
class _Listener {
  _Listener(this.id);
  final int id;
  VoicePeer? peer;
  String? offer;
  bool accepted = false;
}
