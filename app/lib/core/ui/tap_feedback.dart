import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:modori/core/ui/haptics.dart';

/// Observe without entering the gesture arena. A drag that returns to its start
/// is still a drag, so discard the pointer as soon as it exceeds touch slop.
void afterTap(PointerDownEvent down, VoidCallback callback) {
  final router = GestureBinding.instance.pointerRouter;
  final slop = computeHitSlop(down.kind, null);
  late Timer hold;
  void track(PointerEvent event) {
    final cancel =
        event is PointerCancelEvent || (event.position - down.position).distance > slop || event.timeStamp - down.timeStamp >= kLongPressTimeout;
    if (!cancel && event is! PointerUpEvent) return;
    hold.cancel();
    router.removeRoute(down.pointer, track);
    if (!cancel) callback();
  }

  hold = Timer(kLongPressTimeout, () => router.removeRoute(down.pointer, track));
  router.addRoute(down.pointer, track);
}

enum TapImpact { confirm, handled }

/// Covers the navigator and its overlays, including Material menus, chips and
/// custom gesture buttons. Only one vibration per tap, even for nested controls.
class TapFeedback extends StatelessWidget {
  const TapFeedback({super.key, required this.child});
  final Widget child;

  void _down(PointerDownEvent event) {
    final hit = HitTestResult();
    GestureBinding.instance.hitTestInView(hit, event.position, event.viewId);
    var tappable = false;
    var confirm = false;
    for (final entry in hit.path) {
      final target = entry.target;
      if (target is RenderEditable) return;
      if (target is RenderMetaData) {
        if (target.metaData == TapImpact.handled) return;
        if (target.metaData == TapImpact.confirm) confirm = true;
      }
      if (target is RenderSemanticsGestureHandler && target.onTap != null) tappable = true;
      if (target is RenderSemanticsAnnotations) {
        final semantics = target.properties;
        if (semantics.textField == true) return;
        if (semantics.onTap != null && semantics.enabled != false) tappable = true;
      }
    }
    if (tappable) afterTap(event, () => Haptics.play(Touch.tap, confirm ? Impact.medium : Impact.light));
  }

  @override
  Widget build(BuildContext context) => Listener(onPointerDown: _down, child: child);
}
