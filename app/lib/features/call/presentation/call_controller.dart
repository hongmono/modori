import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/call/data/livekit_line.dart';
import 'package:modori/features/call/domain/call.dart';
import 'package:modori/features/chat/presentation/voice_wave.dart';

enum CallPhase { off, connecting, talking, reconnecting, failed }

enum CallFailure {
  /// The owner did not allow the microphone.
  denied,

  /// The chosen microphone or speaker of the Mac does not answer.
  devices,

  /// It never began.
  unavailable,

  /// The connection broke and did not come back.
  lost,
}

/// The one voice call of the app. It goes on while the owner reads the chat, other screens or
/// nothing at all.
class CallController extends ChangeNotifier {
  CallController(this.app) {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'hangUp') hangUp();
      if (call.method == 'open' && active) show();
    });
  }

  /// Asks for the microphone and keeps the call going outside the app.
  static const channel = OptionalMethodChannel('modori/call');
  static CallLine Function() connect = LiveKitLine.new;

  /// How long the assistant may take to come into the room.
  static const _answer = Duration(seconds: 20);

  final AppState app;
  final mine = SoundLevels(), theirs = SoundLevels();

  /// How long the two have talked, in seconds.
  final seconds = ValueNotifier(0);

  /// Said once where the call screen is not in sight.
  ValueChanged<String>? notice;

  CallPhase _phase = CallPhase.off;
  CallPhase get phase => _phase;
  CallFailure? _failure;
  CallFailure? get failure => _failure;
  Talk _talk = Talk.listening;
  Talk get talk => _talk;
  Caption? _caption;
  Caption? get caption => _caption;
  bool _shown = false, _muted = false, _speaker = false;

  /// The call has the screen. Without it only the capsule above the composer shows it.
  bool get shown => _shown;
  bool get muted => _muted;
  bool get speaker => _speaker;
  bool get active => _phase != CallPhase.off && _phase != CallPhase.failed;

  /// This device can call and the hub offers it.
  bool get available =>
      (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.macOS) &&
      app.assistant.value.call &&
      app.repository is CallApi;

  static bool get hasEarpiece => defaultTargetPlatform == TargetPlatform.android;

  /// The call that runs. A late answer to an earlier one finds another object here.
  Object? _run;
  CallLine? _line;
  StreamSubscription<CallEvent>? _events;
  Timer? _clock, _waiting;

  Future<void> start() async {
    if (active) return show();
    if (!available) return;
    final run = _run = Object();
    _failure = null;
    _caption = null;
    _muted = _speaker = false;
    _shown = true;
    seconds.value = 0;
    _set(CallPhase.connecting);
    try {
      final allowed = await channel.invokeMethod<bool>('prepare');
      if (_run != run) return;
      if (allowed == false) return _fail(CallFailure.denied);
      final usable = await channel.invokeMethod<bool>('devices');
      if (_run != run) return;
      if (usable == false) return _fail(CallFailure.devices);
      final ticket = await (app.repository as CallApi).startCall();
      if (_run != run) return;
      await channel.invokeMethod<void>('start', {'name': app.assistant.value.name});
      if (_run != run) return;
      final line = _line = connect();
      _events = line.events.listen(_heard);
      _waiting = Timer(_answer, () => _fail(CallFailure.unavailable));
      _ear();
      await line.open(ticket, speaker: _speaker);
      if (_run == run) _hear();
    } catch (_) {
      if (_run == run) _fail(CallFailure.unavailable);
    }
  }

  void _heard(CallEvent event) {
    switch (event) {
      case TalkChanged(:final talk):
        _waiting?.cancel();
        _clock ??= Timer.periodic(const Duration(seconds: 1), (_) => seconds.value++);
        _talk = talk;
        if (_phase == CallPhase.connecting) _phase = CallPhase.talking;
        notifyListeners();
      case Caption():
        _caption = event;
        notifyListeners();
      case LinkChanged(:final up):
        if (_phase == CallPhase.connecting) return;
        _set(up ? CallPhase.talking : CallPhase.reconnecting);
      case Sound(:final pcm, :final mine):
        (mine ? this.mine : theirs).add(pcm);
      case CallOver(:final ended):
        if (_phase == CallPhase.connecting) return _fail(CallFailure.unavailable);
        if (!ended) return _fail(CallFailure.lost);
        hangUp();
        notice?.call('통화가 끝났어요.');
    }
  }

  void hangUp() {
    if (_phase == CallPhase.off) return;
    _end();
    _shown = false;
    _set(CallPhase.off);
    unawaited(app.chat.syncChat());
  }

  void _fail(CallFailure failure) {
    _end();
    _failure = failure;
    if (_shown) return _set(CallPhase.failed);
    _set(CallPhase.off);
    notice?.call(message(failure));
  }

  static String message(CallFailure failure) => switch (failure) {
    CallFailure.denied => '마이크를 쓸 수 없어요',
    CallFailure.devices => '소리 장치가 응답하지 않아요',
    CallFailure.unavailable => '통화를 연결하지 못했어요',
    CallFailure.lost => '연결이 끊겨 통화가 끝났어요',
  };

  void _end() {
    _run = null;
    _waiting?.cancel();
    _clock?.cancel();
    _clock = null;
    unawaited(_events?.cancel());
    _events = null;
    final line = _line;
    _line = null;
    if (line != null) unawaited(line.close().catchError((Object _) {}));
    unawaited(channel.invokeMethod<void>('stop').catchError((Object _) {}));
    mine.clear();
    theirs.clear();
  }

  void show() {
    if (_shown || _phase == CallPhase.off) return;
    _shown = true;
    _hear();
    notifyListeners();
  }

  /// Back to the chat. A call that failed is put away.
  void hide() {
    if (!_shown) return;
    _shown = false;
    if (_phase == CallPhase.failed) _phase = CallPhase.off;
    _hear();
    notifyListeners();
  }

  void mute() {
    _muted = !_muted;
    mine.clear();
    unawaited(_line?.mute(_muted).catchError((Object _) {}));
    notifyListeners();
  }

  void toggleSpeaker() {
    _speaker = !_speaker;
    unawaited(_line?.speaker(_speaker).catchError((Object _) {}));
    _ear();
    notifyListeners();
  }

  void openSettings() => unawaited(channel.invokeMethod<void>('settings').catchError((Object _) {}));

  void _ear() {
    if (hasEarpiece) unawaited(channel.invokeMethod<void>('ear', !_speaker).catchError((Object _) {}));
  }

  /// The waves need the sound only while somebody sees them.
  void _hear() => unawaited(_line?.hear(_shown && app.active).catchError((Object _) {}));
  void foreground() => _hear();

  void _set(CallPhase phase) {
    _phase = phase;
    notifyListeners();
  }

  @override
  void dispose() {
    if (_phase != CallPhase.off) _end();
    channel.setMethodCallHandler(null);
    seconds.dispose();
    mine.dispose();
    theirs.dispose();
    super.dispose();
  }
}
