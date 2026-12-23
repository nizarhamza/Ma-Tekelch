import 'dart:math';

import 'package:flutter/material.dart';

import '../game/cards.dart';
import 'mode_icon.dart';
import 'strings.dart';
import 'theme.dart';

/// The modes that are left, around a circle. They fly out from its middle, and
/// then each one has its turn to move.
class ModeCircle extends StatefulWidget {
  const ModeCircle({
    super.key,
    required this.left,
    required this.title,
    this.onPick,
  });

  final List<GameMode> left;

  /// In the middle of the circle.
  final String title;

  /// Null when there is nothing to tap: a light then runs around the circle.
  final void Function(GameMode mode)? onPick;

  @override
  State<ModeCircle> createState() => ModeCircleState();
}

class ModeCircleState extends State<ModeCircle> with TickerProviderStateMixin {
  late final _arrival = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  /// The turn of one mode. With reduced motion only its rule is shown.
  late final _turn = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.onPick == null ? 420 : 2600),
    animationBehavior: AnimationBehavior.preserve,
  )..addStatusListener(_next);

  final _icons = [for (final _ in GameMode.values) GlobalKey()];

  /// Position in [ModeCircle.left] of the mode whose turn it is.
  int _active = 0;

  /// The mode that left the circle.
  GameMode? _taken;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_arrival.value > 0) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _arrival.value = 1;
    } else {
      _arrival.forward();
    }
    _turn.forward();
  }

  void _next(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    setState(() => _active++);
    _turn.forward(from: 0);
  }

  @override
  void dispose() {
    _arrival.dispose();
    _turn.dispose();
    super.dispose();
  }

  /// Takes the chosen [mode] out of the circle, for somebody else to draw.
  /// Returns where it was on the screen.
  Rect? take(GameMode mode) {
    final box =
        _icons[mode.index].currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    // Shown with the next frame, since the lights never rest.
    _taken = mode;
    return MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    // Names must fit between the icons, so they grow only a little.
    builder: (context, box) => MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: AnimatedBuilder(
        animation: Listenable.merge([_arrival, _turn]),
        builder: (context, _) => _circle(context, box.biggest),
      ),
    ),
  );

  Widget _circle(BuildContext context, Size room) {
    final s = Strings.of(context);
    final modes = widget.left;
    final still = MediaQuery.disableAnimationsOf(context);
    final active = modes[_active % modes.length];
    // Two sit side by side. Otherwise the first one is at the top.
    final first = modes.length == 2 ? pi : -pi / 2;
    final angles = [
      for (var i = 0; i < modes.length; i++) first + i * 2 * pi / modes.length,
    ];
    final icon = min(68.0, min(room.width * 0.2, room.height * 0.21));
    final name = MediaQuery.textScalerOf(context).scale(12) * 1.3;
    final width = max(icon, min(92.0, room.width * 0.28));
    // Two of five are at the bottom, which is less far from the middle than the
    // top. With fewer the circle keeps its place if it can.
    final down = angles.map(sin).fold(cos(pi / 5), max);
    final aside = angles.map(cos).fold(sin(2 * pi / 5), max);
    final radius = min(
      150.0,
      min(
        (room.width - width) / (2 * aside),
        (room.height - icon - name - AppTokens.xs) / (1 + down),
      ),
    );
    final height = radius * (1 + down) + icon + name + AppTokens.xs;
    final middle = Offset(
      room.width / 2,
      (room.height - height) / 2 + icon / 2 + radius,
    );
    final glow = sin(_turn.value * pi);

    Widget place(int i) {
      final mode = modes[i];
      final t = Interval(
        i * 0.08,
        0.62 + i * 0.09,
        curve: Curves.easeOutBack,
      ).transform(_arrival.value);
      final angle = angles[i] - (1 - t) * 2.2;
      final at = middle + Offset(cos(angle), sin(angle)) * radius * t;
      final mine = mode == active && _taken == null;
      return Positioned(
        left: at.dx - width / 2,
        top: at.dy - icon / 2,
        width: width,
        child: Opacity(
          opacity: mode == _taken ? 0 : (t * 2).clamp(0, 1),
          child: Transform.scale(
            scale: 0.3 + 0.7 * t,
            child: _ModeButton(
              mode,
              iconKey: _icons[mode.index],
              size: icon,
              glow: mine ? glow : 0,
              at: mine && !still && widget.onPick != null
                  ? (_turn.value / 0.8).clamp(0, 1)
                  : 1,
              onTap: widget.onPick == null ? null : () => widget.onPick!(mode),
            ),
          ),
        ),
      );
    }

    final inside = Size(
      min(
        radius * (modes.length == 3 ? 1.08 : 1.24),
        2 * radius * 0.95 - width,
      ),
      radius * 0.94,
    );
    final hint = _taken == null && widget.onPick != null
        ? s.modeHint(active)
        : null;
    return SizedBox.fromSize(
      size: room,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _CirclePainter(
                middle: middle,
                radius: radius,
                drawn: Curves.easeInOut.transform(_arrival.value),
                color: context.colors.primary,
              ),
            ),
          ),
          Positioned.fromRect(
            rect: Rect.fromCenter(
              center: middle + Offset(0, radius * 0.06),
              width: inside.width,
              height: inside.height,
            ),
            child: Opacity(
              opacity: _taken == null ? _arrival.value : 0,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: SizedBox(
                  width: inside.width,
                  child: Column(
                    children: [
                      Text(
                        widget.title,
                        textAlign: TextAlign.center,
                        style: context.text.titleLarge,
                      ),
                      if (hint != null) ...[
                        const SizedBox(height: AppTokens.xs),
                        // Each mode has the rule on its button for screen
                        // readers.
                        ExcludeSemantics(
                          child: Opacity(
                            opacity: min(
                              1,
                              min(_turn.value, 1 - _turn.value) * 10,
                            ),
                            // Room for two lines, so the title stays in place.
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight:
                                    MediaQuery.textScalerOf(context).scale(14) *
                                    2.6,
                              ),
                              child: Text(
                                hint,
                                textAlign: TextAlign.center,
                                style: context.text.bodySmall!.copyWith(
                                  color: context.colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          for (var i = 0; i < modes.length; i++) place(i),
        ],
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton(
    this.mode, {
    required this.iconKey,
    required this.size,
    required this.glow,
    required this.at,
    required this.onTap,
  });
  final GameMode mode;
  final Key iconKey;
  final double size, glow, at;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final gold = context.colors.primary;
    return Semantics(
      button: onTap != null,
      enabled: onTap != null,
      label: '${s.mode(mode)}. ${s.modeHint(mode)}',
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  if (glow > 0)
                    BoxShadow(
                      color: gold.withValues(alpha: 0.4 * glow),
                      blurRadius: size * 0.5,
                    ),
                ],
              ),
              child: Transform.scale(
                key: iconKey,
                scale: 1 + 0.12 * glow,
                child: ModeIcon(mode, size: size, at: at),
              ),
            ),
            const SizedBox(height: AppTokens.xs),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                s.mode(mode),
                maxLines: 1,
                style: context.text.titleSmall!.copyWith(
                  fontSize: 12,
                  height: 1.3,
                  color: glow > 0
                      ? Color.lerp(context.colors.onSurface, gold, glow)
                      : null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The thin line the modes sit on.
class _CirclePainter extends CustomPainter {
  const _CirclePainter({
    required this.middle,
    required this.radius,
    required this.drawn,
    required this.color,
  });
  final Offset middle;
  final double radius, drawn;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawArc(
    Rect.fromCircle(center: middle, radius: radius),
    -pi / 2,
    2 * pi * drawn,
    false,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = color.withValues(alpha: 0.28),
  );

  @override
  bool shouldRepaint(_CirclePainter old) =>
      old.middle != middle ||
      old.radius != radius ||
      old.drawn != drawn ||
      old.color != color;
}
