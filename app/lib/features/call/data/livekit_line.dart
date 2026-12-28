import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:livekit_client/livekit_client.dart';
import 'package:modori/features/call/domain/call.dart';

/// A call in a LiveKit room with the agent that answers there.
class LiveKitLine implements CallLine {
  final _room = Room();
  late final _heard = _room.createListener();
  final _events = StreamController<CallEvent>.broadcast();
  final _captures = <CancelListenFunc>[];
  Timer? _missing;
  bool _hearing = false, _closed = false;

  static const _phoneOps = ['open', 'read', 'tap', 'type', 'scroll', 'back', 'prepare_send', 'send', 'stop'];

  /// How long the agent may be gone while the room stays.
  static const _patience = Duration(seconds: 10);

  @override
  Stream<CallEvent> get events => _events.stream;

  void _tell(CallEvent event) {
    if (!_events.isClosed) _events.add(event);
  }

  void _talk(Map<String, String> attributes) {
    final talk = switch (attributes['lk.agent.state']) {
      'listening' => Talk.listening,
      'thinking' => Talk.thinking,
      'speaking' => Talk.speaking,
      _ => null,
    };
    if (talk == null) return;
    _missing?.cancel();
    _tell(TalkChanged(talk));
  }

  @override
  Future<void> open(CallTicket ticket, {required bool speaker, PhoneHand? phone}) async {
    _heard
      ..on<ParticipantConnectedEvent>((e) => _talk(e.participant.attributes))
      ..on<ParticipantAttributesChanged>((e) {
        if (e.participant is RemoteParticipant) _talk(e.participant.attributes);
      })
      ..on<ParticipantDisconnectedEvent>((_) {
        if (phone != null) unawaited(phone('stop', '{}').catchError((Object _) => ''));
        _missing?.cancel();
        _missing = Timer(_patience, () => _tell(const CallOver(ended: false)));
      })
      ..on<RoomReconnectingEvent>((_) => _tell(const LinkChanged(up: false)))
      ..on<RoomResumingEvent>((_) => _tell(const LinkChanged(up: false)))
      ..on<RoomReconnectedEvent>((_) => _tell(const LinkChanged(up: true)))
      ..on<TrackSubscribedEvent>((_) => _capture())
      ..on<LocalTrackPublishedEvent>((_) => _capture())
      ..on<RoomDisconnectedEvent>((e) {
        final ended = const {DisconnectReason.roomDeleted, DisconnectReason.roomClosed, DisconnectReason.participantRemoved}.contains(e.reason);
        if (!_closed) _tell(CallOver(ended: ended));
      });
    _room.registerTextStreamHandler('lk.transcription', _caption);
    if (phone != null) {
      for (final op in _phoneOps) {
        _room.registerRpcMethod('phone.$op', (data) {
          // Only the server gives out the kind of a participant.
          if (_closed || _room.remoteParticipants[data.callerIdentity]?.kind != ParticipantKind.AGENT) throw RpcError.builtIn(RpcError.unsupportedMethod);
          return phone(op, data.payload);
        });
      }
    }
    if (Platform.isAndroid) await this.speaker(speaker);
    await _room.connect(ticket.url, ticket.token);
    if (_closed) return;
    await _room.localParticipant!.setMicrophoneEnabled(true);
    for (final other in _room.remoteParticipants.values) {
      _talk(other.attributes);
    }
  }

  /// The owner's words come as whole texts that replace each other, the assistant's as pieces of one.
  Future<void> _caption(TextStreamReader reader, String identity) async {
    final mine = identity == _room.localParticipant?.identity;
    final bytes = BytesBuilder();
    try {
      await for (final chunk in reader) {
        bytes.add(chunk.content);
        final text = utf8.decode(bytes.toBytes(), allowMalformed: true).trim();
        if (text.isNotEmpty) _tell(Caption(text, mine: mine));
      }
    } catch (_) {
      // The rest of these words is lost. The call goes on without them.
    }
  }

  Future<void> _capture() async {
    await _release();
    if (!_hearing || _closed) return;
    void take(AudioTrack? track, {required bool mine}) {
      if (track == null) return;
      final piece = BytesBuilder();
      _captures.add(
        track.addAudioRenderer(
          options: const AudioRendererOptions(sampleRate: 16000),
          onFrame: (frame) {
            piece.add(frame.data);
            if (piece.length >= 3200) _tell(Sound(piece.takeBytes(), mine: mine));
          },
        ),
      );
    }

    for (final own in _room.localParticipant?.audioTrackPublications ?? const <LocalTrackPublication<LocalAudioTrack>>[]) {
      take(own.track, mine: true);
    }
    for (final other in _room.remoteParticipants.values) {
      for (final voice in other.audioTrackPublications) {
        take(voice.track, mine: false);
      }
    }
  }

  Future<void> _release() async {
    final captures = [..._captures];
    _captures.clear();
    for (final stop in captures) {
      await stop();
    }
  }

  @override
  Future<void> hear(bool on) async {
    if (_hearing == on) return;
    _hearing = on;
    await _capture();
  }

  @override
  Future<void> mute(bool muted) async => _room.localParticipant?.setMicrophoneEnabled(!muted);

  // Without the speaker a headset comes first, then the ear.
  @override
  Future<void> speaker(bool on) => AudioManager.instance.setSpeakerOutputPreferred(on, force: on);

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _missing?.cancel();
    for (final op in _phoneOps) {
      _room.unregisterRpcMethod('phone.$op');
    }
    try {
      await _release();
      await _room.disconnect();
    } finally {
      await _heard.dispose();
      await _room.dispose();
      await _events.close();
    }
  }
}
