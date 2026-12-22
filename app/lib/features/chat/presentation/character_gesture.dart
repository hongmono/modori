import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:modori/features/character/character_session.dart';

/// The gesture over the Rive pose, for any surface that draws the character.
/// The first four moods are Rive's own and have none.
extension CharacterGestures on CharacterMood {
  Duration? get gestureLoop => index < 4
      ? null
      : Duration(
          milliseconds: switch (this) {
            CharacterMood.supervising => 3200,
            CharacterMood.waiting => 2750,
            CharacterMood.listening => 1800,
            _ => 1500,
          },
        );

  /// How far the body leans and rises at [t], from 0 to 1 within a loop.
  (double angle, double lift) gestureAt(double t) {
    final sway = math.sin(t * 2 * math.pi);
    final pulse = math.sin(t * math.pi);
    return switch (this) {
      CharacterMood.supervising => (.15 * sway, .014 * math.sin(t * 4 * math.pi)),
      CharacterMood.listening => (-.17 * pulse, .02 * pulse),
      CharacterMood.greeting => (-.14 * sway, .05 * pulse),
      CharacterMood.surprised => (-.09 * pulse, .13 * math.pow(pulse, 6)),
      CharacterMood.embarrassed => (.12 * math.sin(t * 6 * math.pi) * pulse, -.055 * pulse),
      CharacterMood.waiting => (.12 * sway, 0.0),
      _ => (0.0, 0.0),
    };
  }

  void paintProps(Canvas canvas, Size size, double t) => _PropPainter(this, t).paint(canvas, size);
}

// Props share the 48-unit stage. The Rive controller underneath keeps animating the
// face and breathing mesh, including while a transient gesture settles.
class CharacterGesture extends StatefulWidget {
  const CharacterGesture(this.mood, this.child, {super.key});
  final CharacterMood mood;
  final Widget child;
  @override
  State<CharacterGesture> createState() => _CharacterGestureState();
}

class _CharacterGestureState extends State<CharacterGesture> with SingleTickerProviderStateMixin {
  late final AnimationController clock = AnimationController(vsync: this);
  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(CharacterGesture old) {
    super.didUpdateWidget(old);
    if (widget.mood != old.mood) _start();
  }

  void _start() {
    clock.stop();
    clock.value = 0;
    final loop = widget.mood.gestureLoop;
    if (loop == null) return;
    clock.duration = loop;
    clock.repeat();
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.mood.gestureLoop == null) return widget.child;
    return AnimatedBuilder(
      animation: clock,
      child: widget.child,
      builder: (_, child) {
        final t = clock.value;
        final (angle, lift) = widget.mood.gestureAt(t);
        return CustomPaint(
          foregroundPainter: _PropPainter(widget.mood, t),
          child: FractionalTranslation(
            translation: Offset(0, -lift),
            child: Transform.rotate(angle: angle, alignment: Alignment.bottomCenter, child: child),
          ),
        );
      },
    );
  }
}

class _PropPainter extends CustomPainter {
  const _PropPainter(this.mood, this.t);
  final CharacterMood mood;
  final double t;
  static const ink = Color(0xff563744),
      cream = Color(0xfffffaf1),
      pink = Color(0xffed608d),
      mint = Color(0xff278a84),
      gold = Color(0xffffc44e);
  @override
  bool shouldRepaint(_PropPainter old) => old.t != t || old.mood != mood;
  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.scale(size.width / 48);
    final phase = t * math.pi * 2;
    final s = math.sin(phase), p = math.sin(phase / 2);
    final brush = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    void stroke(Path path, Color color, double weight) {
      c.drawPath(
        path,
        brush
          ..style = PaintingStyle.stroke
          ..color = color
          ..strokeWidth = weight,
      );
    }

    void line(double x, double y, double toX, double toY, Color color, [double width = 1.7]) {
      stroke(
        Path()
          ..moveTo(x, y)
          ..lineTo(toX, toY),
        color,
        width,
      );
    }

    void blob(Path shape, Color fill, [double width = 1.4]) {
      c.drawPath(
        shape,
        brush
          ..style = PaintingStyle.fill
          ..color = fill,
      );
      stroke(shape, ink, width);
    }

    void dot(double x, double y, double r, Color color) => c.drawCircle(
      Offset(x, y),
      r,
      brush
        ..style = PaintingStyle.fill
        ..color = color,
    );
    switch (mood) {
      case CharacterMood.supervising:
        c.translate(35, 36 + 1.2 * s);
        c.rotate(.12 - .10 * s);
        blob(Path()..addRRect(RRect.fromLTRBR(-7, -8, 7, 9, const Radius.circular(2.3))), cream);
        blob(Path()..addRRect(RRect.fromLTRBR(-3, -9, 3, -6, const Radius.circular(1.2))), gold, 1);
        for (var i = 0; i < 3; i++) {
          final y = -3 + i * 4.2;
          line(0, y, 4, y, const Color(0xffb8a7a8), 1.15);
          if (t > (i + 1) * .22) {
            stroke(
              Path()
                ..moveTo(-5, y)
                ..lineTo(-3.8, y + 1.1)
                ..lineTo(-2, y - 1.1),
              mint,
              1.4,
            );
          }
        }
        final y = -5.0 + 12 * math.min(1.0, t * 1.35);
        line(5, y, 10, y - 5, ink, 3.6);
        line(5, y, 10, y - 5, pink, 1.9);
      case CharacterMood.greeting:
        c.translate(37, 31);
        c.rotate(.34 + .42 * math.sin(phase * 2));
        blob(Path()..addOval(const Rect.fromLTWH(-5, -12, 10, 14)), cream);
        dot(0, -4, 2.1, pink);
        for (int i = -1; i <= 1; i++) {
          dot(2.3 * i, -8.2 + i.abs() * .6, 1, pink);
        }
        line(-3, -16, -5, -19, gold);
        line(1, -16, 2, -20, gold);
      case CharacterMood.happy:
        c.translate(36, 11 - 4 * p);
        c.scale(.75 + .25 * p);
        blob(
          Path()
            ..moveTo(0, 6)
            ..cubicTo(-13, -2, -5, -9, 0, -4)
            ..cubicTo(5, -9, 13, -2, 0, 6),
          pink,
          1.2,
        );
      case CharacterMood.surprised:
        c.translate(37, 9 - 2 * p);
        c.rotate(.24);
        line(0, -4, 0, 1, ink, 5);
        line(0, -4, 0, 1, gold, 2.5);
        dot(0, 5, 2.2, ink);
        dot(0, 5, 1, gold);
      case CharacterMood.celebrating:
        for (var i = 0; i < 10; i++) {
          final q = (t + (i % 5) * .065) % 1;
          final x = 24 + (i.isOdd ? 1 : -1) * (9.0 + i % 4 * 4) * q;
          final y = 16 + 23 * q - (18 + i % 3 * 3) * math.sin(q * math.pi);
          line(x, y, x + 1.7 * math.cos(phase + i), y + 2 * math.sin(phase + i), [gold, pink, mint][i % 3], 2.15);
        }
      case CharacterMood.embarrassed:
        c.translate(37, 15 + 4 * p);
        blob(
          Path()
            ..moveTo(0, -6)
            ..cubicTo(0, -6, 9, 4, 0, 5)
            ..cubicTo(-9, 4, 0, -6, 0, -6),
          const Color(0xff83d9ed),
          1.1,
        );
        dot(-1.5, 1, 1, cream);
      case CharacterMood.waiting:
        c.translate(36, 35);
        blob(Path()..addOval(const Rect.fromLTWH(-7, -7, 14, 14)), cream);
        line(0, 0, -3, -2, ink);
        line(0, 0, 5 * math.sin(phase), -5 * math.cos(phase), pink);
      case CharacterMood.listening:
        for (int i = 0; i < 3; i++) {
          final a = 2 + 3 * (.5 + .5 * math.sin(phase * 2 - i * 1.3));
          line(35 + i * 4, 10 - a, 35 + i * 4, 10 + a, cream, 3.8);
          line(35 + i * 4, 10 - a, 35 + i * 4, 10 + a, mint, 2.3);
        }
      default:
        break;
    }
    c.restore();
  }
}
