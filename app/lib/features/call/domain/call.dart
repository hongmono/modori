import 'dart:typed_data';

import 'package:modori/core/generated/api.dart' show CallTicket;

export 'package:modori/core/generated/api.dart' show CallTicket;

/// A hub that starts voice calls. Every ticket is for a room of its own.
abstract interface class CallApi {
  Future<CallTicket> startCall();
}

/// What the assistant does in the call.
enum Talk { listening, thinking, speaking }

sealed class CallEvent {
  const CallEvent();
}

/// The assistant is in the room. It says so again with every change.
class TalkChanged extends CallEvent {
  const TalkChanged(this.talk);
  final Talk talk;
}

/// The words of one side so far, while they are said.
class Caption extends CallEvent {
  const Caption(this.text, {required this.mine});
  final String text;
  final bool mine;
}

/// The connection broke and is being restored, or is back.
class LinkChanged extends CallEvent {
  const LinkChanged({required this.up});
  final bool up;
}

/// A tenth of a second of one side: 16-bit mono at 16 kHz.
class Sound extends CallEvent {
  const Sound(this.pcm, {required this.mine});
  final Uint8List pcm;
  final bool mine;
}

/// The call is over and nobody here ended it. [ended] when the other side did.
class CallOver extends CallEvent {
  const CallOver({required this.ended});
  final bool ended;
}

/// Does one thing on this phone for the assistant and answers with JSON.
typedef PhoneHand = Future<String> Function(String op, String args);

/// One call. Nothing is sent before [open].
abstract interface class CallLine {
  Stream<CallEvent> get events;

  /// Throws when the room cannot be reached. With [phone] the assistant may operate this phone
  /// until the line closes.
  Future<void> open(CallTicket ticket, {required bool speaker, PhoneHand? phone});
  Future<void> mute(bool muted);
  Future<void> speaker(bool on);

  /// Whether [Sound] is wanted.
  Future<void> hear(bool on);
  Future<void> close();
}
