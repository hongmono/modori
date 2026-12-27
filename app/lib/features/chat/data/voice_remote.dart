import 'dart:typed_data';

import 'package:modori/core/generated/api.dart' show Dictation;
import 'package:modori/core/network/hub_client.dart';
import 'package:modori/features/chat/domain/voice.dart';

mixin VoiceRemote implements VoiceApi {
  HubClient get client;

  @override
  Future<VoiceLine> dictate() async => _Line(await client.core.dictate());
}

class _Line implements VoiceLine {
  _Line(this._core);
  final Dictation _core;
  @override
  void audio(Uint8List pcm) => _core.audio(pcm: pcm);
  @override
  void finish() => _core.finish();
  @override
  void close() => _core.close();
  @override
  Future<Heard?> next() => _core.nextHeard();
}
