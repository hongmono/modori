import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderEditable;
import 'package:flutter/services.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/navigation/presentation/sidebar.dart';

/// Modal drawers cover the conversation for read receipts even when part of
/// its preview is visible. A docked sidebar leaves the conversation usable.
class DrawerCover extends InheritedWidget {
  const DrawerCover({super.key, required this.active, required super.child});
  final bool active;
  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<DrawerCover>()?.active ?? false;
  @override
  bool updateShouldNotify(DrawerCover oldWidget) => active != oldWidget.active;
}

/// Top-level pages above the shell can opt into drawer navigation.
/// Settings and its detail pages keep horizontal gestures local.
class DrawerDestination extends StatelessWidget {
  const DrawerDestination({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (isMac) return child;
    return RevealDrawer(modal: true, docked: false, width: 0, toggleDock: () {}, onPicked: () => Navigator.pop(context), child: child);
  }
}

class RevealDrawer extends StatefulWidget {
  const RevealDrawer({
    super.key,
    this.swipeEnabled = true,
    this.onPicked,
    required this.modal,
    required this.docked,
    required this.width,
    required this.toggleDock,
    required this.child,
  });
  final bool modal, docked, swipeEnabled;
  final VoidCallback? onPicked;
  final double width;
  final VoidCallback toggleDock;
  final Widget child;

  @override
  State<RevealDrawer> createState() => RevealDrawerState();
}

class RevealDrawerState extends State<RevealDrawer> with SingleTickerProviderStateMixin {
  late final _progress = AnimationController(vsync: this, value: !widget.modal && widget.docked ? 1 : 0);
  final _workspace = FocusNode(skipTraversal: true);
  bool _active = false;
  bool get covering => widget.modal && _active;
  bool _dragging = false;
  bool _startedOpen = false;
  double _width = 0;

  @override
  void didUpdateWidget(RevealDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.modal != widget.modal) {
      _active = _dragging = false;
      _progress.value = !widget.modal && widget.docked ? 1 : 0;
    } else if (!widget.modal && widget.docked != oldWidget.docked) {
      _settle(widget.docked);
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    _workspace.dispose();
    super.dispose();
  }

  void toggle() {
    if (covering) {
      closeDrawer();
    } else {
      open();
    }
  }

  void open() {
    if (!widget.modal) return widget.toggleDock();
    _workspace.requestFocus();
    setState(() => _active = true);
    _settle(true);
  }

  void closeDrawer() {
    if (!mounted || !covering) return;
    _settle(false);
  }

  void _settle(bool show) {
    final end = show ? 1.0 : 0.0;
    final duration = Motion.of(context, Motion.page) * (end - _progress.value).abs();
    _progress.animateTo(end, duration: duration, curve: Motion.move).then((_) {
      if (mounted && !show && covering && !_dragging) setState(() => _active = false);
    });
  }

  void _start(DragStartDetails details) {
    _startedOpen = widget.modal ? covering : widget.docked;
    _progress.stop();
    if (widget.modal) _workspace.requestFocus();
    setState(() {
      _dragging = true;
      _active = widget.modal;
    });
  }

  void _drag(DragUpdateDetails details) {
    if (_dragging) _progress.value += details.delta.dx / _width;
  }

  void _end([DragEndDetails? details]) {
    if (!_dragging) return;
    final speed = details?.velocity.pixelsPerSecond.dx ?? 0;
    final show = details == null
        ? _startedOpen
        : speed.abs() > 420
        ? speed > 0
        : _progress.value >= .5;
    if (!isMac && show != _startedOpen) HapticFeedback.selectionClick();
    setState(() => _dragging = false);
    if (!widget.modal && show != widget.docked) {
      widget.toggleDock();
    } else {
      _settle(show);
    }
  }

  Widget _withGestures(BuildContext context, Widget child) {
    if (isMac) return child;
    final insets = MediaQuery.systemGestureInsetsOf(context);
    final screen = MediaQuery.sizeOf(context);
    final open = widget.modal ? covering : widget.docked;
    bool allowed(Offset position) =>
        position.dx >= insets.left &&
        position.dx < screen.width - insets.right &&
        position.dy < screen.height - insets.bottom &&
        (widget.swipeEnabled || covering || (open && position.dx < _width));
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      gestures: {
        _DrawerSwipe: GestureRecognizerFactoryWithHandlers<_DrawerSwipe>(_DrawerSwipe.new, (drag) {
          drag
            ..gestureSettings = MediaQuery.gestureSettingsOf(context)
            ..allowed = allowed
            ..track = _track
            ..open = open
            ..onStart = _start
            ..onUpdate = _drag
            ..onEnd = _end
            ..onCancel = _end;
        }),
      },
      child: Listener(
        onPointerMove: (e) {
          if (_pointer != e.pointer) return;
          _velocity?.addPosition(e.timeStamp, e.position);
          if (_handoff) {
            _progress.value += e.delta.dx / _width;
          } else if (_webEdge) {
            _takeDrag(e.position);
          }
        },
        onPointerUp: (e) => _finishScroll(e.pointer, false),
        onPointerCancel: (e) => _finishScroll(e.pointer, true),
        child: NotificationListener<ScrollNotification>(onNotification: _scroll, child: child),
      ),
    );
  }

  // The inner scrollable wins the gesture arena. Accept its unused drag only
  // when it started at the outward boundary, never as a page lands there.
  int? _pointer;
  Offset _origin = Offset.zero;
  VelocityTracker? _velocity;
  bool _handoff = false, _webEdge = false;

  void _track(PointerDownEvent e) {
    if (_pointer != null) {
      _finishScroll(_pointer!, true);
      return;
    }
    _pointer = e.pointer;
    _origin = e.position;
    _velocity = VelocityTracker.withKind(e.kind)..addPosition(e.timeStamp, e.position);
  }

  // An Android WebView owns its gesture. A boundary hint can only allow
  // an actual finger drag that started in that view, never initiate one.
  void webBoundary(int pointer, {required bool left, required bool right}) {
    if (pointer == _pointer && !_dragging) _webEdge = (widget.modal ? covering : widget.docked) ? right : left;
  }

  void _finishScroll(int pointer, bool cancel) {
    if (_pointer != pointer) return;
    if (_handoff) _end(cancel ? null : DragEndDetails(velocity: _velocity!.getVelocity()));
    _pointer = null;
    _handoff = _webEdge = false;
    _velocity = null;
  }

  bool _scroll(ScrollNotification n) {
    if (_pointer == null || _dragging || _handoff) return false;
    if (n is ScrollUpdateNotification && n.dragDetails != null && n.scrollDelta != 0) {
      _finishScroll(_pointer!, true);
    } else if (n is OverscrollNotification && n.dragDetails != null && n.metrics.axis == Axis.horizontal) {
      return _takeDrag(n.dragDetails!.globalPosition);
    }
    return false;
  }

  bool _takeDrag(Offset position) {
    final delta = position - _origin;
    if (delta.distance <= computeHitSlop(PointerDeviceKind.touch, MediaQuery.gestureSettingsOf(context))) return false;
    if (!_outward(delta.dx, delta.dy, widget.modal ? covering : widget.docked)) {
      _finishScroll(_pointer!, true);
      return false;
    }
    _handoff = true;
    _start(DragStartDetails(globalPosition: _origin));
    _progress.value += delta.dx / _width;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final modal = widget.modal;
    final covered = covering;
    final palette = context.palette;
    final menu = modal
        ? Drawer(
            elevation: 0,
            shape: const RoundedRectangleBorder(),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Sidebar(onPicked: widget.onPicked ?? closeDrawer, onDismiss: closeDrawer),
              ),
            ),
          )
        : SafeArea(
            top: false,
            child: Row(
              children: [
                const Expanded(child: Sidebar()),
                if (!isMac) VerticalDivider(width: 1, color: palette.line),
              ],
            ),
          );
    final drawer = RepaintBoundary(child: menu);
    final panel = isMac
        ? GestureDetector(
            onHorizontalDragStart: _start,
            onHorizontalDragUpdate: _drag,
            onHorizontalDragEnd: _end,
            onHorizontalDragCancel: _end,
            child: drawer,
          )
        : drawer;
    final body = PopScope(
      canPop: !covered,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && covered) closeDrawer();
      },
      child: LayoutBuilder(
        builder: (context, bounds) {
          _width = isMac && modal
              ? math.min(widget.width + 12, bounds.maxWidth * .56)
              : modal ? math.min(340, bounds.maxWidth * .76) : widget.width + 1;
          return ColoredBox(
            color: isMac ? palette.sidebar.withValues(alpha: Theme.of(context).brightness == Brightness.dark ? .90 : .76) : palette.sidebar,
            child: AnimatedBuilder(
              animation: _progress,
              child: DrawerCover(
                active: covered,
                child: ExcludeSemantics(
                  excluding: covered,
                  child: IgnorePointer(
                    ignoring: covered,
                    child: Focus(
                      focusNode: _workspace,
                      child: RepaintBoundary(child: widget.child),
                    ),
                  ),
                ),
              ),
              builder: (context, child) {
                final t = _progress.value;
                final dx = t * _width;
                // A narrow Mac window has a modal sidebar. Fit its inert
                // conversation preview beside it instead of pushing the right
                // edge out of the window. Keep at least 360pt for layout.
                final macInset = isMac ? 5 * (1 - t) : 0.0;
                final preview = isMac && modal;
                final available = bounds.maxWidth - macInset - 5 - dx;
                final extra = preview ? math.max(0.0, 360 - available) : 0.0;
                final zoom = isMac
                    ? 0.0
                    : modal
                    ? t
                    : 4 * t * (1 - t);
                final radius = isMac ? 14.0 : 26 * zoom;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: _width,
                      child: ExcludeFocus(
                        excluding: isMac && t == 0,
                        child: ExcludeSemantics(
                          excluding: t == 0,
                          child: t > 0 ? panel : const SizedBox.shrink(),
                        ),
                      ),
                    ),
                    Positioned(
                      left: (modal && !isMac ? 0 : dx - extra) + macInset,
                      top: isMac ? 5 : 0,
                      bottom: isMac ? 5 : 0,
                      right: isMac ? 5 : null,
                      width: isMac ? null : bounds.maxWidth - (modal ? 0 : dx),
                      child: Transform.translate(
                        offset: Offset(modal && !isMac ? dx : extra, 0),
                        child: Transform.rotate(
                          angle: modal && !isMac ? -.055 * t : 0,
                          alignment: Alignment.centerLeft,
                          child: Transform.scale(
                            alignment: Alignment.centerLeft,
                            scale: extra > 0 ? available / 360 : 1 - zoom * (modal ? .16 : .055),
                            child: PhysicalModel(
                              key: const ValueKey('drawer-surface'),
                              color: palette.background,
                              elevation: isMac ? 3 : zoom * 14,
                              shadowColor: Colors.black54,
                              borderRadius: BorderRadius.circular(radius),
                              clipBehavior: radius > 0 ? Clip.antiAlias : Clip.none,
                              child: Material(type: MaterialType.transparency, child: child),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (covered || isMac)
                      Positioned(
                        left: covered ? dx : 0,
                        top: 0,
                        bottom: 0,
                        width: covered
                            ? bounds.maxWidth - dx
                            : !modal && widget.docked
                            ? 0
                            : 22,
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          excludeFromSemantics: true,
                          onTap: covered ? closeDrawer : null,
                          onHorizontalDragStart: isMac ? _start : null,
                          onHorizontalDragUpdate: isMac ? _drag : null,
                          onHorizontalDragEnd: isMac ? _end : null,
                          onHorizontalDragCancel: isMac ? _end : null,
                        ),
                      ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
    return _withGestures(context, body);
  }
}

bool _outward(double dx, double dy, bool open) => dx.abs() >= dy.abs() * 1.6 && (open ? dx < 0 : dx > 0);

// Descendant scrollables get first refusal. Editing and system edges stay native.
class _DrawerSwipe extends HorizontalDragGestureRecognizer {
  _DrawerSwipe() : super(supportedDevices: {PointerDeviceKind.touch}) {
    onlyAcceptDragOnThreshold = true;
    dragStartBehavior = DragStartBehavior.down;
  }

  late bool Function(Offset) allowed;
  late void Function(PointerDownEvent) track;
  bool open = false;
  Offset _origin = Offset.zero;
  double _vertical = 0;
  bool _rejected = false;

  @override
  bool isPointerAllowed(PointerEvent event) {
    if (!super.isPointerAllowed(event) || !allowed(event.position)) return false;
    final hit = HitTestResult();
    GestureBinding.instance.hitTestInView(hit, event.position, event.viewId);
    for (final entry in hit.path) {
      final target = entry.target;
      if (target is RenderEditable) return false;
    }
    return true;
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    track(event);
    _origin = event.position;
    _vertical = 0;
    _rejected = false;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) _vertical = (event.position.dy - _origin.dy).abs();
    super.handleEvent(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(PointerDeviceKind kind, double? slop) {
    if (_rejected) return false;
    final dx = globalDistanceMoved;
    if (math.max(dx.abs(), _vertical) <= computeHitSlop(kind, gestureSettings)) return false;
    _rejected = !_outward(dx, _vertical, open);
    return !_rejected;
  }
}
