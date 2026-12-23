import 'dart:math';

import 'package:flutter/material.dart';

import '../stats.dart';
import 'strings.dart';
import 'theme.dart';

/// The scores as a gold line, without axes. For small tiles.
class ScoreSparkline extends StatelessWidget {
  const ScoreSparkline(this.games, {super.key});
  final List<GameRecord> games;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size.infinite,
      painter: _LinePainter(
        [for (final g in games) g.score],
        gold: context.colors.primary,
        surface: context.tokens.panelTop,
        grid: null,
        selected: games.length - 1,
      ),
    ),
  );
}

/// Score of each game. Touch or drag to read one of them.
class ScoreChart extends StatefulWidget {
  const ScoreChart(this.games, {super.key});
  final List<GameRecord> games;

  @override
  State<ScoreChart> createState() => _ScoreChartState();
}

class _ScoreChartState extends State<ScoreChart> {
  int? _picked;

  @override
  void didUpdateWidget(ScoreChart old) {
    super.didUpdateWidget(old);
    if (old.games.length != widget.games.length) _picked = null;
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final games = widget.games;
    final selected = _picked ?? games.length - 1;
    final game = games[selected];
    final muted = context.text.bodySmall!.copyWith(
      color: context.colors.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(s.points(game.score), style: context.text.titleLarge),
        Text('${s.date(game.date)}   ${s.place(game.place)}', style: muted),
        const SizedBox(height: AppTokens.md),
        SizedBox(
          height: 140,
          child: LayoutBuilder(
            builder: (context, box) {
              void pick(Offset at) {
                final x = _LinePainter.inset;
                final room = box.maxWidth - 2 * x;
                final i = ((at.dx - x) / room * (games.length - 1)).round();
                setState(() => _picked = i.clamp(0, games.length - 1));
              }

              return Semantics(
                label: s.scoreCurve,
                value: games.map((g) => g.score).join(', '),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => pick(d.localPosition),
                  onHorizontalDragUpdate: (d) => pick(d.localPosition),
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: _LinePainter(
                      [for (final g in games) g.score],
                      gold: context.colors.primary,
                      surface: context.tokens.panelTop,
                      grid: context.colors.outlineVariant,
                      selected: selected,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: AppTokens.sm),
        Text(s.lowerIsBetter, style: muted),
      ],
    );
  }
}

class _LinePainter extends CustomPainter {
  const _LinePainter(
    this.values, {
    required this.gold,
    required this.surface,
    required this.grid,
    required this.selected,
  });

  final List<int> values;
  final Color gold, surface;
  final Color? grid;
  final int selected;

  static const inset = 6.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final top = max(1, values.reduce(max));
    final base = size.height - inset;
    final room = size.width - 2 * inset;
    Offset at(int i) => Offset(
      values.length == 1
          ? size.width / 2
          : inset + room * i / (values.length - 1),
      base - (base - inset) * values[i] / top,
    );
    if (grid case final color?) {
      final line = Paint()
        ..color = color
        ..strokeWidth = 1;
      for (var i = 0; i <= 2; i++) {
        final y = inset + (base - inset) * i / 2;
        canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
      }
      final x = at(selected).dx;
      canvas.drawLine(
        Offset(x, inset),
        Offset(x, base),
        Paint()..color = gold.withValues(alpha: 0.5),
      );
    }
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    if (values.length > 1) {
      final area = Path.from(path)
        ..lineTo(at(values.length - 1).dx, base)
        ..lineTo(at(0).dx, base)
        ..close();
      canvas
        ..drawPath(
          area,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [gold.withValues(alpha: 0.3), gold.withValues(alpha: 0)],
            ).createShader(Offset.zero & size),
        )
        ..drawPath(
          path,
          Paint()
            ..color = gold
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 2,
        );
    }
    canvas
      ..drawCircle(at(selected), 6, Paint()..color = surface)
      ..drawCircle(at(selected), 4, Paint()..color = gold);
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.selected != selected ||
      old.gold != gold ||
      old.values.length != values.length ||
      old.values.join() != values.join();
}

/// Share of games won, as a ring.
class WinRing extends StatelessWidget {
  const WinRing(this.percent, {super.key, required this.label});
  final int percent;
  final String label;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: AspectRatio(
      aspectRatio: 1,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: percent / 100),
        duration: context.motion(700),
        curve: Curves.easeOutCubic,
        builder: (context, value, child) => CustomPaint(
          painter: _RingPainter(
            value,
            gold: context.colors.primary,
            track: context.colors.outlineVariant,
          ),
          child: child,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.base),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('$percent%', style: context.text.headlineSmall),
                Text(
                  label,
                  style: context.text.bodySmall!.copyWith(
                    color: context.colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.value, {required this.gold, required this.track});
  final double value;
  final Color gold, track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(4);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 5;
    canvas.drawArc(rect, 0, 2 * pi, false, paint..color = track);
    if (value > 0) {
      canvas.drawArc(rect, -pi / 2, 2 * pi * value, false, paint..color = gold);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.gold != gold;
}

/// One horizontal bar with its name and number.
class StatBar extends StatelessWidget {
  const StatBar({
    super.key,
    required this.leading,
    required this.label,
    required this.value,
    required this.max,
  });
  final Widget leading;
  final String label;
  final int value, max;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          leading,
          const SizedBox(width: AppTokens.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (label.isNotEmpty) ...[
                  Text(label, style: context.text.bodyMedium),
                  const SizedBox(height: AppTokens.xs),
                ],
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: SizedBox(
                    height: 8,
                    child: ColoredBox(
                      color: context.colors.outlineVariant,
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: max == 0 ? 0 : value / max,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: context.colors.primary,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppTokens.md),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 32),
            child: Text(
              '$value',
              textAlign: TextAlign.end,
              style: context.text.titleMedium,
            ),
          ),
        ],
      ),
    ),
  );
}
