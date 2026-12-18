part of 'files.dart';

class ImageAlbum extends StatefulWidget {
  const ImageAlbum(this.files, this.server, {super.key, this.labels, this.photoAnchor, this.localPhotos = const [], this.owner = false});
  final bool owner;

  /// Names on screen, like image1.png, in the order of [files].
  final List<String>? labels;
  final Key? photoAnchor;
  final List<ImageProvider> localPhotos;
  final List<Json> files;
  final String server;

  /// [shown] is what the album has on the screen, so that the photo does not turn soft on its way up.
  void _open(BuildContext context, int index, {ImageProvider? shown}) {
    if (files[index]['id'] == null) return;
    final origin = AttachmentOrigin(context);
    // The selected card is live in the image cache. Read its aspect ratio
    // synchronously, without waiting for the full-size download.
    Size? intrinsic;
    final stream = _image(files[index], server, 584).resolve(createLocalImageConfiguration(context));
    final listener = ImageStreamListener((info, _) {
      intrinsic = Size(info.image.width.toDouble(), info.image.height.toDouble());
      info.dispose();
    }, onError: (_, _) {});
    stream.addListener(listener);
    stream.removeListener(listener);
    FocusScope.of(context).unfocus();
    showGeneralDialog<void>(
      context: context,
      barrierColor: Colors.transparent,
      transitionDuration: Motion.of(context, Motion.page),
      transitionBuilder: (_, _, _, child) => child,
      pageBuilder: (_, animation, _) => VisibleSurface(
        child: EscapeCloses(
          child: _Gallery(album: this, initial: index, origin: origin, intrinsic: intrinsic, shown: shown, animation: animation),
        ),
      ),
    );
  }

  // The collapsed deck only needs the cover and two small background images.
  Widget _deck(BuildContext context) {
    final p = context.palette;
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        for (var i = math.min(files.length - 1, 2); i >= 0; i--)
          Transform.translate(
            offset: i == 0 ? Offset.zero : Offset((i == 1 ? 1 : -1) * 5.0, -6.0 * i),
            child: Transform.rotate(
              angle: const [0.0, .062, -.075][i],
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: p.botBubble,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: p.cardShadow,
                ),
                child: Image(
                  image: files[i]['id'] == null ? localPhotos[i] : _image(files[i], server, i == 0 ? 584 : 240),
                  frameBuilder: files[i]['id'] == null || i >= localPhotos.length
                      ? null
                      : (_, child, frame, _) => frame != null
                            ? child
                            : Image(
                                image: localPhotos[i],
                                fit: BoxFit.cover,
                                alignment: Alignment.topCenter,
                                errorBuilder: (_, _, _) => child,
                              ),
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) => Icon(Icons.broken_image_outlined, color: p.textMuted),
                ),
              ),
            ),
          ),
        Positioned(
          top: 10,
          right: 10,
          child: DecoratedBox(
            decoration: const ShapeDecoration(color: Color(0xc01b1918), shape: StadiumBorder()),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.photo_library_outlined, size: 16, color: Colors.white),
                  const SizedBox(width: 5),
                  Text(
                    '${files.length}',
                    style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  State<ImageAlbum> createState() => _ImageAlbumState();
}

class _ImageAlbumState extends State<ImageAlbum> with SingleTickerProviderStateMixin {
  late final _spread = AnimationController(vsync: this);
  final _pages = PageController(keepPage: false);
  int _index = 0;
  double _ratio = 1.5;
  // The page in view and its large picture, once it is decoded.
  (int, ImageProvider)? _sharp;
  ImageStream? _stream;
  late final _listener = ImageStreamListener((info, _) {
    final ratio = info.image.width / info.image.height;
    info.dispose();
    if (mounted && ratio != _ratio) setState(() => _ratio = ratio);
  }, onError: (_, _) {});

  ImageProvider _preview(int i) => widget.files[i]['id'] == null ? widget.localPhotos[i] : _image(widget.files[i], widget.server, 584);

  static const _rail = 32.0;
  // What the spread grows to and what it last measured, to hold the lines being read while it folds.
  double _open = 0, _height = 0;
  bool _hold = false;
  ScrollPosition? _scroll;
  bool _halted = false;

  double _heightAt(double spread) => 217 + (_open + _rail - 217) * Motion.move.transform(spread);

  @override
  void initState() {
    super.initState();
    _spread.addListener(_keepPlace);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scroll = Scrollable.maybeOf(context)?.position;
    if (scroll == _scroll) return;
    _scroll?.isScrollingNotifier.removeListener(_scrolled);
    _scroll = scroll?..isScrollingNotifier.addListener(_scrolled);
  }

  // A finger that only stops a moving list is still scrolling. The list hears of it first.
  void _scrolled() {
    if (_scroll!.isScrollingNotifier.value) return;
    _halted = true;
    scheduleMicrotask(() => _halted = false);
  }

  // The list lays out from its first edge. What lies behind the album would move by all it loses.
  void _keepPlace() {
    final before = _height;
    _height = _heightAt(_spread.value);
    final scroll = _scroll;
    if (!_hold || scroll == null) return;
    scroll.correctBy(math.max(_height - before, math.min(0, scroll.minScrollExtent - scroll.pixels)));
  }

  /// Whether the lines being read are the ones behind the album in its list.
  bool _readsBehind(Offset tap) {
    final scroll = _scroll;
    final box = context.findRenderObject(), view = scroll == null ? null : Scrollable.of(context).context.findRenderObject();
    if (box is! RenderBox || view is! RenderBox) return false;
    final album = box.localToGlobal(Offset.zero) & box.size, list = view.localToGlobal(Offset.zero) & view.size;
    return scroll!.axisDirection == AxisDirection.up
        ? (list.contains(tap) && tap.dy < album.top) || album.bottom > list.bottom
        : (list.contains(tap) && tap.dy > album.bottom) || album.top < list.top;
  }

  // Watches without taking the tap, so a link or a button under it works as well.
  void _outside(PointerDownEvent down) {
    if (_halted || down.buttons != kPrimaryButton || !_spread.isForwardOrCompleted || ModalRoute.isCurrentOf(context) == false) return;
    afterTap(down, () {
      if (mounted && _spread.isForwardOrCompleted) toggle(hold: _readsBehind(down.position));
    });
  }

  // Measure only the current page, using the same bounded decode as its Image.
  void _select(int index) {
    _stream?.removeListener(_listener);
    setState(() => _index = index);
    _stream = _preview(index).resolve(createLocalImageConfiguration(context))..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _scroll?.isScrollingNotifier.removeListener(_scrolled);
    _spread.dispose();
    _pages.dispose();
    super.dispose();
  }

  void toggle({bool? hold}) {
    _spread.duration = Motion.of(context, Motion.page);
    _height = _heightAt(_spread.value);
    _hold = _spread.isForwardOrCompleted && (hold ?? _readsBehind(Offset.infinite));
    if (_spread.isForwardOrCompleted) {
      _spread.reverse().then((_) {
        _stream?.removeListener(_listener);
        _stream = null;
      });
    } else {
      _select(_spread.isDismissed ? 0 : _index);
      _spread.forward();
    }
  }

  Widget _page(BuildContext context, int i, Size frame) => Semantics(
    label: '${i + 1}번째 사진 크게 보기',
    button: true,
    child: GestureDetector(
      key: ValueKey('album-photo-$i'),
      onTap: () => widget._open(context, i, shown: _sharp?.$1 == i ? _sharp!.$2 : null),
      child: SharpPhoto(
        widget.files[i]['id'] == null ? widget.localPhotos[i] : _original(widget.files[i], widget.server),
        thumbnail: _preview(i),
        frame: frame,
        active: i == _index,
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        onImage: (image) {
          if (image != null) {
            _sharp = (i, image);
          } else if (_sharp?.$1 == i) {
            _sharp = null;
          }
        },
      ),
    ),
  );

  Widget _arrow(int delta) {
    final target = _index + delta;
    if (target < 0 || target >= widget.files.length) return const SizedBox.shrink();
    return Align(
      alignment: delta < 0 ? Alignment.centerLeft : Alignment.centerRight,
      child: IconButton.filled(
        tooltip: delta < 0 ? '묶음 이전 사진' : '묶음 다음 사진',
        style: IconButton.styleFrom(backgroundColor: Colors.black54, foregroundColor: Colors.white),
        icon: Icon(delta < 0 ? Icons.chevron_left : Icons.chevron_right),
        onPressed: () {
          if (MediaQuery.disableAnimationsOf(context)) {
            _pages.jumpToPage(target);
          } else {
            _pages.animateToPage(target, duration: Motion.standard, curve: Motion.move);
          }
        },
      ),
    );
  }

  Widget _carousel(BuildContext context, Size frame) {
    final p = context.palette;
    final count = widget.files.length;
    final scroll = ScrollConfiguration.of(context);
    return Column(
      key: const ValueKey('expanded-album'),
      children: [
        Expanded(
          child: TapRegion(
            onTapOutside: _outside,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: ColoredBox(
                color: p.botBubble,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ScrollConfiguration(
                      behavior: scroll.copyWith(dragDevices: {...scroll.dragDevices, PointerDeviceKind.mouse}, scrollbars: false),
                      child: PageView.builder(
                        key: const ValueKey('album-pages'),
                        controller: _pages,
                        itemCount: count,
                        onPageChanged: _select,
                        itemBuilder: (_, i) => Builder(builder: (context) => _page(context, i, frame)),
                      ),
                    ),
                    if (Theme.of(context).platform == TargetPlatform.macOS) ...[_arrow(-1), _arrow(1)],
                  ],
                ),
              ),
            ),
          ),
        ),
        // A screen reader does not tap beside things.
        Semantics(
          container: true,
          button: true,
          label: '사진 묶음 접기',
          value: '$count장 중 ${_index + 1}번째',
          onTap: toggle,
          excludeSemantics: true,
          child: SizedBox(
            height: _rail,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: Text('${_index + 1}/$count', style: Theme.of(context).textTheme.labelMedium),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 64),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < count; i++)
                          AnimatedContainer(
                            duration: Motion.of(context, Motion.quick),
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            height: 6,
                            width: i == _index ? 16 : 6,
                            decoration: ShapeDecoration(
                              color: i == _index ? p.text : p.textMuted.withValues(alpha: .34),
                              shape: const StadiumBorder(),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _cover(Widget deck) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 24, 10, 9),
    child: Semantics(
      button: true,
      label: '사진 ${widget.files.length}장 펼치기',
      excludeSemantics: true,
      onTap: toggle,
      child: GestureDetector(
        onTap: toggle,
        child: SizedBox(key: widget.photoAnchor, child: deck),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      // Only geometry and opacity vary during the spread. Keep the image
      // providers and page subtree stable until selection or constraints change.
      final deck = widget._deck(context);
      final compact = math.min(width, 276.0);
      final cap = math.min(520.0, MediaQuery.heightOf(context) * .48);
      final height = math.min(width / _ratio, cap);
      late final carousel = _carousel(context, Size(width, height));
      return TweenAnimationBuilder<double>(
        tween: Tween(end: height),
        duration: Motion.of(context, Motion.standard),
        curve: Motion.move,
        builder: (context, h, _) => AnimatedBuilder(
          animation: _spread,
          builder: (context, _) {
            _open = h;
            if (_spread.isDismissed) return SizedBox(width: compact, height: 217, child: _cover(deck));
            final t = Motion.move.transform(_spread.value);
            return SizedBox(
              width: compact + (width - compact) * t,
              height: _heightAt(_spread.value),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  IgnorePointer(
                    ignoring: t < 1,
                    child: Opacity(opacity: const Interval(.35, .94).transform(t), child: carousel),
                  ),
                  if (t < 1)
                    IgnorePointer(
                      child: Opacity(
                        opacity: 1 - const Interval(.38, .94).transform(t),
                        child: Padding(padding: EdgeInsets.fromLTRB(8 * (1 - t), 24 * (1 - t), 10 * (1 - t), 9 + (_rail - 9) * t), child: deck),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      );
    },
  );
}

class _Gallery extends StatefulWidget {
  const _Gallery({required this.initial, required this.album, required this.origin, required this.intrinsic, required this.shown, required this.animation});
  final int initial;
  final ImageAlbum album;
  final AttachmentOrigin origin;
  final Size? intrinsic;
  final ImageProvider? shown;
  final Animation<double> animation;

  @override
  State<_Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<_Gallery> {
  late final _pages = PageController(initialPage: widget.initial);
  final _viewport = GlobalKey();

  Rect _destination(BuildContext context) {
    final box = _viewport.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return Offset.zero & MediaQuery.sizeOf(context);
    final bounds = box.localToGlobal(Offset.zero) & box.size;
    final size = widget.intrinsic;
    if (size == null) return bounds;
    final fit = applyBoxFit(BoxFit.contain, size, bounds.size);
    return Alignment.center.inscribe(fit.destination, bounds);
  }

  late int _index = widget.initial;
  bool _zoomed = false, _busy = false, _dragging = false;
  double _down = 0;
  List<Json> get files => widget.album.files;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _step(int delta) {
    final target = _index + delta;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(target);
    } else {
      _pages.animateToPage(target, duration: Motion.standard, curve: Motion.enter);
    }
  }

  Future<void> _sendFile(BuildContext context, bool share) async {
    setState(() => _busy = true);
    try {
      await _export(context, files[_index], widget.album.server, share ? _Action.share : _Action.save);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _arrow(int delta) {
    final enabled = _index + delta >= 0 && _index + delta < files.length;
    return Align(
      alignment: delta < 0 ? Alignment.centerLeft : Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: IconButton.filled(
          tooltip: delta < 0 ? '이전 사진' : '다음 사진',
          style: IconButton.styleFrom(
            backgroundColor: Colors.white12,
            foregroundColor: Colors.white,
            disabledForegroundColor: Colors.white24,
          ),
          icon: Icon(delta < 0 ? Icons.chevron_left : Icons.chevron_right, size: 30),
          onPressed: enabled ? () => _step(delta) : null,
        ),
      ),
    );
  }

  void _resetDrag() => setState(() {
    _down = 0;
    _dragging = false;
  });

  Widget _viewer(BuildContext context) {
    final wide = WindowLayout.of(MediaQuery.sizeOf(context)).sidebar;
    final caption = (widget.album.labels ?? fileLabels(files))[_index];
    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: Column(
          children: [
            MacOverlayHeader(
              leading: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CloseButton(color: Colors.white),
                  if (!isMac && !widget.album.owner) const SizedBox(width: 48),
                ],
              ),
              middle: Text(
                '${_index + 1} / ${files.length}',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
              ),
              trailing: [
                if (!widget.album.owner)
                  IconButton(
                    tooltip: '저장',
                    color: Colors.white,
                    icon: const Icon(Icons.download_outlined),
                    onPressed: _busy ? null : () => _sendFile(context, false),
                  ),
                IconButton(
                  tooltip: '공유',
                  color: Colors.white,
                  icon: const Icon(Icons.ios_share),
                  onPressed: _busy ? null : () => _sendFile(context, true),
                ),
              ],
            ),
            SizedBox(height: 2, child: _busy ? const LinearProgressIndicator() : null),
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  GestureDetector(
                    onVerticalDragUpdate: _zoomed
                        ? null
                        : (d) => setState(() {
                            _dragging = true;
                            _down = math.max(0, _down + d.delta.dy);
                          }),
                    onVerticalDragEnd: _zoomed
                        ? null
                        : (d) {
                            if (_down > math.min(110, MediaQuery.heightOf(context) * .18) ||
                                (_down > 10 && d.velocity.pixelsPerSecond.dy > 750)) {
                              Navigator.pop(context);
                            } else {
                              _resetDrag();
                            }
                          },
                    onVerticalDragCancel: _zoomed ? null : _resetDrag,
                    child: AnimatedContainer(
                      duration: _dragging ? Duration.zero : Motion.of(context, Motion.quick),
                      transform: Matrix4.translationValues(0, _down, 0),
                      child: PageView.builder(
                        key: _viewport,
                        controller: _pages,
                        physics: _zoomed ? const NeverScrollableScrollPhysics() : const PageScrollPhysics(),
                        itemCount: files.length,
                        onPageChanged: (i) => setState(() {
                          _index = i;
                          _zoomed = false;
                        }),
                        itemBuilder: (_, i) => _ZoomPage(
                          key: ValueKey(i),
                          thumbnail: i == widget.initial ? widget.shown : null,
                          file: files[i],
                          server: widget.album.server,
                          active: _index == i,
                          onZoom: (zoomed) {
                            if (_index == i && zoomed != _zoomed) setState(() => _zoomed = zoomed);
                          },
                        ),
                      ),
                    ),
                  ),
                  if (wide) ...[_arrow(-1), _arrow(1)],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
              child: Text(
                caption,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white70, fontSize: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.animation,
    child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: ScaffoldMessenger(child: Builder(builder: _viewer)),
    ),
    builder: (context, viewer) {
      final t = Curves.easeInOutCubic.transform(widget.animation.value);
      // A different or zoomed page can return as a live surface, including
      // a partially dragged image, without switching back to the first photo.
      if (widget.animation.status == AnimationStatus.reverse && (_index != widget.initial || _zoomed || _down != 0)) {
        return AttachmentMotion(origin: widget.origin, animation: widget.animation, child: viewer!);
      }
      final fan = _index == widget.initial && _down == 0 && !_zoomed && t < 1;
      final fade = fan ? const Interval(.93, 1).transform(t) : t;
      return Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: Colors.black.withValues(alpha: (t * 1.8).clamp(0, 1) * (1 - (_down / 400).clamp(0, .58)))),
          if (fan)
            Positioned.fromRect(
              rect: Rect.lerp(widget.origin.current, _destination(context), t)!,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14 * (1 - t)),
                child: Image(
                  image: widget.shown ?? _image(files[_index], widget.album.server, 584),
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          IgnorePointer(
            ignoring: t < 1,
            child: Opacity(opacity: fade, child: viewer),
          ),
        ],
      );
    },
  );
}

class _ZoomPage extends StatefulWidget {
  const _ZoomPage({
    super.key,
    required this.file,
    required this.thumbnail,
    required this.server,
    required this.active,
    required this.onZoom,
  });
  final Json file;
  final String server;
  final ImageProvider? thumbnail;
  final bool active;
  final ValueChanged<bool> onZoom;
  @override
  State<_ZoomPage> createState() => _ZoomPageState();
}

class _ZoomPageState extends State<_ZoomPage> with SingleTickerProviderStateMixin {
  final _matrix = TransformationController();
  late final AnimationController _clock = AnimationController(vsync: this, duration: Motion.standard)
    ..addListener(() => _matrix.value = _tween.transform(Motion.enter.transform(_clock.value)));
  late Matrix4Tween _tween;
  Offset _tap = Offset.zero;

  @override
  void initState() {
    super.initState();
    _matrix.addListener(() => widget.onZoom(_matrix.value.getMaxScaleOnAxis() > 1.001));
  }

  @override
  void didUpdateWidget(_ZoomPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active && !widget.active) {
      _clock.stop();
      _matrix.value = Matrix4.identity();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    _matrix.dispose();
    super.dispose();
  }

  void _toggle() {
    final target = _matrix.value.getMaxScaleOnAxis() > 1.001
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translateByDouble(-2 * _tap.dx, -2 * _tap.dy, 0, 1)
            ..scaleByDouble(3, 3, 1, 1));
    if (MediaQuery.disableAnimationsOf(context)) {
      _matrix.value = target;
    } else {
      _tween = Matrix4Tween(begin: _matrix.value, end: target);
      _clock.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onDoubleTapDown: (d) => _tap = d.localPosition,
    onDoubleTap: _toggle,
    child: ZoomPhoto(
      _original(widget.file, widget.server),
      thumbnail: widget.thumbnail ?? _image(widget.file, widget.server, 584),
      controller: _matrix,
      onStart: _clock.stop,
      maxScale: 6,
      active: widget.active,
      error: const Center(
        child: Text('사진을 열 수 없어요.', style: TextStyle(color: Colors.white70)),
      ),
    ),
  );
}
