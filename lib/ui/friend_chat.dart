import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../social.dart';
import 'friends_view.dart';
import 'panels.dart';
import 'strings.dart';
import 'theme.dart';

/// Opens a room and invites these members of a chat, or with a code joins the
/// room of the one who invited.
typedef StartGame =
    Future<void> Function({String? code, String? chat, List<String> guests});

Future<void> openChat(
  BuildContext context,
  Social social,
  String chat,
  StartGame onPlay,
) => Navigator.of(context).push(
  MaterialPageRoute<void>(builder: (_) => ChatScreen(social, chat, onPlay)),
);

/// What a message says. [short] is on one line, with the name of the sender.
String letterText(
  Strings s,
  Social social,
  Letter letter, {
  bool short = false,
}) {
  final mine = letter.sender == social.me?.id;
  final others = [
    for (final g in letter.guests)
      if (g.id != social.me?.id) g.name,
  ].join(', ');
  final me = letter.guests.any((g) => g.id == social.me?.id);
  final names = me ? s.andYou(others) : others;
  return switch (letter.kind) {
    LetterKind.game when mine => s.youInvited(names),
    LetterKind.game when me && others.isEmpty => s.newsGame(letter.name),
    LetterKind.game => s.invited(letter.name, names),
    LetterKind.added when mine => s.youAdded(names),
    LetterKind.added when me && others.isEmpty => s.newsAdded(letter.name),
    LetterKind.added => s.added(letter.name, names),
    LetterKind.text when !short => letter.body,
    LetterKind.text =>
      '${mine ? s.you : letter.name}: ${letter.body.replaceAll('\n', ' ')}',
  };
}

/// Chooses who is invited, then opens the table.
class PlayButton extends StatelessWidget {
  const PlayButton(this.social, this.chat, {super.key, required this.onPlay});
  final Social social;
  final Chat chat;
  final StartGame onPlay;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: Strings.of(context).startGame,
    color: context.colors.primary,
    onPressed: social.others(chat).isEmpty
        ? null
        : () async {
            final guests = await showModalBottomSheet<List<String>>(
              context: context,
              isScrollControlled: true,
              useSafeArea: true,
              showDragHandle: true,
              builder: (_) => _GuestSheet(social.others(chat)),
            );
            if (guests != null) await onPlay(chat: chat.id, guests: guests);
          },
    icon: const Icon(Icons.play_circle_outline_rounded, size: 28),
  );
}

class _GuestSheet extends StatefulWidget {
  const _GuestSheet(this.people);
  final List<Person> people;

  @override
  State<_GuestSheet> createState() => _GuestSheetState();
}

class _GuestSheetState extends State<_GuestSheet> {
  /// Three others and this player fill the table.
  late final _chosen = {
    if (widget.people.length <= 3)
      for (final p in widget.people) p.id,
  };

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.base,
        0,
        AppTokens.base,
        AppTokens.base,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(s.startGame, style: context.text.titleLarge),
          const SizedBox(height: AppTokens.xs),
          Text(
            s.startGameHint,
            style: context.text.bodyMedium!.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppTokens.sm),
          Flexible(
            child: PeoplePicker(
              widget.people,
              chosen: _chosen,
              most: 3,
              onChanged: () => setState(() {}),
            ),
          ),
          const SizedBox(height: AppTokens.md),
          FilledButton(
            onPressed: _chosen.isEmpty
                ? null
                : () => Navigator.pop(context, _chosen.toList()),
            child: Text(s.inviteAndOpen, textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }
}

/// A list of people to tick. Changes [chosen], which stays below [most].
class PeoplePicker extends StatelessWidget {
  const PeoplePicker(
    this.people, {
    super.key,
    required this.chosen,
    required this.most,
    required this.onChanged,
    this.inside = false,
  });
  final List<Person> people;
  final Set<String> chosen;
  final int most;
  final VoidCallback onChanged;

  /// Whether it is part of another list, which scrolls.
  final bool inside;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: ListView(
      shrinkWrap: true,
      physics: inside ? const NeverScrollableScrollPhysics() : null,
      children: [
        for (final p in people)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            secondary: PersonMark(p.name, size: 40),
            title: Text(p.name),
            value: chosen.contains(p.id),
            onChanged: !chosen.contains(p.id) && chosen.length >= most
                ? null
                : (on) {
                    on! ? chosen.add(p.id) : chosen.remove(p.id);
                    onChanged();
                  },
          ),
      ],
    ),
  );
}

/// The messages with one friend or a group.
class ChatScreen extends StatefulWidget {
  const ChatScreen(this.social, this.id, this.onPlay, {super.key});
  final Social social;
  final String id;
  final StartGame onPlay;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _loading = false;
  Social get social => widget.social;

  @override
  void initState() {
    super.initState();
    social
      ..openChat(widget.id)
      ..addListener(_look);
  }

  @override
  void dispose() {
    social
      ..removeListener(_look)
      ..closeChat(widget.id);
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// The friend or the group may be gone while the chat is open.
  void _look() {
    if (social.chat(widget.id) != null || !mounted) return;
    if (social.state == SocialState.loading) return;
    social.removeListener(_look);
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    // Also what is open above it, such as the list of members.
    Navigator.of(context)
      ..popUntil((r) => r == route || r.isFirst)
      ..pop();
  }

  void _send() {
    final text = _text.text;
    if (cleanLetter(text).isEmpty) return;
    _text.clear();
    _focus.requestFocus();
    tryWithFriends(context, () => social.write(widget.id, text));
  }

  Future<void> _older() async {
    if (_loading) return;
    setState(() => _loading = true);
    await tryWithFriends(context, () => social.loadOlder(widget.id));
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _unfriend(Strings s, Person friend) async {
    final sure = await askFirst(
      context,
      title: s.removeTitle(friend.name),
      body: s.removeFriendBody,
      yes: s.removeButton,
    );
    if (sure && mounted) {
      await tryWithFriends(context, () => social.unfriend(friend.id));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: social,
    builder: (context, _) {
      final s = Strings.of(context);
      final chat = social.chat(widget.id);
      if (chat == null) return const Scaffold();
      final letters = social.letters(chat.id);
      final older = social.hasOlder(chat.id) && letters.length >= 30;
      final title = social.title(chat);
      return Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: Row(
            children: [
              PersonMark(title, group: chat.isGroup, size: 38),
              const SizedBox(width: AppTokens.md),
              Expanded(
                child: Text(title, maxLines: 1, overflow: TextOverflow.fade),
              ),
            ],
          ),
          actions: [
            PlayButton(social, chat, onPlay: widget.onPlay),
            if (chat.isGroup)
              IconButton(
                tooltip: s.members,
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => GroupScreen(social, chat.id),
                  ),
                ),
                icon: const Icon(Icons.group_rounded),
              )
            else if (social.others(chat).firstOrNull case final friend?)
              IconButton(
                tooltip: s.remove(friend.name),
                onPressed: () => _unfriend(s, friend),
                icon: const Icon(Icons.person_remove_outlined),
              ),
            const SizedBox(width: AppTokens.xs),
          ],
        ),
        // Down here so that a banner comes above it, not over it.
        bottomNavigationBar: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SafeArea(top: false, child: _composer(s)),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: letters.isEmpty
                    ? Center(
                        child: Text(
                          s.noMessages,
                          style: context.text.bodyLarge!.copyWith(
                            color: context.colors.onSurfaceVariant,
                          ),
                        ),
                      )
                    : ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.all(AppTokens.base),
                        itemCount: letters.length + (older ? 1 : 0),
                        itemBuilder: (context, i) => i == letters.length
                            ? TextButton(
                                onPressed: _loading ? null : _older,
                                child: Text(s.older),
                              )
                            : _LetterView(
                                social,
                                letters[letters.length - 1 - i],
                                before: letters.elementAtOrNull(
                                  letters.length - 2 - i < 0
                                      ? letters.length
                                      : letters.length - 2 - i,
                                ),
                                named: chat.isGroup,
                                onPlay: widget.onPlay,
                              ),
                      ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _composer(Strings s) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppTokens.base,
      AppTokens.xs,
      AppTokens.sm,
      AppTokens.md,
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: TextField(
            controller: _text,
            focusNode: _focus,
            minLines: 1,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: [LengthLimitingTextInputFormatter(maxLetter)],
            decoration: InputDecoration(hintText: s.chatHint),
          ),
        ),
        const SizedBox(width: AppTokens.xs),
        Padding(
          padding: const EdgeInsets.only(bottom: AppTokens.xs),
          child: IconButton(
            tooltip: s.send,
            onPressed: _send,
            color: context.colors.primary,
            icon: const Icon(Icons.send_rounded),
          ),
        ),
      ],
    ),
  );
}

class _LetterView extends StatelessWidget {
  const _LetterView(
    this.social,
    this.letter, {
    required this.before,
    required this.named,
    required this.onPlay,
  });
  final Social social;
  final Letter letter;

  /// The message above this one.
  final Letter? before;

  /// Whether to say who wrote it.
  final bool named;
  final StartGame onPlay;

  @override
  Widget build(BuildContext context) => switch (letter.kind) {
    LetterKind.text => _bubble(context),
    LetterKind.game => _game(context),
    LetterKind.added => Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.md),
      child: Text(
        letterText(Strings.of(context), social, letter),
        textAlign: TextAlign.center,
        style: _small(context),
      ),
    ),
  };

  TextStyle _small(BuildContext context) =>
      context.text.bodySmall!.copyWith(color: context.colors.onSurfaceVariant);

  Widget _bubble(BuildContext context) {
    final s = Strings.of(context);
    final mine = letter.sender == social.me?.id;
    final again =
        before?.kind == LetterKind.text && before?.sender == letter.sender;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width.clamp(0, 520) * 0.78,
        ),
        margin: const EdgeInsets.only(bottom: AppTokens.sm),
        padding: const EdgeInsets.symmetric(
          horizontal: AppTokens.md,
          vertical: AppTokens.sm,
        ),
        decoration: BoxDecoration(
          color: mine
              ? context.colors.primaryContainer
              : context.colors.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.tokens.hairline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (named && !mine && !again)
              Text(
                letter.name,
                style: context.text.bodySmall!.copyWith(
                  color: context.colors.primary,
                ),
              ),
            Text(letter.body, style: context.text.bodyLarge),
            const SizedBox(height: 2),
            if (letter.sent)
              Text(s.timeOf(letter.at, clock.now()), style: _small(context))
            else
              Icon(
                Icons.schedule_rounded,
                size: 14,
                semanticLabel: s.sending,
                color: context.colors.onSurfaceVariant,
              ),
          ],
        ),
      ),
    );
  }

  Widget _game(BuildContext context) {
    final s = Strings.of(context);
    final forMe = letter.guests.any((g) => g.id == social.me?.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.md),
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.style_rounded, color: context.colors.primary),
                const SizedBox(width: AppTokens.md),
                Expanded(
                  child: Text(
                    letterText(s, social, letter),
                    style: context.text.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.xs),
            Text(s.timeOf(letter.at, clock.now()), style: _small(context)),
            if (forMe) ...[
              const SizedBox(height: AppTokens.md),
              if (letter.over)
                Text(s.invitationOver, style: _small(context))
              else
                FilledButton(
                  onPressed: () => onPlay(code: letter.body),
                  child: Text(s.join),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A name and the friends who are in it. Returns the id of the new group.
class NewGroupScreen extends StatefulWidget {
  const NewGroupScreen(this.social, {super.key});
  final Social social;

  @override
  State<NewGroupScreen> createState() => _NewGroupScreenState();
}

class _NewGroupScreenState extends State<NewGroupScreen> {
  final _name = TextEditingController();
  final _chosen = <String>{};
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    setState(() => _busy = true);
    String? id;
    await tryWithFriends(
      context,
      () async =>
          id = await widget.social.createGroup(_name.text, _chosen.toList()),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (id != null) Navigator.pop(context, id);
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.newGroup)),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(AppTokens.base),
                children: [
                  TextField(
                    controller: _name,
                    onChanged: (_) => setState(() {}),
                    textCapitalization: TextCapitalization.sentences,
                    inputFormatters: [LengthLimitingTextInputFormatter(30)],
                    decoration: InputDecoration(labelText: s.groupName),
                  ),
                  SectionLabel(s.chooseMembers),
                  PeoplePicker(
                    widget.social.friends,
                    chosen: _chosen,
                    most: maxGroup - 1,
                    onChanged: () => setState(() {}),
                    inside: true,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppTokens.base),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed:
                      _busy || _chosen.isEmpty || _name.text.trim().isEmpty
                      ? null
                      : _create,
                  child: Text(s.create),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Who is in a group. Its owner can change that.
class GroupScreen extends StatelessWidget {
  const GroupScreen(this.social, this.id, {super.key});
  final Social social;
  final String id;

  Future<void> _rename(BuildContext context, Strings s, Chat chat) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(chat.name),
    );
    if (name != null && context.mounted) {
      await tryWithFriends(context, () => social.renameGroup(id, name));
    }
  }

  Future<void> _add(BuildContext context, Strings s, Chat chat) async {
    final inside = {for (final p in chat.members) p.id};
    final free = [
      for (final f in social.friends)
        if (!inside.contains(f.id)) f,
    ];
    if (free.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(s.everyoneIn)));
      return;
    }
    final chosen = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _AddSheet(free, maxGroup - inside.length),
    );
    if (chosen != null && context.mounted) {
      await tryWithFriends(context, () => social.addMembers(id, chosen));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: social,
    builder: (context, _) {
      final s = Strings.of(context);
      final chat = social.chat(id);
      if (chat == null) return const Scaffold();
      return Scaffold(
        appBar: AppBar(
          title: Text(chat.name, overflow: TextOverflow.fade),
          actions: [
            if (chat.mine)
              IconButton(
                tooltip: s.rename,
                onPressed: () => _rename(context, s, chat),
                icon: const Icon(Icons.edit_rounded),
              ),
            const SizedBox(width: AppTokens.xs),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.base),
            children: [
              SectionLabel(s.memberCount(chat.members.length)),
              for (final p in chat.members)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppTokens.sm),
                  child: Row(
                    children: [
                      PersonMark(p.name),
                      const SizedBox(width: AppTokens.md),
                      Expanded(
                        child: Text(
                          p.id == social.me?.id ? s.you : p.name,
                          style: context.text.titleMedium,
                        ),
                      ),
                      if (chat.mine && p.id != social.me?.id)
                        IconButton(
                          tooltip: s.remove(p.name),
                          onPressed: () => tryWithFriends(
                            context,
                            () => social.removeMember(id, p.id),
                          ),
                          icon: const Icon(Icons.close_rounded),
                        )
                      else
                        const SizedBox(height: 48),
                    ],
                  ),
                ),
              const SizedBox(height: AppTokens.md),
              if (chat.mine && chat.members.length < maxGroup) ...[
                OutlinedButton.icon(
                  onPressed: () => _add(context, s, chat),
                  icon: const Icon(Icons.person_add_alt_1_rounded),
                  label: Text(s.addMembers, textAlign: TextAlign.center),
                ),
                const SizedBox(height: AppTokens.sm),
              ],
              TextButton(
                onPressed: () async {
                  final sure = await askFirst(
                    context,
                    title: s.leaveGroup,
                    body: s.leaveGroupBody,
                    yes: s.leave,
                  );
                  if (sure && context.mounted) {
                    // The chat below closes itself, and this screen with it.
                    await tryWithFriends(
                      context,
                      () => social.removeMember(id),
                    );
                  }
                },
                child: Text(s.leaveGroup),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _NameDialog extends StatefulWidget {
  const _NameDialog(this.initial);
  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    if (_name.text.trim().isNotEmpty) Navigator.pop(context, _name.text);
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return AlertDialog(
      title: Text(s.rename),
      content: TextField(
        controller: _name,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        inputFormatters: [LengthLimitingTextInputFormatter(30)],
        decoration: InputDecoration(labelText: s.groupName),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s.cancel),
        ),
        FilledButton(onPressed: _submit, child: Text(s.rename)),
      ],
    );
  }
}

class _AddSheet extends StatefulWidget {
  const _AddSheet(this.people, this.most);
  final List<Person> people;
  final int most;

  @override
  State<_AddSheet> createState() => _AddSheetState();
}

class _AddSheetState extends State<_AddSheet> {
  final _chosen = <String>{};

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.base,
        0,
        AppTokens.base,
        AppTokens.base,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(s.addMembers, style: context.text.titleLarge),
          Flexible(
            child: PeoplePicker(
              widget.people,
              chosen: _chosen,
              most: widget.most,
              onChanged: () => setState(() {}),
            ),
          ),
          const SizedBox(height: AppTokens.md),
          FilledButton(
            onPressed: _chosen.isEmpty
                ? null
                : () => Navigator.pop(context, _chosen.toList()),
            child: Text(s.addMembers, textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }
}
