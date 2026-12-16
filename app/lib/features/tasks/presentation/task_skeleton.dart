import 'package:flutter/material.dart';
import 'package:modori/core/ui/theme.dart';

/// One moving highlight for all visible rows. Only this paint layer changes
/// between frames, independent of task updates and the surrounding tab.
class TaskSkeleton extends StatefulWidget {
  const TaskSkeleton({super.key});

  @override
  State<TaskSkeleton> createState() => _TaskSkeletonState();
}

class _TaskSkeletonState extends State<TaskSkeleton> with SingleTickerProviderStateMixin {
  late final _sweep = AnimationController(vsync: this, duration: const Duration(milliseconds: 1750));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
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
    label: '작업 불러오는 중',
    child: RepaintBoundary(
      child: CustomPaint(painter: _TaskRows(context.palette, _sweep), child: const SizedBox.expand()),
    ),
  );
}

class _TaskRows extends CustomPainter {
  _TaskRows(this.palette, this.sweep) : super(repaint: sweep);

  final Palette palette;
  final Animation<double> sweep;
  late final _surface = Paint()..color = palette.card;
  late final _border = Paint()
    ..color = palette.line
    ..style = PaintingStyle.stroke;
  late final _highlight = Color.lerp(palette.line, Colors.white, palette.line.computeLuminance() < .5 ? .10 : .64)!;
  late final _gradient = LinearGradient(colors: [palette.line, _highlight, palette.line]);
  final _fill = Paint();
  Size? _size;
  final _cards = <RRect>[];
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
    for (final card in _cards) {
      canvas.drawRRect(card, _surface);
      canvas.drawRRect(card, _border);
    }
    for (final bar in _bars) {
      canvas.drawRRect(bar, _fill);
    }
    canvas.restore();
  }

  void _layout(Size size) {
    _size = size;
    _cards.clear();
    _bars.clear();
    void bar(double x, double y, double w, double h) {
      _bars.add(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(h / 2)));
    }

    bar(12, 22, (size.width * .32).clamp(0, 112), 14);
    // Match the inset and corner radius of SessionRow. Vary line lengths
    // without measuring text or laying out a list behind the placeholder.
    final inner = size.width - 36;
    const lines = [(.72, .89), (.58, .76), (.81, .65)];
    for (var i = 0; ; i++) {
      final y = 54.0 + i * 142;
      if (y >= size.height) break;
      final card = RRect.fromRectAndRadius(Rect.fromLTWH(4, y, size.width - 8, 134), const Radius.circular(19));
      _cards.add(card);
      final (title, step) = lines[i % lines.length];
      bar(18, y + 12, inner.clamp(0, 76), 20);
      bar(18, y + 43, inner * title, 15);
      bar(18, y + 70, inner * step, 12);
      bar(18, y + 92, inner * .42, 10);
      bar(18, y + 113, inner * .63, 9);
    }
  }

  @override
  bool shouldRepaint(_TaskRows oldDelegate) => oldDelegate.palette != palette || oldDelegate.sweep != sweep;
}
