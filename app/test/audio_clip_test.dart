import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:video_player/video_player.dart';

import 'package:modori/features/chat/presentation/audio_clip.dart';
import 'package:modori/core/ui/theme.dart';

import 'support/attachments.dart';
import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

class _Player extends VideoPlayerController {
  _Player(super.url) : super.networkUrl();
  bool released = false;
  @override
  Future<void> initialize() async {
    value = const VideoPlayerValue(duration: Duration(seconds: 8), isInitialized: true);
  }

  @override
  Future<void> play() async => value = value.copyWith(isPlaying: true);
  @override
  Future<void> pause() async => value = value.copyWith(isPlaying: false);
  @override
  Future<void> seekTo(Duration position) async => value = value.copyWith(position: position);
  @override
  Future<void> dispose() async {
    released = true;
    await super.dispose();
  }
}

void main() {
  testWidgets('audio files stay in the conversation across posture changes', (tester) async {
    final hub = ChatHub()..fillChat(1);
    hub.contract['pages']['chat']['messages'].first['attachments'] = [
      for (final ext in ['m4a', 'mp3', 'ogg', 'wav', 'aac'])
        {'id': ext, 'filename': 'test.$ext', 'contentType': 'application/octet-stream', 'size': 400},
    ];
    await pumpApp(tester, const Size(360, 850), hub: hub);
    for (final size in const [Size(880, 920), Size(920, 410), Size(360, 800)]) {
      setSize(tester, size);
      await tester.pumpAndSettle();
      expect(find.byType(AudioClip), findsNWidgets(5));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('preview, seek, pause, resume and exclusive playback on mobile and Mac', (tester) async {
    final players = <_Player>[];
    _Player create(Uri url) {
      players.add(_Player(url));
      return players.last;
    }

    await withAttachments(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: Scaffold(
              body: SizedBox(
                width: 260,
                child: Column(
                  children: [
                    for (final type in ['mp4', 'ogg'])
                      AudioClip(Uri.parse('https://hub.test/$type'), 'file.$type', 'audio/$type', player: create),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      },
      () => MockClient((req) async {
        expect(req.url.query, 'waveform=1');
        return http.Response(
          jsonEncode({
            'durationMs': 8000,
            'peaks': [1, 30, 50, 100],
          }),
          200,
        );
      }),
    );
    expect(players, isEmpty);
    expect(find.text('0:00 / 0:08'), findsNWidgets(2));
    Future<void> tap(Finder f) async {
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.byTooltip('재생').first);
    expect(players.single.value.isPlaying, isTrue);
    await tester.drag(find.byType(Slider).first, const Offset(46, 0));
    await tester.pumpAndSettle();
    expect(players.single.value.position.inMilliseconds, inExclusiveRange(4000, 8000));
    await tap(find.byTooltip('일시정지'));
    expect(players.single.value.isPlaying, isFalse);
    await tap(find.byTooltip('재생').first);
    await tap(find.byTooltip('재생').last);
    expect(players.first.released, isTrue);
    expect(players.last.value.isPlaying, isTrue);
    expect(
      players.last.dataSource.endsWith('?format=mp3'),
      Theme.of(tester.element(find.byType(AudioClip).first)).platform == TargetPlatform.macOS,
    );
    await tester.pumpWidget(const SizedBox());
    expect(players.last.released, isTrue);
  }, variant: const TargetPlatformVariant({TargetPlatform.android, TargetPlatform.macOS}));
}
