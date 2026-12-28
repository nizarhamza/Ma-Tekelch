import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../session/session.dart';
import '../session/voice.dart';
import '../settings.dart';
import '../sound.dart';
import 'bot_levels.dart';
import 'card_widgets.dart';
import 'panels.dart';
import 'room_tools.dart';
import 'strings.dart';
import 'table_view.dart';
import 'theme.dart';

/// Shows a session in whatever state it is: lobby, table or problem.
class GameScreen extends StatefulWidget {
  const GameScreen(this.session, {super.key, this.voice, this.settings});
  final GameSession session;

  /// Can be changed at the table.
  final Settings? settings;

  /// Null when playing alone.
  final VoiceRoom? voice;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with WidgetsBindingObserver {
  GameSession get session => widget.session;
  VoiceRoom? get voice => widget.voice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _obey();
    widget.settings?.addListener(_obey);
    session.addListener(_endVoice);
    session.addListener(_followSeat);
    session.addListener(_hearRoom);
    session.addListener(_chooseMusic);
    voice?.addListener(_chooseMusic);
    _hearRoom();
    _chooseMusic();
  }

  void _obey() => session.autoPlay = widget.settings?.autoPlay ?? true;

  @override
  void dispose() {
    widget.settings?.removeListener(_obey);
    session.removeListener(_endVoice);
    session.removeListener(_followSeat);
    session.removeListener(_hearRoom);
    session.removeListener(_chooseMusic);
    voice?.removeListener(_chooseMusic);
    _sounds?.music = false;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Nobody should be heard while they think the app is closed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) voice?.closeMic();
  }

  late final _sounds = SoundScope.of(context);
  ChatMessage? _lastMessage;

  /// How many people are in the room, null before the host said so.
  int? _people;

  /// How many wait for an answer.
  int _asking = 0;

  /// Somebody wrote, came in, came back, or wants to.
  void _hearRoom() {
    final first = _people == null;
    final message = session.chat.where((m) => !m.mine).lastOrNull;
    if (message != null && message != _lastMessage && !first) {
      _sounds?.play(Sound.message);
    }
    _lastMessage = message;
    if (session.seats.isEmpty) return;
    final people = session.seats
        .where((s) => s.kind == SeatKind.human && s.online)
        .length;
    final asking = session.requests.length;
    if (!first && (people > _people! || asking > _asking)) {
      _sounds?.play(Sound.join);
    }
    _people = people;
    _asking = asking;
  }

  /// During the game, unless people are talking.
  void _chooseMusic() {
    final voice = this.voice;
    final talking =
        voice != null &&
        (voice.micOn || !voice.muted && voice.talking.isNotEmpty);
    _sounds?.music = session.status == SessionStatus.playing && !talking;
  }

  late int? _seat = session.seat;

  void _followSeat() {
    if (session.seat == _seat) return;
    _seat = session.seat;
    voice?.seatChanged();
  }

  void _endVoice() {
    if (session.status
        case SessionStatus.connecting ||
            SessionStatus.asking ||
            // It can still connect.
            SessionStatus.noConnection ||
            SessionStatus.lobby ||
            SessionStatus.playing) {
      if (session.transport != null) return;
    }
    voice?.hangUp();
  }

  Future<void> _leave(BuildContext context) async {
    final s = Strings.of(context);
    final offline = session.code == null;
    final running =
        session.status == SessionStatus.playing ||
        session.status == SessionStatus.lobby;
    final over = session.view?.history.length == 20;
    if (running && !over) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(s.leaveTitle),
          content: Text(
            offline
                ? s.leaveOffline
                : session.isHost
                ? s.leaveHost
                : s.leaveGuest,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(s.stay),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(s.leave),
            ),
          ],
        ),
      );
      if (sure != true || !context.mounted) return;
    }
    // Offline games stay saved. A room that never connected has nothing to
    // tell anyone, and a resumed one must stay resumable.
    voice?.hangUp();
    if (!offline && running) await session.leave();
    if (context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) {
      final s = Strings.of(context);
      void leave() => _leave(context);
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) leave();
        },
        child: Scaffold(
          body: SafeArea(
            child: switch (session.status) {
              SessionStatus.playing when session.view != null => TableView(
                session,
                settings: widget.settings,
                // Nobody to talk to, after going on without the friends.
                voice: session.transport == null ? null : voice,
                onLeave: leave,
              ),
              SessionStatus.connecting => _Notice(
                text: s.connecting,
                busy: true,
                onBack: leave,
              ),
              SessionStatus.lobby || SessionStatus.playing => _Lobby(
                session,
                voice: voice,
                onLeave: leave,
              ),
              SessionStatus.asking => _Notice(
                text: s.asking,
                busy: true,
                onBack: leave,
              ),
              SessionStatus.declined => _Notice(
                text: s.declined,
                onBack: leave,
              ),
              SessionStatus.noConnection => _Notice(
                text: s.noConnection,
                onBack: leave,
                actions: [
                  FilledButton(onPressed: session.retry, child: Text(s.retry)),
                  if (session.canPlayAlone) ...[
                    const SizedBox(height: AppTokens.md),
                    OutlinedButton(
                      onPressed: session.playAlone,
                      child: Text(s.playAlone),
                    ),
                    const SizedBox(height: AppTokens.xs),
                    Text(
                      s.playAloneHint,
                      textAlign: TextAlign.center,
                      style: context.text.bodyMedium!.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: AppTokens.md),
                ],
              ),
              SessionStatus.roomNotFound => _Notice(
                text: s.roomNotFound,
                onBack: leave,
              ),
              SessionStatus.roomFull => _Notice(
                text: s.roomFull,
                onBack: leave,
              ),
              SessionStatus.wrongVersion => _Notice(
                text: s.wrongVersion,
                onBack: leave,
              ),
              SessionStatus.removed => _Notice(text: s.removed, onBack: leave),
              SessionStatus.hostGone ||
              SessionStatus.closed => _Notice(text: s.hostGone, onBack: leave),
            },
          ),
        ),
      );
    },
  );
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.text,
    required this.onBack,
    this.busy = false,
    this.actions = const [],
  });

  /// What can be done, other than going back.
  final List<Widget> actions;
  final String text;
  final bool busy;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(AppTokens.xl),
      child: Column(
        children: [
          if (busy) ...[
            const CircularProgressIndicator(),
            const SizedBox(height: AppTokens.lg),
          ],
          Text(
            text,
            textAlign: TextAlign.center,
            style: context.text.headlineSmall,
          ),
          const SizedBox(height: AppTokens.lg),
          ...actions,
          OutlinedButton(
            onPressed: onBack,
            child: Text(Strings.of(context).back),
          ),
        ],
      ),
    ),
  );
}

class _Lobby extends StatelessWidget {
  const _Lobby(this.session, {required this.voice, required this.onLeave});
  final GameSession session;
  final VoiceRoom? voice;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final session = this.session;
    final muted = context.text.bodyMedium!.copyWith(
      color: context.colors.onSurfaceVariant,
    );
    return Column(
      children: [
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  AppTokens.lg,
                  AppTokens.sm,
                  AppTokens.lg,
                  0,
                ),
                sliver: SliverList.list(
                  children: [
                    Row(
                      children: [
                        IconButton(
                          tooltip: s.leave,
                          onPressed: onLeave,
                          icon: const Icon(Icons.arrow_back_rounded),
                        ),
                        const Spacer(),
                        if (voice case final voice?) ...[
                          SoundButton(voice),
                          const SizedBox(width: AppTokens.xs),
                          MicButton(voice),
                          const SizedBox(width: AppTokens.xs),
                        ],
                        ChatButton(session, voice: voice),
                      ],
                    ),
                    const SizedBox(height: AppTokens.sm),
                    Text(s.shareCode, style: context.text.headlineSmall),
                    const SizedBox(height: AppTokens.md),
                    InvitePanel(session.code ?? ''),
                    const SizedBox(height: AppTokens.md),
                    if (session.isHost) ...[
                      Text(s.seatOrder, style: muted),
                      const SizedBox(height: AppTokens.sm),
                    ],
                  ],
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: AppTokens.lg),
                sliver: session.isHost
                    ? SliverReorderableList(
                        itemCount: session.seats.length,
                        onReorderItem: session.moveSeat,
                        onReorderStart: (_) => HapticFeedback.mediumImpact(),
                        itemBuilder: (context, i) =>
                            ReorderableDelayedDragStartListener(
                              key: ObjectKey(session.seats[i]),
                              index: i,
                              child: _SeatRow(session, i, voice: voice),
                            ),
                      )
                    : SliverList.builder(
                        itemCount: session.seats.length,
                        itemBuilder: (context, i) =>
                            _SeatRow(session, i, voice: voice),
                      ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.lg,
            AppTokens.sm,
            AppTokens.lg,
            AppTokens.base,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (session.isHost) ...[
                FilledButton(onPressed: session.start, child: Text(s.start)),
                const SizedBox(height: AppTokens.sm),
                Text(s.botFills, textAlign: TextAlign.center, style: muted),
              ] else if (session.canTakeOver)
                FilledButton(onPressed: session.takeOver, child: Text(s.goOn))
              else
                Text(
                  session.waitingForHost ? s.waitingHost : s.waitingStart,
                  textAlign: TextAlign.center,
                  style: muted,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Who sits where. Play goes from the first row to the last.
class _SeatRow extends StatelessWidget {
  const _SeatRow(this.session, this.index, {required this.voice});
  final GameSession session;
  final int index;
  final VoiceRoom? voice;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final colors = context.colors;
    final seat = session.seats[index];
    final open = seat.kind == SeatKind.open;
    final name = Text(
      open ? s.openSeat : seat.name,
      style: open
          ? context.text.bodyMedium!.copyWith(color: colors.onSurfaceVariant)
          : context.text.titleMedium,
    );
    // The name and the level of the bot need a line each in little room.
    final stacked = open && AppTokens.stacked(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.sm),
      child: Panel(
        padding: const EdgeInsets.only(left: AppTokens.base),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(
            children: [
              Text(
                '${index + 1}',
                style: context.text.titleMedium!.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: AppTokens.md),
              Icon(
                open
                    ? Icons.event_seat_outlined
                    : seat.online
                    ? Icons.person_rounded
                    : Icons.wifi_off_rounded,
                semanticLabel: seat.online ? null : s.away,
                color: open ? colors.outline : colors.primary,
              ),
              const SizedBox(width: AppTokens.md),
              Expanded(
                child: stacked
                    ? Padding(
                        padding: const EdgeInsets.only(top: AppTokens.sm),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [name, _BotLevel(session, index)],
                        ),
                      )
                    : name,
              ),
              if (voice case final voice?) TalkingMark(voice, index),
              if (open && !stacked) _BotLevel(session, index),
              if (mayRemove(session, index))
                IconButton(
                  tooltip: s.remove(seat.name),
                  onPressed: () => removePlayer(context, session, index),
                  icon: const Icon(Icons.person_remove_outlined),
                ),
              if (session.isHost)
                ReorderableDragStartListener(
                  index: index,
                  child: Padding(
                    padding: const EdgeInsets.all(AppTokens.md),
                    child: Icon(
                      Icons.drag_handle_rounded,
                      semanticLabel: s.moveSeat,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                )
              else
                const SizedBox(width: AppTokens.base),
            ],
          ),
        ),
      ),
    );
  }
}

/// How well the bot will play that takes an open seat. The host may change it.
class _BotLevel extends StatelessWidget {
  const _BotLevel(this.session, this.index);
  final GameSession session;
  final int index;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final level = session.seats[index].level;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          BotIcon(size: 20, level: level, label: s.bot),
          const SizedBox(width: AppTokens.sm),
          Flexible(
            child: session.isHost
                ? LevelLabel(s.level(level))
                : Text(s.level(level), style: context.text.titleSmall),
          ),
        ],
      ),
    );
    if (!session.isHost) return row;
    return LevelMenu(
      level: level,
      onChanged: (level) => session.setLevel(index, level),
      child: row,
    );
  }
}
