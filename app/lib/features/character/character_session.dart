import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:rive/rive.dart' as rive;

import 'package:modori/core/network/repository.dart';
import 'package:modori/core/network/attachments.dart';

enum CharacterMood {
  idle,
  thinking,
  answering,
  sleeping,
  greeting,
  happy,
  surprised,
  celebrating,
  embarrassed,
  waiting,
  listening,
  supervising;

  // Additional gestures are composed over the four authored Rive tracks.
  int get track => switch (this) {
    thinking => 1,
    answering || happy || celebrating => 2,
    sleeping => 3,
    _ => 0,
  };
}

rive.RiveWidgetController characterController(rive.File file) => rive.RiveWidgetController(
  file,
  artboardSelector: const rive.ArtboardNamed('Mochi'),
  stateMachineSelector: const rive.StateMachineNamed('Mochi'),
);

class CharacterRig {
  CharacterRig._(this.id, rive.File file, this.portrait, this._bytes) : decoded = ValueNotifier(file) {
    _resident.add(this);
    if (_resting) _release();
  }
  @visibleForTesting
  CharacterRig.forTest(this.id, Uint8List portrait)
    : portrait = MemoryImage(portrait),
      _bytes = Uint8List(0),
      decoded = ValueNotifier(null);
  final String id;
  final Uint8List _bytes;

  /// The source file, for a surface that keeps its own copy while the app rests.
  Uint8List get animation => _bytes;
  final ValueNotifier<rive.File?> decoded;
  rive.File? get file => decoded.value;
  int _generation = 0;

  // Only the selected rig and a possible studio preview are retained.
  // Keep compressed source bytes so waking up also works offline.
  static final _resident = <CharacterRig>{};
  static bool _resting = false;
  static void rest(bool value) {
    _resting = value;
    for (final rig in _resident) {
      if (value) {
        rig._release();
      } else {
        unawaited(rig._resume());
      }
    }
  }

  void _release() {
    _generation++;
    final old = decoded.value;
    decoded.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  Future<void> _resume() async {
    if (decoded.value != null) return;
    final generation = ++_generation;
    try {
      final next = await rive.File.decode(_bytes, riveFactory: rive.Factory.flutter);
      if (_generation == generation) {
        decoded.value = next;
      } else {
        next?.dispose();
      }
    } catch (_) {
      // The still portrait stays available until the next resume.
    }
  }
  final MemoryImage portrait;

  static Future<CharacterRig> decode(String id, Uint8List animation, Uint8List portrait) async {
    // A corrupt portrait must not displace a working character, even with motion disabled.
    final codec = await ui.instantiateImageCodec(portrait, targetWidth: 192);
    try {
      (await codec.getNextFrame()).image.dispose();
    } finally {
      codec.dispose();
    }
    await rive.RiveNative.init();
    final file = await rive.File.decode(animation, riveFactory: rive.Factory.flutter);
    if (file == null) throw const FormatException();
    try {
      final controller = characterController(file);
      try {
        // ignore: deprecated_member_use
        final state = controller.stateMachine.number('state');
        if (state == null) throw const FormatException();
        state.dispose();
      } finally {
        controller.dispose();
      }
      return CharacterRig._(id, file, MemoryImage(portrait), animation);
    } catch (_) {
      file.dispose();
      rethrow;
    }
  }

  static Future<CharacterRig> load(String base, String id) async {
    if (!RegExp(r'^[0-9a-f-]{36}$').hasMatch(id)) throw const FormatException();
    final parts = await Future.wait([
      readAttachment(fileUri(base, 'character-$id.riv'), limit: 4194304),
      readAttachment(fileUri(base, 'character-$id.png'), limit: 1048576),
    ]);
    return decode(id, parts[0], parts[1]);
  }

  void retire() {
    // Widgets release controllers when the replacement frame unmounts them.
    if (!_resident.remove(this)) return;
    _release();
    WidgetsBinding.instance.ensureVisualUpdate();
  }
}

typedef Supervision = ({int running, int waiting, String? completed});

/// Window-scoped. Only the current rig is shared by the header, capsule and portraits.
class CharacterSession {
  final active = ValueNotifier<CharacterRig?>(null);
  final work = ValueNotifier<Supervision?>(null);
  final pulse = ValueNotifier<CharacterMood?>(null);
  final listening = ValueNotifier(false);
  bool greeted = false;
  Timer? _poll, _settle, _typing;
  int _generation = 0;
  bool _foreground = true;
  CharacterApi? _api;
  String _base = '';

  void signal(CharacterMood mood, {int ms = 1750}) {
    _settle?.cancel();
    pulse.value = mood;
    _settle = Timer(Duration(milliseconds: ms), () => pulse.value = null);
  }

  void typed(bool hasText) {
    _typing?.cancel();
    listening.value = hasText;
    if (hasText) _typing = Timer(const Duration(seconds: 3), () => listening.value = false);
  }

  void connect(HubRepository api, String base) {
    if (api is! CharacterApi || base.isEmpty) return;
    _api = api as CharacterApi;
    _base = base;
    refresh();
  }

  void foreground(bool value) {
    _generation++;
    _foreground = value;
    if (value) {
      refresh();
    } else {
      _poll?.cancel();
    }
  }

  void refresh({bool background = false}) {
    _poll?.cancel();
    final api = _api;
    if ((!_foreground && !background) || api == null) return;
    unawaited(_sync(api, ++_generation));
  }

  Future<void> _sync(CharacterApi api, int generation) async {
    try {
      final data = await api.character();
      if (generation != _generation || data == null) return;
      final w = data['work'];
      final last = work.value;
      final next = w is Map ? (running: w['running'] as int, waiting: w['waiting'] as int, completed: w['completed'] as String?) : null;
      work.value = next;
      if (last != null && next != null && next.completed != null && next.completed != last.completed && last.running > 0) {
        signal(CharacterMood.celebrating, ms: 2300);
      }
      final id = data['current'] as String?;
      if (id != active.value?.id) {
        final rig = id == null ? null : await CharacterRig.load(_base, id);
        if (generation != _generation) {
          rig?.retire();
          return;
        }
        replace(rig);
      }
    } catch (_) {
      // A disconnect is not a successful completion. Never discard the last valid character.
      if (generation == _generation) work.value = null;
    } finally {
      if (_foreground && generation == _generation) _poll = Timer(const Duration(seconds: 6), refresh);
    }
  }

  void replace(CharacterRig? next) {
    final old = active.value;
    if (identical(old, next)) return;
    active.value = next;
    old?.retire();
  }

  void detach() {
    _generation++;
    _poll?.cancel();
    _settle?.cancel();
    _typing?.cancel();
  }

  void reset() {
    _api = null;
    detach();
    work.value = null;
    pulse.value = null;
    listening.value = false;
    replace(null);
    greeted = false;
  }

  void dispose() {
    reset();
    active.dispose();
    work.dispose();
    pulse.dispose();
    listening.dispose();
  }
}
