import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

const _latest =
    'https://api.github.com/repos/nizarhamza/Ma-Tekelch/releases/latest';

/// A version newer than the installed one.
class Release {
  const Release(this.version, this.url, this.size, this.sha256);
  final String version;
  final Uri url;
  final int size;
  final String sha256;

  int get megabytes => (size / 1000000).ceil();
}

enum UpdateState { none, available, downloading, ready, installing, failed }

/// What came out of the last look for a new version.
enum CheckResult { none, checking, upToDate, failed }

/// Looks for a new version on GitHub when the app opens. On Wi-Fi it downloads
/// it as well, and installs it when the player agrees. Android checks that it
/// is signed with the same key.
class Updater extends ChangeNotifier {
  Updater({http.Client? client, MethodChannel? channel, bool? supported})
    : _client = client ?? http.Client(),
      _channel = channel ?? const MethodChannel('matekelch/update'),
      supported =
          supported ??
          (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    if (this.supported) {
      _channel.setMethodCallHandler((call) async {
        // Refused by the player or by Android.
        if (call.method == 'failed') {
          _set(call.arguments == true ? UpdateState.ready : .failed);
        }
      });
    }
  }

  static const checkEvery = Duration(hours: 6);

  final http.Client _client;
  final MethodChannel _channel;
  final bool supported;

  UpdateState state = UpdateState.none;
  Release? release;

  /// The version of this app, once known.
  String? installed;
  CheckResult result = CheckResult.none;

  /// 0 to 1.
  double progress = 0;
  DateTime? _checked;
  bool _disposed = false;

  void _set(UpdateState value) {
    state = value;
    if (!_disposed) notifyListeners();
  }

  void _found(CheckResult value) {
    result = value;
    if (!_disposed) notifyListeners();
  }

  Future<File> _file(Release wanted) async {
    final info = (await _channel.invokeMapMethod<String, Object>('info'))!;
    return File('${info['folder']}/update-${wanted.version}.apk');
  }

  /// Looks again only after [checkEvery], unless the player asks for it [now].
  Future<void> check({bool now = false}) async {
    if (!supported ||
        result == CheckResult.checking ||
        state == UpdateState.downloading ||
        state == UpdateState.installing) {
      return;
    }
    final time = clock.now();
    if (!now && _checked != null && time.difference(_checked!) < checkEvery) {
      return;
    }
    _checked = time;
    _found(CheckResult.checking);
    final bool metered;
    try {
      final info = (await _channel.invokeMapMethod<String, Object>('info'))!;
      installed = info['version']! as String;
      metered = info['metered'] as bool? ?? true;
      final answer = await _client
          .get(
            Uri.parse(_latest),
            headers: {'Accept': 'application/vnd.github+json'},
          )
          .timeout(const Duration(seconds: 20));
      if (answer.statusCode != 200) {
        throw HttpException('${answer.statusCode}');
      }
      release = findUpdate(
        jsonDecode(utf8.decode(answer.bodyBytes)) as Map<String, dynamic>,
        installed: installed!,
        // Android refuses to go from one kind of file to the other.
        phoneFile: info['code']! as int >= 1000,
      );
    } catch (_) {
      _checked = null; // No connection. Tried again next time.
      _found(CheckResult.failed);
      return;
    }
    state = release == null ? UpdateState.none : UpdateState.available;
    _found(release == null ? CheckResult.upToDate : CheckResult.none);
    if (release != null) await _fetchAhead(release!, metered: metered);
  }

  /// Downloads without being asked, but never on mobile data.
  Future<void> _fetchAhead(Release wanted, {required bool metered}) async {
    try {
      final file = await _file(wanted);
      if (metered && !_complete(wanted, file)) return;
      progress = 0;
      _set(UpdateState.downloading);
      await _download(wanted, file);
      _set(UpdateState.ready);
    } catch (_) {
      // Nobody asked for it, so nobody needs to hear about it.
      _checked = null;
      _set(UpdateState.available);
    }
  }

  bool _complete(Release wanted, File file) =>
      file.existsSync() && file.lengthSync() == wanted.size;

  Future<void> install() async {
    final wanted = release;
    if (wanted == null ||
        state == UpdateState.downloading ||
        state == UpdateState.installing) {
      return;
    }
    final ready = state == UpdateState.ready;
    progress = 0;
    _set(ready ? UpdateState.installing : UpdateState.downloading);
    try {
      final file = await _file(wanted);
      // The system may have cleared the file since. Checked again in any case.
      if (ready && !_complete(wanted, file)) _set(UpdateState.downloading);
      await _download(wanted, file);
      _set(UpdateState.installing);
      await _channel.invokeMethod<void>('install', file.path);
    } catch (_) {
      _set(UpdateState.failed);
    }
  }

  /// Continues where a lost connection stopped, also after a restart.
  Future<void> _download(Release wanted, File file) async {
    var failures = 0;
    while (true) {
      final have = file.existsSync() ? file.lengthSync() : 0;
      if (have == wanted.size) {
        progress = 1;
        if (!_disposed) notifyListeners();
        break;
      }
      if (have > wanted.size) {
        file.deleteSync();
        continue;
      }
      progress = have / wanted.size;
      IOSink? sink;
      var got = 0;
      try {
        final request = http.Request('GET', wanted.url);
        if (have > 0) request.headers['Range'] = 'bytes=$have-';
        final answer = await _client
            .send(request)
            .timeout(const Duration(seconds: 30));
        if (answer.statusCode != 200 && answer.statusCode != 206) {
          throw HttpException('${answer.statusCode}');
        }
        final continues = answer.statusCode == 206;
        sink = file.openWrite(
          mode: continues ? FileMode.append : FileMode.write,
        );
        final start = continues ? have : 0;
        await for (final part in answer.stream.timeout(
          const Duration(seconds: 30),
        )) {
          sink.add(part);
          got += part.length;
          final now = (start + got) / wanted.size;
          if (now - progress >= 0.01 || now < progress) {
            progress = now.clamp(0, 1);
            if (!_disposed) notifyListeners();
          }
        }
        await sink.close();
      } catch (_) {
        try {
          await sink?.close();
        } catch (_) {}
        // As long as something arrives, a slow connection may take its time.
        failures = got > 0 ? 1 : failures + 1;
        if (failures >= 5 || _disposed) rethrow;
        await Future<void>.delayed(Duration(seconds: 2 * failures));
      }
    }
    final digest = await sha256.bind(file.openRead()).first;
    if ('$digest' != wanted.sha256) {
      file.deleteSync();
      throw const FormatException('Damaged download');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _client.close();
    super.dispose();
  }
}

/// The file to install from GitHub's description of the latest release, or
/// null when the app is up to date.
Release? findUpdate(
  Map<String, dynamic> latest, {
  required String installed,
  required bool phoneFile,
}) {
  final version = (latest['tag_name'] as String).replaceFirst('v', '');
  if (!isNewer(version, installed)) return null;
  final ending = phoneFile ? '-phone.apk' : '-universal.apk';
  for (final asset in latest['assets'] as List) {
    final digest = '${asset['digest']}';
    if (!(asset['name'] as String).endsWith(ending)) continue;
    if (!digest.startsWith('sha256:')) continue;
    final url = Uri.parse(asset['browser_download_url'] as String);
    if (!url.isScheme('https') || url.host != 'github.com') continue;
    return Release(version, url, asset['size'] as int, digest.substring(7));
  }
  return null;
}

bool isNewer(String a, String b) {
  List<int> numbers(String v) => [
    for (final n in v.split(RegExp(r'[.+-]')).take(3)) int.tryParse(n) ?? 0,
  ];
  final x = numbers(a), y = numbers(b);
  for (var i = 0; i < 3; i++) {
    final p = i < x.length ? x[i] : 0, q = i < y.length ? y[i] : 0;
    if (p != q) return p > q;
  }
  return false;
}
