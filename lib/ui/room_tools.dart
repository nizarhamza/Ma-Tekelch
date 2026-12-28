import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../invite.dart';
import '../session/session.dart';
import '../session/voice.dart';
import 'card_widgets.dart';
import 'panels.dart';
import 'strings.dart';
import 'theme.dart';

/// A code with every way to give it to a friend: of a room, or of this player.
class InvitePanel extends StatelessWidget {
  const InvitePanel(this.code, {super.key, this.friend = false});
  final String code;

  /// Whether the code makes friends instead of opening a room.
  final bool friend;

  Future<void> _share(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    final s = Strings.of(context);
    final link = inviteLink(code);
    await SharePlus.instance.share(
      ShareParams(
        text: friend ? s.friendText(code, link) : s.inviteText(code, link),
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    // Dark on light with a clear edge, or cameras cannot read it.
    final qr = Container(
      decoration: BoxDecoration(
        color: context.tokens.cardFace,
        borderRadius: BorderRadius.circular(AppTokens.md),
      ),
      padding: const EdgeInsets.all(AppTokens.md),
      child: QrImageView(
        data: inviteLink(code),
        size: 148,
        padding: EdgeInsets.zero,
        semanticsLabel: s.qrLabel,
        eyeStyle: QrEyeStyle(
          eyeShape: QrEyeShape.square,
          color: context.tokens.blackSuit,
        ),
        dataModuleStyle: QrDataModuleStyle(
          dataModuleShape: QrDataModuleShape.square,
          color: context.tokens.blackSuit,
        ),
      ),
    );
    final gold = IconButton.styleFrom(
      foregroundColor: context.colors.primary,
      side: BorderSide(color: context.colors.outline),
    );
    final ways = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: SelectableText(
            code,
            style: context.text.titleLarge!.copyWith(
              letterSpacing: 3,
              color: context.colors.primary,
            ),
          ),
        ),
        const SizedBox(height: AppTokens.xs),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton.outlined(
              tooltip: s.copyCode,
              style: gold,
              icon: const Icon(Icons.copy_rounded, size: 20),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: code));
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(s.copied)));
              },
            ),
            const SizedBox(width: AppTokens.xs),
            Builder(
              builder: (context) => IconButton.outlined(
                tooltip: s.shareLink,
                style: gold,
                icon: const Icon(Icons.share_rounded, size: 20),
                onPressed: () => _share(context),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppTokens.xs),
        Text(
          friend ? s.myCodeHint : s.qrHint,
          textAlign: TextAlign.center,
          style: context.text.bodySmall!.copyWith(
            color: context.colors.onSurfaceVariant,
          ),
        ),
      ],
    );
    return Panel(
      padding: const EdgeInsets.all(AppTokens.md),
      child: AppTokens.stacked(context)
          ? Column(
              children: [
                qr,
                const SizedBox(height: AppTokens.md),
                ways,
              ],
            )
          : Row(
              children: [
                qr,
                const SizedBox(width: AppTokens.md),
                Expanded(child: ways),
              ],
            ),
    );
  }
}

/// Opens and closes this player's microphone.
class MicButton extends StatelessWidget {
  const MicButton(this.voice, {super.key});
  final VoiceRoom voice;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: voice,
    builder: (context, _) {
      final s = Strings.of(context);
      return IconButton(
        tooltip: voice.micOn ? s.micClose : s.micOpen,
        isSelected: voice.micOn,
        onPressed: voice.opening
            ? null
            : () async {
                HapticFeedback.selectionClick();
                final messenger = ScaffoldMessenger.of(context);
                await voice.toggleMic();
                if (voice.refused) {
                  messenger.showSnackBar(SnackBar(content: Text(s.micRefused)));
                }
              },
        style: IconButton.styleFrom(
          backgroundColor: voice.micOn ? context.colors.primary : null,
        ),
        color: context.colors.onSurfaceVariant,
        selectedIcon: Icon(Icons.mic_rounded, color: context.colors.onPrimary),
        icon: const Icon(Icons.mic_off_rounded),
      );
    },
  );
}

/// Hear the others, or not.
class SoundButton extends StatelessWidget {
  const SoundButton(this.voice, {super.key});
  final VoiceRoom voice;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: voice,
    builder: (context, _) {
      final s = Strings.of(context);
      return IconButton(
        tooltip: voice.muted ? s.soundOn : s.soundOff,
        onPressed: voice.toggleSound,
        color: voice.muted
            ? context.colors.onSurfaceVariant
            : context.colors.primary,
        icon: Icon(
          voice.muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
        ),
      );
    },
  );
}

/// Beside the name of a player whose microphone is open.
class TalkingMark extends StatelessWidget {
  const TalkingMark(this.voice, this.seat, {super.key, this.size = 20});
  final VoiceRoom voice;
  final int seat;
  final double size;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: voice,
    builder: (context, _) {
      if (!voice.talking.contains(seat)) return const SizedBox.shrink();
      final s = Strings.of(context);
      final lost = voice.unreachable.contains(seat);
      final icon = Icon(
        lost ? Icons.hearing_disabled_rounded : Icons.mic_rounded,
        size: size,
        semanticLabel: lost ? s.notHeard : s.talking,
        color: lost ? context.colors.error : context.colors.primary,
      );
      if (!lost) return icon;
      return Tooltip(
        message: s.notHeardWhy,
        triggerMode: TooltipTriggerMode.tap,
        showDuration: const Duration(seconds: 5),
        excludeFromSemantics: true,
        child: icon,
      );
    },
  );
}

/// Opens the messages, and counts those that arrived since.
class ChatButton extends StatefulWidget {
  const ChatButton(this.session, {super.key, this.voice});
  final GameSession session;
  final VoiceRoom? voice;

  @override
  State<ChatButton> createState() => _ChatButtonState();
}

class _ChatButtonState extends State<ChatButton> {
  ChatMessage? _lastRead;
  bool _open = false;

  @override
  void initState() {
    super.initState();
    _lastRead = widget.session.chat.lastOrNull;
  }

  Future<void> _show() async {
    _open = true;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => ChatSheet(widget.session, voice: widget.voice),
    );
    _open = false;
    if (mounted) setState(() => _lastRead = widget.session.chat.lastOrNull);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.session,
    builder: (context, _) {
      final s = Strings.of(context);
      final chat = widget.session.chat;
      final read = _lastRead == null ? -1 : chat.lastIndexOf(_lastRead!);
      final unread = _open
          ? 0
          : chat.skip(read + 1).where((m) => !m.mine).length;
      return IconButton(
        tooltip: unread == 0 ? s.chat : s.unread(unread),
        color: context.colors.onSurfaceVariant,
        onPressed: _show,
        icon: Badge(
          isLabelVisible: unread > 0,
          label: Text('$unread', textScaler: TextScaler.noScaling),
          child: const Icon(Icons.chat_bubble_outline_rounded),
        ),
      );
    },
  );
}

class ChatSheet extends StatefulWidget {
  const ChatSheet(this.session, {super.key, this.voice});
  final GameSession session;
  final VoiceRoom? voice;

  @override
  State<ChatSheet> createState() => _ChatSheetState();
}

class _ChatSheetState extends State<ChatSheet> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _send() {
    if (cleanChat(_text.text).isEmpty) return;
    widget.session.say(_text.text);
    _text.clear();
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final size = MediaQuery.sizeOf(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: size.height * 0.55,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppTokens.base),
              child: Row(
                children: [
                  Expanded(child: Text(s.chat, style: context.text.titleLarge)),
                  if (widget.voice case final voice?) ...[
                    SoundButton(voice),
                    const SizedBox(width: AppTokens.xs),
                    MicButton(voice),
                  ],
                ],
              ),
            ),
            Expanded(
              child: ListenableBuilder(
                listenable: widget.session,
                builder: (context, _) {
                  final chat = widget.session.chat;
                  if (chat.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(AppTokens.lg),
                        child: Text(
                          s.chatEmpty,
                          textAlign: TextAlign.center,
                          style: context.text.bodyMedium!.copyWith(
                            color: context.colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    );
                  }
                  return ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.all(AppTokens.base),
                    itemCount: chat.length,
                    itemBuilder: (context, i) =>
                        _Bubble(chat[chat.length - 1 - i]),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.base,
                AppTokens.xs,
                AppTokens.sm,
                AppTokens.md,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _text,
                      focusNode: _focus,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.send,
                      inputFormatters: [
                        LengthLimitingTextInputFormatter(maxChatLength),
                      ],
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(hintText: s.chatHint),
                    ),
                  ),
                  const SizedBox(width: AppTokens.xs),
                  IconButton(
                    tooltip: s.send,
                    onPressed: _send,
                    color: context.colors.primary,
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.message);
  final ChatMessage message;
  bool get mine => message.mine;

  @override
  Widget build(BuildContext context) => Align(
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
          if (!mine)
            Text(
              message.name,
              style: context.text.bodySmall!.copyWith(
                color: context.colors.primary,
              ),
            ),
          Text(message.text, style: context.text.bodyMedium),
          if (!message.sent)
            Icon(
              Icons.schedule_rounded,
              size: 14,
              semanticLabel: Strings.of(context).sending,
              color: context.colors.onSurfaceVariant,
            ),
        ],
      ),
    ),
  );
}

/// Shows a new message over the table for a moment.
class ChatToast extends StatefulWidget {
  const ChatToast(this.session, {super.key});
  final GameSession session;

  @override
  State<ChatToast> createState() => _ChatToastState();
}

class _ChatToastState extends State<ChatToast> {
  ChatMessage? _seen, _shown;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    _seen = widget.session.chat.lastOrNull;
    widget.session.addListener(_look);
  }

  @override
  void dispose() {
    widget.session.removeListener(_look);
    _hide?.cancel();
    super.dispose();
  }

  void _look() {
    final last = widget.session.chat.lastOrNull;
    if (last == null || identical(last, _seen)) return;
    _seen = last;
    if (last.mine) return;
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _shown = null);
    });
    if (mounted) setState(() => _shown = last);
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedSwitcher(
      duration: context.motion(200),
      child: switch (_shown) {
        null => const SizedBox.shrink(),
        final m => Semantics(
          key: ObjectKey(m),
          liveRegion: true,
          child: Container(
            margin: const EdgeInsets.all(AppTokens.sm),
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.md,
              vertical: AppTokens.sm,
            ),
            decoration: BoxDecoration(
              color: context.colors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: context.colors.outline),
            ),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${m.name}  ',
                    style: TextStyle(color: context.colors.primary),
                  ),
                  TextSpan(text: m.text),
                ],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.text.bodyMedium,
            ),
          ),
        ),
      },
    ),
  );
}

/// Whether this player may send the one in [seat] away.
bool mayRemove(GameSession session, int seat) =>
    session.isHost &&
    session.transport != null &&
    seat != session.seat &&
    session.seats[seat].kind == SeatKind.human;

/// Asks first, since it cannot be taken back.
Future<void> removePlayer(
  BuildContext context,
  GameSession session,
  int seat,
) async {
  final s = Strings.of(context);
  final player = session.seats[seat], id = player.id;
  final sure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(s.removeTitle(player.name)),
      content: Text(s.removeBody),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(s.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(s.removeButton),
        ),
      ],
    ),
  );
  // The players may sit in another order by now.
  final now = session.seats.indexWhere((x) => x.id == id);
  if (sure == true && id != null && now >= 0 && mayRemove(session, now)) {
    session.remove(now);
  }
}

/// Builds with the seconds that are left, or null when there is no limit.
class Countdown extends StatefulWidget {
  const Countdown(this.session, {super.key, required this.builder});
  final GameSession session;
  final Widget Function(BuildContext context, int? seconds) builder;

  @override
  State<Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<Countdown> {
  Timer? _tick;

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.session.timeLeft;
    _tick?.cancel();
    if (left != null && left > Duration.zero) {
      // Again when the number changes.
      final part = left.inMilliseconds % 1000;
      _tick = Timer(Duration(milliseconds: part == 0 ? 1000 : part), () {
        if (mounted) setState(() {});
      });
    }
    return widget.builder(
      context,
      left == null ? null : (left.inMilliseconds / 1000).ceil(),
    );
  }
}

/// Tells the host that somebody wants to come into the running game.
class RequestBar extends StatelessWidget {
  const RequestBar(this.session, {super.key});
  final GameSession session;

  @override
  Widget build(BuildContext context) {
    final request = session.requests.firstOrNull;
    if (request == null) return const SizedBox.shrink();
    final s = Strings.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.base,
        AppTokens.sm,
        AppTokens.base,
        0,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                s.wantsIn(request.name),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.text.titleMedium,
              ),
            ),
          ),
          const SizedBox(width: AppTokens.md),
          FilledButton(
            onPressed: () => _answer(context, request),
            child: Text(s.answer),
          ),
        ],
      ),
    );
  }

  Future<void> _answer(
    BuildContext context,
    JoinRequest request,
  ) => showDialog<void>(
    context: context,
    builder: (context) => ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final s = Strings.of(context);
        final waits = session.requests.contains(request);
        void answer(int? seat) {
          Navigator.pop(context);
          session.answer(request, seat);
        }

        return AlertDialog(
          scrollable: true,
          title: Text(s.wantsIn(request.name)),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(waits ? s.whichSeat : s.gaveUp(request.name)),
              // Somebody may come back while the host is thinking.
              for (final seat in waits ? session.freeSeats : const <int>[]) ...[
                const SizedBox(height: AppTokens.sm),
                OutlinedButton.icon(
                  onPressed: () => answer(seat),
                  icon: session.seats[seat].kind == SeatKind.bot
                      ? BotIcon(size: 18, label: s.bot)
                      : Icon(
                          Icons.wifi_off_rounded,
                          size: 18,
                          semanticLabel: s.away,
                        ),
                  label: Text(s.seatOf(session.seats[seat].name)),
                ),
              ],
            ],
          ),
          actions: [
            if (waits)
              TextButton(onPressed: () => answer(null), child: Text(s.refuse)),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(s.cancel),
            ),
          ],
        );
      },
    ),
  );
}
