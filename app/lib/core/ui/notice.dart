import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';

/// Says what happened in a capsule that floats like the composer.
void showNotice(BuildContext context, String text) => Notices.maybeOf(context)?.show(text);

/// The notices of one window. Take it before waiting for something when the
/// widget that asked may be gone by the time there is something to say.
///
/// They live in the root overlay, above every route: a notice from a sheet is
/// not hidden behind it.
class Notices {
  Notices._(this._overlay);
  static final _all = Expando<Notices>();
  final OverlayState _overlay;
  final _waiting = Queue<String>();
  bool _busy = false;

  static Notices? maybeOf(BuildContext context) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    return overlay == null ? null : _all[overlay] ??= Notices._(overlay);
  }

  static Notices of(BuildContext context) => maybeOf(context)!;

  void show(String text) {
    if (!_overlay.mounted) return;
    _waiting.add(text);
    if (!_busy) _next();
  }

  void _next() {
    _busy = _waiting.isNotEmpty && _overlay.mounted;
    if (!_busy) return;
    final text = _waiting.removeFirst();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _Notice(
        text,
        onDone: () {
          entry
            ..remove()
            ..dispose();
          _next();
        },
      ),
    );
    _overlay.insert(entry);
  }
}

/// Marks an input at the bottom of a page. Notices stay above it, also while it
/// grows or moves with the keyboard.
class NoticeAnchor extends StatefulWidget {
  const NoticeAnchor({super.key, this.covered = false, required this.child});

  /// Whether something else, like an open drawer, lies over the page.
  final bool covered;
  final Widget child;

  @override
  State<NoticeAnchor> createState() => _NoticeAnchorState();
}

class _Anchors extends ChangeNotifier {
  final _active = <_NoticeAnchorState>[];
  _NoticeAnchorState? get current => _active.lastOrNull;

  void set(_NoticeAnchorState anchor, bool active) {
    if (_active.contains(anchor) == active) return;
    active ? _active.add(anchor) : _active.remove(anchor);
    // Called while building.
    if (hasListeners) WidgetsBinding.instance.addPostFrameCallback((_) => notifyListeners());
  }
}

final _anchors = _Anchors();

class _NoticeAnchorState extends State<NoticeAnchor> {
  final link = LayerLink();

  @override
  void dispose() {
    _anchors.set(this, false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // A Mac dialog leaves the input in sight. A page over it stops its tickers.
    final seen = ModalRoute.isCurrentOf(context) != false || isMac && TickerMode.valuesOf(context).enabled;
    _anchors.set(this, !widget.covered && seen);
    return CompositedTransformTarget(link: link, child: widget.child);
  }
}

class _Notice extends StatefulWidget {
  const _Notice(this.text, {required this.onDone});
  final String text;
  final VoidCallback onDone;

  @override
  State<_Notice> createState() => _NoticeState();
}

class _NoticeState extends State<_Notice> with SingleTickerProviderStateMixin {
  static const _stay = Duration(seconds: 4);
  late final _c = AnimationController(vsync: this, duration: Motion.paced(Motion.standard), reverseDuration: Motion.paced(Motion.quick))
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed) _timer = Timer(_stay, _leave);
      if (status == AnimationStatus.dismissed) widget.onDone();
    });
  late final _opacity = CurvedAnimation(parent: _c, curve: Motion.enter, reverseCurve: Curves.linear);
  Timer? _timer;
  _NoticeAnchorState? _anchor = _anchors.current;

  bool get _still => Motion.still(context);

  void _leave() => _still ? widget.onDone() : _c.reverse();

  // An input that is merely covered by a sheet opened later is still the place to stay.
  void _moved() {
    final next = _anchors.current ?? (_anchor?.mounted == true ? _anchor : null);
    if (next != _anchor && mounted) setState(() => _anchor = next);
  }

  @override
  void initState() {
    super.initState();
    _anchors.addListener(_moved);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.status != AnimationStatus.dismissed) return;
    _still ? _c.value = 1 : _c.forward();
  }

  @override
  void dispose() {
    _anchors.removeListener(_moved);
    _timer?.cancel();
    _opacity.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final media = MediaQuery.of(context);
    // Opaque on every platform, unlike the composer: there may be text right behind it.
    final capsule = Semantics(
      container: true,
      liveRegion: true,
      onDismiss: widget.onDone,
      child: Dismissible(
        key: const ValueKey('notice'),
        direction: DismissDirection.down,
        resizeDuration: null,
        onDismissed: (_) => widget.onDone(),
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, child) => Transform.translate(
            offset: Offset(0, _c.status == AnimationStatus.forward ? 8 * (1 - _opacity.value) : 0),
            child: child,
          ),
          child: FadeTransition(
            opacity: _opacity,
            child: DecoratedBox(
              decoration: FloatDecoration(
                color: p.circle,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(isMac ? 18 : 24)),
                shadows: p.floatShadow,
              ),
              child: Material(
                type: MaterialType.transparency,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: isMac ? 16 : 20, vertical: isMac ? 8.5 : 13),
                  child: Text(widget.text, style: Theme.of(context).textTheme.bodyMedium),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Widget limit(double width) => ConstrainedBox(
      constraints: BoxConstraints(maxWidth: math.min(480, math.max(0, math.min(width, media.size.width) - 32))),
      child: capsule,
    );
    final link = _anchor?.link;
    final size = link?.leaderSize;
    if (link == null || size == null) {
      return Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.only(bottom: math.max(media.viewInsets.bottom, media.viewPadding.bottom) + 16),
          child: limit(media.size.width),
        ),
      );
    }
    return Stack(
      children: [
        Positioned(
          left: 0,
          top: 0,
          child: CompositedTransformFollower(
            link: link,
            showWhenUnlinked: false,
            targetAnchor: Alignment.topCenter,
            followerAnchor: Alignment.bottomCenter,
            offset: const Offset(0, -8),
            child: limit(size.width),
          ),
        ),
      ],
    );
  }
}
