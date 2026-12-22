import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../session/session.dart';
import '../session/transport.dart';
import '../settings.dart';
import 'card_widgets.dart';
import 'game_screen.dart';
import 'strings.dart';
import 'theme.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen(this.settings, {super.key});
  final Settings settings;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Settings get settings => widget.settings;
  late final _name = TextEditingController(text: settings.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String _playerName(Strings s, {bool online = false}) {
    final typed = _name.text.trim();
    if (typed.isNotEmpty) return cleanName(typed);
    // Friends would read "You" as themselves.
    return online ? s.guestName(10 + Random().nextInt(90)) : s.you;
  }

  Future<void> _open(GameSession session) async {
    FocusScope.of(context).unfocus();
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => GameScreen(session)));
    session.dispose();
    if (mounted) setState(() {}); // The saved game may have changed.
  }

  /// A new game overwrites the unfinished one, so ask first.
  Future<bool> _mayReplaceSaved(Strings s) async {
    if (settings.savedGame == null) return true;
    final answer = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.replaceTitle),
        content: Text(s.replaceBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(s.newGame),
          ),
        ],
      ),
    );
    return answer ?? false;
  }

  Future<void> _playBots(Strings s) async {
    if (!await _mayReplaceSaved(s)) return;
    await _open(
      HostSession.offline(name: _playerName(s), onSave: settings.saveGame),
    );
  }

  Future<void> _resume() async {
    final saved = settings.savedGame!;
    final online = saved['code'] != null;
    final session = HostSession.resume(
      saved,
      transport: online ? SupabaseTransport() : null,
      onSave: settings.saveGame,
    );
    if (online) session.connect();
    await _open(session);
  }

  Future<void> _createRoom(Strings s) async {
    if (!await _mayReplaceSaved(s)) return;
    final session = HostSession.online(
      name: _playerName(s, online: true),
      code: randomCode(),
      transport: SupabaseTransport(),
      onSave: settings.saveGame,
    );
    session.connect();
    await _open(session);
  }

  Future<void> _joinRoom(Strings s) async {
    final code = await showDialog<String>(
      context: context,
      builder: (_) => _CodeDialog(settings.lastCode),
    );
    if (code == null) return;
    settings.setLastCode(code);
    final session = GuestSession(
      code: code,
      name: _playerName(s, online: true),
      id: settings.deviceId,
      transport: SupabaseTransport(),
    );
    session.connect();
    await _open(session);
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final saved = settings.savedGame;
    final canResume =
        saved != null && (saved['code'] == null || OnlineConfig.isReady);
    const gap = SizedBox(height: AppTokens.md);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppTokens.lg),
          children: [
            const _Banner(),
            const SizedBox(height: AppTokens.lg),
            Text('Ma Tekelch', style: context.text.displayMedium),
            Text(
              s.tagline,
              style: context.text.bodyLarge!.copyWith(
                color: context.colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppTokens.lg),
            TextField(
              controller: _name,
              onChanged: settings.setName,
              textCapitalization: TextCapitalization.words,
              inputFormatters: [LengthLimitingTextInputFormatter(14)],
              decoration: InputDecoration(labelText: s.yourName),
            ),
            const SizedBox(height: AppTokens.base),
            if (canResume) ...[
              FilledButton(
                onPressed: _resume,
                child: Text(
                  '${s.resume}  (${s.resumeRound(_savedRound(saved))})',
                  textAlign: TextAlign.center,
                ),
              ),
              gap,
              OutlinedButton(
                onPressed: () => _playBots(s),
                child: Text(s.playBots),
              ),
            ] else
              FilledButton(
                onPressed: () => _playBots(s),
                child: Text(s.playBots),
              ),
            const SizedBox(height: AppTokens.lg),
            Text(s.withFriends, style: context.text.titleMedium),
            gap,
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: OnlineConfig.isReady
                        ? () => _createRoom(s)
                        : null,
                    child: Text(s.createRoom, textAlign: TextAlign.center),
                  ),
                ),
                const SizedBox(width: AppTokens.md),
                Expanded(
                  child: OutlinedButton(
                    onPressed: OnlineConfig.isReady ? () => _joinRoom(s) : null,
                    child: Text(s.joinRoom, textAlign: TextAlign.center),
                  ),
                ),
              ],
            ),
            if (!OnlineConfig.isReady) ...[
              const SizedBox(height: AppTokens.sm),
              Text(
                s.onlineMissing,
                style: context.text.bodyMedium!.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: AppTokens.lg),
            SegmentedButton<AppLanguage>(
              showSelectedIcon: false,
              segments: [
                for (final l in AppLanguage.values)
                  ButtonSegment(value: l, label: Text(l.label)),
              ],
              selected: {settings.language},
              onSelectionChanged: (v) => settings.setLanguage(v.single),
            ),
            gap,
            TextButton.icon(
              onPressed: () => showRules(context),
              icon: const Icon(Icons.menu_book_rounded),
              label: Text(s.rules),
            ),
          ],
        ),
      ),
    );
  }

  static int _savedRound(Map<String, dynamic> saved) {
    final done = ((saved['engine'] as Map)['history'] as List).length;
    return done >= 20 ? 20 : done + 1;
  }
}

/// A strip of tiles, like the ones around a Tunisian doorway.
class _Banner extends StatelessWidget {
  const _Banner();

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(AppTokens.radius),
    child: AspectRatio(
      aspectRatio: 9 / 2,
      child: ExcludeSemantics(
        child: CustomPaint(
          painter: TilePainter(
            context.tokens.cardBack,
            context.tokens.cardFace,
            columns: 9,
          ),
        ),
      ),
    ),
  );
}

class _CodeDialog extends StatefulWidget {
  const _CodeDialog(this.initial);
  final String initial;

  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  late final _code = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _submit() {
    if (_code.text.length == 5) Navigator.pop(context, _code.text);
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return AlertDialog(
      title: Text(s.roomCode),
      content: TextField(
        controller: _code,
        autofocus: true,
        autocorrect: false,
        enableSuggestions: false,
        textAlign: TextAlign.center,
        textCapitalization: TextCapitalization.characters,
        style: context.text.headlineSmall!.copyWith(letterSpacing: 6),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
          LengthLimitingTextInputFormatter(5),
          TextInputFormatter.withFunction(
            (_, now) => now.copyWith(text: now.text.toUpperCase()),
          ),
        ],
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s.cancel),
        ),
        FilledButton(
          onPressed: _code.text.length == 5 ? _submit : null,
          child: Text(s.join),
        ),
      ],
    );
  }
}
