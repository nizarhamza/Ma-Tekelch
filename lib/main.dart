import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account.dart';
import 'device_key.dart';
import 'notices.dart';
import 'session/transport.dart';
import 'settings.dart';
import 'social.dart';
import 'social_supabase.dart';
import 'sound.dart';
import 'ui/home_screen.dart';
import 'ui/strings.dart';
import 'ui/theme.dart';
import 'updater.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  LicenseRegistry.addLicense(() async* {
    for (final font in ['Figtree', 'SourceSerif4']) {
      yield LicenseEntryWithLineBreaks([
        font,
      ], await rootBundle.loadString('assets/fonts/$font-OFL.txt'));
    }
  });
  final prefs = await SharedPreferences.getInstance();
  final settings = Settings(prefs, deviceKey: await loadDeviceKey(prefs));
  final account = OnlineConfig.isReady
      ? Account(settings, SupabaseCloud())
      : null;
  final social = OnlineConfig.isReady
      ? Social(settings, SupabaseSocial(), PhoneNotices())
      : null;
  account?.beforeSignIn = social?.prepareMove;
  runApp(
    YakelApp(
      settings,
      account: account,
      social: social,
      updater: Updater(),
      sounds: Sounds(settings, DeviceSpeaker()),
      links: kIsWeb ? null : AppLinks().uriLinkStream,
    ),
  );
  unawaited(account?.start());
  unawaited(social?.start());
}

class YakelApp extends StatelessWidget {
  const YakelApp(
    this.settings, {
    super.key,
    this.account,
    this.social,
    this.updater,
    this.sounds,
    this.links,
  });
  final Settings settings;
  final Account? account;
  final Social? social;
  final Updater? updater;
  final Sounds? sounds;

  /// Links that open the app, such as invitations.
  final Stream<Uri>? links;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: settings,
    builder: (context, _) => StringsScope(
      strings: Strings(settings.language),
      child: SoundScope(
        sounds: sounds,
        child: MaterialApp(
          title: 'Ma Tekelch',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark, settings.pureBlack),
          themeMode: settings.themeMode,
          themeAnimationDuration: Duration.zero,
          // Phones first. On a wide window the game keeps a phone's width.
          builder: (context, child) => AnnotatedRegion(
            value: systemBars(context.colors),
            child: ColoredBox(
              color: context.colors.surface,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: child,
                ),
              ),
            ),
          ),
          home: HomeScreen(
            settings,
            account: account,
            social: social,
            updater: updater,
            links: links,
          ),
        ),
      ),
    ),
  );
}
