import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yakel/invite.dart';
import 'package:yakel/session/session.dart';
import 'package:yakel/session/voice.dart';
import 'package:yakel/session/voice_webrtc.dart';

import 'session_test.dart' show Hub, HubTransport, quickMove;

/// Stands in for WebRTC: a pair connects once both descriptions are known.
class FakeEngine implements VoiceEngine {
  FakeEngine({this.refuse = false, this.blocked = false});
  bool refuse, blocked, open = false;
  final peers = <FakePeer>[];
  int get alive => peers.where((p) => !p.closed).length;

  @override
  Future<void> openMic() async {
    if (refuse) throw StateError('refused');
    open = true;
  }

  @override
  Future<void> closeMic() async => open = false;

  @override
  Future<VoicePeer> createPeer({required bool sending}) async {
    final p = FakePeer(this);
    peers.add(p);
    return p;
  }

  @override
  Future<void> dispose() async {}
}

class FakePeer implements VoicePeer {
  FakePeer(this.engine);
  static final all = <String, FakePeer>{};
  final FakeEngine engine;
  late final name = 'peer${all.length}';
  FakePeer? other;
  bool closed = false, connected = false;

  @override
  void Function(bool)? onChange;

  @override
  Future<String> offer() async {
    all[name] = this;
    return name;
  }

  @override
  Future<String> answer(String offer) async {
    other = all[offer];
    all[name] = this;
    return name;
  }

  @override
  Future<void> accept(String answer) async {
    other = all[answer];
    if (engine.blocked || other!.closed) return;
    for (final p in [this, other!]) {
      p.connected = true;
      p.onChange?.call(true);
    }
  }

  @override
  Future<void> close() async => closed = true;
}

void main() {
  late Hub hub;
  late FakeAsync time;
  final sessions = <GameSession>[];
  final voices = <VoiceRoom>[];

  void wait(num seconds) =>
      time.elapse(Duration(milliseconds: (seconds * 1000).round()));

  HostSession host() {
    final s = HostSession.online(
      name: 'Host',
      code: 'ABCDE',
      transport: HubTransport(hub),
      think: quickMove,
    );
    sessions.add(s);
    unawaited(s.connect());
    return s;
  }

  GuestSession guest(String id, {HubTransport? via}) {
    final s = GuestSession(
      code: 'ABCDE',
      name: 'Guest $id',
      id: id,
      transport: via ?? HubTransport(hub),
    );
    sessions.add(s);
    unawaited(s.connect());
    return s;
  }

  VoiceRoom voiceOf(GameSession s, FakeEngine engine) {
    final v = VoiceRoom(s, engine);
    voices.add(v);
    return v;
  }

  void run(void Function() body) => fakeAsync((t) {
    time = t;
    hub = Hub();
    sessions.clear();
    voices.clear();
    FakePeer.all.clear();
    body();
    for (final v in voices) {
      v.dispose();
    }
    for (final s in sessions) {
      s.dispose();
    }
    t.elapse(const Duration(seconds: 1));
    expect(t.pendingTimers.where((x) => x.isPeriodic), isEmpty);
  });

  List<String> texts(GameSession s) => [for (final m in s.chat) m.text];

  group('invitations', () {
    test('a link leads back to its code', () {
      expect(codeFromLink(Uri.parse(inviteLink('AB2CD'))), 'AB2CD');
      expect(codeFromLink(Uri.parse('matekelch://join/AB2CD')), 'AB2CD');
      expect(codeFromLink(Uri.parse('matekelch://join/ab2cd')), 'AB2CD');
    });

    test('a scanned code is a link or the code itself', () {
      expect(codeFromQr(inviteLink('AB2CD')), 'AB2CD');
      expect(codeFromQr(' ab2cd '), 'AB2CD');
      for (final other in ['https://example.com/#AB2CD', 'WIFI:S:x;;', '']) {
        expect(codeFromQr(other), isNull, reason: other);
      }
    });

    test('other links are ignored', () {
      for (final link in [
        'matekelch://login?code=ABCDE',
        'matekelch://join/',
        'matekelch://join/ABCDEF',
        'matekelch://join/AB1CD', // 1 is never used in a code.
        'https://example.com/#AB2CD',
        invitePage,
      ]) {
        expect(codeFromLink(Uri.parse(link)), isNull, reason: link);
      }
    });
  });

  group('messages', () {
    test(
      'reach everybody once and in the same order on a bad network',
      () => run(() {
        final h = host();
        wait(1);
        final a = guest('a'), b = guest('b');
        wait(4);
        hub
          ..loss = 0.3
          ..delay = const Duration(milliseconds: 800)
          ..jitter = const Duration(seconds: 2);
        for (var i = 0; i < 12; i++) {
          a.say('a$i');
          if (i.isEven) h.say('h$i');
          if (i % 3 == 0) b.say('b$i');
          wait(3);
        }
        expect(a.chat.where((m) => m.text == 'a0'), hasLength(1));
        wait(60);
        expect(texts(h), hasLength(22));
        expect(texts(h).toSet(), hasLength(22));
        expect(texts(a), texts(h));
        expect(texts(b), texts(h));
        expect(a.chat.every((m) => m.sent), isTrue);
        final mine = h.chat.firstWhere((m) => m.text == 'a0');
        expect((mine.seat, mine.name), (1, 'Guest a'));
      }),
    );

    test(
      'show at once for the writer, marked until they arrive',
      () => run(() {
        final h = host();
        wait(1);
        final a = guest('a');
        wait(3);
        hub.loss = 1;
        a.say('  hello   there ');
        expect(a.chat.single.text, 'hello there');
        expect(a.chat.single.sent, isFalse);
        wait(3);
        expect(h.chat, isEmpty);
        hub.loss = 0;
        wait(3);
        expect(a.chat.single.sent, isTrue);
        expect(texts(h), ['hello there']);
      }),
    );

    test(
      'limits: length, floods, strangers, playing alone',
      () => run(() {
        final h = host();
        wait(1);
        final a = guest('a');
        wait(3);
        a.say('x' * 500);
        a.say('   ');
        wait(1);
        expect(h.chat.single.text, hasLength(maxChatLength));
        for (var i = 0; i < 15; i++) {
          a.say('flood $i');
        }
        wait(1);
        expect(h.chat.length, lessThanOrEqualTo(7));
        final rogue = HubTransport(hub);
        unawaited(rogue.open('ABCDE'));
        final before = h.chat.length;
        rogue
          ..send({'t': 'chat', 'id': 'nobody', 'n': 1, 'text': 'hi'})
          ..send({'t': 'chat', 'id': 'a', 'n': 'x', 'text': 'hi'})
          ..send({'t': 'chat', 'id': 'a', 'n': 5, 'text': 7});
        time.elapse(const Duration(milliseconds: 100));
        expect(h.chat, hasLength(before));
        final alone = HostSession.offline(name: 'Me', think: quickMove);
        sessions.add(alone);
        alone.say('anyone?');
        expect(alone.chat, isEmpty);
      }),
    );
  });

  group('voice', () {
    test(
      'who is sent away hears nothing more, and a stranger nothing at all',
      () => run(() {
        final h = host();
        wait(1);
        final a = guest('a');
        wait(3);
        final mic = FakeEngine();
        final vh = voiceOf(h, mic), va = voiceOf(a, FakeEngine());
        unawaited(vh.toggleMic());
        wait(5);
        expect(va.talking, {0});
        expect(mic.alive, 1);

        final rogue = HubTransport(hub);
        final offers = <Map<String, dynamic>>[];
        String? talker;
        rogue.messages.listen((m) {
          if (m['k'] == 'on') talker = m['from'] as String;
          if (m['k'] == 'offer') offers.add(m);
        });
        unawaited(rogue.open('ABCDE'));
        wait(4);
        rogue.send({
          't': 'voice',
          'id': 'nobody',
          'from': 'x',
          'k': 'want',
          'to': talker,
          'link': 1 << 50,
        });
        wait(4);
        expect(talker, isNotNull);
        expect(offers, isEmpty);
        expect(mic.alive, 1);

        h.remove(1);
        wait(8);
        expect(a.status, SessionStatus.removed);
        expect(vh.micOn, isTrue);
        expect(mic.alive, 0);
      }),
    );

    test(
      'an open mic is heard by everybody, and closing it ends all',
      () => run(() {
        final h = host();
        wait(1);
        final a = guest('a'), b = guest('b');
        wait(3);
        final engines = [for (var i = 0; i < 3; i++) FakeEngine()];
        final [vh, va, vb] = [
          for (final (i, s) in [h, a, b].indexed) voiceOf(s, engines[i]),
        ];
        expect(engines.every((e) => !e.open), isTrue, reason: 'off at first');
        unawaited(va.toggleMic());
        wait(2);
        expect(va.micOn, isTrue);
        expect(vh.talking, {1});
        expect(vb.talking, {1});
        expect(engines[1].peers.where((p) => p.connected), hasLength(2));
        expect(engines[0].peers.single.connected, isTrue);
        expect(engines[0].open, isFalse, reason: 'listening needs no mic');
        unawaited(vh.toggleMic());
        wait(2);
        expect(vb.talking, {0, 1});
        expect(va.talking, {0, 1});
        unawaited(va.toggleMic());
        wait(1);
        expect(vb.talking, {0});
        expect(engines[1].open, isFalse);
        unawaited(vh.closeMic());
        wait(20);
        expect(engines.map((e) => e.alive), [0, 0, 0]);
      }),
    );

    test(
      'the open mic follows its player to another seat',
      () => run(() {
        final h = host();
        wait(1);
        final a = guest('a');
        wait(3);
        final vh = voiceOf(h, FakeEngine()), va = voiceOf(a, FakeEngine());
        unawaited(va.toggleMic());
        wait(1);
        expect(vh.talking, {1});
        h.moveSeat(1, 3);
        wait(0.5);
        va.seatChanged(); // As the screen does.
        wait(0.5);
        expect(vh.talking, {3});
      }),
    );

    test(
      'connects although messages are lost and late',
      () => run(() {
        final h = host();
        wait(1);
        final a = guest('a');
        wait(3);
        hub
          ..loss = 0.3
          ..delay = const Duration(seconds: 1)
          ..jitter = const Duration(seconds: 1);
        final eh = FakeEngine(), ea = FakeEngine();
        voiceOf(h, eh);
        unawaited(voiceOf(a, ea).toggleMic());
        wait(60);
        expect(eh.peers.last.connected, isTrue);
        expect(eh.alive, 1);
        expect(ea.alive, 1);
      }),
    );

    test(
      'a broken connection is made again',
      () => run(() {
        final h = host();
        wait(1);
        final a = guest('a');
        wait(3);
        final eh = FakeEngine(), ea = FakeEngine();
        voiceOf(h, eh);
        unawaited(voiceOf(a, ea).toggleMic());
        wait(2);
        final first = eh.peers.single;
        first.onChange!(false);
        wait(5);
        expect(first.closed, isTrue);
        expect(eh.peers.last.connected, isTrue);
        expect([eh.alive, ea.alive], [1, 1]);
      }),
    );

    test(
      'says so when the network lets no sound through',
      () => run(() {
        final h = host();
        wait(1);
        final a = guest('a');
        wait(3);
        final eh = FakeEngine();
        final vh = voiceOf(h, eh);
        unawaited(voiceOf(a, FakeEngine(blocked: true)).toggleMic());
        wait(10);
        expect(vh.unreachable, isEmpty);
        wait(60);
        expect(vh.unreachable, {1});
        expect(eh.alive, lessThanOrEqualTo(1));
      }),
    );

    test(
      'refused microphone, muted sound, and a talker who vanishes',
      () => run(() {
        final h = host();
        wait(1);
        final wire = HubTransport(hub);
        final a = guest('a', via: wire);
        wait(3);
        final eh = FakeEngine(refuse: true);
        final vh = voiceOf(h, eh), va = voiceOf(a, FakeEngine());
        unawaited(vh.toggleMic());
        wait(1);
        expect((vh.micOn, vh.refused, vh.opening), (false, true, false));
        vh.toggleSound();
        unawaited(va.toggleMic());
        wait(10);
        expect(vh.talking, {1}, reason: 'still shown as talking');
        expect(eh.peers, isEmpty);
        vh.toggleSound();
        wait(4);
        expect(eh.peers.last.connected, isTrue);
        wire.offline = true;
        wait(25);
        expect(vh.talking, isEmpty);
        expect(eh.alive, 0);
      }),
    );

    test('the sound is asked for at a low rate', () {
      const sdp =
          'm=audio 9 UDP/TLS/RTP/SAVPF 111\r\na=rtpmap:111 opus/48000/2\r\n';
      const fmtp = 'a=fmtp:111 minptime=10;useinbandfec=1\r\n';
      for (final s in [lightVoice(sdp), lightVoice('$sdp$fmtp')]) {
        expect('maxaveragebitrate=20000'.allMatches(s), hasLength(1));
        expect('a=fmtp:111'.allMatches(s), hasLength(1));
        expect(s, endsWith('\r\n'));
      }
      expect(lightVoice('nothing here'), 'nothing here');
    });
  });
}
