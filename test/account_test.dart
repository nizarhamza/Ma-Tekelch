import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yakel/account.dart';
import 'package:yakel/settings.dart';
import 'package:yakel/stats.dart';
import 'package:yakel/updater.dart';

/// Rows by user, shared by the "phones" of a test.
class FakeCloud implements Cloud {
  FakeCloud(this.rows);
  final Map<String, CloudData> rows;
  final _changes = StreamController<void>.broadcast(sync: true);
  bool offline = false, ready = true;
  int saves = 0;
  Future<void>? slow;

  @override
  CloudUser? user;
  @override
  Stream<void> get changes => _changes.stream;
  @override
  Future<void> start() async {}
  @override
  Future<bool> signIn() async => ready;

  void become(CloudUser? next) {
    user = next;
    _changes.add(null);
  }

  @override
  Future<void> signOut() async => become(null);
  @override
  Future<CloudData?> load() async {
    if (offline) throw const SocketException('offline');
    return rows[user!.id];
  }

  @override
  Future<void> save(CloudData data) async {
    if (offline) throw const SocketException('offline');
    saves++;
    if (slow != null) await slow;
    rows[user!.id] = data;
  }
}

GameRecord game(int day) => GameRecord(
  date: DateTime(2026, 12, day),
  signature: 'game $day',
  score: 700 + day,
  place: 1,
  online: false,
  eatenByMode: const [1, 2, 3, 4, 5],
);

Future<Settings> phone({List<int> days = const [], String name = ''}) async {
  SharedPreferences.setMockInitialValues({'name': name});
  final s = Settings(await SharedPreferences.getInstance());
  for (final d in days) {
    s.addGame(game(d));
  }
  return s;
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

List<int> days(Settings s) => [for (final g in s.stats.games) g.date.day];

const sami = CloudUser('1', email: 'sami@example.com', name: 'Sami Ben');
const lina = CloudUser('2', email: 'lina@example.com', name: 'Lina');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('account', () {
    test('joins the games of two phones and brings the name along', () async {
      final rows = <String, CloudData>{};
      final one = await phone(days: [1, 3], name: 'Hamma');
      final cloud = FakeCloud(rows);
      final a = Account(one, cloud);
      await a.start();
      expect(rows, isEmpty, reason: 'nothing leaves without signing in');
      cloud.become(sami);
      await settle();
      expect(rows['1']!.name, 'Hamma');

      final two = await phone(days: [2, 3]);
      final cloud2 = FakeCloud(rows)..user = sami;
      final b = Account(two, cloud2);
      await b.start();
      expect(days(two), [1, 2, 3]);
      expect(two.name, 'Hamma');
      expect(rows['1']!.games, hasLength(3));
      await b.sync();
      expect(cloud2.saves, 1, reason: 'nothing new, nothing sent');
      a.dispose();
      b.dispose();
    });

    test('takes the first name from Google when none was typed', () async {
      final s = await phone();
      final a = Account(s, FakeCloud({})..user = sami);
      await a.start();
      expect(s.name, 'Sami');
      a.dispose();
    });

    test('erased statistics do not come back from the account', () async {
      final rows = {
        '1': CloudData(name: 'S', games: [game(1), game(2)]),
      };
      final s = await phone();
      final a = Account(s, FakeCloud(rows)..user = sami);
      await a.start();
      expect(days(s), [1, 2]);
      s
        ..clearGames()
        ..erasedAt = DateTime(2026, 12, 20).millisecondsSinceEpoch;
      await a.sync();
      expect(days(s), isEmpty);
      expect(rows['1']!.games, isEmpty);
      s.addGame(game(25));
      await a.sync();
      expect(days(s), [25]);
      a.dispose();
    });

    test('two people on one phone keep their games apart', () async {
      final rows = <String, CloudData>{};
      final s = await phone(days: [1], name: 'Sami');
      final cloud = FakeCloud(rows)..user = sami;
      final a = Account(s, cloud);
      await a.start();
      await a.signOut();
      expect(days(s), isEmpty);
      expect(rows['1']!.games, hasLength(1));

      // Signed out without a connection: the games wait on the phone.
      cloud.become(sami);
      await settle();
      s.addGame(game(5));
      cloud.offline = true;
      await a.signOut();
      expect(days(s), [1, 5]);
      cloud.offline = false;
      cloud.become(lina);
      await settle();
      expect(days(s), isEmpty, reason: 'they are not Lina\'s');
      expect(s.name, 'Lina');
      expect(rows['2']!.games, isEmpty);
      a.dispose();
    });

    test('typing during a slow save is not overwritten', () async {
      final rows = <String, CloudData>{};
      final s = await phone(name: 'Sa');
      final gate = Completer<void>();
      final cloud = FakeCloud(rows)..slow = gate.future;
      final a = Account(s, cloud);
      await a.start();
      cloud.become(sami);
      await settle();
      s.setName('Samir');
      gate.complete();
      await settle();
      expect(s.name, 'Samir');
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      expect(rows['1']!.name, 'Samir');
      a.dispose();
    });

    test('problems are told, and the app goes on', () async {
      final s = await phone(days: [1]);
      final cloud = FakeCloud({})..ready = false;
      final a = Account(s, cloud);
      await a.start();
      await a.signIn();
      expect(a.problem, AccountProblem.notSetUp);
      cloud
        ..offline = true
        ..become(sami);
      await settle();
      expect(a.problem, AccountProblem.failed);
      expect(days(s), [1]);
      a.dispose();
    });
  });

  group('update', () {
    final file = List.generate(5000, (i) => i % 251);
    Map<String, dynamic> latest(String version, {String? digest}) => {
      'tag_name': 'v$version',
      'assets': [
        for (final kind in ['phone', 'universal'])
          {
            'name': 'ma-tekelch-$version-$kind.apk',
            'size': file.length,
            'digest': digest ?? 'sha256:${sha256.convert(file)}',
            'browser_download_url': 'https://github.com/x/$kind.apk',
          },
      ],
    };

    test('compares versions as numbers', () {
      expect(isNewer('0.10.0', '0.9.9'), isTrue);
      expect(isNewer('0.4.0', '0.4.0'), isFalse);
      expect(isNewer('0.3.9', '0.4.0'), isFalse);
      expect(isNewer('1.0', '0.9.9+4'), isTrue);
    });

    test('picks the same kind of file, from GitHub only', () {
      Release? find(Map<String, dynamic> m, {bool phone = true}) =>
          findUpdate(m, installed: '0.3.0', phoneFile: phone);
      expect('${find(latest('0.4.0'))!.url}', endsWith('phone.apk'));
      expect(
        '${find(latest('0.4.0'), phone: false)!.url}',
        endsWith('universal.apk'),
      );
      expect(find(latest('0.3.0')), isNull);
      expect(find(latest('0.4.0', digest: 'null')), isNull);
      final elsewhere = latest('0.4.0');
      for (final a in elsewhere['assets'] as List) {
        a['browser_download_url'] = 'https://example.com/a-phone.apk';
      }
      expect(find(elsewhere), isNull);
    });

    late Directory folder;
    final calls = <MethodCall>[];
    const channel = MethodChannel('matekelch/update');
    setUp(() {
      calls.clear();
      folder = Directory.systemTemp.createTempSync('update');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return call.method == 'info'
                ? {'version': '0.3.0', 'code': 2003, 'folder': folder.path}
                : null;
          });
    });
    tearDown(() => folder.deleteSync(recursive: true));

    test(
      'a download that is cut continues, and is then installed',
      () async {
        final ranges = <String?>[];
        final client = MockClient.streaming((request, _) async {
          if (request.url.host == 'api.github.com') {
            return http.StreamedResponse(
              Stream.value(utf8.encode(jsonEncode(latest('0.4.0')))),
              200,
            );
          }
          final range = request.headers['Range'];
          ranges.add(range);
          final from = range == null
              ? 0
              : int.parse(RegExp(r'\d+').firstMatch(range)![0]!);
          Stream<List<int>> body() async* {
            yield file.sublist(from, (from + 2000).clamp(0, file.length));
            if (from + 2000 < file.length) {
              throw const SocketException('cut');
            }
          }

          return http.StreamedResponse(body(), range == null ? 200 : 206);
        });
        final u = Updater(client: client, channel: channel, supported: true);
        await u.check();
        expect(u.state, UpdateState.available);
        expect(u.release!.version, '0.4.0');
        await u.install();
        expect(ranges, [null, 'bytes=2000-', 'bytes=4000-']);
        expect(u.state, UpdateState.installing);
        expect(calls.last.method, 'install');
        expect(File(calls.last.arguments as String).readAsBytesSync(), file);
        u.dispose();
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );

    test('a damaged file is never installed', () async {
      final client = MockClient((request) async {
        return request.url.host == 'api.github.com'
            ? http.Response(jsonEncode(latest('0.4.0')), 200)
            : http.Response.bytes(List.filled(file.length, 7), 200);
      });
      final u = Updater(client: client, channel: channel, supported: true);
      await u.check();
      await u.install();
      expect(u.state, UpdateState.failed);
      expect(calls.map((c) => c.method), isNot(contains('install')));
      expect(folder.listSync(), isEmpty);
      u.dispose();
    });

    test('on Wi-Fi it is downloaded ahead, on mobile data it is not', () async {
      final client = MockClient((request) async {
        return request.url.host == 'api.github.com'
            ? http.Response(jsonEncode(latest('0.4.0')), 200)
            : http.Response.bytes(file, 200);
      });
      for (final metered in [true, false]) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              calls.add(call);
              return {
                'version': '0.3.0',
                'code': 2003,
                'folder': folder.path,
                'metered': metered,
              };
            });
        final u = Updater(client: client, channel: channel, supported: true);
        await u.check();
        expect(u.installed, '0.3.0');
        expect(u.state, metered ? UpdateState.available : UpdateState.ready);
        expect(folder.listSync(), hasLength(metered ? 0 : 1));
        expect(calls.map((c) => c.method), isNot(contains('install')));
        if (!metered) {
          final states = <UpdateState>{};
          u.addListener(() => states.add(u.state));
          await u.install();
          expect(calls.last.method, 'install');
          expect(states, {UpdateState.installing}, reason: 'nothing to load');
        }
        u.dispose();
      }
    });

    test('the player can look for a new version at any time', () async {
      var asked = 0;
      final client = MockClient((_) async {
        asked++;
        return http.Response(jsonEncode(latest('0.3.0')), 200);
      });
      final u = Updater(client: client, channel: channel, supported: true);
      await u.check();
      await u.check();
      expect(asked, 1);
      await u.check(now: true);
      expect(asked, 2);
      expect((u.state, u.result), (UpdateState.none, CheckResult.upToDate));
      u.dispose();
    });

    test('no connection: silent', () async {
      final client = MockClient((_) async => throw const SocketException('x'));
      final u = Updater(client: client, channel: channel, supported: true);
      await u.check();
      expect(u.state, UpdateState.none);
      u.dispose();
    });
  });
}
