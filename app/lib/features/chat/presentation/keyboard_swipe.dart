import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Closes the software keyboard when a finger swipes down over [child].
///
/// It only listens to pointers, so the scrollables and the text field under
/// it keep every drag. A swipe must travel [distance] down, mostly vertically
/// and before a long press would start text selection. It counts when the
/// finger lifts, so dragging back up keeps the keyboard.
class KeyboardSwipeDismiss extends StatefulWidget {
  const KeyboardSwipeDismiss({super.key, required this.child, this.armed});
  final Widget child;

  /// Asked when the finger lands. False leaves that swipe alone.
  final bool Function()? armed;

  static const distance = 56.0;

  @override
  State<KeyboardSwipeDismiss> createState() => _KeyboardSwipeDismissState();
}

class _KeyboardSwipeDismissState extends State<KeyboardSwipeDismiss> {
  final _touching = <int>{};
  int? _pointer;
  bool _swiped = false;
  Offset _start = Offset.zero;
  Duration _landed = Duration.zero;

  static bool get _phone => defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

  void _down(PointerDownEvent event) {
    // A second finger is a pinch or a zoom, not a swipe.
    if ((_touching..add(event.pointer)).length > 1) {
      _pointer = null;
      return;
    }
    final touch = event.kind == PointerDeviceKind.touch || event.kind == PointerDeviceKind.stylus;
    final keyboard = View.of(context).viewInsets.bottom > 0;
    _pointer = touch && keyboard && (widget.armed?.call() ?? true) ? event.pointer : null;
    _swiped = false;
    _start = event.position;
    _landed = event.timeStamp;
  }

  bool _downward(Offset travel) => travel.dy >= KeyboardSwipeDismiss.distance && travel.dx.abs() <= travel.dy * .5;

  void _move(PointerMoveEvent event) {
    if (event.pointer != _pointer || _swiped) return;
    final travel = event.position - _start;
    if (travel.dy < KeyboardSwipeDismiss.distance) return;
    // Slow drags belong to text selection and reading.
    _swiped = _downward(travel) && event.timeStamp - _landed <= kLongPressTimeout;
    if (!_swiped) _pointer = null;
  }

  void _up(PointerEvent event) {
    _touching.remove(event.pointer);
    if (event.pointer != _pointer) return;
    _pointer = null;
    if (event is PointerUpEvent && _swiped && _downward(event.position - _start)) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_phone) return widget.child;
    return Listener(onPointerDown: _down, onPointerMove: _move, onPointerUp: _up, onPointerCancel: _up, child: widget.child);
  }
}
