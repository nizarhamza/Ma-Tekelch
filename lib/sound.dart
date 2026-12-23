import 'dart:async';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'settings.dart';

/// Everything that can be heard, apart from the music. The files are made by
/// tool/make_sounds.py.
enum Sound {
  deal,
  card(files: 4),
  take(files: 3, volume: 0.8),

  /// The game waits for this player.
  turn(volume: 0.7),
  reveal(volume: 0.8),
  round(volume: 0.8),
  win,
  lose(volume: 0.8),
  message(volume: 0.8),
  join(volume: 0.8),

  /// A card that may not be played.
  refuse(volume: 0.8);

  const Sound({this.files = 1, this.volume = 1});

  /// Recordings of the same thing, so that it never sounds like a machine.
  final int files;
  final double volume;

  List<String> get names =>
      files == 1 ? [name] : [for (var i = 1; i <= files; i++) '$name$i'];
}

/// The part that makes the noise.
abstract class Speaker {
  /// [onQuiet] tells now and later whether the phone is on silent or vibrate.
  Future<void> open(void Function(bool quiet) onQuiet);
  void play(String name, double volume);

  /// Whether there is a track to play during the game.
  bool get hasMusic;
  void startMusic();
  void stopMusic();

  /// Whether another app is playing music.
  Future<bool> othersPlaying();
}

/// Decides what is heard: the switches of the player, the silent mode of the
/// phone and whether the app is on the screen.
class Sounds with WidgetsBindingObserver {
  Sounds(this._settings, this._speaker, {Random? random})
    : _random = random ?? Random() {
    _settings.addListener(_updateMusic);
    WidgetsBinding.instance.addObserver(this);
    unawaited(
      _speaker.open((quiet) {
        _quiet = quiet;
        _updateMusic();
      }),
    );
  }

  final Settings _settings;
  final Speaker _speaker;
  final Random _random;
  final _last = <Sound, int>{};

  /// Silent until the phone has said that it is not.
  bool _quiet = true;
  bool _away = false, _wanted = false, _running = false;

  void play(Sound sound) {
    if (!_settings.sounds || _quiet || _away) return;
    final names = sound.names;
    var i = 0;
    if (names.length > 1) {
      // Not the same recording twice in a row.
      final last = _last[sound];
      i = _random.nextInt(names.length - (last == null ? 0 : 1));
      if (last != null && i >= last) i++;
      _last[sound] = i;
    }
    _speaker.play(names[i], sound.volume);
  }

  /// Whether this is a moment for music.
  set music(bool wanted) {
    _wanted = wanted;
    _updateMusic();
  }

  bool get hasMusic => _speaker.hasMusic;

  bool get _due => hasMusic && _settings.music && _wanted && !_quiet && !_away;

  Future<void> _updateMusic() async {
    if (_due == _running) return;
    if (_running) {
      _running = false;
      _speaker.stopMusic();
      return;
    }
    // Whoever listens to something else does not want both.
    if (await _speaker.othersPlaying() || _running || !_due) return;
    _running = true;
    _speaker.startMusic();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _away = switch (state) {
      AppLifecycleState.resumed || AppLifecycleState.inactive => false,
      _ => true,
    };
    _updateMusic();
  }

  void dispose() {
    _wanted = false;
    _updateMusic();
    _settings.removeListener(_updateMusic);
    WidgetsBinding.instance.removeObserver(this);
  }
}

/// Lets every screen play sounds. Without it, as in most tests, all is silent.
class SoundScope extends InheritedWidget {
  const SoundScope({super.key, required this.sounds, required super.child});
  final Sounds? sounds;

  static Sounds? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SoundScope>()?.sounds;

  @override
  bool updateShouldNotify(SoundScope old) => false;
}

class DeviceSpeaker implements Speaker {
  static const _channel = MethodChannel('matekelch/sound');

  /// Low, since people talk at the table.
  static const _musicVolume = 0.25;

  final _players = <String, AudioPlayer>{};
  late final Future<AudioPlayer> _music = _openMusic();

  /// A sound that fails must never stop the game.
  static Future<void> _try(Future<void> Function() action) async {
    try {
      await action();
    } on Exception catch (e) {
      debugPrint('Sound: $e');
    }
  }

  @override
  Future<void> open(void Function(bool quiet) onQuiet) async {
    // Once, before any voice connection: the package also sets the loudspeaker
    // of the whole phone here. A single player must never get its own context,
    // because that would cut off a conversation.
    await _try(
      () => AudioPlayer.global.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            usageType: AndroidUsageType.game,
            // Does not interrupt voices or the music of other apps.
            audioFocus: AndroidAudioFocus.none,
          ),
        ),
      ),
    );
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'quiet') onQuiet(call.arguments as bool);
    });
    await Future.wait([
      for (final sound in Sound.values)
        for (final name in sound.names) _try(() => _load(name)),
    ]);
    var quiet = false;
    try {
      quiet = await _channel.invokeMethod<bool>('quiet') ?? false;
    } on MissingPluginException {
      // Only Android has a silent mode that the app can read.
    }
    onQuiet(quiet);
  }

  Future<void> _load(String name) async {
    final player = AudioPlayer();
    await player.setPlayerMode(PlayerMode.lowLatency);
    await player.setReleaseMode(ReleaseMode.stop);
    await player.setSource(AssetSource('sounds/$name.ogg'));
    _players[name] = player;
  }

  Future<AudioPlayer> _openMusic() async {
    final player = AudioPlayer();
    await player.setReleaseMode(ReleaseMode.loop);
    await player.setVolume(_musicVolume);
    await player.setSource(AssetSource('sounds/music.ogg'));
    return player;
  }

  /// Off until there is a new track: assets/sounds/music.ogg.
  @override
  bool get hasMusic => false;

  @override
  void play(String name, double volume) {
    final player = _players[name];
    if (player == null) return;
    _try(() async {
      await player.stop();
      await player.setVolume(volume);
      await player.resume();
    });
  }

  @override
  void startMusic() => _try(() async => (await _music).resume());

  /// It goes on from the same place the next time.
  @override
  void stopMusic() => _try(() async => (await _music).pause());

  @override
  Future<bool> othersPlaying() async {
    try {
      return await _channel.invokeMethod<bool>('othersPlaying') ?? false;
    } on MissingPluginException {
      return false;
    }
  }
}
