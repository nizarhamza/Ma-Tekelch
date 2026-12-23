import 'dart:math';

import 'package:flutter/material.dart';

import '../game/cards.dart';
import 'strings.dart';
import 'theme.dart';

/// Suits are drawn, not typed, because Android shows ♥ and ♦ as emoji.
class SuitIcon extends StatelessWidget {
  const SuitIcon(this.suit, {super.key, required this.size, this.color});

  final Suit suit;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _SuitPainter(suit, color ?? suitColor(context, suit)),
  );
}

Color suitColor(BuildContext context, Suit suit) =>
    suit == Suit.hearts || suit == Suit.diamonds
    ? context.tokens.redSuit
    : context.tokens.blackSuit;

class _SuitPainter extends CustomPainter {
  const _SuitPainter(this.suit, this.color);
  final Suit suit;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100, size.height / 100);
    canvas.drawPath(suitPath(suit), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SuitPainter old) =>
      old.suit != suit || old.color != color;
}

/// A suit in a square of 100.
Path suitPath(Suit suit) {
  final p = Path();
  void stem() => p
    ..moveTo(47, 60)
    ..quadraticBezierTo(47, 84, 32, 95)
    ..lineTo(68, 95)
    ..quadraticBezierTo(53, 84, 53, 60)
    ..close();
  switch (suit) {
    case Suit.hearts:
      p
        ..moveTo(50, 94)
        ..cubicTo(38, 78, 5, 60, 5, 33)
        ..cubicTo(5, 4, 41, 2, 50, 28)
        ..cubicTo(59, 2, 95, 4, 95, 33)
        ..cubicTo(95, 60, 62, 78, 50, 94)
        ..close();
    case Suit.diamonds:
      p
        ..moveTo(50, 3)
        ..quadraticBezierTo(66, 30, 88, 50)
        ..quadraticBezierTo(66, 70, 50, 97)
        ..quadraticBezierTo(34, 70, 12, 50)
        ..quadraticBezierTo(34, 30, 50, 3)
        ..close();
    case Suit.spades:
      p
        ..moveTo(50, 4)
        ..cubicTo(62, 22, 94, 38, 94, 60)
        ..cubicTo(94, 84, 60, 84, 50, 64)
        ..cubicTo(40, 84, 6, 84, 6, 60)
        ..cubicTo(6, 38, 38, 22, 50, 4)
        ..close();
      stem();
    case Suit.clubs:
      p
        ..addOval(Rect.fromCircle(center: const Offset(50, 26), radius: 22))
        ..addOval(Rect.fromCircle(center: const Offset(26, 58), radius: 22))
        ..addOval(Rect.fromCircle(center: const Offset(74, 58), radius: 22))
        ..addRect(const Rect.fromLTRB(38, 36, 62, 66));
      stem();
  }
  return p;
}

/// A crown, 100 wide and 70 high.
Path crownPath() => Path()
  ..moveTo(6, 18)
  ..lineTo(28, 38)
  ..lineTo(50, 8)
  ..lineTo(72, 38)
  ..lineTo(94, 18)
  ..lineTo(85, 54)
  ..lineTo(15, 54)
  ..close()
  ..addRect(const Rect.fromLTRB(16, 59, 84, 68))
  ..addOval(Rect.fromCircle(center: const Offset(6, 13), radius: 5.5))
  ..addOval(Rect.fromCircle(center: const Offset(50, 4), radius: 5.5))
  ..addOval(Rect.fromCircle(center: const Offset(94, 13), radius: 5.5));

/// The eight-pointed star of Tunisian tiles.
Path starPath(Offset center, double radius) => Path()
  ..addPolygon([
    for (var i = 0; i < 16; i++)
      center +
          Offset(cos(i * pi / 8), sin(i * pi / 8)) *
              (i.isEven ? radius : radius * 0.765),
  ], true);

class CrownIcon extends StatelessWidget {
  const CrownIcon({super.key, required this.size, this.color});
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(size, size * 0.7),
    painter: _CrownPainter(color ?? context.colors.primary),
  );
}

class _CrownPainter extends CustomPainter {
  const _CrownPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100);
    canvas.drawPath(crownPath(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_CrownPainter old) => old.color != color;
}

const cardRatio = 1.42;

class CardFace extends StatelessWidget {
  const CardFace(
    this.card, {
    super.key,
    required this.width,
    this.dimmed = false,
    this.highlighted = false,
  });

  final PlayingCard card;
  final double width;
  final bool dimmed;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final color = suitColor(context, card.suit);
    final rank = Strings.of(context).rank(card.rank);
    return AnimatedContainer(
      duration: context.motion(160),
      width: width,
      height: width * cardRatio,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            for (final c in [tokens.cardFace, tokens.cardFaceShade])
              dimmed ? Color.lerp(c, tokens.table, 0.5)! : c,
          ],
        ),
        borderRadius: BorderRadius.circular(width * 0.12),
        border: Border.all(
          color: highlighted ? context.colors.primary : tokens.cardEdge,
          width: highlighted ? 3 : 1,
          strokeAlign: highlighted
              ? BorderSide.strokeAlignOutside
              : BorderSide.strokeAlignInside,
        ),
        boxShadow: [
          BoxShadow(
            color: tokens.shadow,
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
          if (highlighted)
            BoxShadow(
              color: context.colors.primary.withValues(alpha: 0.45),
              blurRadius: 20,
            ),
        ],
      ),
      // The face is a picture, so it keeps its size when text is enlarged.
      child: MediaQuery.withNoTextScaling(
        child: Stack(
          children: [
            Positioned(
              left: width * 0.07,
              top: width * 0.05,
              width: width * 0.4,
              child: Column(
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      rank,
                      maxLines: 1,
                      style: context.text.titleLarge!.copyWith(
                        color: color,
                        fontSize: width * 0.38,
                        height: 1.05,
                        letterSpacing: rank.length > 1 ? -1.5 : 0,
                      ),
                    ),
                  ),
                  SizedBox(height: width * 0.03),
                  SuitIcon(card.suit, size: width * 0.25),
                ],
              ),
            ),
            Positioned(
              right: width * 0.1,
              bottom: width * 0.1,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SuitIcon(card.suit, size: width * 0.5),
                  // The two ranks worth points wear a crown.
                  if (card.rank == Rank.king || card.rank == Rank.queen)
                    Padding(
                      padding: EdgeInsets.only(top: width * 0.02),
                      child: CrownIcon(
                        size: width * 0.2,
                        color: tokens.cardFace,
                      ),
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

/// Back of a card: a gold crown in a thin gold frame.
class CardBack extends StatelessWidget {
  const CardBack({super.key, required this.width});
  final double width;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final gold = context.colors.primary;
    return Container(
      width: width,
      height: width * cardRatio,
      decoration: BoxDecoration(
        color: tokens.cardBack,
        borderRadius: BorderRadius.circular(width * 0.14),
        border: Border.all(color: gold, width: 0.8),
        boxShadow: [BoxShadow(color: tokens.shadow, blurRadius: 3)],
      ),
      child: CustomPaint(painter: _BackPainter(gold)),
    );
  }
}

class _BackPainter extends CustomPainter {
  const _BackPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(w * 0.1),
        Radius.circular(w * 0.07),
      ),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(0.5, w * 0.018),
    );
    final scale = w * 0.0048;
    canvas
      ..translate(w / 2 - 50 * scale, size.height / 2 - 35 * scale)
      ..scale(scale)
      ..drawPath(crownPath(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_BackPainter old) => old.color != color;
}

/// Stands for a bot: a playing card with a face.
class BotIcon extends StatelessWidget {
  const BotIcon({super.key, required this.size, required this.label});
  final double size;
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: CustomPaint(
      size: Size(size * 0.8, size),
      painter: _BotPainter(context.colors.primary),
    ),
  );
}

class _BotPainter extends CustomPainter {
  const _BotPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 80, size.height / 100);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 9;
    canvas
      ..drawRRect(
        RRect.fromLTRBR(5, 5, 75, 95, const Radius.circular(17)),
        line,
      )
      ..drawCircle(const Offset(28, 41), 7.5, Paint()..color = color)
      ..drawCircle(const Offset(52, 41), 7.5, Paint()..color = color)
      ..drawPath(
        Path()
          ..moveTo(26, 64)
          ..quadraticBezierTo(40, 77, 54, 64),
        line..strokeWidth = 8,
      );
  }

  @override
  bool shouldRepaint(_BotPainter old) => old.color != color;
}

class _StarPainter extends CustomPainter {
  const _StarPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide * 0.36;
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        starPath(center, radius),
        Path()..addOval(Rect.fromCircle(center: center, radius: radius * 0.4)),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_StarPainter old) => old.color != color;
}

/// Small drawing that stands for a mode, in gold.
class ModeIcon extends StatelessWidget {
  const ModeIcon(this.mode, {super.key, this.size = 40});
  final GameMode mode;
  final double size;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final tokens = context.tokens;
    final gold = context.colors.primary;
    Widget letter(String text) => Text(
      text,
      textScaler: TextScaler.noScaling,
      style: context.text.titleLarge!.copyWith(
        color: gold,
        fontSize: size * 0.52,
        height: 1,
        letterSpacing: 0,
      ),
    );
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [tokens.lacquer, tokens.lacquerEdge],
        ),
        borderRadius: BorderRadius.circular(size * 0.28),
        border: Border.all(color: context.colors.outline),
      ),
      child: switch (mode) {
        GameMode.dineri => SuitIcon(
          Suit.diamonds,
          size: size * 0.56,
          color: gold,
        ),
        GameMode.king => Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            letter(s.rank(Rank.king)),
            SizedBox(width: size * 0.03),
            SuitIcon(Suit.hearts, size: size * 0.3, color: gold),
          ],
        ),
        GameMode.dames => letter(s.rank(Rank.queen)),
        GameMode.last => Icon(
          Icons.flag_rounded,
          size: size * 0.58,
          color: gold,
        ),
        GameMode.generale => SizedBox.square(
          dimension: size * 0.82,
          child: CustomPaint(painter: _StarPainter(gold)),
        ),
      },
    );
  }
}
