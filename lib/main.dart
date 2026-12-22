import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'settings.dart';
import 'ui/home_screen.dart';
import 'ui/strings.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle.light.copyWith(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: buildTheme().colorScheme.surface,
    ),
  );
  LicenseRegistry.addLicense(() async* {
    for (final font in ['Figtree', 'SourceSerif4']) {
      yield LicenseEntryWithLineBreaks([
        font,
      ], await rootBundle.loadString('assets/fonts/$font-OFL.txt'));
    }
  });
  runApp(YakelApp(Settings(await SharedPreferences.getInstance())));
}

class YakelApp extends StatelessWidget {
  const YakelApp(this.settings, {super.key});
  final Settings settings;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: settings,
    builder: (context, _) => StringsScope(
      strings: Strings(settings.language),
      child: MaterialApp(
        title: 'Ma Tekelch',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        // Phones first. On a wide window the game keeps a phone's width.
        builder: (context, child) => ColoredBox(
          color: context.colors.surface,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: child,
            ),
          ),
        ),
        home: HomeScreen(settings),
      ),
    ),
  );
}
