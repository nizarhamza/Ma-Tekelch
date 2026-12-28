import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../invite.dart';
import '../settings.dart';
import '../social.dart';
import 'friend_chat.dart';
import 'panels.dart';
import 'room_tools.dart';
import 'scan_screen.dart';
import 'strings.dart';
import 'theme.dart';

/// What to tell the player when the server says no.
String socialProblem(Strings s, SocialProblem problem) => switch (problem) {
  SocialProblem.notSetUp => s.friendsNotSetUp,
  SocialProblem.offline => s.noConnection,
  SocialProblem.gone => s.chatGone,
  SocialProblem.tooFast => s.tooFast,
  SocialProblem.full => s.groupFull,
  SocialProblem.notFriends => s.notFriends,
};

/// Runs [action], and shows why when it fails. True when it went well.
Future<bool> tryWithFriends(
  BuildContext context,
  Future<void> Function() action,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final s = Strings.of(context);
  try {
    await action();
    return true;
  } on SocialException catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text(socialProblem(s, e.problem))),
    );
    return false;
  }
}

/// A question before something that cannot be taken back.
Future<bool> askFirst(
  BuildContext context, {
  required String title,
  required String body,
  required String yes,
}) async {
  final s = Strings.of(context);
  final sure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(s.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(yes),
        ),
      ],
    ),
  );
  return sure ?? false;
}

/// The letter of a friend, or the sign of a group.
class PersonMark extends StatelessWidget {
  const PersonMark(this.name, {super.key, this.group = false, this.size = 44});
  final String name;
  final bool group;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: context.colors.primaryContainer,
        border: Border.all(color: context.tokens.hairline),
      ),
      child: group
          ? Icon(
              Icons.groups_rounded,
              size: size * 0.55,
              color: context.colors.primary,
            )
          : Text(
              name.isEmpty ? '?' : name.characters.first.toUpperCase(),
              textScaler: TextScaler.noScaling,
              style: context.text.titleLarge!.copyWith(
                color: context.colors.primary,
                fontSize: size * 0.42,
              ),
            ),
    ),
  );
}

/// The tab with friends, groups and requests.
class FriendsView extends StatelessWidget {
  const FriendsView(
    this.settings, {
    super.key,
    required this.social,
    required this.onPlay,
    required this.onAccount,
  });
  final Settings settings;

  /// Null while online play is not set up.
  final Social? social;
  final StartGame onPlay;

  /// Opens the place to sign in with Google.
  final VoidCallback onAccount;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final social = this.social;
    if (social == null) {
      return _Page(children: [_Quiet(s.onlineMissing)]);
    }
    return ListenableBuilder(
      listenable: social,
      builder: (context, _) => switch (social.state) {
        SocialState.off => _Welcome(settings, social),
        SocialState.loading => _Page(
          children: [
            if (social.problem case final problem?) ...[
              _Quiet(socialProblem(s, problem)),
              const SizedBox(height: AppTokens.base),
              OutlinedButton(onPressed: social.sync, child: Text(s.retry)),
            ] else
              const Padding(
                padding: EdgeInsets.all(AppTokens.xl),
                child: Center(child: CircularProgressIndicator()),
              ),
          ],
        ),
        SocialState.on => _everything(context, s, social),
      },
    );
  }

  Widget _everything(BuildContext context, Strings s, Social social) {
    final tiles = [
      _Tile(
        icon: Icons.person_add_alt_1_rounded,
        title: s.addFriend,
        hint: s.addFriendHint,
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => AddFriendScreen(social)),
        ),
      ),
      _Tile(
        icon: Icons.group_add_rounded,
        title: s.newGroup,
        hint: s.newGroupHint,
        onTap: social.friends.isEmpty ? null : () => _newGroup(context, social),
      ),
    ];
    return RefreshIndicator(
      onRefresh: social.sync,
      child: _Page(
        children: [
          if (social.problem case final problem?) ...[
            _Quiet(socialProblem(s, problem)),
            const SizedBox(height: AppTokens.base),
          ],
          if (AppTokens.stacked(context)) ...[
            tiles[0],
            const SizedBox(height: AppTokens.md),
            tiles[1],
          ] else
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: tiles[0]),
                  const SizedBox(width: AppTokens.md),
                  Expanded(child: tiles[1]),
                ],
              ),
            ),
          if (social.asking.isNotEmpty || social.asked.isNotEmpty) ...[
            SectionLabel(s.requests),
            for (final f in social.asking) _Request(social, f),
            for (final f in social.asked) _Request(social, f),
          ],
          SectionLabel(s.chat),
          if (social.chats.isEmpty)
            _Quiet(s.noFriendsYet)
          else
            for (final chat in social.chats)
              _ChatRow(social, chat, onPlay: onPlay, key: ValueKey(chat.id)),
          const SizedBox(height: AppTokens.lg),
          if (social.anonymous) ...[
            Panel(
              onTap: onAccount,
              child: Row(
                children: [
                  Icon(Icons.shield_outlined, color: context.colors.primary),
                  const SizedBox(width: AppTokens.md),
                  Expanded(child: _Quiet(s.keepFriends)),
                ],
              ),
            ),
            const SizedBox(height: AppTokens.sm),
          ],
          TextButton(
            onPressed: () async {
              final sure = await askFirst(
                context,
                title: s.quitFriends,
                body: s.quitFriendsBody,
                yes: s.delete,
              );
              if (sure && context.mounted) {
                await tryWithFriends(context, social.quit);
              }
            },
            child: Text(s.quitFriends, textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }

  Future<void> _newGroup(BuildContext context, Social social) async {
    final id = await Navigator.of(
      context,
    ).push(MaterialPageRoute<String>(builder: (_) => NewGroupScreen(social)));
    if (id != null && context.mounted) {
      await openChat(context, social, id, onPlay);
    }
  }
}

class _Page extends StatelessWidget {
  const _Page({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(AppTokens.base),
    children: [
      Text(Strings.of(context).friendsTab, style: context.text.headlineMedium),
      const SizedBox(height: AppTokens.base),
      ...children,
    ],
  );
}

class _Quiet extends StatelessWidget {
  const _Quiet(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: context.text.bodyMedium!.copyWith(
      color: context.colors.onSurfaceVariant,
    ),
  );
}

/// Before the first friend: a name is all it takes.
class _Welcome extends StatefulWidget {
  const _Welcome(this.settings, this.social);
  final Settings settings;
  final Social social;

  @override
  State<_Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<_Welcome> {
  late final _name = TextEditingController(text: widget.settings.name);
  bool _busy = false;
  SocialProblem? _problem;

  @override
  void initState() {
    super.initState();
    widget.settings.addListener(_takeName);
  }

  /// It can also be typed in the settings.
  void _takeName() {
    if (_name.text != widget.settings.name) _name.text = widget.settings.name;
  }

  @override
  void dispose() {
    widget.settings.removeListener(_takeName);
    _name.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final name = _name.text.trim();
    if (name.isEmpty || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await widget.social.begin(name);
    } on SocialException catch (e) {
      _problem = e.problem;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return _Page(
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(s.friendsIntro, style: context.text.titleLarge),
              const SizedBox(height: AppTokens.sm),
              _Quiet(s.friendsWelcome),
              const SizedBox(height: AppTokens.lg),
              TextField(
                controller: _name,
                onChanged: widget.settings.setName,
                onSubmitted: (_) => _start(),
                textCapitalization: TextCapitalization.words,
                inputFormatters: [LengthLimitingTextInputFormatter(14)],
                decoration: InputDecoration(labelText: s.yourName),
              ),
              const SizedBox(height: AppTokens.base),
              ListenableBuilder(
                listenable: _name,
                builder: (context, _) => FilledButton(
                  onPressed: _busy || _name.text.trim().isEmpty ? null : _start,
                  child: Text(_busy ? s.connecting : s.friendsStart),
                ),
              ),
              if (_problem case final problem?) ...[
                const SizedBox(height: AppTokens.md),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    socialProblem(s, problem),
                    style: context.text.bodyMedium!.copyWith(
                      color: context.colors.error,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppTokens.base),
        _Quiet(s.friendsPrivacy),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.title,
    required this.hint,
    required this.onTap,
  });
  final IconData icon;
  final String title, hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    child: Opacity(
      opacity: onTap == null ? 0.5 : 1,
      child: Panel(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: context.colors.primary, size: 26),
            const SizedBox(height: AppTokens.md),
            Text(title, style: context.text.titleMedium),
            const SizedBox(height: 2),
            _Quiet(hint),
          ],
        ),
      ),
    ),
  );
}

/// Somebody who asks, with the two answers, or who has not answered yet.
class _Request extends StatelessWidget {
  const _Request(this.social, this.friend);
  final Social social;
  final Friend friend;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final asks = friend.state == Friendship.asks;
    Future<void> answer({required bool yes}) =>
        tryWithFriends(context, () => social.answer(friend, yes: yes));
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.sm),
      child: Panel(
        padding: const EdgeInsets.symmetric(
          horizontal: AppTokens.md,
          vertical: AppTokens.sm,
        ),
        child: Row(
          children: [
            PersonMark(friend.name),
            const SizedBox(width: AppTokens.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(friend.name, style: context.text.titleMedium),
                  if (!asks) _Quiet(s.waitingAnswer),
                ],
              ),
            ),
            if (asks) ...[
              IconButton(
                tooltip: s.refuse,
                onPressed: () => answer(yes: false),
                icon: const Icon(Icons.close_rounded),
              ),
              IconButton.filled(
                tooltip: s.accept,
                onPressed: () => answer(yes: true),
                icon: const Icon(Icons.check_rounded),
              ),
            ] else
              IconButton(
                tooltip: s.cancel,
                onPressed: () =>
                    tryWithFriends(context, () => social.unfriend(friend.id)),
                icon: const Icon(Icons.close_rounded),
              ),
          ],
        ),
      ),
    );
  }
}

/// A friend or a group with the last message.
class _ChatRow extends StatelessWidget {
  const _ChatRow(this.social, this.chat, {super.key, required this.onPlay});
  final Social social;
  final Chat chat;
  final StartGame onPlay;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final last = social.letters(chat.id).lastOrNull;
    final title = social.title(chat);
    final unread = chat.unread > 0;
    final preview = last == null
        ? s.noMessages
        : letterText(s, social, last, short: true);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.sm),
      child: Panel(
        onTap: () => openChat(context, social, chat.id, onPlay),
        padding: const EdgeInsets.fromLTRB(
          AppTokens.md,
          AppTokens.sm,
          AppTokens.xs,
          AppTokens.sm,
        ),
        child: Row(
          children: [
            Badge(
              isLabelVisible: unread,
              label: Text(
                '${chat.unread}',
                textScaler: TextScaler.noScaling,
                semanticsLabel: s.unread(chat.unread),
              ),
              child: PersonMark(title, group: chat.isGroup),
            ),
            const SizedBox(width: AppTokens.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleMedium,
                  ),
                  Text(
                    preview,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodyMedium!.copyWith(
                      color: unread
                          ? context.colors.onSurface
                          : context.colors.onSurfaceVariant,
                    ),
                  ),
                  if (last != null)
                    Text(
                      s.timeOf(last.at, clock.now()),
                      style: context.text.bodySmall!.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            PlayButton(social, chat, onPlay: onPlay),
          ],
        ),
      ),
    );
  }
}

/// Gives this player's code to a friend, or takes one.
class AddFriendScreen extends StatefulWidget {
  const AddFriendScreen(this.social, {super.key, this.initial = ''});
  final Social social;

  /// From a link that opened the app.
  final String initial;

  @override
  State<AddFriendScreen> createState() => _AddFriendScreenState();
}

class _AddFriendScreenState extends State<AddFriendScreen> {
  late final _code = TextEditingController(text: widget.initial);
  bool _busy = false, _good = false;
  String? _answer;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _ask() async {
    final code = friendFromText(_code.text);
    if (code == null || _busy) return;
    FocusScope.of(context).unfocus();
    final s = Strings.of(context);
    setState(() {
      _busy = true;
      _answer = null;
    });
    try {
      final result = await widget.social.ask(code);
      _good = result == 'asked' || result == 'friends';
      _answer = s.asked(result);
    } on SocialException catch (e) {
      _good = false;
      _answer = socialProblem(s, e.problem);
    }
    if (!mounted) return;
    if (_good) _code.clear();
    setState(() => _busy = false);
  }

  Future<void> _scan() async {
    FocusScope.of(context).unfocus();
    final code = await Navigator.of(context).push(
      MaterialPageRoute<String>(builder: (_) => const ScanScreen(friend: true)),
    );
    if (code == null || !mounted) return;
    _code.text = code;
    await _ask();
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.addFriend)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: AppTokens.base),
          children: [
            SectionLabel(s.friendCode),
            TextField(
              controller: _code,
              autocorrect: false,
              enableSuggestions: false,
              textAlign: TextAlign.center,
              textCapitalization: TextCapitalization.characters,
              style: context.text.titleLarge!.copyWith(letterSpacing: 4),
              inputFormatters: [
                TextInputFormatter.withFunction((old, now) {
                  // A pasted message holds the link of a friend.
                  final code = RegExp(
                    r'(?:#|friend/)([A-HJ-NP-Z2-9]{8})\b',
                    caseSensitive: false,
                  ).firstMatch(now.text)?.group(1);
                  final text = (code ?? now.text).toUpperCase().replaceAll(
                    RegExp('[^A-Z0-9]'),
                    '',
                  );
                  if (text.length > 8) return old;
                  return TextEditingValue(
                    text: text,
                    selection: text.length == now.text.length
                        ? now.selection
                        : TextSelection.collapsed(offset: text.length),
                  );
                }),
              ],
              onSubmitted: (_) => _ask(),
            ),
            const SizedBox(height: AppTokens.md),
            ListenableBuilder(
              listenable: _code,
              builder: (context, _) => FilledButton(
                onPressed: _busy || friendFromText(_code.text) == null
                    ? null
                    : _ask,
                child: Text(s.askFriend, textAlign: TextAlign.center),
              ),
            ),
            const SizedBox(height: AppTokens.sm),
            OutlinedButton.icon(
              onPressed: _busy ? null : _scan,
              icon: const Icon(Icons.qr_code_scanner_rounded),
              label: Text(s.scanQr, textAlign: TextAlign.center),
            ),
            if (_answer case final answer?)
              Padding(
                padding: const EdgeInsets.only(top: AppTokens.md),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    answer,
                    textAlign: TextAlign.center,
                    style: context.text.bodyLarge!.copyWith(
                      color: _good
                          ? context.colors.primary
                          : context.colors.error,
                    ),
                  ),
                ),
              ),
            SectionLabel(s.myCode),
            ListenableBuilder(
              listenable: widget.social,
              builder: (context, _) =>
                  InvitePanel(widget.social.code, friend: true),
            ),
            const SizedBox(height: AppTokens.sm),
            TextButton(
              onPressed: () async {
                final sure = await askFirst(
                  context,
                  title: s.newCode,
                  body: s.newCodeBody,
                  yes: s.newCode,
                );
                if (sure && context.mounted) {
                  await tryWithFriends(context, widget.social.newCode);
                }
              },
              child: Text(s.newCode),
            ),
            const SizedBox(height: AppTokens.base),
          ],
        ),
      ),
    );
  }
}
