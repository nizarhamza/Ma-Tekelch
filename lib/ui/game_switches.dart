import 'package:flutter/material.dart';

import '../settings.dart';
import '../sound.dart';
import 'strings.dart';
import 'theme.dart';

/// Whether the game and its music are heard.
class SoundSwitches extends StatelessWidget {
  const SoundSwitches(this.settings, {super.key});
  final Settings settings;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return Column(
      children: [
        _Switch(
          title: s.soundEffects,
          hint: s.soundEffectsHint,
          value: settings.sounds,
          onChanged: settings.setSounds,
        ),
        if (SoundScope.of(context)?.hasMusic ?? false)
          _Switch(
            title: s.music,
            hint: s.musicHint,
            value: settings.music,
            onChanged: settings.setMusic,
          ),
      ],
    );
  }
}

/// What the app does for the player when there is nothing left to decide.
class AutoSwitches extends StatelessWidget {
  const AutoSwitches(this.settings, {super.key});
  final Settings settings;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return Column(
      children: [
        _Switch(
          title: s.autoTake,
          hint: s.autoTakeHint,
          value: settings.autoTake,
          onChanged: settings.setAutoTake,
        ),
        _Switch(
          title: s.autoPlay,
          hint: s.autoPlayHint,
          value: settings.autoPlay,
          onChanged: settings.setAutoPlay,
        ),
      ],
    );
  }
}

class _Switch extends StatelessWidget {
  const _Switch({
    required this.title,
    required this.hint,
    required this.value,
    required this.onChanged,
  });
  final String title, hint;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    subtitle: Text(
      hint,
      style: context.text.bodyMedium!.copyWith(
        color: context.colors.onSurfaceVariant,
      ),
    ),
    value: value,
    onChanged: onChanged,
  );
}

/// The settings that matter during a game, without leaving the table.
Future<void> showTableSettings(BuildContext context, Settings settings) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 520),
      builder: (context) => ListenableBuilder(
        listenable: settings,
        builder: (context, _) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.base,
            0,
            AppTokens.base,
            AppTokens.base,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                Strings.of(context).settings,
                style: context.text.headlineMedium,
              ),
              const SizedBox(height: AppTokens.sm),
              SoundSwitches(settings),
              AutoSwitches(settings),
            ],
          ),
        ),
      ),
    );
