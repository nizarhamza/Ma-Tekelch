import 'dart:math';

import 'package:flutter/material.dart';

import '../game/cards.dart';
import 'card_widgets.dart';
import 'strings.dart';
import 'theme.dart';

/// A card above its plinth, in a ring of gold. It floats and turns for as long
/// as it is on screen, and spins into the card of the next mode every [each].
/// The king of hearts comes first. Everything is drawn, so it stays sharp on any
/// screen and adds nothing to the download.
class HeroArt extends StatefulWidget {
  const HeroArt({super.key, required this.width});
  final double width;

  static const each = Duration(seconds: 30);

  /// The last part of [each], in which the card spins.
  static const spin = Duration(milliseconds: 1500);

  static const modes = [
    GameMode.king,
    GameMode.dames,
    GameMode.dineri,
    GameMode.last,
    GameMode.generale,
  ];

  /// Height for a given [width].
  static const ratio = 1.36;

  @override
  State<HeroArt> createState() => _HeroArtState();
}

class _HeroArtState extends State<HeroArt> with TickerProviderStateMixin {
  late final _arrival = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  /// One turn to each side and back.
  late final _sway = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );

  /// Once through all the modes.
  late final _round = AnimationController(
    vsync: this,
    duration: HeroArt.each * HeroArt.modes.length,
  );

  /// The mode on the card, and how far it has spun into the next one.
  (int, double) get _shown {
    final at = _round.value * HeroArt.modes.length;
    final mode = at.floor() % HeroArt.modes.length;
    final share = HeroArt.spin.inMilliseconds / HeroArt.each.inMilliseconds;
    return (mode, ((at - at.floor() - 1 + share) / share).clamp(0, 1));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _arrival.value = 1;
      _sway
        ..stop()
        ..value = 0;
      _round
        ..stop()
        ..value = 0;
      return;
    }
    if (_arrival.value == 0) _arrival.forward();
    if (!_sway.isAnimating) _sway.repeat();
    if (!_round.isAnimating) _round.repeat();
  }

  @override
  void dispose() {
    _arrival.dispose();
    _sway.dispose();
    _round.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final gold = tokens.leaf;
    final width = widget.width;
    final size = Size(width, width * HeroArt.ratio);
    final center = Offset(width * 0.5, width * 0.56);
    final radius = width * 0.43;
    final ground = center.dy + radius * 0.93;
    final cardWidth = width * 0.5;
    return ExcludeSemantics(
      child: SizedBox.fromSize(
        size: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // Costly to draw, so it is kept apart from what always moves.
            Positioned.fill(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _arrival,
                  builder: (context, _) => CustomPaint(
                    painter: _ScenePainter(
                      center: center,
                      radius: radius,
                      ground: ground,
                      ring: Curves.easeInOutCubic.transform(
                        (_arrival.value / 0.8).clamp(0, 1),
                      ),
                      tokens: tokens,
                      gold: gold,
                      night: context.colors.surface,
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _SparkPainter(
                    _sway,
                    burst: () => _shown.$2,
                    center: center,
                    radius: radius,
                    color: tokens.dust,
                  ),
                ),
              ),
            ),
            Positioned(
              left: center.dx - cardWidth / 2,
              top: ground - cardWidth * cardRatio + width * 0.015,
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: Listenable.merge([_arrival, _sway, _round]),
                  builder: (context, _) {
                    final (mode, part) = _shown;
                    final spin = Curves.easeInOutCubic.transform(part);
                    final rise = Curves.easeOutCubic.transform(
                      ((_arrival.value - 0.15) / 0.6).clamp(0, 1),
                    );
                    final turn = _sway.value * 2 * pi;
                    // Twice up and down for each turn from side to side.
                    final float = (1 - cos(turn * 2)) / 2;
                    final yaw =
                        2 * pi * spin - 0.32 * cos(turn) - 0.2 * sin(turn);
                    // Once around: this mode, the back, then the next mode.
                    final face = cos(yaw) < 0
                        ? CardBack(width: cardWidth)
                        : LeafCard(
                            HeroArt.modes[(mode + spin.round()) %
                                HeroArt.modes.length],
                            width: cardWidth,
                          );
                    return Opacity(
                      opacity: rise,
                      child: Transform.translate(
                        offset: Offset(
                          0,
                          (1 - rise) * width * 0.08 -
                              float * width * 0.045 -
                              sin(part * pi) * width * 0.06,
                        ),
                        child: Transform(
                          alignment: Alignment.bottomCenter,
                          transform: Matrix4.identity()
                            ..setEntry(3, 2, 0.0016)
                            ..rotateY(yaw)
                            ..rotateZ(0.03 * sin(turn)),
                          child: face,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sparks that run around the ring, and fly off it while the card spins.
class _SparkPainter extends CustomPainter {
  _SparkPainter(
    this.time, {
    required this.burst,
    required this.center,
    required this.radius,
    required this.color,
  }) : super(repaint: time);
  final Animation<double> time;

  /// How far the spin is, from 0 to 1.
  final double Function() burst;
  final Offset center;
  final double radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < 3; i++) {
      for (var tail = 0; tail < 14; tail++) {
        final angle = (time.value + i / 3) * 2 * pi - tail * 0.035;
        canvas.drawCircle(
          center + Offset(cos(angle), sin(angle)) * radius,
          radius * 0.018 * (1 - tail / 16),
          Paint()..color = color.withValues(alpha: 0.9 * (1 - tail / 14)),
        );
      }
    }
    final out = burst();
    if (out <= 0 || out >= 1) return;
    final random = Random(3);
    for (var i = 0; i < 36; i++) {
      final angle = (i + random.nextDouble()) / 36 * 2 * pi + out * 0.5;
      final far =
          0.72 +
          Curves.easeOutCubic.transform(out) *
              (0.3 + random.nextDouble() * 0.4);
      canvas.drawCircle(
        center + Offset(cos(angle), sin(angle)) * radius * far,
        radius * (0.008 + random.nextDouble() * 0.014),
        Paint()..color = color.withValues(alpha: sin(out * pi)),
      );
    }
  }

  @override
  bool shouldRepaint(_SparkPainter old) =>
      old.center != center || old.radius != radius || old.color != color;
}

class _ScenePainter extends CustomPainter {
  const _ScenePainter({
    required this.center,
    required this.radius,
    required this.ground,
    required this.ring,
    required this.tokens,
    required this.gold,
    required this.night,
  });

  final Offset center;
  final double radius, ground;

  /// How much of the ring is drawn, 0 to 1.
  final double ring;
  final AppTokens tokens;
  final Color gold, night;

  @override
  void paint(Canvas canvas, Size size) {
    final random = Random(7);

    void glow(Offset at, double r, Color color) => canvas.drawCircle(
      at,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [color, color.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: at, radius: r)),
    );

    // Smoke behind, then warm light from the ring.
    glow(
      center + Offset(radius * 0.1, -radius * 0.2),
      radius * 1.5,
      tokens.smoke.withValues(alpha: 0.26),
    );
    glow(
      center + Offset(radius * 0.95, radius * 0.7),
      radius * 0.8,
      tokens.smoke.withValues(alpha: 0.2),
    );
    glow(
      center + Offset(-radius * 0.8, radius * 0.9),
      radius * 0.7,
      tokens.smoke.withValues(alpha: 0.12),
    );
    glow(
      center + Offset(0, radius * 0.2),
      radius * 0.95,
      gold.withValues(alpha: 0.13),
    );

    // Ring: bright on two sides, almost gone in between.
    final circle = Rect.fromCircle(center: center, radius: radius);
    final shader = SweepGradient(
      colors: [
        gold,
        gold.withValues(alpha: 0.25),
        gold.withValues(alpha: 0.7),
        tokens.dust,
        gold.withValues(alpha: 0.3),
        gold,
        tokens.dust,
        gold,
      ],
      stops: const [0, 0.14, 0.36, 0.5, 0.64, 0.76, 0.88, 1],
    ).createShader(circle);
    const from = pi * 0.5;
    canvas
      ..drawArc(
        circle,
        from,
        2 * pi * ring,
        false,
        Paint()
          ..shader = shader
          ..style = PaintingStyle.stroke
          ..strokeWidth = radius * 0.07
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.07),
      )
      ..drawArc(
        circle,
        from,
        2 * pi * ring,
        false,
        Paint()
          ..shader = shader
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = max(1.2, radius * 0.016),
      );

    // Gold dust shaken off the ring.
    for (var i = 0; i < 110; i++) {
      final turn = random.nextDouble();
      final spread = pow(random.nextDouble(), 2.4) * radius * 0.24;
      final out = random.nextBool() ? spread : -spread * 0.6;
      final angle = from + turn * 2 * pi;
      final alpha = 0.25 + random.nextDouble() * 0.65;
      final dot = 0.35 + random.nextDouble() * 0.9;
      if (turn > ring) continue;
      canvas.drawCircle(
        center + Offset(cos(angle), sin(angle)) * (radius + out),
        dot,
        Paint()..color = tokens.dust.withValues(alpha: alpha),
      );
    }

    _plinth(canvas, size);

    // Broken stones, floating.
    for (final (dx, dy, s) in const [
      (-0.98, 0.52, 0.075),
      (-0.86, 0.8, 0.11),
      (0.98, 0.3, 0.085),
      (0.9, 0.74, 0.06),
      (-0.72, 0.3, 0.035),
      (1.06, 0.58, 0.035),
    ]) {
      _stone(canvas, center + Offset(dx, dy) * radius, s * radius, random);
    }
  }

  void _plinth(Canvas canvas, Size size) {
    final half = radius * 0.98;
    final top = Rect.fromCenter(
      center: Offset(center.dx, ground),
      width: half * 2,
      height: radius * 0.3,
    );
    final depth = radius * 0.2;
    final body = Path()
      ..moveTo(top.left, ground)
      ..lineTo(top.left + half * 0.05, ground + depth * 0.55)
      ..lineTo(top.left + half * 0.3, ground + depth * 1.1)
      ..lineTo(top.left + half * 0.55, ground + depth * 1.05)
      ..lineTo(top.left + half * 0.9, ground + depth * 1.45)
      ..lineTo(top.left + half * 1.3, ground + depth * 1.2)
      ..lineTo(top.left + half * 1.6, ground + depth * 1.25)
      ..lineTo(top.right - half * 0.12, ground + depth * 0.7)
      ..lineTo(top.right, ground)
      ..close();
    final bounds = body.getBounds();
    canvas
      ..drawPath(
        body,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [tokens.stone, night],
          ).createShader(bounds),
      )
      ..drawOval(
        top,
        Paint()
          ..shader = RadialGradient(
            colors: [
              Color.lerp(tokens.stone, gold, 0.28)!,
              tokens.stone,
              Color.lerp(tokens.stone, night, 0.5)!,
            ],
            stops: const [0, 0.55, 1],
          ).createShader(top),
      )
      ..drawArc(
        top,
        0.1,
        pi - 0.2,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..shader = LinearGradient(
            colors: [
              gold.withValues(alpha: 0.1),
              gold.withValues(alpha: 0.8),
              gold.withValues(alpha: 0.1),
            ],
          ).createShader(top),
      )
      // The shadow of the card.
      ..drawOval(
        Rect.fromCenter(
          center: Offset(center.dx, ground + radius * 0.03),
          width: radius * 1.35,
          height: radius * 0.13,
        ),
        Paint()
          ..color = tokens.shadow
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.04),
      );
  }

  void _stone(Canvas canvas, Offset at, double r, Random random) {
    final path = Path();
    final points = [
      for (var i = 0; i < 6; i++)
        at +
            Offset(cos(i * pi / 3 + 0.3), sin(i * pi / 3 + 0.3)) *
                r *
                (0.7 + random.nextDouble() * 0.4),
    ];
    path.addPolygon(points, true);
    canvas
      ..drawPath(path, Paint()..color = Color.lerp(tokens.stone, night, 0.35)!)
      // The side that faces the light.
      ..drawPath(
        Path()..addPolygon([points[3], points[4], points[5], at], true),
        Paint()..color = Color.lerp(tokens.stone, tokens.smoke, 0.3)!,
      );
  }

  @override
  bool shouldRepaint(_ScenePainter old) =>
      old.ring != ring ||
      old.radius != radius ||
      old.center != center ||
      old.tokens != tokens;
}

/// The card of a mode in gold leaf. When it is small, only what can still be
/// read is drawn, and larger.
class LeafCard extends StatelessWidget {
  const LeafCard(this.mode, {super.key, required this.width});
  final GameMode mode;
  final double width;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final s = Strings.of(context);
    // Black at night, white by day, where the gold must be deeper to show.
    final light = context.colors.brightness == Brightness.light;
    final gold = context.colors.primary;
    final small = width < 40;
    final letter = switch (mode) {
      GameMode.king => s.rank(Rank.king),
      GameMode.dames => s.rank(Rank.queen),
      GameMode.dineri => 'X',
      GameMode.last || GameMode.generale => null,
    };
    final suit = width * (small ? 0.2 : 0.11);
    final corner = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (letter != null)
          Text(
            letter,
            textScaler: TextScaler.noScaling,
            style: context.text.titleLarge!.copyWith(
              color: gold,
              fontSize: width * (small ? 0.4 : 0.2),
              height: 1,
            ),
          ),
        switch (mode) {
          GameMode.king => SuitIcon(Suit.hearts, size: suit, color: gold),
          GameMode.dineri => SuitIcon(Suit.diamonds, size: suit, color: gold),
          GameMode.dames => CrownIcon(size: suit * 1.2, color: gold),
          GameMode.generale => CrownIcon(size: width * 0.18, color: gold),
          GameMode.last => CustomPaint(
            size: Size.square(width * 0.17),
            painter: _CornerFlagPainter(gold),
          ),
        },
      ],
    );
    return Container(
      width: width,
      height: width * cardRatio,
      padding: EdgeInsets.all(width * 0.035),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(width * 0.09),
        gradient: context.gold,
        boxShadow: [
          BoxShadow(
            color: gold.withValues(alpha: 0.3),
            blurRadius: width * 0.16,
          ),
        ],
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(width * 0.09),
        // A sheen across the lacquer.
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            tokens.cardFace.withValues(alpha: 0.16),
            tokens.cardFace.withValues(alpha: 0),
            tokens.cardFace.withValues(alpha: 0),
            tokens.cardFace.withValues(alpha: 0.07),
          ],
          stops: const [0, 0.34, 0.7, 1],
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(width * 0.065),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [tokens.lacquer, tokens.lacquerEdge],
          ),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _EmblemPainter(
                  mode,
                  light: light ? tokens.leaf : tokens.goldLight,
                  gold: light ? tokens.dust : gold,
                  deep: light ? gold : tokens.goldDeep,
                  ground: tokens.lacquerEdge,
                  small: small,
                ),
              ),
            ),
            Positioned(left: width * 0.05, top: width * 0.05, child: corner),
            if (!small)
              Positioned(
                right: width * 0.05,
                bottom: width * 0.05,
                child: Transform.rotate(angle: pi, child: corner),
              ),
          ],
        ),
      ),
    );
  }
}

/// The flag at the end of a race in a square of 100: its cloth, and the dark
/// squares on it.
(Path, Path) _flag() {
  const left = 16.0, top = 10.0, width = 78.0, height = 56.0;
  Offset point(double x, double y) =>
      Offset(left + x * width, top + y * height + 7 * sin(x * 2 * pi));
  Path piece(double l, double t, double r, double b) => Path()
    ..addPolygon([
      for (var i = 0; i <= 8; i++) point(l + (r - l) * i / 8, t),
      for (var i = 8; i >= 0; i--) point(l + (r - l) * i / 8, b),
    ], true);
  final dark = Path();
  for (var row = 0; row < 3; row++) {
    for (var column = 0; column < 4; column++) {
      if ((row + column).isOdd) continue;
      dark.addPath(
        piece(column / 4, row / 3, (column + 1) / 4, (row + 1) / 3),
        Offset.zero,
      );
    }
  }
  final cloth = Path();
  for (var column = 0; column < 4; column++) {
    cloth.addPath(piece(column / 4, 0, (column + 1) / 4, 1), Offset.zero);
  }
  return (cloth, dark);
}

const _pole = Rect.fromLTRB(9, 4, 15, 98);

class _CornerFlagPainter extends CustomPainter {
  const _CornerFlagPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    canvas
      ..scale(size.width / 100)
      ..drawPath(_flag().$2, paint)
      ..drawRect(_pole, paint);
  }

  @override
  bool shouldRepaint(_CornerFlagPainter old) => old.color != color;
}

/// What the mode is about, in a double ring.
class _EmblemPainter extends CustomPainter {
  const _EmblemPainter(
    this.mode, {
    required this.light,
    required this.gold,
    required this.deep,
    required this.ground,
    required this.small,
  });
  final GameMode mode;
  final Color light, gold, deep, ground;

  /// Leaves out the ring and the rays, and makes the emblem larger.
  final bool small;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width * (small ? 1.75 : 1);
    final middle = small
        ? Offset(size.width * 0.58, size.height * 0.68)
        : size.center(Offset.zero);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(0.7, w * 0.008);

    for (final (r, alpha) in [
      if (!small) ...[(0.385, 0.75), (0.35, 0.3)],
    ]) {
      canvas.drawCircle(
        middle,
        w * r,
        line..color = gold.withValues(alpha: alpha),
      );
    }
    // Rays between the ring and the emblem.
    for (var i = 0; i < 48 && !small; i++) {
      final a = i * pi / 24;
      final way = Offset(cos(a), sin(a));
      canvas.drawLine(
        middle + way * w * 0.235,
        middle + way * w * (i.isEven ? 0.3 : 0.27),
        line..color = gold.withValues(alpha: 0.4),
      );
    }

    void leaf(Path path) {
      final box = path.getBounds();
      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [light, gold, deep],
            stops: const [0, 0.45, 1],
          ).createShader(box),
      );
    }

    Path placed(Path path, Offset at, double scale) => path
        .transform(Matrix4.diagonal3Values(scale, scale, 1).storage)
        .shift(at);

    /// A drawing in a square of 100, [share] of the card wide, with its middle
    /// at [dx], [dy].
    Path centred(Path path, double dx, double dy, double share) => placed(
      path,
      middle + Offset(dx - share / 2, dy - share / 2) * w,
      w * share / 100,
    );

    /// A thin line inside, as if engraved.
    void engrave(Path path) =>
        canvas.drawPath(path, line..color = ground.withValues(alpha: 0.55));

    /// The crown is 70 high in its square.
    Path crown(double dy, double share) =>
        centred(crownPath(), 0, dy + share * 0.15, share);

    switch (mode) {
      case GameMode.king:
        final heart = w * 0.0031;
        leaf(
          placed(
            suitPath(Suit.hearts),
            middle + Offset(-50 * heart, -34 * heart),
            heart,
          ),
        );
        final inner = w * 0.0021;
        engrave(
          placed(
            suitPath(Suit.hearts),
            middle + Offset(-50 * inner, -28 * inner),
            inner,
          ),
        );
        final top = w * 0.0026;
        leaf(
          placed(
            crownPath(),
            middle + Offset(-50 * top, -36 * heart - 62 * top),
            top,
          ),
        );
      case GameMode.dineri:
        leaf(centred(suitPath(Suit.diamonds), 0, 0, 0.42));
        engrave(centred(suitPath(Suit.diamonds), 0, 0, 0.29));
        for (final (dx, dy) in const [
          (-0.2, -0.2),
          (0.2, -0.2),
          (-0.2, 0.2),
          (0.2, 0.2),
        ]) {
          leaf(centred(suitPath(Suit.diamonds), dx, dy, 0.11));
        }
      case GameMode.dames:
        leaf(crown(0, 0.26));
        for (final (suit, dx, dy) in const [
          (Suit.spades, 0.0, -0.2),
          (Suit.hearts, 0.225, 0.0),
          (Suit.clubs, 0.0, 0.2),
          (Suit.diamonds, -0.225, 0.0),
        ]) {
          leaf(centred(suitPath(suit), dx, dy, 0.15));
        }
      case GameMode.last:
        final (cloth, dark) = _flag();
        // On its own ground, so that the rays do not shine through.
        canvas.drawPath(centred(cloth, 0.01, 0, 0.5), Paint()..color = ground);
        leaf(centred(dark, 0.01, 0, 0.5));
        leaf(centred(Path()..addRect(_pole), 0.01, 0, 0.5));
      case GameMode.generale:
        leaf(crown(-0.07, 0.42));
        for (final (i, suit) in Suit.values.indexed) {
          leaf(centred(suitPath(suit), (i - 1.5) * 0.115, 0.15, 0.095));
        }
    }
  }

  @override
  bool shouldRepaint(_EmblemPainter old) =>
      old.mode != mode || old.gold != gold || old.small != small;
}
