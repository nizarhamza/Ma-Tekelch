import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:flutter/foundation.dart';

import 'session.dart' show protocolVersion;
import 'transport.dart';

final _signer = DartEd25519();
final _exchange = DartX25519();
final _cipher = DartChacha20.poly1305Aead();
final _hash = DartHmac.sha256();

String _text(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
Uint8List _bytes(String text) => base64Url.decode(base64Url.normalize(text));

Future<List<int>> _derive(List<int> secret, String purpose) async =>
    (await _hash.calculateMac(
      utf8.encode(purpose),
      secretKey: SecretKey(secret),
    )).bytes;

typedef _ToSign = ({List<int> seed, String text});
typedef _ToCheck = ({String id, String text, String sign});

Future<String> _signText(_ToSign m) async => _text(
  (await _signer.sign(
    utf8.encode(m.text),
    keyPair: await _signer.newKeyPairFromSeed(m.seed),
  )).bytes,
);

Future<bool> _checkText(_ToCheck m) => _signer.verify(
  utf8.encode(m.text),
  signature: Signature(
    _bytes(m.sign),
    publicKey: SimplePublicKey(_bytes(m.id), type: KeyPairType.ed25519),
  ),
);

/// Runs a calculation that takes a slow phone longer than one picture.
typedef Worker =
    Future<R> Function<M, R>(Future<R> Function(M message) work, M message);

Future<R> _elsewhere<M, R>(Future<R> Function(M) work, M message) =>
    compute(work, message);

/// Who this phone is in one room. The same after a restart of the app, and
/// somebody else in another room, so that nobody can be followed around.
class RoomKey {
  RoomKey._(this.code, this._seed, this._box, this.id, this._boxPublic);

  /// [secret] never leaves this phone.
  static Future<RoomKey> of(String secret, String code) async {
    final seed = utf8.encode(secret);
    final signSeed = await _derive(seed, 'sign $code');
    final sign = await _signer.newKeyPairFromSeed(signSeed);
    final box = await _exchange.newKeyPairFromSeed(
      await _derive(seed, 'box $code'),
    );
    return RoomKey._(
      code,
      signSeed,
      box,
      _text((await sign.extractPublicKey()).bytes),
      _text((await box.extractPublicKey()).bytes),
    );
  }

  final String code;
  final List<int> _seed;
  final SimpleKeyPair _box;

  /// The public name of this phone. Only this phone can speak for it.
  final String id;
  final String _boxPublic;
}

/// Everybody who knows the code of a room can send there and listen. So every
/// message is signed by the phone it comes from, and carries its verified name
/// as `id`. What stands under `private`, by the name of a phone, can be read by
/// that phone only.
class SecureTransport implements RoomTransport {
  SecureTransport(this._inner, this._key, {this.worker = _elsewhere}) {
    _incoming = _inner.messages.listen((m) {
      // Checking costs time, which a flood must not take from the game.
      if (_waiting >= _maxWaiting) return;
      _waiting++;
      _reading = _reading.then((_) => _read(m)).whenComplete(() => _waiting--);
    });
  }

  static const _maxWaiting = 100, _maxLength = 64 * 1024, _maxPeers = 64;

  final RoomTransport _inner;
  final RoomKey _key;
  final Worker worker;
  final _messages = StreamController<Message>.broadcast();
  late final StreamSubscription<Message> _incoming;

  // One after the other, so that nothing overtakes.
  Future<void> _reading = Future.value(), _writing = Future.value();
  int _waiting = 0;

  /// Makes every message different, so that a copy of it can be recognised.
  int _count = Random.secure().nextInt(1 << 31);
  final _seen = <String>{};

  /// How to write privately to the others.
  final _boxes = <String, String>{};
  final _shared = <String, SecretKey>{};

  @override
  Stream<Message> get messages => _messages.stream;
  @override
  bool get connected => _inner.connected;
  @override
  Stream<void> get reconnected => _inner.reconnected;
  @override
  Future<void> open(String code) => _inner.open(code);

  @override
  void send(Message message) {
    if (_messages.isClosed) return;
    if (message['t'] == 'refused' && message['why'] == 'version') {
      // Phones with another version could not read it otherwise.
      _inner.send(message);
      return;
    }
    _writing = _writing.then((_) => _write(message));
  }

  Future<void> _write(Message message) async {
    try {
      final secrets = <String, String>{};
      for (final MapEntry(:key, :value)
          in (message['private'] as Map<String, Object?>? ?? const {})
              .entries) {
        final shared = await _sharedWith(key);
        // Without its key nothing is sent. The phone asks again, and its
        // question brings the key.
        if (shared == null) continue;
        final box = await _cipher.encrypt(
          utf8.encode(jsonEncode(value)),
          secretKey: shared,
          aad: utf8.encode('${_key.code} ${_key.id} $key'),
        );
        secrets[key] = _text(box.concatenation());
      }
      final text = jsonEncode({
        ...message,
        if (message.containsKey('private')) 'private': secrets,
        'id': _key.id,
        'box': _key._boxPublic,
        'count': _count++,
      });
      final sign = await worker(_signText, (
        seed: _key._seed,
        text: '${_key.code} $text',
      ));
      // As text, since the server may change the order of a map.
      _inner.send({'text': text, 'sign': sign});
    } catch (_) {
      return; // Lost like any other message. What matters is sent again.
    }
  }

  Future<void> _read(Message m) async {
    try {
      final text = m['text'], sign = m['sign'];
      if (text is! String || sign is! String) return _readOld(m);
      if (text.length > _maxLength) return;
      final message = (jsonDecode(text) as Map).cast<String, dynamic>();
      final id = message['id'] as String, box = message['box'] as String;
      final count = '$id ${message['count'] as int}';
      if (id == _key.id || _seen.contains(count)) return;
      final genuine = await worker(_checkText, (
        id: id,
        text: '${_key.code} $text',
        sign: sign,
      ));
      if (!genuine) return;
      _seen.add(count);
      if (_seen.length > 4096) _seen.remove(_seen.first);
      if (_boxes[id] != box) _shared.remove(id);
      _boxes
        ..remove(id)
        ..[id] = box;
      if (_boxes.length > _maxPeers) {
        _shared.remove(_boxes.keys.first);
        _boxes.remove(_boxes.keys.first);
      }
      final private = message['private'];
      if (private is Map) {
        final mine = private[_key.id];
        message['private'] = {
          if (mine is String) _key.id: await _open(id, mine),
        };
      }
      if (!_messages.isClosed) _messages.add(message);
    } catch (_) {
      return; // Not written by this app.
    }
  }

  /// Versions before 0.8.0 did not sign. The only thing to say to them, and to
  /// hear from them, is that one of the two apps has to be updated.
  void _readOld(Message m) {
    if (_messages.isClosed) return;
    final version = m['v'];
    if (m['t'] == 'join' && version is int && version < protocolVersion ||
        m['t'] == 'refused' && m['why'] == 'version') {
      _messages.add({'id': '', ...m});
    }
  }

  Future<Object?> _open(String from, String secret) async {
    final clear = await _cipher.decrypt(
      SecretBox.fromConcatenation(
        _bytes(secret),
        nonceLength: _cipher.nonceLength,
        macLength: _cipher.macAlgorithm.macLength,
      ),
      secretKey: (await _sharedWith(from))!,
      aad: utf8.encode('${_key.code} $from ${_key.id}'),
    );
    return jsonDecode(utf8.decode(clear));
  }

  Future<SecretKey?> _sharedWith(String id) async {
    final box = _boxes[id];
    if (box == null) return null;
    if (_shared[id] case final known?) return known;
    final secret = await _exchange.sharedSecretKey(
      keyPair: _key._box,
      remotePublicKey: SimplePublicKey(_bytes(box), type: KeyPairType.x25519),
    );
    return _shared[id] = SecretKey(
      await _derive(await secret.extractBytes(), 'room ${_key.code}'),
    );
  }

  @override
  Future<void> close() async {
    unawaited(_incoming.cancel());
    unawaited(_messages.close());
    // The last message may be a goodbye.
    await _writing;
    await _inner.close();
  }
}
