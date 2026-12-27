import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/theme.dart';

// The app's only materials. Content lies flat on the page. A card lifts content
// a little; a float is something the owner can press that stays above it. Both
// are told apart by fill and shadow, never by an outline.

/// The system's reduce-transparency setting, which Flutter does not report.
/// The macOS and iOS runners send it and [SurfaceSettings] passes it on.
final ValueNotifier<bool> reduceTransparency = ValueNotifier(false);

/// Asks the runner once and then follows its changes. Android has no such
/// setting and never draws translucent surfaces anyway.
void watchTransparency() {
  if (!isMac && defaultTargetPlatform != TargetPlatform.iOS) return;
  const channel = OptionalMethodChannel('modori/surface');
  channel.setMethodCallHandler((call) async {
    if (call.method == 'opaque') reduceTransparency.value = call.arguments == true;
  });
  channel.invokeMethod<bool>('opaque').then((value) => reduceTransparency.value = value ?? false);
}

/// Treats reduced transparency like high contrast for everything below it.
class SurfaceSettings extends StatelessWidget {
  const SurfaceSettings({super.key, required this.child, this.resting = false});
  final Widget child;

  /// Nobody sees the window. Its last frame leaves out the blur, whose buffer
  /// is as large as the window and would otherwise stay until it shows again.
  final bool resting;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: reduceTransparency,
    builder: (context, reduced, child) {
      final media = MediaQuery.of(context);
      return MediaQuery(data: media.copyWith(highContrast: media.highContrast || reduced || resting), child: child!);
    },
    child: child,
  );
}

/// Whether a floating surface has to be opaque here. High contrast and reduced
/// transparency ask for it. Android always gets it: blurring the backdrop again
/// for every scrolled frame is a cost no phone of ours has been measured for.
/// So does the Mac, where the blur holds more memory than the whole window.
bool opaqueSurfaces(BuildContext context) =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.macOS ||
    (MediaQuery.maybeHighContrastOf(context) ?? false);

/// Shadow drawn only outside [shape], so a translucent fill does not show it.
void paintOuterShadow(Canvas canvas, Path shape, List<BoxShadow> shadows) {
  if (shadows.isEmpty) return;
  final bounds = shape.getBounds();
  canvas.save();
  canvas.clipPath(
    Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(bounds.inflate(80))
      ..addPath(shape, Offset.zero),
  );
  for (final shadow in shadows) {
    canvas.drawPath(shape.shift(shadow.offset), shadow.toPaint());
  }
  canvas.restore();
}

/// A [ShapeDecoration] whose shadow stays outside the shape.
class FloatDecoration extends ShapeDecoration {
  const FloatDecoration({super.color, required super.shape, List<BoxShadow> super.shadows = const []});

  static FloatDecoration _from(ShapeDecoration d) => FloatDecoration(color: d.color, shape: d.shape, shadows: d.shadows ?? const []);

  @override
  ShapeDecoration? lerpFrom(Decoration? a, double t) => switch (super.lerpFrom(a, t)) {
    final ShapeDecoration d => _from(d),
    _ => null,
  };

  @override
  ShapeDecoration? lerpTo(Decoration? b, double t) => switch (super.lerpTo(b, t)) {
    final ShapeDecoration d => _from(d),
    _ => null,
  };

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _FloatPainter(this, ShapeDecoration(color: color, shape: shape).createBoxPainter(onChanged));
}

class _FloatPainter extends BoxPainter {
  _FloatPainter(this.decoration, this.fill);
  final FloatDecoration decoration;
  final BoxPainter fill;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final rect = offset & configuration.size!;
    paintOuterShadow(canvas, decoration.shape.getOuterPath(rect, textDirection: configuration.textDirection), decoration.shadows!);
    fill.paint(canvas, offset, configuration);
  }

  @override
  void dispose() {
    fill.dispose();
    super.dispose();
  }
}

/// Something pressable that floats above the content: a round button, a
/// capsule, the composer. Translucent with a blurred backdrop where the
/// platform and the owner's settings allow it.
class FloatSurface extends StatelessWidget {
  const FloatSurface({super.key, required this.child, this.shape = const StadiumBorder(), this.color, this.shadows});
  final Widget child;
  final ShapeBorder shape;
  final Color? color;
  final List<BoxShadow>? shadows;

  // Blur plus a little saturation, so colours behind the glass stay alive.
  static final _glass = ui.ImageFilter.compose(
    outer: const ColorFilter.matrix(<double>[
      1.63, -.572, -.058, 0, 0, //
      -.17, 1.228, -.058, 0, 0, //
      -.17, -.572, 1.742, 0, 0, //
      0, 0, 0, 1, 0,
    ]),
    inner: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20, tileMode: TileMode.mirror),
  );

  @override
  Widget build(BuildContext context) {
      final p = context.palette;
      final opaque = opaqueSurfaces(context);
      final fill = color ?? p.circle;
      final body = Material(
        color: opaque ? fill : fill.withValues(alpha: p.glass),
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: child,
      );
      return DecoratedBox(
        decoration: FloatDecoration(shape: shape, shadows: shadows ?? p.floatShadow),
        child: opaque
            ? body
            : ClipPath(
                clipper: ShapeBorderClipper(shape: shape, textDirection: Directionality.maybeOf(context)),
                child: BackdropFilter(filter: _glass, child: body),
              ),
      );
  }
}

/// Content on a borderless white card. [raised] marks the one that is open.
class SoftCard extends StatelessWidget {
  const SoftCard({super.key, required this.child, this.radius, this.color, this.raised = false, this.onTap, this.padding});
  final Widget child;
  final double? radius;
  final Color? color;
  final bool raised;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? padding;

  static double get cardRadius => isMac ? 14 : 18;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final shape = BorderRadius.circular(radius ?? cardRadius);
    Widget body = child;
    if (padding != null) body = Padding(padding: padding!, child: body);
    if (onTap != null) body = InkWell(onTap: onTap, child: body);
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: shape, boxShadow: raised ? p.floatShadow : p.cardShadow),
      child: Material(
        color: color ?? (raised ? p.raised : p.card),
        borderRadius: shape,
        clipBehavior: Clip.antiAlias,
        child: body,
      ),
    );
  }
}

/// A field that floats: no outline, only the shadow. Focus and error borders
/// keep their visible side.
class FloatInputBorder extends OutlineInputBorder {
  const FloatInputBorder({super.borderSide = BorderSide.none, super.borderRadius = const BorderRadius.all(Radius.circular(999)), this.shadows = const []});
  final List<BoxShadow> shadows;

  // A floating label stays inside the field instead of cutting its edge.
  @override
  bool get isOutline => false;

  FloatInputBorder _with(OutlineInputBorder b) => FloatInputBorder(borderSide: b.borderSide, borderRadius: b.borderRadius, shadows: shadows);

  @override
  FloatInputBorder copyWith({BorderSide? borderSide, BorderRadius? borderRadius, double? gapPadding}) =>
      FloatInputBorder(borderSide: borderSide ?? this.borderSide, borderRadius: borderRadius ?? this.borderRadius, shadows: shadows);

  @override
  FloatInputBorder scale(double t) => _with(super.scale(t));

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => switch (super.lerpFrom(a, t)) {
    final OutlineInputBorder b => _with(b),
    final other => other,
  };

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => switch (super.lerpTo(b, t)) {
    final OutlineInputBorder o => _with(o),
    final other => other,
  };

  @override
  void paint(Canvas canvas, Rect rect, {double? gapStart, double gapExtent = 0, double gapPercentage = 0, TextDirection? textDirection}) {
    paintOuterShadow(canvas, Path()..addRRect(borderRadius.toRRect(rect)), shadows);
    super.paint(canvas, rect, gapStart: gapStart, gapExtent: gapExtent, gapPercentage: gapPercentage, textDirection: textDirection);
  }

  @override
  bool operator ==(Object other) => super == other && other is FloatInputBorder && listEquals(other.shadows, shadows);
  @override
  int get hashCode => Object.hash(super.hashCode, Object.hashAll(shadows));
}

/// Scrolled content fades into the page instead of being cut by a line. The
/// fade shows only on a side that has more to scroll to.
class ScrollEdge extends StatefulWidget {
  const ScrollEdge({super.key, required this.child, this.color, this.top = true, this.bottom = false, this.extent = 20});
  final Widget child;
  final Color? color;
  final bool top, bottom;
  final double extent;

  @override
  State<ScrollEdge> createState() => _ScrollEdgeState();
}

class _ScrollEdgeState extends State<ScrollEdge> {
  var _above = false, _below = false;

  bool _read(ScrollMetrics m, int depth) {
    if (depth != 0 || m.axis != Axis.vertical || !m.hasContentDimensions) return false;
    final reversed = m.axisDirection == AxisDirection.up;
    final above = (reversed ? m.extentAfter : m.extentBefore) > 1, below = (reversed ? m.extentBefore : m.extentAfter) > 1;
    if (above != _above || below != _below) {
      setState(() {
        _above = above;
        _below = below;
      });
    }
    return false;
  }

  Widget _fade(bool top) {
    final color = widget.color ?? context.palette.background;
    return Positioned(
      left: 0,
      right: 0,
      top: top ? 0 : null,
      bottom: top ? null : 0,
      height: widget.extent,
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: (top ? _above : _below) ? 1 : 0,
          duration: const Duration(milliseconds: 120),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: top ? Alignment.topCenter : Alignment.bottomCenter,
                end: top ? Alignment.bottomCenter : Alignment.topCenter,
                colors: [color, color.withValues(alpha: 0)],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollMetricsNotification>(
    onNotification: (n) => _read(n.metrics, n.depth),
    child: NotificationListener<ScrollUpdateNotification>(
      onNotification: (n) => _read(n.metrics, n.depth),
      child: Stack(fit: StackFit.passthrough, children: [widget.child, if (widget.top) _fade(true), if (widget.bottom) _fade(false)]),
    ),
  );
}

/// Dims what scrolls on to the top or bottom edge of the screen with the page's own colour.
/// It is strongest at the edge and never covers: the content stays faintly visible there.
class EdgeShade extends StatelessWidget {
  const EdgeShade.top({super.key}) : _edge = Alignment.topCenter;
  const EdgeShade.bottom({super.key}) : _edge = Alignment.bottomCenter;
  final Alignment _edge;

  static const strength = .88;
  static const _steps = 8;

  @override
  Widget build(BuildContext context) {
    final color = context.palette.background;
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: _edge,
            end: -_edge,
            // Eased at both ends, so neither shows as a line.
            colors: [
              for (var i = 0; i <= _steps; i++)
                color.withValues(alpha: strength * (1 - Curves.easeInOut.transform(i / _steps))),
            ],
          ),
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

/// Hairline inside a white group, starting where the label starts.
class InsetLine extends StatelessWidget {
  const InsetLine({super.key, this.indent = 0});
  final double indent;

  @override
  Widget build(BuildContext context) => Divider(height: 1, thickness: 1, indent: indent, color: context.palette.line);
}

/// The blurred backdrop on its own, for a surface that paints its own shell.
class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({super.key, required this.shape});
  final ShapeBorder shape;

  @override
  Widget build(BuildContext context) => opaqueSurfaces(context)
        ? const SizedBox.shrink()
        : ClipPath(
            clipper: ShapeBorderClipper(shape: shape),
            child: BackdropFilter(filter: FloatSurface._glass, child: const SizedBox.expand()),
          );
}

/// Fill of a floating surface that paints its own shell.
Color floatFill(BuildContext context) {
  final p = context.palette;
  return opaqueSurfaces(context) ? p.circle : p.circle.withValues(alpha: p.glass);
}

/// A field on the page or on a light sheet: white, borderless, floating. The
/// focus ring and the error border stay visible.
InputDecoration floatField(BuildContext context, InputDecoration decoration, {double radius = 999}) {
  final p = context.palette;
  final plain = FloatInputBorder(borderRadius: BorderRadius.circular(radius), shadows: p.cardShadow);
  FloatInputBorder ring(Color color, double width) => plain.copyWith(borderSide: BorderSide(color: color, width: width));
  return decoration.copyWith(
    filled: true,
    fillColor: p.circle,
    border: plain,
    enabledBorder: plain,
    focusedBorder: ring(p.link, 2),
    errorBorder: ring(p.danger, 1),
    focusedErrorBorder: ring(p.danger, 2),
  );
}

/// The bar at the top of a scrolling page. Unlike an app bar it never clips
/// its buttons, so their shadows fade out below it.
class FloatBar extends StatelessWidget {
  const FloatBar({super.key, required this.height, this.pinned = false, this.leading, this.title, this.actions = const [], this.start = 12});
  final double height;

  /// Distance from the left edge to the first widget.
  final double start;
  final bool pinned;
  final Widget? leading, title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => SliverPersistentHeader(
    pinned: pinned,
    floating: true,
    delegate: _FloatBarDelegate(
      height,
      Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          const FadeBar(),
          Material(
            type: MaterialType.transparency,
            child: Padding(
              padding: EdgeInsetsDirectional.only(start: start),
              child: Row(
                children: [
                  if (leading != null) ...[leading!, const SizedBox(width: 12)],
                  Expanded(
                    child: title == null
                        ? const SizedBox()
                        : Semantics(
                            header: true,
                            // A bar of fixed height, so the title grows as little as an app bar's.
                            child: MediaQuery.withClampedTextScaling(maxScaleFactor: 1.34, child: title!),
                          ),
                  ),
                  ...actions,
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _FloatBarDelegate extends SliverPersistentHeaderDelegate {
  const _FloatBarDelegate(this.height, this.child);
  final double height;
  final Widget child;

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => child;
  @override
  bool shouldRebuild(_FloatBarDelegate old) => true;
}

/// Background of a bar that content scrolls under: solid behind the buttons,
/// gone at its lower edge.
class FadeBar extends StatelessWidget {
  const FadeBar({super.key});

  @override
  Widget build(BuildContext context) {
    final color = context.palette.background;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color, color.withValues(alpha: .9), color.withValues(alpha: 0)],
          stops: const [0, .72, 1],
        ),
      ),
      child: const SizedBox.expand(),
    );
  }
}
