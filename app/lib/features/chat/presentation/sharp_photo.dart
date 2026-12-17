import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/presentation/attachment_motion.dart';

/// Decodes [source] for a frame of [width] by [height] device pixels.
///
/// [ResizeImage] limits the longest side, which leaves a tall screenshot only a
/// few hundred pixels wide. This one fills the frame the way [fit] does.
class SharpImage extends ImageProvider<(Object, int, int, BoxFit)> {
  const SharpImage(this.source, {required this.width, required this.height, required this.fit});
  final ImageProvider source;
  final int width, height;
  final BoxFit fit;

  /// 64 MB once decoded, and the longest side that every graphics chip takes.
  static const maxPixels = 16 << 20, maxSide = 8192;

  /// Never larger than the original.
  static ({int width, int height}) target(int width, int height, Size frame, BoxFit fit) {
    final x = frame.width / width, y = frame.height / height;
    final scale = [
      1.0,
      fit == BoxFit.cover ? math.max(x, y) : math.min(x, y),
      math.sqrt(maxPixels / (width * height)),
      maxSide / math.max(width, height),
    ].reduce(math.min);
    return (width: (width * scale).round().clamp(1, width), height: (height * scale).round().clamp(1, height));
  }

  @override
  Future<(Object, int, int, BoxFit)> obtainKey(ImageConfiguration configuration) {
    final inner = source.obtainKey(configuration);
    // Stays synchronous, so a picture that is already decoded shows in the first frame.
    return inner is SynchronousFuture<Object>
        ? inner.then((key) => (key, width, height, fit))
        : inner.then((key) => (key, width, height, fit));
  }

  @override
  ImageStreamCompleter loadImage((Object, int, int, BoxFit) key, ImageDecoderCallback decode) => source.loadImage(
    key.$1,
    (buffer, {getTargetSize}) => decode(
      buffer,
      getTargetSize: (w, h) {
        final size = target(w, h, Size(width.toDouble(), height.toDouble()), fit);
        return ui.TargetImageSize(width: size.width, height: size.height);
      },
    ),
  );

  @override
  bool operator ==(Object other) =>
      other is SharpImage && other.source == source && other.width == width && other.height == height && other.fit == fit;
  @override
  int get hashCode => Object.hash(source, width, height, fit);
}

/// A picture as sharp as the screen shows it. [thumbnail] stays until it is ready.
class SharpPhoto extends StatefulWidget {
  const SharpPhoto(
    this.source, {
    super.key,
    required this.thumbnail,
    this.frame,
    this.zoom = 1,
    this.active = true,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.center,
    this.semanticLabel,
    this.onImage,
    this.error,
  });
  final ImageProvider source;
  final ImageProvider? thumbnail;

  /// Its final size while an animation still changes the one it has. Otherwise the size it is given.
  final Size? frame;

  /// How far it is magnified by what is around it.
  final double zoom;

  /// Only the page in view is worth a large picture.
  final bool active;
  final BoxFit fit;
  final AlignmentGeometry alignment;
  final String? semanticLabel;

  /// The large picture while it is on the screen, or null.
  final ValueChanged<ImageProvider?>? onImage;

  /// Shown when the original does not open. The thumbnail stays without it.
  final Widget? error;

  @override
  State<SharpPhoto> createState() => _SharpPhotoState();
}

class _SharpPhotoState extends State<SharpPhoto> {
  static const _settle = Duration(milliseconds: 200);
  SharpImage? _image;
  bool _ready = false;
  Timer? _later;

  // The cache would keep a large picture that nothing shows any more.
  void _release() {
    _later?.cancel();
    _later = null;
    final image = _image;
    _image = null;
    _ready = false;
    if (image == null) return;
    unawaited(image.evict());
    widget.onImage?.call(null);
  }

  /// Every new size reads the file again, so wait until a window or a fingertip has settled,
  /// and keep a picture that is larger than needed.
  void _fit(Size frame) {
    final scale = MediaQuery.devicePixelRatioOf(context) * widget.zoom;
    final wide = (frame.width * scale).ceil(), high = (frame.height * scale).ceil();
    final old = _image;
    SharpImage next() => SharpImage(widget.source, width: wide, height: high, fit: widget.fit);
    if (old == null || old.source != widget.source) {
      _release();
      _image = next();
    } else if (wide > old.width * 1.05 || high > old.height * 1.05) {
      _later?.cancel();
      _later = Timer(_settle, () {
        setState(() => _image = next());
        unawaited(old.evict());
      });
    } else {
      _later?.cancel();
    }
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  Widget _thumbnail() => switch (widget.thumbnail) {
    null => const Center(child: CircularProgressIndicator(color: Colors.white60)),
    final image => Image(
      image: image,
      fit: widget.fit,
      alignment: widget.alignment,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) =>
          widget.error == null ? Icon(Icons.broken_image_outlined, color: context.palette.textMuted) : const SizedBox.shrink(),
    ),
  };

  Widget _photo(Size frame) {
    if (!widget.active || !TickerMode.valuesOf(context).enabled || frame.isEmpty) {
      _release();
      return _thumbnail();
    }
    _fit(frame.isFinite ? frame : MediaQuery.sizeOf(context));
    return Image(
      image: _image!,
      fit: widget.fit,
      alignment: widget.alignment,
      filterQuality: FilterQuality.medium,
      semanticLabel: widget.semanticLabel,
      excludeFromSemantics: widget.semanticLabel == null,
      // A still larger one replaces it without going back to the thumbnail.
      gaplessPlayback: true,
      frameBuilder: (_, child, frame, _) {
        if (frame != null && !_ready) {
          _ready = true;
          widget.onImage?.call(_image);
        }
        return _ready ? child : _thumbnail();
      },
      errorBuilder: (_, _, _) => widget.error ?? _thumbnail(),
    );
  }

  @override
  Widget build(BuildContext context) => switch (widget.frame) {
    final frame? => _photo(frame),
    null => LayoutBuilder(builder: (_, box) => _photo(box.biggest)),
  };
}

/// Pinching magnifies it and reads the pixels for that as well.
class ZoomPhoto extends StatefulWidget {
  const ZoomPhoto(this.source, {super.key, required this.thumbnail, this.controller, this.maxScale = 5, this.active = true, this.onStart, this.error});
  final ImageProvider source;
  final ImageProvider? thumbnail;
  final TransformationController? controller;
  final double maxScale;
  final bool active;
  final VoidCallback? onStart;
  final Widget? error;

  @override
  State<ZoomPhoto> createState() => _ZoomPhotoState();
}

class _ZoomPhotoState extends State<ZoomPhoto> {
  late final _own = widget.controller == null ? TransformationController() : null;
  late final _matrix = widget.controller ?? _own!;
  bool _near = false;

  @override
  void initState() {
    super.initState();
    _matrix.addListener(_zoomed);
  }

  // Once, for the closest view. It stays for as long as the photo is open.
  void _zoomed() {
    if (!_near && _matrix.value.getMaxScaleOnAxis() > 1.05) setState(() => _near = true);
  }

  @override
  void didUpdateWidget(ZoomPhoto old) {
    super.didUpdateWidget(old);
    if (!widget.active) _near = false;
  }

  @override
  void dispose() {
    _matrix.removeListener(_zoomed);
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InteractiveViewer(
    transformationController: _matrix,
    onInteractionStart: (_) => widget.onStart?.call(),
    maxScale: widget.maxScale,
    child: SharpPhoto(
      widget.source,
      thumbnail: widget.thumbnail,
      zoom: _near ? widget.maxScale : 1,
      active: widget.active,
      error: widget.error ?? const Center(child: Text('사진을 열 수 없어요.')),
    ),
  );
}

/// One photo, large, over the page it is in.
Future<void> showPhoto(BuildContext context, ImageProvider source, {required ImageProvider thumbnail}) => showAttachment(
  context,
  Stack(
    alignment: Alignment.topRight,
    children: [
      ZoomPhoto(source, thumbnail: thumbnail),
      if (isMac)
        Padding(
          padding: const EdgeInsets.all(10),
          child: Material(color: context.palette.card, shape: const CircleBorder(), child: const CloseButton()),
        )
      else
        const CloseButton(),
    ],
  ),
);
