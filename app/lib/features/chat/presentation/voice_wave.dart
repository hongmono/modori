import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/core/ui/motion.dart';

/// How loud the microphone was, the newest last: 0 for a quiet room, 1 for a loud voice.
class SoundLevels extends ChangeNotifier {
  static const length = 120;

  /// One level is a twentieth of a second of 16-bit samples at 16 kHz.
  static const _bytes = 16000 ~/ 20 * 2;
  static const _quiet = -50.0, _loud = -10.0;

  var _recent = Float64List(length);
  Float64List get recent => _recent;

  void add(Uint8List pcm) {
    final next = [..._recent, for (var at = 0; at + 1 < pcm.length; at += _bytes) _level(pcm, at)];
    _recent = Float64List.fromList(next.sublist(next.length - length));
    notifyListeners();
  }

  void clear() {
    _recent = Float64List(length);
    notifyListeners();
  }

  static double _level(Uint8List pcm, int from) {
    final data = ByteData.sublistView(pcm);
    final end = math.min(from + _bytes, pcm.length - 1);
    var sum = 0.0, count = 0;
    for (var at = from; at < end; at += 2, count++) {
      final sample = data.getInt16(at, Endian.little) / 32768;
      sum += sample * sample;
    }
    if (sum == 0) return 0;
    final decibels = 10 * math.log(sum / count) / math.ln10;
    // The power keeps the syllables of a near voice apart.
    return math.pow(((decibels - _quiet) / (_loud - _quiet)).clamp(0.0, 1.0), 1.6).toDouble();
  }
}

/// Bars that rise with the sound and hand it on to the left. In silence they are a still row
/// of dots. Without motion the row stands still and fills up as far as the sound is loud.
class VoiceWave extends StatefulWidget {
  const VoiceWave({super.key, required this.levels, this.color});
  final SoundLevels levels;

  /// Of the sound. By default the ink of text.
  final Color? color;

  @override
  State<VoiceWave> createState() => _VoiceWaveState();
}

class _VoiceWaveState extends State<VoiceWave> with SingleTickerProviderStateMixin {
  late final _rise = AnimationController(vsync: this, value: 1)..addListener(_draw);
  late Float64List _from = widget.levels.recent, _to = _from;
  late final _shown = ValueNotifier<Float64List>(_to);

  @override
  void initState() {
    super.initState();
    widget.levels.addListener(_heard);
  }

  void _heard() {
    _from = _shown.value;
    _to = widget.levels.recent;
    if (listEquals(_from, _to)) return;
    _rise.duration = Motion.of(context, Motion.quick);
    _rise.forward(from: 0);
  }

  void _draw() {
    final t = _rise.value;
    _shown.value = Float64List.fromList([for (var i = 0; i < _to.length; i++) _from[i] + (_to[i] - _from[i]) * t]);
  }

  @override
  void dispose() {
    widget.levels.removeListener(_heard);
    _rise.dispose();
    _shown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.infinite,
      painter: _Bars(_shown, still: Motion.still(context), loud: widget.color ?? context.palette.text, quiet: context.palette.textMuted),
    ),
  );
}

class _Bars extends CustomPainter {
  _Bars(this.levels, {required this.still, required this.loud, required this.quiet}) : super(repaint: levels);
  final ValueNotifier<Float64List> levels;
  final bool still;
  final Color loud, quiet;

  static const _width = 3.0, _step = 6.0;

  @override
  void paint(Canvas canvas, Size size) {
    final now = levels.value;
    final count = math.min(size.width ~/ _step, now.length);
    final paint = Paint();
    for (var i = 0; i < count; i++) {
      final level = now[now.length - count + i];
      final filled = still ? i < now.last * count : level > 0;
      final height = still ? _width * 2 : _width + (size.height - _width) * level;
      paint.color = filled ? loud : quiet;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(size.width - (count - i - .5) * _step, size.height / 2), width: _width, height: height),
          const Radius.circular(_width / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Bars old) => old.levels != levels || old.still != still || old.loud != loud || old.quiet != quiet;
}
