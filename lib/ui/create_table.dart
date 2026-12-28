import 'package:flutter/material.dart';

import '../session/transport.dart';
import '../settings.dart';
import 'bot_levels.dart';
import 'panels.dart';
import 'strings.dart';
import 'theme.dart';

/// The level of each bot, before a new game. It is played on this phone alone,
/// unless friends are invited.
class CreateTableScreen extends StatelessWidget {
  const CreateTableScreen(
    this.settings, {
    super.key,
    required this.onStart,
    required this.onInvite,
  });

  final Settings settings;
  final VoidCallback onStart, onInvite;

  /// A game takes the place of this page, see [replacedByGame].
  static Route<void> route({
    required Settings settings,
    required VoidCallback onStart,
    required VoidCallback onInvite,
  }) => MaterialPageRoute<void>(
    settings: const RouteSettings(name: _name),
    builder: (_) =>
        CreateTableScreen(settings, onStart: onStart, onInvite: onInvite),
  );

  static const _name = 'create-table';

  static bool replacedByGame(Route<dynamic> route) =>
      route.settings.name == _name;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final online = OnlineConfig.isReady;
    final muted = context.text.bodyMedium!.copyWith(
      color: context.colors.onSurfaceVariant,
    );
    return Scaffold(
      appBar: AppBar(title: Text(s.createRoom)),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: AppTokens.base),
                children: [
                  SectionLabel(s.opponents),
                  ListenableBuilder(
                    listenable: settings,
                    builder: (context, _) => Opponents(
                      settings.botLevels,
                      onChanged: settings.setBotLevel,
                    ),
                  ),
                  SectionLabel(s.withFriends),
                  OutlinedButton.icon(
                    onPressed: online ? onInvite : null,
                    icon: const Icon(Icons.person_add_alt_1_rounded),
                    label: Text(s.inviteFriends, textAlign: TextAlign.center),
                  ),
                  const SizedBox(height: AppTokens.sm),
                  Text(
                    online ? s.inviteFriendsHint : s.onlineMissing,
                    textAlign: TextAlign.center,
                    style: muted,
                  ),
                  const SizedBox(height: AppTokens.base),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.base,
                AppTokens.sm,
                AppTokens.base,
                AppTokens.base,
              ),
              child: FilledButton(onPressed: onStart, child: Text(s.start)),
            ),
          ],
        ),
      ),
    );
  }
}
