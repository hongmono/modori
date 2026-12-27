import 'dart:typed_data';

import 'package:modori/core/generated/api.dart' show Heard;

export 'package:modori/core/generated/api.dart' show Heard, VoiceEnd;

/// A hub that lets this app turn speech into words.
abstract interface class VoiceApi {
  Future<VoiceLine> dictate();
}

/// One spoken entry. Nothing leaves the device before the first audio.
abstract interface class VoiceLine {
  /// 16-bit little-endian mono at 16 kHz.
  void audio(Uint8List pcm);

  /// The microphone has stopped. The last words still come.
  void finish();
  void close();

  /// Null once it was closed.
  Future<Heard?> next();
}
