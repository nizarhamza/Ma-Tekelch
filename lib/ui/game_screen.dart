import 'package:flutter/material.dart';

import '../session/session.dart';
import '../session/voice.dart';
import 'panels.dart';
import 'room_tools.dart';
import 'strings.dart';
import 'table_view.dart';
import 'theme.dart';

/// Shows a session in whatever state it is: lobby, table or problem.
class GameScreen extends StatefulWidget {
  const GameScreen(this.session, {super.key, this.voice});
  final GameSession session;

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
    session.addListener(_endVoice);
  }

  @override
  void dispose() {
    session.removeListener(_endVoice);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Nobody should be heard while they think the app is closed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) voice?.closeMic();
  }

  void _endVoice() {
    if (session.status
        case SessionStatus.connecting ||
            SessionStatus.lobby ||
            SessionStatus.playing) {
      return;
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
                voice: voice,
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
              SessionStatus.noConnection => _Notice(
                text: s.noConnection,
                onBack: leave,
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
  const _Notice({required this.text, required this.onBack, this.busy = false});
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
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.lg,
              AppTokens.sm,
              AppTokens.lg,
              AppTokens.sm,
            ),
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
              for (final (i, seat) in session.seats.indexed) ...[
                Panel(
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    leading: Icon(
                      seat.kind == SeatKind.open
                          ? Icons.event_seat_outlined
                          : Icons.person_rounded,
                      color: seat.kind == SeatKind.open
                          ? context.colors.outline
                          : context.colors.primary,
                    ),
                    title: Text(
                      seat.kind == SeatKind.open ? s.openSeat : seat.name,
                      style: seat.kind == SeatKind.open
                          ? muted
                          : context.text.titleMedium,
                    ),
                    trailing: voice == null ? null : TalkingMark(voice!, i),
                  ),
                ),
                const SizedBox(height: AppTokens.sm),
              ],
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
              if (session is HostSession) ...[
                FilledButton(onPressed: session.start, child: Text(s.start)),
                const SizedBox(height: AppTokens.sm),
                Text(s.botFills, textAlign: TextAlign.center, style: muted),
              ] else
                Text(s.waitingStart, textAlign: TextAlign.center, style: muted),
            ],
          ),
        ),
      ],
    );
  }
}
