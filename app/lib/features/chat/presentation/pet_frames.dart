import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:rive/rive.dart' as rive;

import 'package:modori/features/character/character_session.dart';

import 'character_gesture.dart';

typedef PetPart = ({int x, int y, int width, int height});

abstract interface class PetArtist {
  /// Seconds after which a pose at rest begins again, by its name. The window draws such a round once.
  Map<String, double> get rounds;

  /// Moves on by [seconds] and returns premultiplied RGBA of [side] by [side] pixels, or of only a [part] of them.
  Future<ByteData?> draw(CharacterMood mood, double seconds, int side, {PetPart? part});
  void dispose();
}

/// Draws the character into plain pixels, for a window that Flutter does not own.
/// It keeps its own copy of the file: the app lets go of its character while hidden.
class PetFrames implements PetArtist {
  PetFrames._(this._file) : _controller = characterController(_file) {
    // A Rive widget does this for the painters it shows.
    _controller.artboardChanged(_controller.artboard);
    // ignore: deprecated_member_use
    _input = _controller.stateMachine.number('state')!;
    // The window says "생각 중" in a bubble, which would half cover the dots over the head.
    // Their size belongs to the animation, so they go out of the picture instead.
    for (var i = 0; i < 3; i++) {
      final dot = _controller.artboard.component('dot_$i');
      dot?.x = -10000;
      dot?.dispose();
    }
  }

  /// Room around the stage for props and raised poses, as a part of its side.
  static const margin = .125;

  /// Where the body touches the ground, as a part of the stage. Leaning turns around it.
  static const _foot = .85;

  /// Leaning and hopping as a part of what the face in the app does: the whole body moves here already.
  static const _calm = .5;

  final rive.File _file;
  final rive.RiveWidgetController _controller;
  // ignore: deprecated_member_use
  late final rive.NumberInput _input;
  // The window draws the shadow itself, where the character really stands.
  late final rive.Component? _shadow = _controller.artboard.component('shadow');
  CharacterMood? _mood;
  double _elapsed = 0;

  @override
  late final Map<String, double> rounds = {
    for (final (mood, name) in [(CharacterMood.idle, 'idle'), (CharacterMood.sleeping, 'sleep')]) mood.name: ?_length(name),
  };

  double? _length(String name) {
    final animation = _controller.artboard.animationNamed(name);
    final seconds = animation?.duration;
    animation?.dispose();
    return seconds;
  }

  /// The character the owner chose, or the bundled one.
  static Future<PetFrames> open(Uint8List? animation) async {
    await rive.RiveNative.init();
    final file = animation == null
        ? await rive.File.asset('assets/character/character.riv', riveFactory: rive.Factory.flutter)
        : await rive.File.decode(animation, riveFactory: rive.Factory.flutter);
    if (file == null) throw const FormatException();
    try {
      return PetFrames._(file);
    } catch (_) {
      file.dispose();
      rethrow;
    }
  }

  @override
  Future<ByteData?> draw(CharacterMood mood, double seconds, int side, {PetPart? part}) async {
    if (_mood != mood) {
      _mood = mood;
      _elapsed = 0;
      _input.value = mood.track.toDouble();
    } else {
      _elapsed += seconds;
    }
    _controller.advance(seconds);
    _shadow?.scaleX = 0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    if (part != null) canvas.translate(-part.x.toDouble(), -part.y.toDouble());
    final stage = side / (1 + 2 * margin);
    canvas.translate(stage * margin, stage * margin);
    final loop = mood.gestureLoop;
    final t = loop == null ? 0.0 : (_elapsed * 1e6 / loop.inMicroseconds) % 1;
    final (angle, lift) = mood.gestureAt(t);
    canvas
      ..save()
      ..translate(stage / 2, (_foot - lift * _calm) * stage)
      ..rotate(angle * _calm)
      ..translate(-stage / 2, -_foot * stage);
    final renderer = rive.Renderer.make(canvas);
    _controller.paint(renderer, Size.square(stage), 1);
    renderer.dispose();
    canvas.restore();
    if (loop != null) mood.paintProps(canvas, Size.square(stage), t);
    final picture = recorder.endRecording();
    ui.Image? image;
    try {
      image = await picture.toImage(math.max(1, part?.width ?? side), math.max(1, part?.height ?? side));
      return await image.toByteData();
    } finally {
      picture.dispose();
      image?.dispose();
    }
  }

  @override
  void dispose() {
    _shadow?.dispose();
    _input.dispose();
    _controller.dispose();
    _file.dispose();
  }
}
