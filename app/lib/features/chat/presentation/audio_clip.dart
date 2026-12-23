import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'package:modori/core/network/attachments.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/presentation/speech.dart';

bool audioAttachment(String type, String name) =>
    type.startsWith('audio/') || RegExp(r'\.(m4a|mp3|wav|ogg|oga|opus|aac|flac)$', caseSensitive: false).hasMatch(name);

/// Load only a small envelope on display. The platform player is created on
/// demand and released before a different clip starts.
class AudioClip extends StatefulWidget {
  const AudioClip(this.url, this.name, this.type, {super.key, this.label, this.player = playMedia});
  final Uri url;
  final String name, type;

  /// Shown instead of [name], which still decides the format.
  final String? label;
  final VideoPlayerController Function(Uri) player;

  /// Only one thing is heard at a time.
  static void silence() => unawaited(_AudioClipState._active?._release());

  @override
  State<AudioClip> createState() => _AudioClipState();
}

class _AudioClipState extends State<AudioClip> with WidgetsBindingObserver {
  static _AudioClipState? _active;
  VideoPlayerController? _player;
  List<int> _peaks = const [];
  int _duration = 0, _position = 0;
  double? _drag;
  bool _starting = false, _failed = false;
  bool get _playing => _player?.value.isPlaying == true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadEnvelope();
  }

  Future<void> _loadEnvelope() async {
    try {
      final bytes = await readAttachment(widget.url.replace(queryParameters: {'waveform': '1'}), limit: 1048576);
      if (!mounted) return;
      final info = jsonDecode(utf8.decode(bytes));
      final peaks = List<int>.from(info['peaks']);
      final int duration = info['durationMs'];
      if (peaks.isEmpty || duration <= 0) return;
      setState(() {
        _peaks = peaks;
        if (_duration == 0) _duration = duration;
      });
    } catch (_) {
      // Playback and the native duration are independent of the preview.
    }
  }

  void _update() {
    final value = _player?.value;
    if (!mounted || value == null || _starting) return;
    setState(() {
      _failed = value.hasError;
      if (value.duration > Duration.zero) _duration = value.duration.inMilliseconds;
      _position = value.position.inMilliseconds;
    });
  }

  Future<void> _release() async {
    if (_active == this) _active = null;
    final old = _player;
    _player = null;
    _starting = false;
    old?.removeListener(_update);
    if (mounted) setState(() {});
    await old?.dispose();
  }

  Future<void> _toggle() async {
    if (_starting) return;
    try {
      if (_failed && _player != null) {
        await _release();
        if (!mounted || _active != null) return;
      }
      if (_playing) {
        await _player!.pause();
        return;
      }
      speech.stop();
      final previous = _active;
      _active = this;
      setState(() {
        _starting = true;
        _failed = false;
      });
      if (previous != null && previous != this) await previous._release();
      if (_active != this || !mounted) return;
      if (_player == null) {
        final convert =
            Theme.of(context).platform == TargetPlatform.macOS &&
            (RegExp(r'\.(ogg|oga|opus|webm)$', caseSensitive: false).hasMatch(widget.name) ||
                const ['audio/ogg', 'audio/opus', 'audio/webm'].contains(widget.type));
        final player = _player = widget.player(convert ? widget.url.replace(queryParameters: {'format': 'mp3'}) : widget.url);
        player.addListener(_update);
        await player.initialize().timeout(const Duration(seconds: 25));
        if (_player != player) return;
        if (_position > 0 && _position < player.value.duration.inMilliseconds) {
          await player.seekTo(Duration(milliseconds: _position));
        }
      }
      if (_active != this || !mounted) return;
      await _player!.play();
      _starting = false;
      _update();
    } catch (_) {
      if (mounted && _active == this) {
        _failed = true;
        await _release();
      }
    }
  }

  Future<void> _seek(double value) async {
    setState(() {
      _drag = null;
      _position = value.round();
    });
    try {
      await _player?.seekTo(Duration(milliseconds: _position));
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _active == this) unawaited(_release());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_active == this) _active = null;
    _player?.removeListener(_update);
    _player?.dispose();
    _player = null;
    super.dispose();
  }

  String _time(int ms) {
    final s = ms ~/ 1000;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final value = (_drag ?? _position.toDouble()).clamp(0.0, _duration.toDouble());
    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 10, 14, 8),
        child: Row(
          children: [
            IconButton.filled(
              tooltip: _playing
                  ? '일시정지'
                  : _failed
                  ? '다시 재생'
                  : '재생',
              onPressed: _starting ? null : _toggle,
              style: IconButton.styleFrom(backgroundColor: p.ink, foregroundColor: p.onInk),
              icon: _starting
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(
                      _playing
                          ? Icons.pause_rounded
                          : _failed
                          ? Icons.refresh
                          : Icons.play_arrow_rounded,
                    ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(widget.label ?? widget.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelLarge),
                  SizedBox(
                    height: 40,
                    child: CustomPaint(
                      painter: _Waveform(_peaks, _duration > 0 ? value / _duration : 0, p),
                      child: SliderTheme(
                        data: SliderTheme.of(
                          context,
                        ).copyWith(trackHeight: 0, thumbShape: SliderComponentShape.noThumb, overlayShape: SliderComponentShape.noOverlay),
                        child: Slider(
                          padding: EdgeInsets.zero,
                          value: value,
                          max: math.max(1.0, _duration.toDouble()),
                          semanticFormatterCallback: (v) => _time(v.round()),
                          onChanged: _duration == 0 || _starting ? null : (v) => setState(() => _drag = v),
                          onChangeEnd: _seek,
                        ),
                      ),
                    ),
                  ),
                  Text(
                    _failed ? '재생할 수 없어요. 다시 시도해 주세요.' : '${_time(value.round())} / ${_duration > 0 ? _time(_duration) : '--:--'}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: _failed ? p.danger : p.textMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Waveform extends CustomPainter {
  const _Waveform(this.peaks, this.fraction, this.palette);
  final List<int> peaks;
  final double fraction;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final count = math.max(1, (size.width / 4).floor());
    final step = size.width / count;
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.5;
    for (var i = 0; i < count; i++) {
      final x = step * (i + .5);
      final peak = peaks.isEmpty ? 0 : peaks[i * peaks.length ~/ count].clamp(0, 100);
      final h = 1 + peak * .13;
      paint.color = x <= fraction * size.width ? palette.link : palette.textMuted.withValues(alpha: .55);
      canvas.drawLine(Offset(x, size.height / 2 - h), Offset(x, size.height / 2 + h), paint);
    }
    if (fraction > 0) {
      paint.color = palette.link;
      canvas.drawLine(Offset(fraction * size.width, 4), Offset(fraction * size.width, size.height - 4), paint);
    }
  }

  @override
  bool shouldRepaint(_Waveform old) => peaks != old.peaks || fraction != old.fraction || palette != old.palette;
}
