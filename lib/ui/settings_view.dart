import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../account.dart';
import '../settings.dart';
import 'account_view.dart';
import 'panels.dart';
import 'strings.dart';
import 'theme.dart';

class SettingsView extends StatefulWidget {
  const SettingsView(this.settings, {super.key, this.account});
  final Settings settings;
  final Account? account;

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  Settings get settings => widget.settings;
  late final _name = TextEditingController(text: settings.name);

  @override
  void initState() {
    super.initState();
    settings.addListener(_takeName);
  }

  /// The name may arrive from the account.
  void _takeName() {
    if (_name.text != settings.name) _name.text = settings.name;
  }

  @override
  void dispose() {
    settings.removeListener(_takeName);
    _name.dispose();
    super.dispose();
  }

  Future<void> _erase(Strings s) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.erase),
        content: Text(s.eraseBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(s.eraseConfirm),
          ),
        ],
      ),
    );
    if (sure ?? false) settings.clearGames();
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return ListView(
      padding: const EdgeInsets.all(AppTokens.base),
      children: [
        Text(s.settings, style: context.text.headlineMedium),
        SectionLabel(s.player),
        TextField(
          controller: _name,
          onChanged: settings.setName,
          textCapitalization: TextCapitalization.words,
          inputFormatters: [LengthLimitingTextInputFormatter(14)],
          decoration: InputDecoration(labelText: s.yourName),
        ),
        if (widget.account case final account?) ...[
          SectionLabel(s.account),
          AccountSection(account),
        ],
        SectionLabel(s.languageTitle),
        SegmentedButton<AppLanguage>(
          showSelectedIcon: false,
          direction: AppTokens.stacked(context)
              ? Axis.vertical
              : Axis.horizontal,
          // A column of buttons cannot stretch inside a list.
          expandedInsets: AppTokens.stacked(context) ? null : EdgeInsets.zero,
          segments: [
            for (final l in AppLanguage.values)
              ButtonSegment(value: l, label: Text(l.label)),
          ],
          selected: {settings.language},
          onSelectionChanged: (v) => settings.setLanguage(v.single),
        ),
        SectionLabel(s.data),
        OutlinedButton.icon(
          onPressed: settings.stats.isEmpty ? null : () => _erase(s),
          icon: const Icon(Icons.delete_outline_rounded),
          label: Text(s.erase),
        ),
        const SizedBox(height: AppTokens.sm),
        TextButton(
          onPressed: () =>
              showLicensePage(context: context, applicationName: 'Ma Tekelch'),
          child: Text(s.licences),
        ),
      ],
    );
  }
}
