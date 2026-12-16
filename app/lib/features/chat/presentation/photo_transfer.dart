part of 'bubble_flight.dart';

typedef FileOrigin = ({String name, Rect from, GlobalKey target});
typedef PhotoOrigin = ({Rect from, ImageProvider image});

/// Android's document picker returns a local cache path. Don't read the whole
/// original into Dart memory just to show or animate its thumbnail.
ImageProvider? draftPhoto(PlatformFile file) {
  if (!RegExp(r'\.(jpe?g|png|gif|webp|heic|heif|avif|bmp)$', caseSensitive: false).hasMatch(file.name)) return null;
  final path = file.path;
  if (path == null || path.isEmpty) return null;
  return ResizeImage(FileImage(File(path)), width: 640, height: 640, policy: ResizeImagePolicy.fit);
}

class DraftPhoto extends StatelessWidget {
  const DraftPhoto({super.key, required this.image, required this.name, required this.remove});
  final ImageProvider image;
  final String name;
  final VoidCallback remove;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 1,
    child: Stack(
      fit: StackFit.expand,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: ColoredBox(
            color: context.palette.selected,
            child: Image(
              image: image,
              fit: BoxFit.cover,
              semanticLabel: name,
              errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
            ),
          ),
        ),
        Positioned(
          top: 0,
          right: 0,
          child: IconButton(
            tooltip: '$name 빼기',
            onPressed: remove,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 36, height: 36),
            icon: const CircleAvatar(
              backgroundColor: Colors.black54,
              radius: 11,
              child: Icon(Icons.close_rounded, color: Colors.white, size: 16),
            ),
          ),
        ),
      ],
    ),
  );
}

/// Photos close into a stack while each document settles into its own chip.
/// All elements share the same curve and the same handoff to the live tile.
class PhotoTransfer extends StatelessWidget {
  const PhotoTransfer({super.key, required this.photos, required this.docs, required this.surface, required this.target, required this.clock});
  final List<PhotoOrigin> photos;
  final List<FileOrigin> docs;
  final GlobalKey surface, target;
  final Animation<double> clock;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var i = photos.length - 1; i >= 0; i--)
          _MovingAttachment(
            spec: (surface: surface, target: target, start: photos[i].from, index: i, radius: photos.length == 1 ? 16.0 : 18.0),
            clock: clock,
            child: Image(image: photos[i].image, errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined)),
          ),
        for (final doc in docs)
          _MovingAttachment(
            spec: (surface: surface, target: doc.target, start: doc.from, index: null, radius: SoftCard.cardRadius),
            clock: clock,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: p.card,
                borderRadius: BorderRadius.circular(SoftCard.cardRadius),
                boxShadow: p.cardShadow,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(doc.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

typedef _AttachmentSpec = ({GlobalKey surface, GlobalKey target, Rect start, int? index, double radius});

class _MovingAttachment extends SingleChildRenderObjectWidget {
  const _MovingAttachment({required this.spec, required this.clock, required super.child});
  final _AttachmentSpec spec;
  final Animation<double> clock;
  @override
  _AttachmentRender createRenderObject(BuildContext context) => _AttachmentRender(spec, clock);
}

// Keep the image at its intrinsic aspect ratio. Only its crop and transform
// change during the transfer, even for several photos sent together.
class _AttachmentRender extends RenderProxyBox {
  _AttachmentRender(this.spec, this.clock);
  final _AttachmentSpec spec;
  final Animation<double> clock;
  Rect? landing;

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
    child!.layout(spec.index == null ? BoxConstraints.tight(spec.start.size) : BoxConstraints.loose(size), parentUsesSize: true);
    landing = null;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final natural = child!.size;
    if (natural.isEmpty) return;
    landing ??= bubbleBounds(spec.surface, spec.target);
    final i = spec.index;
    final p = sendProgress(clock.value);
    final end = landing?.shift(i == null ? Offset.zero : Offset(const [0.0, 5.0, -5.0][i], -6.0 * i)) ?? spec.start;
    final rect = sendBounds(spec.start, end, p);
    final matrix = Matrix4.identity()..translateByDouble(rect.center.dx, rect.center.dy, 0, 1);
    if (i != null) matrix.rotateZ(const [0.0, .062, -.075][i] * p);
    final local = Rect.fromCenter(center: Offset.zero, width: rect.width, height: rect.height);
    final crop = RRect.fromRectAndRadius(local, Radius.circular(lerpDouble(i == null ? 9 : 14, spec.radius, p)!));
    final source = i == null ? natural : applyBoxFit(BoxFit.cover, natural, rect.size).source;
    final align = Alignment.lerp(Alignment.center, Alignment.topCenter, p)!;
    final origin = align.inscribe(source, Offset.zero & natural).topLeft;
    final scale = Matrix4.identity()
      ..translateByDouble(local.left, local.top, 0, 1)
      ..scaleByDouble(rect.width / source.width, rect.height / source.height, 1, 1)
      ..translateByDouble(-origin.dx, -origin.dy, 0, 1);
    context.pushTransform(needsCompositing, offset, matrix, (rotated, at) {
      rotated.pushClipRRect(needsCompositing, at, local, crop, (clipped, at) {
        clipped.pushTransform(needsCompositing, at, scale, (ctx, at) => ctx.paintChild(child!, at));
      });
    });
  }
}
