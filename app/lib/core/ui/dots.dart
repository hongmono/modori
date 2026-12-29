import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'motion.dart';
import 'theme.dart';

/// Three dots that swell in turn: something goes on.
class Dots extends StatefulWidget {
  const Dots({super.key, this.size = 8});
  final double size;

  @override
  State<Dots> createState() => _DotsState();
}

class _DotsState extends State<Dots> with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.still(context)) {
      _turn.stop();
    } else if (!_turn.isAnimating) {
      _turn.repeat();
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _turn,
        builder: (_, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                width: widget.size,
                height: widget.size,
                margin: EdgeInsets.symmetric(horizontal: widget.size * .75),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color.lerp(p.textMuted.withValues(alpha: .45), p.text, math.max(0, math.sin((_turn.value - i / 5) * 2 * math.pi))),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
