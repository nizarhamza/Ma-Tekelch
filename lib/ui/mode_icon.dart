import 'dart:math';

import 'package:flutter/material.dart';

import '../game/cards.dart';
import 'card_widgets.dart';
import 'hero_art.dart';
import 'theme.dart';

/// The picture of a mode. Each one has a move of its own, which [at] runs
/// through from 0 to 1. It stands still at 1.
class ModeIcon extends StatelessWidget {
  const ModeIcon(this.mode, {super.key, this.size = 40, this.at = 1});
  final GameMode mode;
  final double size, at;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    Widget paint(CustomPainter painter) =>
        CustomPaint(size: Size.square(size), painter: painter);
    return SizedBox.square(
      dimension: size,
      // The name of the mode is always next to it, or given by the parent.
      child: ExcludeSemantics(
        child: switch (mode) {
          GameMode.dineri => paint(
            _DiamondPainter(at, tokens, context.text.titleLarge!),
          ),
          GameMode.king => _King(at, size),
          GameMode.dames => paint(_QueensPainter(at, context.text.titleLarge!)),
          GameMode.last => paint(_FlagPainter(at, tokens)),
          GameMode.generale => paint(_CrownPainter(at, tokens)),
        },
      ),
    );
  }
}

/// A mode icon that makes its move once, each time it becomes [active].
class LiveModeIcon extends StatefulWidget {
  const LiveModeIcon(
    this.mode, {
    super.key,
    required this.size,
    required this.active,
  });
  final GameMode mode;
  final double size;
  final bool active;

  @override
  State<LiveModeIcon> createState() => _LiveModeIconState();
}

class _LiveModeIconState extends State<LiveModeIcon>
    with SingleTickerProviderStateMixin {
  late final _move = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
    value: 1,
  );
  bool _started = false;

  void _start() {
    if (!MediaQuery.disableAnimationsOf(context)) _move.forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (widget.active) _start();
  }

  @override
  void didUpdateWidget(LiveModeIcon old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _start();
  }

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _move,
    builder: (context, _) =>
        ModeIcon(widget.mode, size: widget.size, at: _move.value),
  );
}

/// How far [t] is between [begin] and [end].
double _part(
  double t,
  double begin,
  double end, [
  Curve curve = Curves.linear,
]) => curve.transform(((t - begin) / (end - begin)).clamp(0, 1));

/// [path] with its origin at [at], [scale] times as large.
Path _placed(Path path, Offset at, double scale) =>
    path.transform(Matrix4.diagonal3Values(scale, scale, 1).storage).shift(at);

/// A letter whose top left corner is at [at].
void _letter(
  Canvas canvas,
  String text,
  TextStyle style,
  Color color,
  double size,
  Offset at, {
  double scale = 1,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: style.copyWith(
        color: color,
        fontSize: size,
        height: 1,
        letterSpacing: 0,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final middle = painter.size.center(at);
  canvas
    ..save()
    ..translate(middle.dx, middle.dy)
    ..scale(scale);
  painter.paint(canvas, -painter.size.center(Offset.zero));
  canvas.restore();
  painter.dispose();
}

/// Draws in a square of 100.
abstract class _ModePainter extends CustomPainter {
  const _ModePainter(this.at);
  final double at;

  void draw(Canvas canvas);

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.shortestSide / 100);
    draw(canvas);
    canvas.restore();
  }
}

/// The X of diamonds. Its diamond spins, and small ones fly off.
class _DiamondPainter extends _ModePainter {
  const _DiamondPainter(super.at, this.tokens, this.style);
  final AppTokens tokens;
  final TextStyle style;

  @override
  void draw(Canvas canvas) {
    final red = Paint()..color = tokens.redSuit;
    final gem = suitPath(Suit.diamonds);

    final fly = _part(at, 0.05, 0.85, Curves.easeOutCubic);
    if (fly > 0 && fly < 1) {
      for (var i = 0; i < 12; i++) {
        final angle = i * pi / 6 + 0.26;
        final way = Offset(cos(angle), sin(angle));
        final size = (i.isEven ? 0.17 : 0.11) * (1 - fly * 0.5);
        canvas.drawPath(
          _placed(
            gem,
            const Offset(50, 50) +
                way * (30 + fly * (i.isEven ? 58 : 44)) -
                Offset(50 * size, 50 * size),
            size,
          ),
          Paint()..color = tokens.redSuit.withValues(alpha: 1 - fly),
        );
      }
    }

    final card = RRect.fromLTRBR(17, 3, 83, 97, const Radius.circular(9));
    canvas
      ..drawRRect(
        card,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [tokens.cardFace, tokens.cardFaceShade],
          ).createShader(card.outerRect),
      )
      ..drawRRect(
        card.deflate(0.75),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = tokens.cardEdge,
      );
    _letter(
      canvas,
      'X',
      style,
      tokens.redSuit,
      37,
      const Offset(21, 6),
      scale: 1 + 0.18 * sin(_part(at, 0, 0.35) * pi),
    );
    canvas
      ..drawPath(_placed(gem, const Offset(25, 43), 0.18), red)
      ..save()
      ..translate(57, 68)
      ..scale(cos(_part(at, 0, 0.9, Curves.easeOutCubic) * 4 * pi), 1)
      ..drawPath(_placed(gem, const Offset(-24, -24), 0.48), red)
      ..restore();
  }

  @override
  bool shouldRepaint(_DiamondPainter old) =>
      old.at != at || old.tokens != tokens;
}

/// The king of hearts of the home screen. He turns from side to side while
/// sparks run around him.
class _King extends StatelessWidget {
  const _King(this.at, this.size);
  final double at, size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _SparksPainter(at, context.tokens.dust),
    child: Center(
      child: Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.16 / size)
          ..rotateY(0.75 * sin(at * 3 * pi) * (1 - at)),
        child: LeafCard(GameMode.king, width: size / cardRatio),
      ),
    ),
  );
}

class _SparksPainter extends _ModePainter {
  const _SparksPainter(super.at, this.color);
  final Color color;

  @override
  void draw(Canvas canvas) {
    if (at <= 0 || at >= 1) return;
    final strength = sin(at * pi);
    for (var i = 0; i < 3; i++) {
      for (var tail = 0; tail < 16; tail++) {
        final angle = (at * 1.4 + i / 3) * 2 * pi - tail * 0.05;
        canvas.drawCircle(
          const Offset(50, 50) + Offset(cos(angle), sin(angle)) * 66,
          2.2 * (1 - tail / 18),
          Paint()..color = color.withValues(alpha: strength * (1 - tail / 16)),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_SparksPainter old) => old.at != at || old.color != color;
}

/// The four queens, fanned like the logo: two cards of the dark theme and two
/// of the light one, in turn. The fan closes and opens, then each queen bows.
class _QueensPainter extends _ModePainter {
  const _QueensPainter(super.at, this.style);
  final TextStyle style;

  static const _corner = Offset(37, 89);
  static const _size = Size(45, 75);
  static const _suits = [Suit.spades, Suit.clubs, Suit.diamonds, Suit.hearts];

  @override
  void draw(Canvas canvas) {
    for (final (i, suit) in _suits.indexed) {
      final open =
          1 -
          _part(at, 0, 0.16, Curves.easeInOut) +
          _part(at, 0.18 + i * 0.05, 0.42 + i * 0.05, Curves.easeOutBack);
      final bow = sin(_part(at, 0.55 + i * 0.09, 0.73 + i * 0.09) * pi);
      canvas
        ..save()
        ..translate(_corner.dx, _corner.dy)
        ..rotate((-29 + 15 * i * open + 29 * (1 - open)) * pi / 180)
        ..translate(0, -_size.height - bow * 7);
      _card(canvas, suit, dark: i.isEven, front: i == 3);
      canvas.restore();
    }
  }

  void _card(
    Canvas canvas,
    Suit suit, {
    required bool dark,
    required bool front,
  }) {
    final look = dark ? AppTokens.night : AppTokens.day;
    final ink = dark ? look.leaf : look.blackSuit;
    final card = RRect.fromRectAndRadius(
      Offset.zero & _size,
      const Radius.circular(7),
    );
    canvas
      ..drawRRect(
        card,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [look.lacquer, look.lacquerEdge],
          ).createShader(card.outerRect),
      )
      ..drawRRect(
        card.deflate(0.8),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = look.leaf,
      );
    _letter(canvas, 'D', style, ink, 16.5, const Offset(3.2, 3.5));
    canvas.drawPath(
      _placed(suitPath(suit), const Offset(4, 21), 0.105),
      Paint()..color = ink,
    );
    if (!front) return;
    canvas
      ..drawPath(
        _placed(suitPath(suit), const Offset(11, 34), 0.29),
        Paint()..color = ink,
      )
      ..drawPath(
        _placed(crownPath(), const Offset(18.5, 43), 0.14),
        Paint()..color = look.lacquer,
      );
  }

  @override
  bool shouldRepaint(_QueensPainter old) => old.at != at;
}

/// The flag at the end of a race. It waves hard, then hangs in a light wind.
class _FlagPainter extends _ModePainter {
  const _FlagPainter(super.at, this.tokens);
  final AppTokens tokens;

  static const _columns = 5, _rows = 4;
  static const _cloth = Rect.fromLTWH(16, 13, 80, 60);

  /// How far the cloth is pushed down at [x], from 0 at the pole to 1.
  double _wave(double x) {
    final force = 5 + 7 * sin(at * pi);
    final phase = 0.2 - 3 * _part(at, 0, 1, Curves.easeOut);
    return force * (0.25 + 0.75 * x) * sin(2 * pi * (x * 0.95 + phase)) -
        force * 0.25 * sin(2 * pi * phase);
  }

  Offset _point(double x, double y) =>
      _cloth.topLeft + Offset(x * _cloth.width, y * _cloth.height + _wave(x));

  /// The part of the cloth between these shares of its width and height.
  Path _piece(double left, double top, double right, double bottom) {
    final steps = max(4, ((right - left) * 30).round());
    double x(int i) => left + (right - left) * i / steps;
    return Path()..addPolygon([
      for (var i = 0; i <= steps; i++) _point(x(i), top),
      for (var i = steps; i >= 0; i--) _point(x(i), bottom),
    ], true);
  }

  @override
  void draw(Canvas canvas) {
    final all = _piece(0, 0, 1, 1);
    canvas.drawPath(all, Paint()..color = AppTokens.day.cardFace);
    final black = Path();
    for (var row = 0; row < _rows; row++) {
      for (var column = 0; column < _columns; column++) {
        if ((row + column).isOdd) continue;
        black.addPath(
          _piece(
            column / _columns,
            row / _rows,
            (column + 1) / _columns,
            (row + 1) / _rows,
          ),
          Offset.zero,
        );
      }
    }
    canvas.drawPath(black, Paint()..color = tokens.blackSuit);
    // Folds: darker where the cloth goes down, lighter where it goes up.
    const folds = 16;
    canvas
      ..drawPath(
        all,
        Paint()
          ..shader = LinearGradient(
            colors: [
              for (var i = 0; i <= folds; i++)
                if (_wave(i / folds + 0.02) - _wave(i / folds - 0.02)
                    case final slope)
                  slope > 0
                      ? Colors.black.withValues(alpha: min(0.35, slope * 0.13))
                      : Colors.white.withValues(
                          alpha: min(0.22, -slope * 0.08),
                        ),
            ],
          ).createShader(_cloth),
      )
      ..drawPath(
        all,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 1.4
          ..color = tokens.cardEdge,
      );
    const pole = Rect.fromLTRB(11, 6, 16.5, 98);
    final gold = Paint()
      ..shader = LinearGradient(
        colors: [tokens.goldLight, tokens.leaf, tokens.goldDeep],
      ).createShader(pole);
    canvas
      ..drawRRect(RRect.fromRectAndRadius(pole, const Radius.circular(3)), gold)
      ..drawCircle(const Offset(13.75, 6), 4.6, gold);
  }

  @override
  bool shouldRepaint(_FlagPainter old) => old.at != at || old.tokens != tokens;
}

/// A golden crown. It jumps, lands, and a light runs over it.
class _CrownPainter extends _ModePainter {
  const _CrownPainter(super.at, this.tokens);
  final AppTokens tokens;

  static const _left = 3.0, _top = 16.0, _scale = 0.94;

  @override
  void draw(Canvas canvas) {
    final jump = sin(_part(at, 0, 0.32) * pi);
    final again = sin(_part(at, 0.32, 0.5) * pi);
    // Pressed flat for a moment when it lands.
    final press =
        sin(_part(at, 0.29, 0.37) * pi) * 0.14 +
        sin(_part(at, 0.48, 0.56) * pi) * 0.06;
    final shape = _placed(crownPath(), const Offset(_left, _top), _scale);
    final box = shape.getBounds();
    canvas
      ..save()
      ..translate(50, box.bottom - 34 * jump - 9 * again)
      ..rotate(-0.16 * jump)
      ..scale(1 + press * 0.6, 1 - press)
      ..translate(-50, -box.bottom);

    canvas
      ..drawPath(
        shape,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [tokens.goldLight, tokens.leaf, tokens.goldDeep],
            stops: const [0, 0.45, 1],
          ).createShader(box),
      )
      ..drawPath(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 1.4
          ..color = tokens.goldDeep,
      );

    final sheen = _part(at, 0.5, 0.85, Curves.easeInOut);
    if (sheen > 0 && sheen < 1) {
      final x = -20 + 140 * sheen;
      canvas
        ..save()
        ..clipPath(shape)
        ..drawPath(
          Path()..addPolygon([
            Offset(x, 0),
            Offset(x + 16, 0),
            Offset(x - 8, 100),
            Offset(x - 24, 100),
          ], true),
          Paint()..color = Colors.white.withValues(alpha: 0.65),
        )
        ..restore();
    }

    // Jewels: a ruby between two dark stones.
    void jewel(double x, double size, Color color) => canvas.drawPath(
      _placed(
        suitPath(Suit.diamonds),
        Offset(x - size * 50, 55 - size * 50),
        size,
      ),
      Paint()..color = color,
    );
    jewel(50, 0.17, tokens.redSuit);
    jewel(30, 0.11, tokens.blackSuit);
    jewel(70, 0.11, tokens.blackSuit);

    for (final (i, x, y) in const [
      (0, 6.0, 13.0),
      (1, 94.0, 13.0),
      (2, 50.0, 4.0),
    ]) {
      final t = _part(at, 0.52 + i * 0.12, 0.76 + i * 0.12);
      if (t > 0 && t < 1) {
        _twinkle(
          canvas,
          Offset(_left + x * _scale, _top + y * _scale),
          15 * sin(t * pi),
        );
      }
    }
    canvas.restore();
  }

  /// A glint with four thin rays.
  void _twinkle(Canvas canvas, Offset at, double r) {
    final path = Path()..moveTo(at.dx, at.dy - r);
    for (final (dx, dy) in const [(1, 0), (0, 1), (-1, 0), (0, -1)]) {
      path.quadraticBezierTo(at.dx, at.dy, at.dx + dx * r, at.dy + dy * r);
    }
    canvas.drawPath(path, Paint()..color = tokens.dust);
  }

  @override
  bool shouldRepaint(_CrownPainter old) => old.at != at || old.tokens != tokens;
}
