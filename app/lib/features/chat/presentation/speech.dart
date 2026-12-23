import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/widgets.dart';
import 'package:modori/core/network/attachments.dart';
import 'package:modori/features/chat/presentation/audio_clip.dart';
import 'package:video_player/video_player.dart';

/// Reads one message at a time aloud. The hub makes the sound of each sentence,
/// so the first one plays while the next is made.
final speech = Speech();

class Speech {
  Speech({this.player = Playback.new});
  final Playback Function() player;

  /// The message that is read now.
  String? message;
  Playback? _playback;
  AppLifecycleListener? _pause;

  /// Completes at the end, or when it is stopped. Returns what went wrong.
  Future<String?> read(String id, List<Uri> sentences) async {
    stop();
    AudioClip.silence();
    _pause ??= AppLifecycleListener(onPause: stop);
    message = id;
    final playback = _playback = player();
    bool stopped() => _playback != playback;
    Directory? folder;
    Future<File>? next;
    try {
      final into = folder = await Directory.systemTemp.createTemp('speech-');
      Future<File> load(int i) async => File('${into.path}/$i.wav').writeAsBytes(await readAttachment(sentences[i], limit: 16 << 20));
      next = load(0);
      for (var i = 0; i < sentences.length; i++) {
        final file = await next!;
        if (stopped()) return null;
        if (i + 1 < sentences.length) next = load(i + 1)..ignore();
        try {
          await playback.play(file);
        } catch (_) {
          return stopped() ? null : '이 기기에서 소리를 재생하지 못했어요.';
        }
        if (stopped()) return null;
      }
      return null;
    } catch (_) {
      return stopped() ? null : '음성을 만들지 못했어요. 허브 연결을 확인해 주세요.';
    } finally {
      if (!stopped()) stop();
      unawaited(_discard(folder, next));
    }
  }

  /// A sentence may still be on its way into the folder.
  Future<void> _discard(Directory? folder, Future<File>? last) async {
    try {
      await last;
    } catch (_) {
      // It failed, and was told if it mattered.
    }
    try {
      await folder?.delete(recursive: true);
    } on FileSystemException {
      // The system empties this place.
    }
  }

  void stop() {
    final old = _playback;
    _playback = null;
    message = null;
    unawaited(old?.stop());
  }
}

/// Plays sound files one after the other with what the system has.
class Playback {
  factory Playback() => switch (Platform.operatingSystem) {
    'linux' => _Linux(),
    'windows' => _Windows(),
    _ => _Media(),
  };

  /// Completes at the end of the file, or when it is stopped.
  Future<void> play(File file) => throw UnimplementedError();
  Future<void> stop() => throw UnimplementedError();
}

class _Media implements Playback {
  VideoPlayerController? _player;
  Completer<void>? _done;

  @override
  Future<void> play(File file) async {
    final player = _player = VideoPlayerController.file(file);
    final done = _done = Completer<void>();
    void update() {
      if (done.isCompleted) return;
      if (player.value.hasError) return done.completeError(StateError('playback'));
      if (player.value.isCompleted) done.complete();
    }

    try {
      await player.initialize().timeout(const Duration(seconds: 10));
      if (done.isCompleted) return;
      player.addListener(update);
      await player.play();
      await done.future;
    } finally {
      player.removeListener(update);
      unawaited(player.dispose());
    }
  }

  @override
  Future<void> stop() async {
    if (_done case final done? when !done.isCompleted) {
      done.complete();
      await _player?.pause();
    }
  }
}

/// PipeWire, PulseAudio or ALSA: a desktop has at least one of their players.
class _Linux implements Playback {
  Process? _process;
  bool _stopped = false;

  @override
  Future<void> play(File file) async {
    // paplay stays for up to two seconds after the sound, so its length decides.
    // The hub sends 24 kHz, 16 bit, one channel, after a header of 44 bytes.
    final length = Duration(milliseconds: (await file.length() - 44) ~/ 48 + 300);
    for (final program in const ['pw-play', 'paplay', 'aplay']) {
      if (_stopped) return;
      try {
        final process = _process = await Process.start(program, [file.path]);
        if (_stopped) process.kill();
        unawaited(process.stdout.drain<void>());
        unawaited(process.stderr.drain<void>());
        if (await process.exitCode.timeout(length, onTimeout: () => 0) == 0) return;
      } on ProcessException {
        // Not installed.
      }
    }
    if (!_stopped) throw StateError('playback');
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    _process?.kill();
  }
}

class _Windows implements Playback {
  bool _playing = false;

  @override
  Future<void> play(File file) async {
    final path = file.path;
    _playing = true;
    try {
      if (!await Isolate.run(() => _playSound(path))) throw StateError('playback');
    } finally {
      _playing = false;
    }
  }

  @override
  Future<void> stop() async {
    // The other thread may not have started the sound yet.
    while (_playing) {
      _playSound(null);
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
  }
}

/// Waits for the end of the sound. Null ends the one that plays.
bool _playSound(String? path) {
  final play = DynamicLibrary.open(
    'winmm.dll',
  ).lookupFunction<Int32 Function(Pointer<Utf16>, Pointer<Void>, Uint32), int Function(Pointer<Utf16>, Pointer<Void>, int)>('PlaySoundW');
  if (path == null) return play(nullptr, nullptr, 0) != 0;
  final name = path.toNativeUtf16();
  try {
    // SND_FILENAME | SND_NODEFAULT
    return play(name, nullptr, 0x20002) != 0;
  } finally {
    malloc.free(name);
  }
}
