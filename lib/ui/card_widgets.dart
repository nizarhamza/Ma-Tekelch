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
    canvas.drawPath(_path(suit), Paint()..color = color);
  }

  static Path _path(Suit suit) {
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

  @override
  bool shouldRepaint(_SuitPainter old) =>
      old.suit != suit || old.color != color;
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
        color: dimmed
            ? Color.lerp(tokens.cardFace, tokens.table, 0.45)
            : tokens.cardFace,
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
            blurRadius: 6,
            offset: const Offset(0, 2),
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
                        fontSize: width * 0.36,
                        height: 1.05,
                        letterSpacing: rank.length > 1 ? -1.5 : 0,
                        fontWeight: FontWeight.w800,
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
              child: SuitIcon(card.suit, size: width * 0.5),
            ),
          ],
        ),
      ),
    );
  }
}

/// Back of a card: the eight-pointed star of Tunisian tiles.
class CardBack extends StatelessWidget {
  const CardBack({super.key, required this.width});
  final double width;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      width: width,
      height: width * cardRatio,
      padding: EdgeInsets.all(width * 0.09),
      decoration: BoxDecoration(
        color: tokens.cardFace,
        borderRadius: BorderRadius.circular(width * 0.14),
        boxShadow: [BoxShadow(color: tokens.shadow, blurRadius: 3)],
      ),
      child: CustomPaint(
        painter: TilePainter(tokens.cardBack, tokens.cardFace, columns: 2),
      ),
    );
  }
}

class TilePainter extends CustomPainter {
  const TilePainter(this.ground, this.star, {required this.columns});
  final Color ground;
  final Color star;
  final int columns;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..clipRect(Offset.zero & size)
      ..drawRect(Offset.zero & size, Paint()..color = ground);
    final step = size.width / columns;
    final paint = Paint()..color = star;
    final hole = Paint()..color = ground;
    for (var y = step / 2; y < size.height + step / 2; y += step) {
      for (var x = step / 2; x < size.width; x += step) {
        final path = Path();
        for (var i = 0; i < 16; i++) {
          final radius = step * (i.isEven ? 0.46 : 0.34);
          final angle = i * pi / 8;
          final point = Offset(
            x + radius * cos(angle),
            y + radius * sin(angle),
          );
          i == 0
              ? path.moveTo(point.dx, point.dy)
              : path.lineTo(point.dx, point.dy);
        }
        canvas
          ..drawPath(path..close(), paint)
          ..drawCircle(Offset(x, y), step * 0.17, hole);
      }
    }
  }

  @override
  bool shouldRepaint(TilePainter old) =>
      old.ground != ground || old.star != star || old.columns != columns;
}

/// Small drawing that stands for a mode.
class ModeIcon extends StatelessWidget {
  const ModeIcon(this.mode, {super.key, this.size = 40});
  final GameMode mode;
  final double size;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final tokens = context.tokens;
    Widget letter(String text, Color color) => Text(
      text,
      textScaler: TextScaler.noScaling,
      style: context.text.titleLarge!.copyWith(
        color: color,
        fontSize: size * 0.5,
        height: 1,
        fontWeight: FontWeight.w900,
      ),
    );
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tokens.cardFace,
        borderRadius: BorderRadius.circular(size * 0.22),
      ),
      child: switch (mode) {
        GameMode.dineri => SuitIcon(Suit.diamonds, size: size * 0.62),
        GameMode.king => Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            letter(s.rank(Rank.king), tokens.redSuit),
            SuitIcon(Suit.hearts, size: size * 0.36),
          ],
        ),
        GameMode.dames => letter(s.rank(Rank.queen), tokens.blackSuit),
        GameMode.last => Icon(
          Icons.flag_rounded,
          size: size * 0.66,
          color: tokens.cardBack,
        ),
        GameMode.generale => Padding(
          padding: EdgeInsets.all(size * 0.14),
          child: CustomPaint(
            size: Size.infinite,
            painter: TilePainter(tokens.cardFace, tokens.redSuit, columns: 1),
          ),
        ),
      },
    );
  }
}
