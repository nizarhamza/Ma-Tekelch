import 'dart:math';

import 'package:flutter/material.dart';

import '../account.dart';
import '../updater.dart';
import 'panels.dart';
import 'strings.dart';
import 'theme.dart';

/// Sign in with Google, or who is signed in.
class AccountSection extends StatelessWidget {
  const AccountSection(this.account, {super.key});
  final Account account;

  Future<void> _signOut(BuildContext context, Strings s) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.signOutTitle),
        content: Text(s.signOutBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(s.signOut),
          ),
        ],
      ),
    );
    if (sure ?? false) await account.signOut();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: account,
    builder: (context, _) {
      final s = Strings.of(context);
      final user = account.user;
      final muted = context.text.bodyMedium!.copyWith(
        color: context.colors.onSurfaceVariant,
      );
      final problem = switch (account.problem) {
        null => null,
        AccountProblem.notSetUp => s.googleNotSetUp,
        AccountProblem.failed => s.accountFailed,
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (user == null) ...[
            Text(s.accountHint, style: muted),
            const SizedBox(height: AppTokens.md),
            FilledButton(
              onPressed: account.signIn,
              // Google asks for its own colours on this button.
              style: FilledButton.styleFrom(
                foregroundColor: const Color(0xFF1F1F1F),
                backgroundColor: Colors.white,
                backgroundBuilder: (_, _, child) => DecoratedBox(
                  decoration: ShapeDecoration(
                    color: Colors.white,
                    shape: StadiumBorder(
                      side: Theme.of(context).brightness == Brightness.light
                          ? const BorderSide(color: Color(0xFF747775))
                          : BorderSide.none,
                    ),
                  ),
                  child: child,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const CustomPaint(
                    size: Size.square(20),
                    painter: _GoogleMark(),
                  ),
                  const SizedBox(width: AppTokens.md),
                  Flexible(child: Text(s.signInGoogle)),
                ],
              ),
            ),
          ] else
            Panel(
              child: Row(
                children: [
                  Icon(
                    Icons.account_circle_rounded,
                    color: context.colors.primary,
                  ),
                  const SizedBox(width: AppTokens.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user.email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.titleSmall,
                        ),
                        Text(account.busy ? s.saving : s.saved, style: muted),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: s.signOut,
                    onPressed: () => _signOut(context, s),
                    icon: const Icon(Icons.logout_rounded),
                  ),
                ],
              ),
            ),
          if (problem != null) ...[
            const SizedBox(height: AppTokens.sm),
            Text(problem, style: muted.copyWith(color: context.colors.error)),
          ],
        ],
      );
    },
  );
}

class _GoogleMark extends CustomPainter {
  const _GoogleMark();

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.2;
    final ring = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: (size.width - stroke) / 2,
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    void arc(double from, double to, int color) => canvas.drawArc(
      ring,
      from * pi / 180,
      (to - from) * pi / 180,
      false,
      paint..color = Color(color),
    );
    arc(-160, -45, 0xFFEA4335);
    arc(150, 200, 0xFFFBBC05);
    arc(45, 150, 0xFF34A853);
    arc(0, 45, 0xFF4285F4);
    canvas.drawRect(
      Rect.fromLTRB(
        size.width / 2,
        (size.height - stroke) / 2,
        size.width,
        (size.height + stroke) / 2,
      ),
      Paint()..color = const Color(0xFF4285F4),
    );
  }

  @override
  bool shouldRepaint(_GoogleMark old) => false;
}

/// Offers a newer version of the app. Takes no room without one.
class UpdateBanner extends StatelessWidget {
  const UpdateBanner(this.updater, {super.key});
  final Updater updater;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updater,
    builder: (context, _) {
      final release = updater.release;
      if (release == null || updater.state == UpdateState.none) {
        return const SizedBox.shrink();
      }
      final s = Strings.of(context);
      final loading = updater.state == UpdateState.downloading;
      return Padding(
        padding: const EdgeInsets.only(bottom: AppTokens.md),
        child: Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                s.updateTitle(release.version),
                style: context.text.titleMedium,
              ),
              const SizedBox(height: AppTokens.xs),
              Text(
                switch (updater.state) {
                  UpdateState.downloading => s.updateLoading(
                    (updater.progress * 100).floor(),
                  ),
                  UpdateState.installing => s.updateInstalling,
                  UpdateState.failed => s.updateFailed,
                  UpdateState.ready => s.updateReady,
                  _ => s.updateBody(release.megabytes),
                },
                style: context.text.bodyMedium!.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppTokens.md),
              if (loading)
                LinearProgressIndicator(
                  value: updater.progress,
                  borderRadius: BorderRadius.circular(AppTokens.xs),
                )
              else
                FilledButton(
                  onPressed: updater.install,
                  child: Text(switch (updater.state) {
                    UpdateState.failed => s.retry,
                    UpdateState.ready => s.install,
                    _ => s.update,
                  }),
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// The installed version, and a way to look for a newer one now.
class VersionSection extends StatelessWidget {
  const VersionSection(this.updater, {super.key});
  final Updater updater;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updater,
    builder: (context, _) {
      final s = Strings.of(context);
      final checking = updater.result == CheckResult.checking;
      final news = switch (updater.result) {
        CheckResult.checking => s.checking,
        CheckResult.upToDate => s.upToDate,
        CheckResult.failed => s.checkFailed,
        CheckResult.none => null,
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (updater.installed case final version?)
            Text(s.version(version), style: context.text.titleMedium),
          if (news != null)
            Semantics(
              liveRegion: true,
              child: Text(
                news,
                style: context.text.bodyMedium!.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
            ),
          const SizedBox(height: AppTokens.md),
          UpdateBanner(updater),
          if (updater.state == UpdateState.none)
            OutlinedButton.icon(
              onPressed: checking ? null : () => updater.check(now: true),
              icon: const Icon(Icons.system_update_rounded),
              label: Text(s.checkUpdate, textAlign: TextAlign.center),
            ),
        ],
      );
    },
  );
}
