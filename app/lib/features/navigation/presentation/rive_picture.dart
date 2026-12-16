import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:rive/rive.dart' as rive;

import 'package:modori/core/network/attachments.dart';
import 'package:modori/core/runtime.dart';

/// Plays the default artboard. Files made before state machines fall back to their first animation.
final class RivePicture {
  RivePicture._(this._file, this.artboard, this.painter);
  final rive.File _file;
  final rive.Artboard artboard;
  final rive.BasicArtboardPainter painter;

  static Future<RivePicture> open(Uint8List bytes) async {
    if (await riveProblem(bytes) case final problem?) throw FormatException(problem);
    await rive.RiveNative.init();
    // No asset loader: a picture only ever draws what is inside its own file.
    final decoding = rive.File.decode(bytes, riveFactory: rive.Factory.flutter);
    final file = await decoding.timeout(
      const Duration(seconds: 8),
      onTimeout: () {
        // A damaged embedded image never reports back.
        decoding.then((late) => late?.dispose()).ignore();
        return null;
      },
    );
    if (file == null) throw const FormatException();
    final artboard = file.defaultArtboard();
    if (artboard == null) {
      file.dispose();
      throw const FormatException();
    }
    final machine = artboard.defaultStateMachine() ?? (artboard.stateMachineCount() > 0 ? artboard.stateMachineAt(0) : null);
    final animation = machine == null && artboard.animationCount() > 0 ? artboard.animationAt(0) : null;
    if (machine != null) {
      final data = file.createDefaultViewModelInstance(artboard);
      if (data != null) machine.bindViewModelInstance(data);
    }
    return RivePicture._(file, artboard, _Painter(machine, animation)..artboardChanged(artboard))..painter.advance(0);
  }

  static final _trials = <String, Future<void>>{};

  /// The renderer takes the whole app down on some damaged files, and a saved picture is drawn
  /// again at every launch. Play each new file once out of sight, and give up on one that
  /// never got through in two launches.
  static Future<RivePicture> saved(PreferencesStore prefs, String id, Uint8List bytes) async {
    await (_trials[id] ??= _try(prefs, 'rivePicture.$id', bytes));
    return open(bytes);
  }

  static Future<void> _try(PreferencesStore prefs, String key, Uint8List bytes) async {
    final unfinished = prefs.getInt(key) ?? 0;
    if (unfinished < 0) return;
    if (unfinished > 1) throw const FormatException();
    await prefs.setInt(key, unfinished + 1);
    var passed = false;
    try {
      await rehearse(bytes);
      passed = true;
    } finally {
      await prefs.setInt(key, passed ? -1 : 0);
    }
  }

  /// Opens the file and draws its first seconds without showing them.
  static Future<void> rehearse(Uint8List bytes) async {
    final picture = await open(bytes);
    try {
      for (var i = 0; i < 120; i++) {
        final recorder = ui.PictureRecorder();
        final renderer = rive.Renderer.make(Canvas(recorder));
        picture.painter
          ..advance(1 / 30)
          ..paint(renderer, const Size.square(24), 1);
        renderer.dispose();
        recorder.endRecording().dispose();
        if (i % 15 == 14) await Future<void>.delayed(Duration.zero);
      }
    } finally {
      picture.dispose();
    }
  }

  /// Opening poses are often empty. A paused picture rests on a later one.
  void settle() {
    for (var i = 0; i < 30; i++) {
      painter.advance(1 / 30);
    }
  }

  void dispose() {
    painter.dispose();
    artboard.dispose();
    _file.dispose();
  }
}

final class _Painter extends rive.BasicArtboardPainter {
  _Painter(this.machine, this.animation) : super(fit: rive.Fit.contain);
  final rive.StateMachine? machine;
  final rive.Animation? animation;

  @override
  bool advance(double elapsedSeconds) =>
      machine?.advanceAndApply(elapsedSeconds) ?? animation?.advanceAndApply(elapsedSeconds) ?? super.advance(elapsedSeconds);

  @override
  void dispose() {
    machine?.dispose();
    animation?.dispose();
    super.dispose();
  }
}
