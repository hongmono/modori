// The shipped app with a local control port, for memory and frame measurements.
// Only scripts/perf.py builds it. It talks to the synthetic hub that script starts.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:modori/core/free_memory.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/runtime.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/features/chat/presentation/character.dart';
import 'package:modori/features/settings/data/updater.dart';
import 'package:modori/features/settings/presentation/settings.dart';
import 'package:modori/main.dart';

const _hub = String.fromEnvironment('PERF_HUB', defaultValue: 'http://127.0.0.1:17990');
const _port = int.fromEnvironment('PERF_PORT', defaultValue: 17991);

late final AppState _state;
final _frames = <FrameTiming>[];
bool _recording = false;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeCore();
  final prefs = await PreferencesStore.load();
  await prefs.setString('serverUrl', _hub);
  // The system's notification prompt would cover the window.
  await prefs.setBool('notifications', false);
  _state = AppState(
    desktop: false,
    prefs: prefs,
    connect: (url) => HttpHubRepository(url, mac: Platform.isMacOS),
    installer: ChannelInstaller(),
  );
  runApp(ModoriApp(state: _state));
  WidgetsBinding.instance.addPostFrameCallback((_) => CharacterRuntime.load());
  WidgetsBinding.instance.addTimingsCallback((t) {
    if (_recording) _frames.addAll(t);
  });
  unawaited(_state.refresh());
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, _port);
  await for (final client in server) {
    unawaited(_serve(client));
  }
}

Future<void> _serve(Socket client) async {
  try {
    await for (final line in utf8.decoder.bind(client).transform(const LineSplitter())) {
      Object? reply;
      try {
        reply = await _run(jsonDecode(line) as Map<String, dynamic>);
      } catch (e) {
        reply = {'error': '$e'};
      }
      client.writeln(jsonEncode(reply ?? {}));
      await client.flush();
    }
  } catch (_) {
    // The script closed the port.
  }
}

Element? _find(bool Function(Widget) test) {
  Element? found;
  void visit(Element e) {
    if (test(e.widget)) found = e;
    e.visitChildElements(visit);
  }

  WidgetsBinding.instance.rootElement!.visitChildElements(visit);
  return found;
}

Element _byKey(String key) => _find((w) => w.key == ValueKey(key)) ?? (throw StateError('no $key'));

Offset _center(Element e) {
  final box = e.renderObject! as RenderBox;
  return box.localToGlobal(box.size.center(Offset.zero));
}

int _pointer = 900;
void _event(PointerEvent e) => GestureBinding.instance.handlePointerEvent(e);

Future<void> _tap(Offset at) async {
  final id = ++_pointer;
  _event(PointerDownEvent(pointer: id, position: at));
  await Future<void>.delayed(const Duration(milliseconds: 30));
  _event(PointerUpEvent(pointer: id, position: at));
}

/// A finger that moves for [ms] and lets go, so the fling runs on its own physics.
Future<void> _swipe(Offset from, Offset by, int ms) async {
  final id = ++_pointer;
  final clock = Stopwatch()..start();
  Duration now() => Duration(microseconds: clock.elapsedMicroseconds);
  _event(PointerDownEvent(pointer: id, position: from, timeStamp: now()));
  var last = from;
  while (clock.elapsedMilliseconds < ms) {
    await Future<void>.delayed(const Duration(milliseconds: 4));
    final next = from + by * (clock.elapsedMilliseconds / ms).clamp(0.0, 1.0);
    _event(PointerMoveEvent(pointer: id, position: next, delta: next - last, timeStamp: now()));
    last = next;
  }
  _event(PointerUpEvent(pointer: id, position: last, timeStamp: now()));
}

Future<Object?> _run(Map<String, dynamic> c) async {
  switch (c['do']) {
    case 'state':
      final view = WidgetsBinding.instance.platformDispatcher.views.first;
      return {
        'room': _state.chat.roomId,
        'messages': _state.chat.messages.length,
        'active': _state.active,
        'lifecycle': '${WidgetsBinding.instance.lifecycleState}',
        'size': [view.physicalSize.width, view.physicalSize.height, view.devicePixelRatio],
        'hz': view.display.refreshRate,
        'images': [imageCache.currentSizeBytes, imageCache.currentSize, imageCache.liveImageCount],
        'rss': ProcessInfo.currentRss,
        'character': CharacterRuntime.file.value != null,
      };
    case 'room':
      _state.chat.openRoom(c['id'] as String, conversation: c['chat'] == true);
    case 'older':
      for (var i = 0; i < (c['pages'] as int); i++) {
        await _state.chat.older();
      }
      return {'messages': _state.chat.messages.length};
    case 'swipe':
      final size = _find((w) => w is Navigator)!.size!;
      final at = Offset(size.width * (c['x'] as num? ?? .6), size.height * (c['y'] as num? ?? .5));
      await _swipe(at, Offset((c['dx'] as num? ?? 0).toDouble(), (c['dy'] as num).toDouble()), c['ms'] as int? ?? 120);
    case 'send':
      final field = _find((w) => w.key == const ValueKey('draft'))!.widget as TextField;
      field.controller!.value = TextEditingValue(
        text: c['text'] as String,
        selection: TextSelection.collapsed(offset: (c['text'] as String).length),
      );
      _state.chat.setDraft(c['text'] as String);
      (field.onChanged!)(c['text'] as String);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await _tap(_center(_byKey('send')));
    case 'settings':
      unawaited(showSettings(_find((w) => w is Scaffold)!));
    case 'character':
      _state.settings.setCharacterMotion(c['on'] as bool);
    case 'flush':
      for (var i = 0; i < (c['frames'] as int); i++) {
        WidgetsBinding.instance.scheduleForcedFrame();
        await WidgetsBinding.instance.endOfFrame;
      }
      releaseUnusedMemory();
    case 'clear':
      imageCache.clear();
      imageCache.clearLiveImages();
    case 'opaque':
      reduceTransparency.value = c['on'] as bool;
    case 'sidebar':
      _state.settings.toggleSidebar();
    case 'pop':
      Navigator.of(_find((w) => w is Scaffold)!, rootNavigator: true).popUntil((r) => r.isFirst);
    case 'record':
      _frames.clear();
      _recording = true;
    case 'frames':
      // Timings arrive in batches of up to a second.
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      _recording = false;
      return {
        'frames': [
          for (final f in _frames)
            [
              f.timestampInMicroseconds(FramePhase.vsyncStart),
              f.buildDuration.inMicroseconds,
              f.rasterDuration.inMicroseconds,
              f.totalSpan.inMicroseconds,
            ],
        ],
      };
    default:
      throw StateError('unknown command');
  }
  return null;
}
