import 'package:animations/animations.dart';
import 'package:flutter/material.dart';

/// Motion tokens. Everything collapses to zero when the system asks for reduced motion.
abstract final class Motion {
  static const quick = Duration(milliseconds: 150);
  static const standard = Duration(milliseconds: 260);
  static const page = Duration(milliseconds: 320);
  static const enter = Curves.easeOutCubic;
  static const move = Curves.easeInOutCubic;

  static Duration of(BuildContext context, Duration d) => MediaQuery.maybeDisableAnimationsOf(context) ?? false ? Duration.zero : d;
}

/// Material fade-through between unrelated destinations (tabs, filters, split-detail selection).
class FadeThroughSwitcher extends StatelessWidget {
  const FadeThroughSwitcher({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => PageTransitionSwitcher(
        duration: Motion.of(context, Motion.page),
        transitionBuilder: (child, primary, secondary) => FadeThroughTransition(
          animation: primary,
          secondaryAnimation: secondary,
          fillColor: Colors.transparent,
          child: child,
        ),
        child: child,
      );
}

/// Horizontal shared-axis slide for going into a detail and back out ([back] reverses it).
class SharedAxisSwitcher extends StatelessWidget {
  const SharedAxisSwitcher({super.key, required this.child, required this.back});
  final Widget child;
  final bool back;

  @override
  Widget build(BuildContext context) => PageTransitionSwitcher(
        duration: Motion.of(context, Motion.page),
        reverse: back,
        transitionBuilder: (child, primary, secondary) => SharedAxisTransition(
          animation: primary,
          secondaryAnimation: secondary,
          transitionType: SharedAxisTransitionType.horizontal,
          fillColor: Colors.transparent,
          child: child,
        ),
        child: child,
      );
}

/// A selection highlight that slides between [count] equal cells along [axis] and fades out when
/// [selected] is null. The cells are drawn on top by [child].
class SlidingHighlight extends StatelessWidget {
  const SlidingHighlight({super.key, required this.count, required this.selected, required this.highlight, required this.child, this.axis = Axis.horizontal});
  final int count;
  final int? selected;
  final Widget highlight;
  final Widget child;
  final Axis axis;

  @override
  Widget build(BuildContext context) {
    final d = Motion.of(context, Motion.standard);
    final i = selected ?? 0;
    final at = count < 2 ? 0.0 : -1 + 2 * i / (count - 1);
    final horizontal = axis == Axis.horizontal;
    return Stack(children: [
      Positioned.fill(
        child: AnimatedAlign(
          duration: d,
          curve: Motion.move,
          alignment: horizontal ? Alignment(at, 0) : Alignment(0, at),
          child: FractionallySizedBox(
            widthFactor: horizontal ? 1 / count : 1,
            heightFactor: horizontal ? 1 : 1 / count,
            child: AnimatedOpacity(duration: d, opacity: selected == null ? 0 : 1, child: highlight),
          ),
        ),
      ),
      child,
    ]);
  }
}

/// Fades and lifts its child in once, on first mount, when [animate] is true.
class Appear extends StatefulWidget {
  const Appear({super.key, required this.animate, required this.child, this.expand = false, this.delay = Duration.zero, this.reveal});
  final Duration delay;
  final Animation<double>? reveal;
  final bool animate, expand;
  final Widget child;

  @override
  State<Appear> createState() => _AppearState();
}

class _AppearState extends State<Appear> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, value: widget.animate ? 0 : 1);
  late final _delay = widget.delay;
  late final _expand = widget.expand && widget.animate;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      if (_c.value < 1) _c.value = 1;
    } else if (_c.value < 1 && !_c.isAnimating) {
      _c.duration = Motion.page + _delay;
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fraction = _delay.inMilliseconds / (Motion.page + _delay).inMilliseconds;
    final a = _c.drive(CurveTween(curve: Interval(fraction, 1, curve: Motion.enter)));
    final entrance = FadeTransition(
      opacity: widget.reveal ?? a,
      child: AnimatedBuilder(
        animation: a,
        builder: (_, child) => Transform.translate(offset: Offset(0, 12 * (1 - a.value)), child: child),
        child: widget.child,
      ),
    );
    // The reversed chat grows from the bottom. Ease the previous bubbles up
    // together with the incoming reply, including at exactly zero offset.
    return _expand ? SizeTransition(sizeFactor: _c.drive(CurveTween(curve: Motion.enter)), child: entrance) : entrance;
  }
}
