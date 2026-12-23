import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What the phone answers with a vibration. Each can be turned off by itself.
enum Touch { tap, send, hold, menu, sort, timer }

enum Impact { selection, light, medium, heavy }

/// Every vibration of the app goes through here, so that the settings hold for all of them.
abstract final class Haptics {
  static const _native = MethodChannel('modori/haptics');

  /// How far from the usual: -1 weaker, 1 stronger.
  static int strength = 0;
  static Set<Touch> off = const {};

  static void play(Touch touch, Impact impact) {
    if (off.contains(touch)) return;
    if (strength != 0 && defaultTargetPlatform == TargetPlatform.android) {
      // Flutter's impacts are kinds of keys on Android, and most phones play them all alike.
      unawaited(
        _native.invokeMethod<void>('play', {'strong': strength > 0}).catchError((Object _) => _play(impact)),
      );
      return;
    }
    unawaited(_play(Impact.values[(impact.index + strength).clamp(0, Impact.values.length - 1)]));
  }

  static Future<void> _play(Impact impact) => switch (impact) {
    Impact.selection => HapticFeedback.selectionClick(),
    Impact.light => HapticFeedback.lightImpact(),
    Impact.medium => HapticFeedback.mediumImpact(),
    Impact.heavy => HapticFeedback.heavyImpact(),
  };
}
