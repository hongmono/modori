import 'dart:async';
import 'dart:ui' as ui;

import 'package:animations/animations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Shared by the panels that push the Mac conversation from either side.
final macSpring = SpringDescription.withDampingRatio(mass: 1.0, stiffness: 360.0, ratio: 1.0);

/// Motion tokens. Everything collapses to zero when the system or the owner asks for none.
abstract final class Motion {
  /// How long everything takes against the usual. Zero is no motion.
  static double pace = 1;
  static const quick = Duration(milliseconds: 150);
  static const standard = Duration(milliseconds: 260);
  static const page = Duration(milliseconds: 320);
  static const enter = Curves.easeOutCubic;
  static const move = Curves.easeInOutCubic;

  static bool still(BuildContext context) => pace == 0 || (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
  static Duration of(BuildContext context, Duration d) => still(context) ? Duration.zero : paced(d);

  /// Where the system's wish is looked at when it starts.
  static Duration paced(Duration d) => d * pace;

  /// For every sheet that rises from the bottom.
  static AnimationStyle sheet(BuildContext context) =>
      AnimationStyle(duration: of(context, page), reverseDuration: of(context, standard), curve: enter, reverseCurve: enter);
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
    if (Motion.still(context)) {
      if (_c.value < 1) _c.value = 1;
    } else if (_c.value < 1 && !_c.isAnimating) {
      _c.duration = Motion.paced(Motion.page + _delay);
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

/// Stacks the outgoing panes of an [AnimatedSwitcher] under the current one.
/// Only the current one can be pressed, focused or read aloud.
Widget paneStack(Widget? current, List<Widget> previous, {StackFit fit = StackFit.expand}) => Stack(
  fit: fit,
  alignment: Alignment.topCenter,
  children: [
    for (final pane in [...previous, ?current])
      ExcludeSemantics(
        key: pane.key,
        excluding: pane != current,
        child: IgnorePointer(
          ignoring: pane != current,
          child: ExcludeFocus(excluding: pane != current, child: pane),
        ),
      ),
  ],
);

/// Changes from one channel to another, and between a list of posts and one of them.
///
/// The conversation reads the open room from the app state, so a second live
/// copy would already show the new room. What fades out is a still of the last frame.
class PlaceSwitcher extends StatefulWidget {
  const PlaceSwitcher({super.key, required this.id, required this.group, required this.detail, required this.child});

  /// Only a new [id] moves anything. Never derive it from the window: folding must not replay the change.
  final String id;

  /// The list [id] belongs to, or [id] itself.
  final String group;

  /// Whether this is an item of [group] rather than its list.
  final bool detail;
  final Widget child;

  @override
  State<PlaceSwitcher> createState() => _PlaceSwitcherState();
}

class _PlaceSwitcherState extends State<PlaceSwitcher> with SingleTickerProviderStateMixin {
  final _picture = GlobalKey();
  late final _c = AnimationController(vsync: this, value: 1)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed && _still != null) setState(_drop);
    });
  late final _back = ReverseAnimation(_c);
  late final _fadeIn = CurvedAnimation(parent: _c, curve: Motion.enter);
  late final _fadeOut = ReverseAnimation(_fadeIn);
  ui.Image? _still;
  bool _deeper = false, _shallower = false;

  void _drop() {
    _still?.dispose();
    _still = null;
  }

  void _capture() {
    _drop();
    final boundary = _picture.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return;
    var painted = true;
    assert(() {
      painted = !boundary.debugNeedsPaint;
      return true;
    }());
    if (!painted) return;
    try {
      _still = boundary.toImageSync(pixelRatio: View.of(context).devicePixelRatio);
    } catch (_) {
      // Without a still the new place only fades in.
    }
  }

  @override
  void didUpdateWidget(PlaceSwitcher old) {
    super.didUpdateWidget(old);
    if (old.id == widget.id) return;
    final axis = old.group == widget.group && old.detail != widget.detail;
    final duration = Motion.of(context, axis ? Motion.page : Motion.quick);
    _deeper = axis && widget.detail;
    _shallower = axis && !widget.detail;
    if (duration == Duration.zero) {
      _drop();
      _c.value = 1;
      return;
    }
    _capture();
    _c.duration = duration;
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _drop();
    _fadeIn.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final axis = _deeper || _shallower;
    Widget slide(Widget child, {required Animation<double> enter, required Animation<double> leave}) => SharedAxisTransition(
      animation: enter,
      secondaryAnimation: leave,
      transitionType: SharedAxisTransitionType.horizontal,
      fillColor: Colors.transparent,
      child: child,
    );
    final still = _still;
    return RepaintBoundary(
      key: _picture,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (still != null)
            IgnorePointer(
              key: const ValueKey('leaving-place'),
              child: () {
                final image = RawImage(
                  image: still,
                  scale: View.of(context).devicePixelRatio,
                  fit: BoxFit.none,
                  alignment: Alignment.topLeft,
                );
                return axis
                    ? slide(
                        image,
                        enter: _shallower ? _back : kAlwaysCompleteAnimation,
                        leave: _deeper ? _c : kAlwaysDismissedAnimation,
                      )
                    : FadeTransition(opacity: _fadeOut, child: image);
              }(),
            ),
          // The wrappers stay the same when the motion ends, or the place would lose its state.
          FadeTransition(
            key: const ValueKey('current-place'),
            opacity: axis ? kAlwaysCompleteAnimation : _fadeIn,
            child: slide(
              widget.child,
              enter: _deeper ? _c : kAlwaysCompleteAnimation,
              leave: _shallower ? _back : kAlwaysDismissedAnimation,
            ),
          ),
        ],
      ),
    );
  }
}

/// Builds [child] one frame late. For the body of something that enters from
/// nothing, so that its frame and its content do not share the first frame.
class NextFrame extends StatefulWidget {
  const NextFrame({super.key, required this.child});
  final Widget child;

  @override
  State<NextFrame> createState() => _NextFrameState();
}

class _NextFrameState extends State<NextFrame> {
  bool? _shown;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_shown != null) return;
    // Without motion the first frame is seen.
    _shown = Motion.of(context, Motion.quick) == Duration.zero;
    if (_shown!) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _shown = true);
    });
  }

  @override
  Widget build(BuildContext context) => _shown! ? widget.child : const SizedBox.expand();
}

/// Fades its child in once when it becomes [ready]. One that is ready from the start stands still.
class FadeWhenReady extends StatefulWidget {
  const FadeWhenReady({super.key, required this.ready, required this.child});
  final bool ready;
  final Widget child;

  @override
  State<FadeWhenReady> createState() => _FadeWhenReadyState();
}

class _FadeWhenReadyState extends State<FadeWhenReady> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: Motion.paced(Motion.quick), value: widget.ready ? 1 : 0);
  late final _opacity = CurvedAnimation(parent: _c, curve: Motion.enter);

  @override
  void didUpdateWidget(FadeWhenReady old) {
    super.didUpdateWidget(old);
    if (old.ready == widget.ready) return;
    if (!widget.ready) {
      _c.value = 0;
    } else if (Motion.of(context, Motion.quick) == Duration.zero) {
      _c.value = 1;
    } else {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _opacity.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _opacity, child: widget.child);
}

/// Moves to the new height in 260ms when its content is replaced at once, such
/// as a button that turns into a form. Other changes of height, such as a line
/// typed into a field, are shown as they are. The top stays where it is.
class Resize extends StatefulWidget {
  const Resize({super.key, this.of, required this.child});

  /// What is shown. Another value replaces the content.
  final Object? of;
  final Widget child;

  /// Call before the change, from inside the content that is about to change.
  static void next(BuildContext context) => context.findAncestorStateOfType<_ResizeState>()?._start();

  @override
  State<Resize> createState() => _ResizeState();
}

class _ResizeState extends State<Resize> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: Motion.paced(Motion.standard), value: 1);
  late final _height = _c.drive(CurveTween(curve: Motion.move));

  /// What leaves keeps its width, also when the new content is narrower.
  double? _width;

  void _start() {
    final box = context.findRenderObject();
    if (box is _RenderResize && box.hasSize) _width = box.size.width;
    if (Motion.of(context, Motion.standard) == Duration.zero || box is! _RenderResize || !box.hasSize) return;
    box.from = box.size.height;
    _c.forward(from: 0);
  }

  @override
  void didUpdateWidget(Resize old) {
    super.didUpdateWidget(old);
    if (widget.of != old.of) _start();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ResizeBox(
    height: _height,
    child: AnimatedSwitcher(
      duration: Motion.of(context, Motion.quick),
      // What leaves takes no room and cannot be used any more.
      layoutBuilder: (current, leaving) => Stack(
        clipBehavior: Clip.none,
        children: [
          for (final child in leaving)
            Positioned(
              key: child.key,
              top: 0,
              left: 0,
              width: _width,
              child: ExcludeSemantics(
                child: IgnorePointer(child: ExcludeFocus(child: child)),
              ),
            ),
          ?current,
        ],
      ),
      child: KeyedSubtree(key: ValueKey(widget.of), child: widget.child),
    ),
  );
}

class _ResizeBox extends SingleChildRenderObjectWidget {
  const _ResizeBox({required this.height, required super.child});
  final Animation<double> height;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderResize(height);
}

class _RenderResize extends RenderProxyBox {
  _RenderResize(this.height);
  final Animation<double> height;
  double from = 0;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    height.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    height.removeListener(markNeedsLayout);
    super.detach();
  }

  @override
  void performLayout() {
    final child = this.child!..layout(constraints, parentUsesSize: true);
    size = height.value == 1
        ? child.size
        : constraints.constrain(Size(child.size.width, ui.lerpDouble(from, child.size.height, height.value)!));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    // At rest nothing is cut off, so shadows stay whole.
    if (height.value == 1) {
      layer = null;
      return super.paint(context, offset);
    }
    layer = context.pushClipRect(needsCompositing, offset, Offset.zero & size, super.paint, oldLayer: layer as ClipRectLayer?);
  }
}

/// A row that opens and closes in place: [Motion.standard] for its height and
/// [Motion.quick] for what is in it. A null [child] closes it.
class Unfold extends StatefulWidget {
  const Unfold({super.key, required this.child, this.instant = false});
  final Widget? child;

  /// Skips the motion, also one that is running. Sending needs the final layout at once.
  final bool instant;

  @override
  State<Unfold> createState() => _UnfoldState();
}

class _UnfoldState extends State<Unfold> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final _height = _c.drive(CurveTween(curve: Motion.move));
  // Closing plays this backwards, so the content is gone first.
  late final _opacity = _c.drive(
    CurveTween(curve: Interval(1 - Motion.quick.inMilliseconds / Motion.standard.inMilliseconds, 1)),
  );
  // The last content stays until the row is closed.
  Widget? _shown;

  // A closed row builds nothing, so a lazy controller would first be read when it already has a child.
  @override
  void initState() {
    super.initState();
    _shown = widget.child;
    _c = AnimationController(vsync: this, duration: Motion.paced(Motion.standard), value: _shown == null ? 0 : 1)
      ..addStatusListener((status) {
        if (!mounted) return;
        if (status == AnimationStatus.dismissed && _shown != null) setState(() => _shown = null);
        // Stop clipping the shadows.
        if (status == AnimationStatus.completed) setState(() {});
      });
  }

  @override
  void didUpdateWidget(Unfold old) {
    super.didUpdateWidget(old);
    final open = widget.child != null;
    if (open) _shown = widget.child;
    if (widget.instant || Motion.of(context, Motion.standard) == Duration.zero) {
      if (!open) _shown = null;
      _c.value = open ? 1 : 0;
    } else if (open != (old.child != null)) {
      open ? _c.forward() : _c.reverse();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    if (shown == null) return const SizedBox.shrink();
    final closing = widget.child == null;
    return ClipRect(
      clipBehavior: _c.isCompleted ? Clip.none : Clip.hardEdge,
      child: AnimatedBuilder(
        animation: _height,
        builder: (_, child) => Align(alignment: Alignment.topCenter, heightFactor: _height.value, child: child),
        child: ExcludeSemantics(
          excluding: closing,
          child: IgnorePointer(
            ignoring: closing,
            child: ExcludeFocus(
              excluding: closing,
              child: FadeTransition(opacity: _opacity, child: shown),
            ),
          ),
        ),
      ),
    );
  }
}

enum LoadPhase { loading, empty, error, content }

/// Moves between loading, an empty page, an error and the content. New content
/// within the same phase replaces the old one in place.
class PhaseSwitcher extends StatefulWidget {
  const PhaseSwitcher({super.key, required this.phase, required this.child, this.fill = true, this.loading});
  final LoadPhase phase;

  /// Not shown while loading.
  final Widget? child;

  /// Stands in for the content from the first frame on. Without it the place
  /// stays empty until the spinner of a long wait.
  final Widget? loading;

  /// Whether it has a bounded height to fill. Inside a list it takes the height of its child instead.
  final bool fill;

  @override
  State<PhaseSwitcher> createState() => _PhaseSwitcherState();
}

class _PhaseSwitcherState extends State<PhaseSwitcher> {
  bool _waiting() => mounted && widget.phase == LoadPhase.loading;

  @override
  Widget build(BuildContext context) {
    final PhaseSwitcher(:phase, :child, :fill, :loading) = widget;
    final duration = Motion.of(context, Motion.standard);
    final switcher = AnimatedSwitcher(
      duration: duration,
      switchInCurve: Motion.enter,
      // Runs backwards: what leaves is gone early.
      switchOutCurve: Motion.enter.flipped,
      layoutBuilder: (current, previous) => paneStack(current, previous, fit: fill ? StackFit.expand : StackFit.loose),
      child: KeyedSubtree(
        key: ValueKey(phase),
        child: phase == LoadPhase.loading
            ? loading ?? Padding(padding: EdgeInsets.symmetric(vertical: fill ? 0 : 24), child: LateSpinner(waiting: _waiting))
            : child!,
      ),
    );
    return fill || duration == Duration.zero
        ? switcher
        : AnimatedSize(duration: duration, curve: Motion.move, alignment: Alignment.topCenter, child: switcher);
  }
}

/// A spinner only for waits that are long enough to notice.
class LateSpinner extends StatefulWidget {
  const LateSpinner({super.key, this.waiting});

  /// A spinner that is already fading out must not start to turn.
  final ValueGetter<bool>? waiting;
  static const delay = Duration(milliseconds: 300);

  @override
  State<LateSpinner> createState() => _LateSpinnerState();
}

class _LateSpinnerState extends State<LateSpinner> {
  bool _late = false;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(LateSpinner.delay, () {
      if (widget.waiting?.call() ?? true) setState(() => _late = true);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Center(heightFactor: 1, child: SizedBox.square(dimension: 36, child: _late ? const CircularProgressIndicator() : null));
}

/// Page changes on Android and the Mac: the new page fades in over the old one, both moving along
/// one axis. The old one never fades, or there would be a moment with neither of them to see.
class AxisPageTransitionsBuilder extends PageTransitionsBuilder {
  const AxisPageTransitionsBuilder();

  /// Done in [Motion.quick], so the two pages are not read through each other for long.
  static final _fade = Interval(0, Motion.quick.inMilliseconds / Motion.page.inMilliseconds, curve: Motion.enter);

  @override
  Duration get transitionDuration => Motion.paced(Motion.page);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    Widget axis(Animation<double> enter, Animation<double> leave) => AnimatedBuilder(
      animation: Listenable.merge([enter, leave]),
      builder: (context, child) => ColoredBox(
        // Fills the edge the old page moves away from.
        color: leave.isDismissed ? Colors.transparent : Theme.of(context).scaffoldBackgroundColor,
        child: Transform.translate(
          offset: Offset(30 * (1 - Motion.move.transform(enter.value) - Motion.move.transform(leave.value)), 0),
          child: child,
        ),
      ),
      child: DualTransitionBuilder(
        animation: enter,
        forwardBuilder: (_, t, child) => FadeTransition(opacity: t.drive(CurveTween(curve: _fade)), child: child),
        reverseBuilder: (_, t, child) =>
            FadeTransition(opacity: ReverseAnimation(t).drive(CurveTween(curve: _fade.flipped)), child: child),
        child: child,
      ),
    );
    final still = Motion.still(context);
    if (defaultTargetPlatform != TargetPlatform.android) return still ? child : axis(animation, secondaryAnimation);
    // The system's back preview moves the page with the finger. Flutter's own
    // builder listens for it and draws it, and stands still the rest of the time.
    const preview = PredictiveBackPageTransitionsBuilder();
    return ListenableBuilder(
      listenable: route.navigator!.userGestureInProgressNotifier,
      builder: (context, _) => route.popGestureInProgress
          ? preview.buildTransitions(route, context, animation, secondaryAnimation, child)
          : preview.buildTransitions(
              route,
              context,
              kAlwaysCompleteAnimation,
              kAlwaysDismissedAnimation,
              still ? child : axis(animation, secondaryAnimation),
            ),
    );
  }
}

/// Every dialog and Mac sheet opens with this instead of [showDialog], which
/// has one fixed length for both directions.
Future<T?> openDialog<T>({required BuildContext context, required WidgetBuilder builder}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  return navigator.push(
    _DialogRoute<T>(
      context: context,
      builder: builder,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      barrierColor: Theme.of(context).dialogTheme.barrierColor ?? Colors.black54,
      animationStyle: AnimationStyle(duration: Motion.of(context, Motion.standard), curve: Motion.enter, reverseCurve: Curves.linear),
      closing: Motion.of(context, Motion.quick),
    ),
  );
}

class _DialogRoute<T> extends DialogRoute<T> {
  _DialogRoute({
    required super.context,
    required super.builder,
    required this.closing,
    super.themes,
    super.barrierColor,
    super.animationStyle,
  }) : super(traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop);
  final Duration closing;

  @override
  Duration get reverseTransitionDuration => closing;

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) =>
      super.buildTransitions(
        context,
        animation,
        secondaryAnimation,
        AnimatedBuilder(
          animation: animation,
          builder: (_, child) => Transform.scale(
            // It grows a little as it opens and only fades as it closes.
            scale: animation.status == AnimationStatus.forward ? .97 + .03 * Motion.enter.transform(animation.value) : 1,
            child: child,
          ),
          child: child,
        ),
      );
}
