import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../session/session.dart';
import 'panels.dart';
import 'strings.dart';
import 'table_view.dart';
import 'theme.dart';

/// Shows a session in whatever state it is: lobby, table or problem.
class GameScreen extends StatelessWidget {
  const GameScreen(this.session, {super.key});
  final GameSession session;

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
                onLeave: leave,
              ),
              SessionStatus.connecting => _Notice(
                text: s.connecting,
                busy: true,
                onBack: leave,
              ),
              SessionStatus.lobby ||
              SessionStatus.playing => _Lobby(session, onLeave: leave),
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
  const _Lobby(this.session, {required this.onLeave});
  final GameSession session;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final session = this.session;
    final muted = context.text.bodyMedium!.copyWith(
      color: context.colors.onSurfaceVariant,
    );
    return ListView(
      padding: const EdgeInsets.all(AppTokens.lg),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: IconButton(
            tooltip: s.leave,
            onPressed: onLeave,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
        const SizedBox(height: AppTokens.base),
        Text(s.shareCode, style: context.text.headlineSmall),
        const SizedBox(height: AppTokens.base),
        Panel(
          child: Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: SelectableText(
                    session.code ?? '',
                    style: context.text.displayMedium!.copyWith(
                      letterSpacing: 6,
                      color: context.colors.primary,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: s.copyCode,
                icon: const Icon(Icons.copy_rounded),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: session.code ?? ''));
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(s.copied)));
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: AppTokens.lg),
        for (final seat in session.seats) ...[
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
            ),
          ),
          const SizedBox(height: AppTokens.sm),
        ],
        const SizedBox(height: AppTokens.base),
        if (session is HostSession) ...[
          FilledButton(onPressed: session.start, child: Text(s.start)),
          const SizedBox(height: AppTokens.sm),
          Text(s.botFills, textAlign: TextAlign.center, style: muted),
        ] else
          Text(s.waitingStart, textAlign: TextAlign.center, style: muted),
      ],
    );
  }
}
