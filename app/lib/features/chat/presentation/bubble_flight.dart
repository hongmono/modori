import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/arrows.dart';
import 'package:modori/features/chat/presentation/progress.dart';
import 'package:modori/features/chat/presentation/skill_tags.dart';

part 'package:modori/features/chat/presentation/photo_transfer.dart';

/// All coordinates are relative to one conversation (also works inside a sheet).
Rect? bubbleBounds(GlobalKey surface, GlobalKey key) {
  final root = surface.currentContext?.findRenderObject();
  final box = key.currentContext?.findRenderObject();
  if (root is! RenderBox || box is! RenderBox || !box.attached || !box.hasSize || box.size.isEmpty) return null;
  return box.localToGlobal(Offset.zero, ancestor: root) & box.size;
}

EdgeInsets get ownerInsets => isMac ? const EdgeInsets.symmetric(horizontal: 13, vertical: 8) : const EdgeInsets.symmetric(horizontal: 16, vertical: 10);
double get bubbleRadius => isMac ? 14 : 24;

/// Space below a message. Without a bubble, only distance tells replies apart.
double get messageGap => isMac ? 16 : 20;

/// Space between two replies of the assistant in a row. Neither has a bubble,
/// so a wider gap shows where one ends and the next begins.
double get replyGap => isMac ? 28 : 36;
const ownerIndent = 40.0;

TextStyle bubbleStyle(BuildContext context) => Theme.of(context).textTheme.bodyLarge!.copyWith(
  fontSize: isMac ? 15 : 17,
  height: isMac ? 22 / 15 : 25 / 17,
);

/// Only the visible glyph range is measured before clearing the editor.
typedef DraftOrigin = ({Rect bounds, int start, int end, bool partial});

DraftOrigin? draftOrigin(GlobalKey surface, GlobalKey field, String text) {
  final root = surface.currentContext?.findRenderObject();
  final container = field.currentContext?.findRenderObject();
  if (root is! RenderBox || container is! RenderBox || !container.hasSize) return null;
  final box = _descendant<RenderEditable>(container);
  if (box == null || !box.hasSize || box.size.isEmpty) return null;
  final trim = text.length - text.trimLeft().length;
  final length = text.trim().length;
  final raw = box.text!.toPlainText(includeSemanticsLabels: false);
  final first = box.getPositionForPoint(box.localToGlobal(Offset.zero)).offset.clamp(0, raw.length);
  final last = box.getPositionForPoint(box.localToGlobal(box.size.bottomRight(Offset.zero))).offset.clamp(first, raw.length);
  final boxes = <TextBox>[];
  int? start, end;
  var skipped = 0;
  for (final run in RegExp(r'[^\uFFFC]+|\uFFFC').allMatches(raw)) {
    if (run[0] == '\uFFFC') {
      skipped++;
      continue;
    }
    final a = run.start.clamp(first, last).clamp(trim + skipped, trim + length + skipped);
    final b = run.end.clamp(first, last).clamp(trim + skipped, trim + length + skipped);
    if (b <= a) continue;
    boxes.addAll(box.getBoxesForSelection(TextSelection(baseOffset: a, extentOffset: b)));
    start ??= a - skipped - trim;
    end = b - skipped - trim;
  }
  if (boxes.isEmpty || start == null || end == null) return null;
  final rect = boxes
      .map((b) => b.toRect())
      .reduce((a, b) => a.expandToInclude(b))
      .shift(box.localToGlobal(Offset.zero, ancestor: container))
      .intersect(Offset.zero & container.size);
  if (rect.isEmpty) return null;
  final bounds = rect.shift(container.localToGlobal(Offset.zero, ancestor: root));
  return (bounds: bounds, start: start, end: end, partial: start > 0 || end < length);
}

T? _descendant<T extends RenderObject>(RenderObject node) {
  if (node is T) return node;
  T? found;
  node.visitChildren((child) => found ??= _descendant<T>(child));
  return found;
}

const sendDuration = Duration(milliseconds: 420);

// Ease into the exponential deceleration so the first 100 ms stay legible.
double sendProgress(double t) => const Cubic(.16, 1, .3, 1).transform(t * t * (.25 + .75 * t));

/// Quadratic Bézier offset from the straight path. Limit both components
/// on short trips so a wide paragraph never reverses or overshoots.
Rect sendBounds(Rect start, Rect end, double progress) {
  final delta = end.center - start.center;
  final lift = math.min(18.0, math.min(delta.dx.abs() * .12, -delta.dy * .24));
  final line = Rect.lerp(start, end, progress)!;
  if (lift <= 0) return line;
  final bend = Offset(-delta.dx.sign * lift, -lift) * (4 * progress * (1 - progress));
  return line.shift(bend);
}

class BubbleFlight {
  BubbleFlight({
    required this.from,
    required this.label,
    required this.mine,
    this.messageId,
    this.draft,
    this.previous,
    this.wrapWidth,
    this.composerHeight,
    this.fileOnly = false,
    this.photos = const [],
    this.docs = const [],
  });
  final DraftOrigin? draft;
  final ({RenderBox box, double top})? previous;
  final double? wrapWidth;
  final double? composerHeight;
  final List<PhotoOrigin> photos;
  final List<FileOrigin> docs;
  final Rect from;
  final String label;
  final bool mine, fileOnly;
  String? messageId;
  final textTarget = GlobalKey(), photoTarget = GlobalKey();
  GlobalKey get target => !fileOnly
      ? textTarget
      : photos.isNotEmpty
      ? photoTarget
      : docs.first.target;
}

/// Only this small layer paints during the transfer. Its destination stays in
/// normal layout, so multiline drafts, files and soft-keyboard changes use the
/// real bubble dimensions. No second copy of a Markdown card or image is built.
class FlightLayer extends StatefulWidget {
  const FlightLayer({super.key, required this.flight, required this.surface, required this.clock});
  final BubbleFlight flight;
  final GlobalKey surface;
  final Animation<double> clock;
  @override
  State<FlightLayer> createState() => _FlightLayerState();
}

class _FlightLayerState extends State<FlightLayer> {
  TextPainter? label;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final flight = widget.flight;
    if (flight.mine) return;
    label?.dispose();
    label = TextPainter(
      text: TextSpan(
        text: flight.label,
        style: progressStyle(context),
      ),
      maxLines: 1,
      ellipsis: '…',
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: (flight.from.width - progressInsets.horizontal).clamp(1, double.infinity));
  }

  @override
  void dispose() {
    label?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.flight.photos.isNotEmpty || widget.flight.docs.isNotEmpty)
            PhotoTransfer(
              photos: widget.flight.photos,
              docs: widget.flight.docs,
              surface: widget.surface,
              target: widget.flight.photoTarget,
              clock: widget.clock,
            ),
          if (widget.flight.mine && !widget.flight.fileOnly)
            _LiftText(widget.flight, widget.surface, widget.clock, context.palette, bubbleStyle(context))
          else if (!widget.flight.mine)
            CustomPaint(
              key: const ValueKey('progress-pill'),
              painter: _FlightPainter(widget.flight, widget.surface, widget.clock, label!, context.palette),
            ),
        ],
      ),
    ),
  );
}

/// A single live paragraph in the conversation's overlay. The editor and the
/// destination share this style and the same wrap width. The paragraph stays
/// in its own retained layer until the destination is revealed.
class _LiftText extends SingleChildRenderObjectWidget {
  _LiftText(this.flight, this.surface, this.clock, this.palette, TextStyle style)
    : super(
        key: const ValueKey('send-flight'),
        child: RepaintBoundary(
          child: SkillTags(
            color: palette.userBubbleText.withValues(alpha: .1),
            child: Text(withArrows(flight.label), style: style.copyWith(color: palette.userBubbleText)),
          ),
        ),
      );

  final BubbleFlight flight;
  final GlobalKey surface;
  final Animation<double> clock;
  final Palette palette;

  @override
  _LiftRender createRenderObject(BuildContext context) => _LiftRender(flight, surface, clock, palette);

  @override
  void updateRenderObject(BuildContext context, _LiftRender renderObject) {
    renderObject.palette = palette;
  }
}

class _LiftRender extends RenderProxyBox {
  _LiftRender(this.flight, this.surface, this.clock, this.palette);

  final BubbleFlight flight;
  final GlobalKey surface;
  final Animation<double> clock;
  Palette palette;
  Rect? landing;
  Offset glyphOffset = Offset.zero;
  Offset at = Offset.zero;

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.translateByDouble(at.dx, at.dy, 0, 1);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    clock.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    clock.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void performLayout() {
    size = constraints.biggest;
    child!.layout(BoxConstraints(maxWidth: flight.wrapWidth ?? size.width), parentUsesSize: true);
    landing = null;
  }

  void measure() {
    landing = bubbleBounds(surface, flight.textTarget);
    final draft = flight.draft;
    final paragraph = _descendant<RenderParagraph>(child!);
    if (draft == null || paragraph == null) return;
    final glyphs = paragraph.getBoxesForSelection(TextSelection(baseOffset: draft.start, extentOffset: draft.end));
    if (glyphs.isNotEmpty) {
      glyphOffset = glyphs.map((b) => b.toRect()).reduce((a, b) => a.expandToInclude(b)).topLeft;
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    // All boxes have completed layout by the time the overlay first paints.
    // A server receipt may replace the invisible tile, never the moving text.
    if (landing == null) measure();
    final source = flight.from;
    final p = sendProgress(clock.value);
    final inset = ownerInsets.topLeft;
    final target =
        landing ?? ((source.topLeft - inset) & Size(child!.size.width + ownerInsets.horizontal, child!.size.height + ownerInsets.vertical));
    final initial = source.topLeft - glyphOffset;
    final partial = flight.draft?.partial ?? false;
    final start = Rect.fromLTWH(
      initial.dx - inset.dx,
      (partial ? source.top : initial.dy) - inset.dy,
      target.width,
      partial ? source.height + ownerInsets.vertical : target.height,
    );
    final rect = sendBounds(start, target, p);
    at = rect.topLeft + inset;
    if (partial) at += Offset(0, (initial.dy - source.top) * (1 - p));
    final shape = RRect.fromRectAndRadius(rect.shift(offset), Radius.circular(lerpDouble(18, bubbleRadius, p)!));
    context.canvas.drawRRect(shape, Paint()..color = Color.lerp(palette.circle, palette.userBubble, p)!);
    void draw(PaintingContext ctx, Offset origin) => ctx.paintChild(child!, origin + at);
    if (partial) {
      context.pushClipRect(needsCompositing, offset, rect.deflate(6), draw, clipBehavior: Clip.hardEdge);
    } else {
      draw(context, offset);
    }
  }
}

class _FlightPainter extends CustomPainter {
  _FlightPainter(this.flight, this.surface, this.clock, this.label, this.palette) : super(repaint: clock);
  final BubbleFlight flight;
  final GlobalKey surface;
  final Animation<double> clock;
  final TextPainter label;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    if (t >= 1) return;
    final source = flight.from;
    final landing = bubbleBounds(surface, flight.target);
    final start = source;
    final progress = Curves.easeOutCubic.transform(t);
    final finish = landing?.intersect(Offset.zero & size);
    final rect = finish == null || finish.isEmpty ? start : Rect.lerp(start, finish, progress)!;
    final radius = Radius.circular(lerpDouble(source.height / 2, bubbleRadius, progress)!);
    final shape = RRect.fromRectAndRadius(rect, radius);
    canvas.save();
    canvas.clipRect(Offset.zero & size, doAntiAlias: false);
    // The reply is plain text, so the capsule opens over it and dissolves.
    final fill = 1 - const Interval(.2, .75, curve: Curves.easeOut).transform(t);
    if (fill > 0) canvas.drawRRect(shape, Paint()..color = palette.circle.withValues(alpha: fill));
    final fade = 1 - const Interval(.02, .42).transform(t);
    if (fade > 0) {
      canvas.clipRect(rect, doAntiAlias: false);
      final left = rect.left + progressInsets.left;
      final top = rect.top + progressInsets.top;
      // Alpha on the glyphs avoids an offscreen texture for the entire bubble.
      final span = label.text! as TextSpan;
      final ink = palette.textMuted;
      final color = ink.withValues(alpha: fade);
      if (span.style!.color != color) {
        label.text = TextSpan(
          text: span.text,
          style: span.style!.copyWith(color: color),
        );
        label.layout(maxWidth: (source.width - progressInsets.horizontal).clamp(1, double.infinity));
      }
      label.paint(canvas, Offset(left, top));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FlightPainter old) => old.flight != flight || old.label != label || old.palette != palette;
}

/// The reverse list is laid out once at its final inset. Offset the existing
/// history back to its previous position, then release it on the send clock.
/// This paint-only adjustment leaves the hidden landing tile measurable.
class HistoryShift extends SingleChildRenderObjectWidget {
  const HistoryShift({super.key, required this.clock, required this.flight, required super.child});
  final Animation<double> clock;
  final BubbleFlight? flight;
  @override
  RenderObject createRenderObject(BuildContext context) => _HistoryShift(clock, flight);
  @override
  void updateRenderObject(BuildContext context, covariant RenderProxyBox renderObject) => (renderObject as _HistoryShift).flight = flight;
}

class _HistoryShift extends RenderProxyBox {
  _HistoryShift(this.clock, this._flight);
  final Animation<double> clock;
  BubbleFlight? _flight;
  @override
  bool get isRepaintBoundary => true;
  double _dy = 0;
  double? _distance;
  set flight(BubbleFlight? value) {
    if (_flight == value) return;
    _flight = value;
    _distance = null;
    markNeedsPaint();
  }

  // A first send or a send from scrollback has no previous tile to shift.
  void _tick() {
    if (_flight?.previous != null && _distance != 0) markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    clock.addListener(_tick);
  }

  @override
  void detach() {
    clock.removeListener(_tick);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_distance == null) {
      final anchor = _flight?.previous;
      // A long send in a short viewport can evict the previous tile during layout.
      if (anchor != null && anchor.box.attached && anchor.box.hasSize) {
        final box = anchor.box;
        final now = box.localToGlobal(Offset.zero, ancestor: this).dy;
        if (now.isFinite) _distance = anchor.top - now;
      }
    }
    _dy = (_distance ?? 0) * (1 - sendProgress(clock.value));
    super.paint(context, offset.translate(0, _dy));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => result.addWithPaintOffset(
    offset: Offset(0, _dy),
    position: position,
    hitTest: (result, point) => super.hitTestChildren(result, position: point),
  );
}

/// The field is cleared and laid out at its new height right away. Its border
/// alone shrinks from the old top edge so it cannot move the landing tile.
class SendingShell extends Decoration {
  const SendingShell(this.shell, this.clock, this.height);
  final ShapeDecoration shell;
  final Animation<double> clock;
  final double height;

  @override
  EdgeInsetsGeometry get padding => shell.padding;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _ShellPainter(this, onChanged!);
}

class _ShellPainter extends BoxPainter {
  _ShellPainter(this.source, VoidCallback repaint) : delegate = source.shell.createBoxPainter(repaint), super(repaint) {
    source.clock.addListener(repaint);
  }
  final SendingShell source;
  final BoxPainter delegate;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size!;
    final extra = (source.height - size.height).clamp(0.0, source.height) * (1 - sendProgress(source.clock.value));
    delegate.paint(canvas, offset - Offset(0, extra), configuration.copyWith(size: Size(size.width, size.height + extra)));
  }

  @override
  void dispose() {
    source.clock.removeListener(onChanged!);
    delegate.dispose();
    super.dispose();
  }
}
