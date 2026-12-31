import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Whether every pixel that shows has about the same colour on an open background, as a line
/// drawing has. A photo fills its square and a logo has several colours.
bool singleColor(ByteData pixels) {
  var clear = 0;
  final low = [255, 255, 255], high = [0, 0, 0];
  for (var i = 0; i < pixels.lengthInBytes; i += 4) {
    final alpha = pixels.getUint8(i + 3);
    if (alpha < 16) clear++;
    // The colour of a fainter pixel is rounded too much to compare.
    if (alpha < 96) continue;
    for (var c = 0; c < 3; c++) {
      final value = pixels.getUint8(i + c);
      if (value < low[c]) low[c] = value;
      if (value > high[c]) high[c] = value;
      if (high[c] - low[c] > 40) return false;
    }
  }
  return high[0] >= low[0] && clear * 4 * 10 >= pixels.lengthInBytes;
}

/// No icon is drawn larger.
ImageProvider iconImage(ImageProvider source) => ResizeImage(source, width: 256, height: 256, policy: ResizeImagePolicy.fit);

/// A picture in the square of an icon. A still drawn in one colour takes [color] like a symbol does,
/// so it is seen in light and dark.
class IconPicture extends StatefulWidget {
  const IconPicture(this.source, {super.key, required this.size, required this.color, this.moving = false, this.fallback, this.onFailed});
  final ImageProvider source;
  final double size;
  final Color color;

  /// Keeps its own colours.
  final bool moving;
  final Widget? fallback;
  final VoidCallback? onFailed;
  @override
  State<IconPicture> createState() => _IconPictureState();
}

class _IconPictureState extends State<IconPicture> {
  static final _single = <ImageProvider, bool>{};
  ImageStream? stream;
  late final listener = ImageStreamListener(_measure, onError: (_, _) => _leave());

  ImageProvider get image => iconImage(widget.source);
  bool? get single => widget.moving ? false : _single[widget.source];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _look();
  }

  @override
  void didUpdateWidget(IconPicture old) {
    super.didUpdateWidget(old);
    if (old.source != widget.source || old.moving != widget.moving) _look();
  }

  void _look() {
    _leave();
    if (single == null) stream = image.resolve(createLocalImageConfiguration(context))..addListener(listener);
  }

  void _leave() {
    stream?.removeListener(listener);
    stream = null;
  }

  Future<void> _measure(ImageInfo info, bool _) async {
    final source = widget.source;
    try {
      final pixels = await info.image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
      _single[source] = pixels != null && singleColor(pixels);
    } catch (_) {
      _single[source] = false;
    } finally {
      info.dispose();
    }
    // Another picture may have come in the meantime. It is measured on its own.
    if (mounted && widget.source == source) setState(_leave);
  }

  @override
  void dispose() {
    _leave();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final single = this.single;
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.size * .26),
      child: Image(
        image: image,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        color: single == true ? widget.color : null,
        colorBlendMode: BlendMode.srcIn,
        // Its own colour must not flash before the right one.
        frameBuilder: (_, child, _, _) => Opacity(opacity: single == null ? 0 : 1, child: child),
        errorBuilder: (_, _, _) {
          widget.onFailed?.call();
          return widget.fallback ?? SizedBox.square(dimension: widget.size);
        },
      ),
    );
  }
}
