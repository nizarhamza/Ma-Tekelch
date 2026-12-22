import 'package:flutter/material.dart';

import '../game/cards.dart';
import 'card_widgets.dart';
import 'panels.dart';
import 'strings.dart';
import 'theme.dart';

/// The rules, as a tab of the home screen or in a sheet during a game.
class RulesView extends StatelessWidget {
  const RulesView({super.key, this.controller});
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return ListView(
      controller: controller,
      padding: const EdgeInsets.all(AppTokens.base),
      children: [
        Text(s.rules, style: context.text.headlineMedium),
        const SizedBox(height: AppTokens.base),
        for (final (title, body) in s.ruleSections)
          Padding(
            padding: const EdgeInsets.only(bottom: AppTokens.md),
            child: Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    title,
                    style: context.text.titleLarge!.copyWith(
                      color: context.colors.primary,
                    ),
                  ),
                  const SizedBox(height: AppTokens.xs),
                  Text(body, style: context.text.bodyLarge),
                ],
              ),
            ),
          ),
        SectionLabel(s.theModes),
        Panel(
          child: Column(
            children: [
              for (final m in GameMode.values) ...[
                if (m.index > 0) const Divider(height: AppTokens.lg),
                Row(
                  children: [
                    ModeIcon(m),
                    const SizedBox(width: AppTokens.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.mode(m), style: context.text.titleMedium),
                          Text(
                            s.modeHint(m),
                            style: context.text.bodyMedium!.copyWith(
                              color: context.colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

void showRules(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  constraints: const BoxConstraints(maxWidth: 520),
  builder: (context) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.85,
    maxChildSize: 0.95,
    builder: (context, controller) => RulesView(controller: controller),
  ),
);
