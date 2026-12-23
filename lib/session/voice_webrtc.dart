import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'voice.dart';

/// Sound between phones with WebRTC. It is encrypted and does not pass
/// through a server, unless a relay (TURN) is configured and needed.
class WebRtcEngine implements VoiceEngine {
  /// One address or several, separated by commas.
  static const _turnUrl = String.fromEnvironment('TURN_URL');
  static const _turnUser = String.fromEnvironment('TURN_USER');
  static const _turnPassword = String.fromEnvironment('TURN_PASSWORD');

  static final _config = <String, dynamic>{
    'iceServers': [
      {
        'urls': [
          'stun:stun.l.google.com:19302',
          'stun:stun.cloudflare.com:3478',
        ],
      },
      if (_turnUrl != '')
        {
          'urls': [for (final url in _turnUrl.split(',')) url.trim()],
          'username': _turnUser,
          'credential': _turnPassword,
        },
    ],
    // For tests: prove that the relay alone is enough.
    if (const bool.fromEnvironment('TURN_ONLY')) 'iceTransportPolicy': 'relay',
  };

  MediaStream? _mic;
  bool _routed = false;

  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// The phone lies on the table: loudspeaker, unless a headset is connected.
  Future<void> _useLoudspeaker() async {
    if (_routed || !_android) return;
    _routed = true;
    await Helper.setSpeakerphoneOnButPreferBluetooth();
  }

  @override
  Future<void> openMic() async {
    _mic = await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': false,
    });
    await _useLoudspeaker();
  }

  @override
  Future<void> closeMic() async {
    final mic = _mic;
    _mic = null;
    if (mic == null) return;
    for (final track in mic.getTracks()) {
      await track.stop();
    }
    await mic.dispose();
  }

  @override
  Future<VoicePeer> createPeer({required bool sending}) async {
    final connection = await createPeerConnection(_config);
    final peer = _WebRtcPeer(connection);
    if (sending) {
      final mic = _mic;
      if (mic == null) {
        await peer.close();
        throw StateError('The microphone is closed');
      }
      await connection.addTransceiver(
        track: mic.getAudioTracks().first,
        init: RTCRtpTransceiverInit(
          direction: TransceiverDirection.SendOnly,
          streams: [mic],
        ),
      );
    } else {
      await _useLoudspeaker();
    }
    return peer;
  }

  @override
  Future<void> dispose() async {
    await closeMic();
    if (_routed) await Helper.clearAndroidCommunicationDevice();
    _routed = false;
  }
}

class _WebRtcPeer implements VoicePeer {
  _WebRtcPeer(this._connection) {
    _connection
      ..onIceCandidate = (candidate) {
        // The address seen from the internet, or the relay if there is one,
        // comes last. Waiting for every other network takes seconds.
        const last = WebRtcEngine._turnUrl == '' ? 'typ srflx' : 'typ relay';
        if (candidate.candidate?.contains(last) ?? false) {
          _enough ??= Timer(const Duration(milliseconds: 300), _haveAddresses);
        }
      }
      ..onIceGatheringState = (state) {
        if (state == RTCIceGatheringState.RTCIceGatheringStateComplete) {
          _haveAddresses();
        }
      }
      ..onConnectionState = (state) {
        switch (state) {
          case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
            _lost?.cancel();
            onChange?.call(true);
          case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
            onChange?.call(false);
          case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
            // Often comes back by itself on a weak signal.
            _lost?.cancel();
            _lost = Timer(
              const Duration(seconds: 8),
              () => onChange?.call(false),
            );
          default:
            break;
        }
      }
      ..onTrack = (event) => unawaited(_play(event));
  }

  final RTCPeerConnection _connection;
  final _gathered = Completer<void>();
  Timer? _lost, _enough;
  RTCVideoRenderer? _webSound;
  bool _closed = false;

  @override
  void Function(bool connected)? onChange;

  void _haveAddresses() {
    if (!_gathered.isCompleted) _gathered.complete();
  }

  /// Android plays incoming sound by itself, a browser needs an element.
  Future<void> _play(RTCTrackEvent event) async {
    if (!kIsWeb || event.streams.isEmpty) return;
    final renderer = RTCVideoRenderer();
    await renderer.initialize();
    if (_closed) return renderer.dispose();
    _webSound = renderer..srcObject = event.streams.first;
  }

  /// The description with the addresses this phone can be reached at. One
  /// larger message survives a poor connection better than many small ones.
  Future<String> _described(RTCSessionDescription description) async {
    await _connection.setLocalDescription(description);
    await _gathered.future.timeout(
      const Duration(seconds: 3),
      onTimeout: () {},
    );
    return (await _connection.getLocalDescription())!.sdp!;
  }

  @override
  Future<String> offer() async =>
      _described(await _connection.createOffer(const {}));

  @override
  Future<String> answer(String offer) async {
    await _connection.setRemoteDescription(
      RTCSessionDescription(offer, 'offer'),
    );
    return _described(await _connection.createAnswer(const {}));
  }

  @override
  Future<void> accept(String answer) => _connection.setRemoteDescription(
    RTCSessionDescription(lightVoice(answer), 'answer'),
  );

  @override
  Future<void> close() async {
    _closed = true;
    _lost?.cancel();
    _enough?.cancel();
    _haveAddresses();
    await _webSound?.dispose();
    await _connection.close();
    await _connection.dispose();
  }
}

/// Asks the sender for speech quality at a low rate, almost nothing during
/// silence, and protection against lost packets.
String lightVoice(String sdp) {
  final opus = RegExp(
    r'a=rtpmap:(\d+) opus/',
    caseSensitive: false,
  ).firstMatch(sdp)?.group(1);
  if (opus == null) return sdp;
  const wanted = 'maxaveragebitrate=20000;usedtx=1;useinbandfec=1;stereo=0';
  final line = RegExp('a=fmtp:$opus [^\r\n]*');
  return line.hasMatch(sdp)
      ? sdp.replaceFirst(line, 'a=fmtp:$opus minptime=10;$wanted')
      : sdp.replaceFirstMapped(
          RegExp('a=rtpmap:$opus [^\r\n]*\r?\n'),
          (m) => '${m[0]}a=fmtp:$opus $wanted\r\n',
        );
}
