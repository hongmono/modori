import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:modori/features/chat/domain/voice.dart';
import 'package:modori/features/chat/presentation/voice_wave.dart';

/// Opens the microphone while it is listened to, and asks for the permission the first time.
const microphone = EventChannel('modori/microphone');

enum VoicePhase {
  off,

  /// Waits for the permission and the first sound.
  opening,
  listening,

  /// The microphone is closed and the last words are on their way.
  finishing,

  /// The same, and what was said is sent after them.
  sending,
}

/// Writes what is said into a text field while it is said. Words go in at the caret and
/// everything around them stays. Any other change of the text ends the entry and keeps
/// the text as it then is. Only [send] sends, and only when the last words have come.
class VoiceInput extends ChangeNotifier {
  VoiceInput({required this.text, required this.write, required this.submit, required this.notice}) {
    text.addListener(_edited);
  }

  final TextEditingController text;
  final ValueChanged<TextEditingValue> write;

  /// Sends what stands in the field.
  final VoidCallback submit;
  final ValueChanged<String> notice;
  final levels = SoundLevels();

  VoicePhase _phase = VoicePhase.off;
  VoicePhase get phase => _phase;

  /// The entry that is open. A late answer to an earlier one finds another object here.
  Object? _entry;
  VoiceLine? _line;
  StreamSubscription<dynamic>? _sound;

  // The field as it was, and the text before and after the words, once the first ones have come.
  TextEditingValue? _before;
  (String, String)? _around;
  String _settled = '';
  bool _spoken = false;

  /// The text of the field while nobody else may change it.
  String? _written;

  static final _word = RegExp(r'^[\p{L}\p{N}]', unicode: true);
  static final _restOfSentence = RegExp(r'^[^\S\n]*[^\s]');
  static final _sentenceStart = RegExp(r'(^|[.!?…。\n])\s*$');

  static const _failed = '음성 입력을 시작하지 못했어요. 잠시 뒤 다시 시도해 주세요.';

  Future<void> start(VoiceApi api) async {
    if (_phase != VoicePhase.off) return;
    final entry = _entry = Object();
    _set(VoicePhase.opening);
    final VoiceLine line;
    try {
      line = await api.dictate();
    } catch (_) {
      if (_entry == entry) _end(_failed);
      return;
    }
    if (_entry != entry) return line.close();
    _line = line;
    _sound = microphone.receiveBroadcastStream().listen(
      (piece) {
        if (_entry != entry) return;
        line.audio(piece as Uint8List);
        levels.add(piece);
        if (_phase == VoicePhase.opening) _set(VoicePhase.listening);
      },
      onError: (Object error) {
        if (_entry != entry) return;
        final denied = error is PlatformException && error.code == 'denied';
        _end(denied ? '말로 쓰려면 기기 설정에서 마이크 권한을 허용해 주세요.' : '마이크를 사용할 수 없어요.');
      },
    );
    try {
      while (true) {
        final heard = await line.next();
        if (_entry != entry) return;
        if (heard == null) return _end(_phase == VoicePhase.sending ? _reason(VoiceEnd.dropped) : null);
        final end = heard.end;
        // A failure brings no words. It must not take back the last guess.
        if (end == null || end == VoiceEnd.finished) _hear(heard);
        if (_entry != entry) return;
        if (end == VoiceEnd.finished && _phase == VoicePhase.sending) return _submit();
        if (end != null) return _end(_reason(end));
      }
    } catch (_) {
      if (_entry == entry) _end(_failed);
    }
  }

  /// Closes the microphone and waits for the last words. Nothing is sent after them, also
  /// when [send] was asked for before.
  void stop() {
    switch (_phase) {
      case VoicePhase.opening:
        close();
      case VoicePhase.listening:
        _finish(VoicePhase.finishing);
      case VoicePhase.sending:
        _set(VoicePhase.finishing);
      case VoicePhase.off || VoicePhase.finishing:
    }
  }

  /// Closes the microphone, waits for the last words and sends. Without any word nothing is sent.
  void send() {
    switch (_phase) {
      case VoicePhase.listening || VoicePhase.finishing:
        // From here on a changed text is not what the owner sent.
        _written ??= text.text;
        _finish(VoicePhase.sending);
      case VoicePhase.off || VoicePhase.opening || VoicePhase.sending:
    }
  }

  /// Ends at once. What already stands in the field stays.
  void close() {
    if (_phase != VoicePhase.off) _end();
  }

  /// Ends at once and takes back what was said.
  void cancel() {
    final before = _before;
    close();
    if (before != null) write(before);
  }

  void _finish(VoicePhase phase) {
    final open = _phase == VoicePhase.listening;
    _silence();
    _set(phase);
    if (open) _line?.finish();
  }

  void _submit() {
    if (!_spoken) return cancel();
    _end();
    submit();
  }

  String? _reason(VoiceEnd end) => switch (end) {
    VoiceEnd.finished => null,
    VoiceEnd.unavailable => _failed,
    VoiceEnd.limit => '한 번에 말할 수 있는 시간이 지나 멈췄어요. 말한 내용은 그대로 있어요.',
    VoiceEnd.quota => 'Soniox 잔액이나 월 한도를 다 써서 음성 입력을 할 수 없어요. 충전하거나 한도를 올려 주세요.',
    // After a stop the owner has what was said. Only its last correction is missing.
    VoiceEnd.dropped => _phase == VoicePhase.finishing ? null : '연결이 끊겨 음성 입력을 멈췄어요. 말한 내용은 그대로 있어요.',
  };

  void _hear(Heard heard) {
    _settled += heard.settled;
    var words = (_settled + heard.pending).trimLeft();
    _spoken = words.isNotEmpty;
    if (_around == null) {
      if (words.isEmpty) return;
      final value = text.value;
      _before = value.copyWith(composing: TextRange.empty);
      final at = value.selection.isValid ? value.selection.end : value.text.length;
      final before = value.text.substring(0, at), after = value.text.substring(at);
      final apart = before.isEmpty || before.trimRight() != before;
      // A caret before a word stands between two words, not in one.
      _around = (apart ? before : '$before ', apart && _word.hasMatch(after) ? ' $after' : after);
    }
    final (before, after) = _around!;
    // The service ends whatever it hears with a full stop, also a few words inside a sentence.
    if (words.endsWith('.') && _restOfSentence.hasMatch(after) && !_sentenceStart.hasMatch(before)) {
      words = words.substring(0, words.length - 1);
    }
    final next = before + words + after;
    if (next == _written) return;
    _written = next;
    write(
      TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: before.length + words.length),
      ),
    );
  }

  void _edited() {
    if (_written == null || text.text == _written) return;
    // A changed draft can arrive while widgets are built. Nobody may be told then.
    scheduleMicrotask(() {
      if (_written != null && text.text != _written) close();
    });
  }

  void _silence() {
    unawaited(_sound?.cancel());
    _sound = null;
  }

  void _end([String? message]) {
    _entry = null;
    _silence();
    _line?.close();
    _line = null;
    _around = null;
    _before = null;
    _spoken = false;
    _written = null;
    _settled = '';
    levels.clear();
    _set(VoicePhase.off);
    if (message != null) notice(message);
  }

  void _set(VoicePhase phase) {
    if (_phase == phase) return;
    _phase = phase;
    notifyListeners();
  }

  @override
  void dispose() {
    text.removeListener(_edited);
    _entry = null;
    _silence();
    _line?.close();
    levels.dispose();
    super.dispose();
  }
}
