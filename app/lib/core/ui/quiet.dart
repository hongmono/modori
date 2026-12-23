import 'dart:async';

import 'package:flutter/foundation.dart';

/// Whether the owner has left the Mac's window alone for a while.
///
/// Something that never stops moving keeps three pictures of the whole window
/// and the buffers behind them in memory, and a window can stay open all day.
/// So what moves only to look alive stops here until something happens again.
/// A phone's screen goes dark by itself.
abstract final class Quiet {
  static const after = Duration(seconds: 10);
  static final ValueNotifier<bool> _value = ValueNotifier(false);
  static ValueListenable<bool> get value => _value;

  static Timer? _timer;
  static bool _again = false;

  /// Something happened: a key, the pointer, a message, another mood.
  static void wake() {
    if (defaultTargetPlatform != TargetPlatform.macOS) return;
    _value.value = false;
    _again = true;
    _timer ??= Timer.periodic(after ~/ 5, _tick);
  }

  // The pointer tells of every move, so it only leaves a mark for the next look.
  static int _still = 0;
  static void _tick(Timer timer) {
    _still = _again ? 0 : _still + 1;
    _again = false;
    if (_still < 5) return;
    stop();
    _value.value = true;
  }

  static void stop() {
    _timer?.cancel();
    _timer = null;
    _still = 0;
    _value.value = false;
  }
}
