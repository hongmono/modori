import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:modori/core/ui/motion.dart';

/// Measure the tapped tile before the keyboard or a route can move it.
class AttachmentOrigin {
  AttachmentOrigin(BuildContext context) : box = context.findRenderObject()! as RenderBox {
    initial = bounds;
  }
  final RenderBox box;
  late final Rect initial;
  Rect get bounds => box.localToGlobal(Offset.zero) & box.size;
  Rect get current => box.attached && box.hasSize && !box.size.isEmpty ? bounds : initial;
}

/// One live destination, including video textures. Transform it after layout
/// so metadata, an IME dismissal or a rotation can change the final bounds.
class AttachmentMotion extends SingleChildRenderObjectWidget {
  const AttachmentMotion({super.key, required this.origin, required this.animation, required super.child});
  final AttachmentOrigin origin;
  final Animation<double> animation;
  @override
  RenderObject createRenderObject(BuildContext context) => _AttachmentRender(origin, animation);
}

class _AttachmentRender extends RenderProxyBox {
  _AttachmentRender(this.origin, this.animation);
  final AttachmentOrigin origin;
  final Animation<double> animation;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    animation.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    animation.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) => animation.isCompleted && super.hitTest(result, position: position);

  final _transform = Matrix4.identity();
  final _clip = LayerHandle<ClipRRectLayer>();
  final _scale = LayerHandle<TransformLayer>();

  @override
  void dispose() {
    _clip.layer = null;
    _scale.layer = null;
    super.dispose();
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) => transform.multiply(_transform);

  @override
  void paint(PaintingContext context, Offset offset) {
    _transform.setIdentity();
    if (animation.isCompleted || size.isEmpty) {
      _clip.layer = null;
      _scale.layer = null;
      return super.paint(context, offset);
    }
    final start = animation.status == AnimationStatus.reverse ? origin.current : origin.initial;
    final t = Motion.move.transform(animation.value);
    final rect = Rect.lerp(start.shift(-localToGlobal(Offset.zero)), Offset.zero & size, t)!;
    final scale = applyBoxFit(BoxFit.cover, size, rect.size);
    final factor = scale.destination.width / scale.source.width;
    final top = rect.center - size.center(Offset.zero) * factor;
    _transform
      ..translateByDouble(top.dx, top.dy, 0, 1)
      ..scaleByDouble(factor, factor, 1, 1);
    _clip.layer = context.pushClipRRect(needsCompositing, offset, rect, RRect.fromRectAndRadius(rect, Radius.circular(15 * (1 - t))), (
      ctx,
      at,
    ) {
      _scale.layer = ctx.pushTransform(needsCompositing, at, _transform, super.paint, oldLayer: _scale.layer);
    }, oldLayer: _clip.layer);
  }
}
