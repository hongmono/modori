import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/theme.dart';

/// The shape a placeholder takes while a screen waits for its first content.
enum SkeletonShape {
  /// Work rows in the task list.
  tasks,

  /// A conversation: the owner's bubbles on the right, the assistant's lines on the left.
  bubbles,

  /// A forum: the search field, then post cards.
  posts,

  /// A forum laid out as a grid: the search field, then picture cards side by side.
  grid,

  /// A program or screen: cards of a few heights.
  cards,

  /// A plain list: a title and two lines, without cards.
  rows,
}

/// Grey places in the layout of what is coming, with one light band passing
/// over them. The band stands still when the system asks for reduced motion.
/// Only this paint layer changes between frames.
class Skeleton extends StatefulWidget {
  const Skeleton({super.key, required this.shape, required this.label, this.fromBottom = false});
  final SkeletonShape shape;
  final String label;

  /// Lay out from the bottom edge up, as a conversation does.
  final bool fromBottom;

  static const sweep = Duration(milliseconds: 1750);

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final _sweep = AnimationController(vsync: this, duration: Skeleton.sweep);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.still(context)) {
      _sweep.reset();
    } else if (!_sweep.isAnimating) {
      _sweep.repeat();
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.label,
    child: RepaintBoundary(
      child: CustomPaint(painter: _Places(context.palette, _sweep, widget.shape, widget.fromBottom), child: const SizedBox.expand()),
    ),
  );
}

class _Places extends CustomPainter {
  _Places(this.palette, this.sweep, this.shape, this.fromBottom) : super(repaint: sweep);

  final Palette palette;
  final Animation<double> sweep;
  final SkeletonShape shape;
  final bool fromBottom;
  late final _card = Paint()..color = palette.card;
  late final _field = Paint()..color = palette.inputFill;
  late final _highlight = Color.lerp(palette.line, Colors.white, palette.line.computeLuminance() < .5 ? .10 : .64)!;
  late final _gradient = LinearGradient(colors: [palette.line, _highlight, palette.line]);
  final _fill = Paint();
  Size? _size;
  final _surfaces = <(RRect, Paint)>[];
  final _bars = <RRect>[];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 48 || size.isEmpty) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final width = size.width * .72;
    final band = Rect.fromLTWH((size.width + width) * sweep.value - width, 0, width, size.height);
    _fill.shader = _gradient.createShader(band);
    if (size != _size) _layout(size);
    for (final (shape, paint) in _surfaces) {
      canvas.drawRRect(shape, paint);
    }
    for (final bar in _bars) {
      canvas.drawRRect(bar, _fill);
    }
    canvas.restore();
  }

  void _bar(double x, double y, double w, double h, [double? radius]) {
    if (w <= 0) return;
    _bars.add(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(radius ?? h / 2)));
  }

  void _surface(Rect rect, double radius, Paint paint) => _surfaces.add((RRect.fromRectAndRadius(rect, Radius.circular(radius)), paint));

  void _layout(Size size) {
    _size = size;
    _surfaces.clear();
    _bars.clear();
    switch (shape) {
      case SkeletonShape.tasks:
        _tasks(size);
      case SkeletonShape.bubbles:
        _conversation(size);
      case SkeletonShape.posts:
        _posts(size);
      case SkeletonShape.grid:
        _grid(size);
      case SkeletonShape.cards:
        _cards(size);
      case SkeletonShape.rows:
        _rows(size);
    }
  }

  void _tasks(Size size) {
    _bar(12, 22, (size.width * .32).clamp(0, 112), 14);
    // Match the inset and corner radius of SessionRow. Vary line lengths
    // without measuring text or laying out a list behind the placeholder.
    final inner = size.width - 36;
    const lines = [(.72, .89), (.58, .76), (.81, .65)];
    for (var i = 0; ; i++) {
      final y = 54.0 + i * 142;
      if (y >= size.height) break;
      _surface(Rect.fromLTWH(4, y, size.width - 8, 134), 19, _card);
      final (title, step) = lines[i % lines.length];
      _bar(18, y + 12, inner.clamp(0, 76), 20);
      _bar(18, y + 43, inner * title, 15);
      _bar(18, y + 70, inner * step, 12);
      _bar(18, y + 92, inner * .42, 10);
      _bar(18, y + 113, inner * .63, 9);
    }
  }

  // Owner messages are bubbles on the right, 40 points in from the left.
  // Assistant replies are plain text on the left with 28 points to spare.
  void _conversation(Size size) {
    const turns = <(bool, List<double>)>[
      (true, [.46]),
      (false, [.94, .88, .52]),
      (true, [.68, .34]),
      (false, [.9, .62]),
      (true, [.3]),
      (false, [.96, .91, .84, .4]),
    ];
    final text = size.width - 28;
    final bubble = math.min(size.width - 40, 520.0);
    var y = 16.0;
    for (var i = 0; y < size.height; i++) {
      final (mine, lines) = turns[i % turns.length];
      final double height;
      if (mine) {
        height = 22.0 * lines.length + 22;
        final w = math.max(96.0, bubble * lines.first);
        final top = fromBottom ? size.height - y - height : y;
        _bar(size.width - w, top, w, height, math.min(24, height / 2));
      } else {
        height = 24.0 * lines.length - 10;
        final top = fromBottom ? size.height - y - height : y;
        for (final (n, part) in lines.indexed) {
          _bar(0, top + n * 24, text * part, 14);
        }
      }
      y += height + 22;
    }
  }

  void _posts(Size size) {
    final w = size.width;
    _surface(Rect.fromLTWH(0, 8, w, 48), 24, _field);
    _bar(18, 25, math.min(w * .36, 140), 14);
    _bar(2, 78, math.min(w * .28, 110), 16);
    const lines = [(.62, .38), (.78, .5), (.54, .44)];
    for (var i = 0; ; i++) {
      final y = 112.0 + i * 118;
      if (y >= size.height) break;
      _surface(Rect.fromLTWH(0, y, w, 106), 18, _card);
      final (title, line) = lines[i % lines.length];
      const thumb = 74.0;
      final inner = w - thumb - 50;
      _bar(16, y + 16, thumb, thumb, 12);
      final x = thumb + 32;
      _bar(x, y + 18, inner * title, 16);
      _bar(x, y + 46, inner * line, 12);
      _bar(x, y + 72, 46, 18);
      _bar(x + 54, y + 72, 58, 18);
    }
  }

  // Columns, gaps and the picture's 1.4 aspect follow a grid board's PostCards.
  void _grid(Size size) {
    final w = size.width;
    _surface(Rect.fromLTWH(0, 8, w, 48), 24, _field);
    _bar(18, 25, math.min(w * .36, 140), 14);
    _bar(2, 78, math.min(w * .28, 110), 16);
    final columns = (w / 165).floor().clamp(1, 4);
    final cell = (w - 12 * (columns - 1)) / columns;
    final picture = (cell - 16) / 1.4;
    final height = picture + 98;
    const lines = [(.84, .56), (.62, .74), (.76, .48), (.58, .66)];
    for (var i = 0; ; i++) {
      final y = 112.0 + i * (height + 12);
      if (y >= size.height) break;
      for (var j = 0; j < columns; j++) {
        final x = j * (cell + 12);
        final (title, line) = lines[(i * columns + j) % lines.length];
        final inner = cell - 24;
        _surface(Rect.fromLTWH(x, y, cell, height), 18, _card);
        _bar(x + 8, y + 8, cell - 16, picture, 12);
        final text = y + 8 + picture + 12;
        _bar(x + 12, text, inner * title, 16);
        _bar(x + 12, text + 26, inner * line, 12);
        _bar(x + 12, text + 48, math.min(46, inner), 18);
      }
    }
  }

  void _cards(Size size) {
    final w = size.width, inner = w - 36;
    // Heights of a summary, a chart and a list, then again.
    const heights = [112.0, 196.0, 148.0];
    var y = 8.0;
    for (var i = 0; y < size.height; i++) {
      final h = heights[i % heights.length];
      _surface(Rect.fromLTWH(0, y, w, h), 18, _card);
      _bar(18, y + 18, math.min(inner * .4, 160), 16);
      switch (i % heights.length) {
        case 0:
          _bar(18, y + 50, inner * .82, 12);
          _bar(18, y + 74, inner * .56, 12);
        case 1:
          _bar(18, y + 50, inner, h - 68, 12);
        default:
          for (var r = 0; r < 3; r++) {
            _bar(18, y + 52 + r * 30, 22, 22);
            _bar(52, y + 57 + r * 30, (inner - 34) * (r.isEven ? .7 : .52), 12);
          }
      }
      y += h + 12;
    }
  }

  void _rows(Size size) {
    const lines = [(.46, .7), (.6, .52), (.38, .64)];
    for (var i = 0; i * 92 < size.height; i++) {
      final y = i * 92.0;
      final (title, line) = lines[i % lines.length];
      _bar(0, y + 12, size.width * title, 16);
      _bar(0, y + 38, size.width * line, 12);
      _bar(0, y + 58, size.width * .3, 12);
    }
  }

  @override
  bool shouldRepaint(_Places oldDelegate) =>
      oldDelegate.palette != palette || oldDelegate.sweep != sweep || oldDelegate.shape != shape || oldDelegate.fromBottom != fromBottom;
}
