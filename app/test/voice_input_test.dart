import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/widgets.dart';
import 'package:modori/features/chat/domain/voice.dart';
import 'package:modori/features/chat/presentation/composer_files.dart';
import 'package:modori/features/chat/presentation/voice_input.dart';
import 'package:modori/features/chat/presentation/voice_wave.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

/// One entry at the hub. The test says what is heard.
class FakeLine implements VoiceLine {
  final sound = <Uint8List>[];
  final _heard = StreamController<Heard?>();
  late final _next = StreamIterator(_heard.stream);
  bool finished = false, closed = false;

  void say(String settled, [String pending = '', VoiceEnd? end]) => _heard.add(Heard(settled: settled, pending: pending, end: end));

  @override
  void audio(Uint8List pcm) => sound.add(pcm);
  @override
  void finish() => finished = true;
  @override
  void close() {
    if (!closed) _heard.add(null);
    closed = true;
  }

  @override
  Future<Heard?> next() async => await _next.moveNext() ? _next.current : null;
}

class VoiceHub extends ChatHub implements VoiceApi {
  final lines = <FakeLine>[];
  @override
  Future<VoiceLine> dictate() async => (lines..add(FakeLine())).last;
}

void main() {
  final draft = find.byKey(const ValueKey('draft'));
  final send = find.byKey(const ValueKey('send'));
  final cancel = find.byKey(const ValueKey('cancel-voice'));
  final waiting = find.text('마저 듣고 보낼게요…');
  final targets = TargetPlatformVariant(const {TargetPlatform.android, TargetPlatform.macOS});
  final piece = Uint8List.fromList([1, 2, 3, 4]);

  /// A tenth of a second of one tone, as every microphone of the app delivers it.
  Uint8List tone(int amplitude) {
    final data = ByteData(3200);
    for (var i = 0; i < 1600; i++) {
      data.setInt16(i * 2, i ~/ 20 % 2 == 0 ? amplitude : -amplitude, Endian.little);
    }
    return data.buffer.asUint8List();
  }

  MockStreamHandlerEventSink? mic;
  setUp(() {
    mic = null;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(composerChannel, (call) async => call.method == 'dictate' ? '구글' : null);
  });

  Future<(AppState, VoiceHub)> open(WidgetTester t, {Size size = const Size(410, 920), bool voice = true}) async {
    // Here and not in setUp: its events must run on the clock of the test.
    t.binding.defaultBinaryMessenger.setMockStreamHandler(
      microphone,
      MockStreamHandler.inline(
        onListen: (_, sink) {
          mic = sink;
        },
        onCancel: (_) {
          mic = null;
        },
      ),
    );
    final hub = VoiceHub()..fillChat(4);
    final s = await pumpApp(t, size, hub: hub);
    final a = s.assistant.value;
    s.assistant.value = Assistant(
      id: a.id,
      name: a.name,
      address: a.address,
      tone: a.tone,
      avatar: a.avatar,
      registry: a.registry,
      voice: voice,
    );
    // The Mac opens with the caret in the field.
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    return (s, hub);
  }

  SendButton button(WidgetTester t) => t.widget(find.ancestor(of: send, matching: find.byType(SendButton)));
  SendRole role(WidgetTester t) => button(t).role;
  TextEditingController field(WidgetTester t) => t.widget<TextField>(draft).controller!;

  Future<FakeLine> listen(WidgetTester t, VoiceHub hub, [Uint8List? sound]) async {
    await t.tap(send);
    await t.pump();
    mic!.success(sound ?? piece);
    await t.pumpAndSettle();
    return hub.lines.last;
  }

  Future<void> hear(WidgetTester t, FakeLine line, String settled, [String pending = '', VoiceEnd? end]) async {
    line.say(settled, pending, end);
    await t.pumpAndSettle();
  }

  for (final size in const [Size(410, 920), Size(342, 466), Size(880, 900)]) {
    testWidgets('one tap on send waits for the last words and sends once at $size', (t) async {
      final (s, hub) = await open(t, size: size);
      expect(role(t), SendRole.listen);
      expect(find.byIcon(Symbols.mic), findsOneWidget);
      expect(cancel, findsNothing);
      final line = await listen(t, hub);
      expect(role(t), SendRole.send);
      expect(cancel, findsOneWidget);
      expect(find.byType(VoiceWave), findsOneWidget);
      expect(line.sound.single, piece);
      await hear(t, line, '', '안녕하');
      expect(field(t).text, '안녕하');
      await hear(t, line, '안녕하세요', ' 오늘');
      await hear(t, line, ' 내일', ' 봐');
      expect(s.chat.draft, '안녕하세요 내일 봐');
      await t.tap(send);
      await t.pump();
      expect(mic, isNull);
      expect(line.finished, isTrue);
      expect(button(t).busy, isTrue);
      expect(waiting, findsOneWidget);
      await t.tap(send);
      line.say(' 봐요.');
      await t.pump();
      await t.pump();
      expect(field(t).text, '안녕하세요 내일 봐요.');
      expect(hub.actions, isEmpty);
      await hear(t, line, '', '', VoiceEnd.finished);
      expect(hub.actions.single['text'], '안녕하세요 내일 봐요.');
      expect(field(t).text, isEmpty);
      expect(cancel, findsNothing);
      expect(role(t), SendRole.listen);
      expect(t.takeException(), isNull);
    }, variant: targets);
  }

  testWidgets('send with nothing heard sends nothing, also not what was typed', (t) async {
    final (_, hub) = await open(t);
    for (final typed in const ['', '쓰던 글']) {
      final line = await listen(t, hub);
      if (typed.isNotEmpty) await t.enterText(draft, typed);
      await hear(t, line, '', '음');
      await t.tap(send);
      await hear(t, line, '', '', VoiceEnd.finished);
      expect(hub.actions, isEmpty);
      expect(field(t).text, typed);
      expect(cancel, findsNothing);
    }
  }, variant: targets);

  testWidgets('cancel takes back what was said in every phase and sends nothing', (t) async {
    final (s, hub) = await open(t);
    await t.tap(send);
    await t.pump();
    final opened = mic!;
    await t.tap(cancel);
    await t.pumpAndSettle();
    opened.success(piece);
    await t.pumpAndSettle();
    expect(mic, isNull);
    expect(hub.lines.single.sound, isEmpty);
    expect(role(t), SendRole.listen);
    for (final waits in const [false, true]) {
      final line = await listen(t, hub);
      await t.enterText(draft, '앞 뒤');
      s.chat.attach([LocalAttachment(XFile('/cache/note.pdf'))]);
      await t.pumpAndSettle();
      field(t).selection = const TextSelection.collapsed(offset: 1);
      await t.pump();
      final before = field(t).value;
      await hear(t, line, '가운데', ' 말');
      expect(s.chat.draft, '앞 가운데 말 뒤');
      if (waits) {
        await t.tap(send);
        await t.pump();
        expect(waiting, findsOneWidget);
      }
      await t.tap(cancel);
      line.say(' 늦은 말', '', VoiceEnd.finished);
      await t.pumpAndSettle();
      expect(mic, isNull);
      expect(line.closed, isTrue);
      expect(field(t).text, before.text);
      expect(field(t).selection, before.selection);
      expect(s.chat.draft, '앞 뒤');
      expect(s.chat.attachments, hasLength(1));
      expect(hub.actions, isEmpty);
      expect(cancel, findsNothing);
      s.chat.removeAttachment(0);
      await t.enterText(draft, '');
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pumpAndSettle();
    }
  }, variant: targets);

  testWidgets('a failure while send waits keeps the words and says so', (t) async {
    final (_, hub) = await open(t);
    for (final (end, notice) in [
      (VoiceEnd.dropped, '연결이 끊겨'),
      (VoiceEnd.quota, 'Soniox 잔액'),
      (VoiceEnd.limit, '시간이 지나'),
      (null, '연결이 끊겨'),
    ]) {
      final line = await listen(t, hub);
      await hear(t, line, '남는', ' 말');
      await t.tap(send);
      await t.pump();
      end == null ? line.close() : line.say('', '', end);
      await t.pump();
      await t.pump();
      expect(find.textContaining(notice), findsOneWidget);
      await t.pumpAndSettle();
      expect(field(t).text, '남는 말');
      expect(hub.actions, isEmpty);
      expect(role(t), SendRole.send);
      expect(button(t).busy, isFalse);
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      await t.enterText(draft, '');
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pumpAndSettle();
    }
  }, variant: targets);

  testWidgets('leaving the app, leaving the room or an edit while send waits sends nothing', (t) async {
    final (s, hub) = await open(t);
    var line = await listen(t, hub);
    await hear(t, line, '남는 말');
    await t.tap(send);
    await t.pump();
    for (final state in const [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    await hear(t, line, '이에요.');
    await hear(t, line, '', '', VoiceEnd.finished);
    expect(field(t).text, '남는 말이에요.');
    expect(hub.actions, isEmpty);

    await t.enterText(draft, '');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    line = await listen(t, hub);
    await t.tap(send);
    await t.pump();
    await t.enterText(draft, '손으로 쓴 글');
    line.say('늦은 말', '', VoiceEnd.finished);
    await t.pumpAndSettle();
    expect(field(t).text, '손으로 쓴 글');
    expect(hub.actions, isEmpty);

    await t.enterText(draft, '');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    line = await listen(t, hub);
    await t.tap(send);
    await t.pump();
    s.chat.openRoom('english');
    line.say('다른 방의 말', '', VoiceEnd.finished);
    await t.pumpAndSettle();
    expect(line.closed, isTrue);
    expect(s.chat.draft, isEmpty);
    expect(hub.actions, isEmpty);
  }, variant: targets);

  testWidgets('a room without a word heard yet does not go on listening in the next one', (t) async {
    final (s, hub) = await open(t);
    final line = await listen(t, hub);
    s.chat.openRoom('english');
    await t.pumpAndSettle();
    expect(mic, isNull);
    expect(line.closed, isTrue);
  }, variant: targets);

  testWidgets('the wave follows the sound alone, and silence stands still', (t) async {
    final (_, hub) = await open(t);
    await listen(t, hub, tone(0));
    final wave = t.widget<VoiceWave>(find.byType(VoiceWave));
    mic!.success(tone(0));
    await t.pump();
    expect(wave.levels.recent, everyElement(0));
    expect(t.binding.hasScheduledFrame, isFalse);
    mic!.success(tone(300));
    await t.pump();
    final soft = wave.levels.recent.last;
    expect(t.binding.hasScheduledFrame, isTrue);
    mic!.success(tone(9000));
    await t.pumpAndSettle();
    expect(soft, inExclusiveRange(0, .5));
    expect(wave.levels.recent.last, inExclusiveRange(.7, 1.01));
    expect(t.widget(find.byType(VoiceWave)), same(wave), reason: 'the composer is not built again for a piece of sound');
  }, variant: targets);

  testWidgets('with reduced motion the wave changes in one frame', (t) async {
    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final (_, hub) = await open(t);
    await listen(t, hub);
    mic!.success(tone(9000));
    await t.pump();
    await t.pump();
    expect(t.binding.hasScheduledFrame, isFalse);
  }, variant: targets);

  testWidgets('text, an attachment or the caret make it the send button', (t) async {
    final (s, _) = await open(t);
    await t.tap(draft);
    await t.pumpAndSettle();
    expect(role(t), SendRole.send);
    await t.enterText(draft, '글');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    expect(role(t), SendRole.send);
    await t.enterText(draft, '');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    expect(role(t), SendRole.listen);
    s.chat.attach([LocalAttachment(XFile('/cache/note.pdf'))]);
    await t.pumpAndSettle();
    expect(role(t), SendRole.send);
  }, variant: targets);

  testWidgets('a hub without a voice key keeps what the app did before', (t) async {
    final (_, hub) = await open(t, voice: false);
    expect(role(t), SendRole.send);
    final old = find.byTooltip('음성 입력');
    if (defaultTargetPlatform == TargetPlatform.macOS) return expect(old, findsNothing);
    await t.tap(old);
    await t.pumpAndSettle();
    expect(field(t).text, '구글');
    expect(hub.lines, isEmpty);
  }, variant: targets);

  testWidgets('other platforms get no microphone', (t) async {
    await open(t);
    expect(role(t), SendRole.send);
    expect(find.byTooltip('음성 입력'), findsNothing);
  }, variant: TargetPlatformVariant(const {TargetPlatform.iOS, TargetPlatform.windows, TargetPlatform.linux}));

  testWidgets('words go in at the caret between what is already there', (t) async {
    final (s, hub) = await open(t);
    final line = await listen(t, hub);
    await t.enterText(draft, '앞 뒤');
    field(t).selection = const TextSelection.collapsed(offset: 1);
    await t.pump();
    await hear(t, line, ' 가운데');
    await hear(t, line, ' 말', '이');
    expect(field(t).text, '앞 가운데 말이 뒤');
    expect(field(t).selection.extentOffset, '앞 가운데 말이'.length);
    expect(s.chat.draft, '앞 가운데 말이 뒤');
  }, variant: targets);

  // The service ends everything it hears with a full stop, also a few words of a sentence.
  for (final (before, after, said, whole) in const [
    ('내일', ' 회의', '오전 10시에.', '내일 오전 10시에 회의'),
    ('내일 ', '회의', '오전 10시에.', '내일 오전 10시에 회의'),
    ('', '내일 봐요.', '안녕하세요.', '안녕하세요. 내일 봐요.'),
    ('내일 ', '.', '회의가 있어요.', '내일 회의가 있어요.'),
    ('안녕하세요. ', '내일 봐요.', '반가워요.', '안녕하세요. 반가워요. 내일 봐요.'),
    ('내일', ' 회의', '몇 시에?', '내일 몇 시에? 회의'),
    ('첫 줄', '\n둘째 줄', '끝.', '첫 줄 끝.\n둘째 줄'),
    ('내일', '', '회의가 있어요.', '내일 회의가 있어요.'),
  ]) {
    testWidgets('"$said" between "$before" and "$after"', (t) async {
      final (s, hub) = await open(t);
      final line = await listen(t, hub);
      await t.enterText(draft, before + after);
      field(t).selection = TextSelection.collapsed(offset: before.length);
      await t.pump();
      await hear(t, line, '', said);
      expect(field(t).text, whole);
      await hear(t, line, said);
      await hear(t, line, '', '', VoiceEnd.finished);
      expect(s.chat.draft, whole);
    }, variant: targets);
  }

  testWidgets('turning to the keyboard while the microphone opens gives the send button back', (t) async {
    final (_, hub) = await open(t);
    await t.tap(send);
    await t.pump();
    final opened = mic!;
    await t.tap(draft);
    await t.pumpAndSettle();
    expect(role(t), SendRole.send);
    expect(mic, isNull);
    expect(hub.lines.single.closed, isTrue);
    opened.success(piece);
    await t.pumpAndSettle();
    expect(hub.lines.single.sound, isEmpty);
  }, variant: targets);

  testWidgets('an edit while words arrive ends the entry and wins', (t) async {
    final (_, hub) = await open(t);
    final line = await listen(t, hub);
    await hear(t, line, '하나', ' 둘');
    await t.enterText(draft, '하나 셋');
    await t.pumpAndSettle();
    expect(mic, isNull);
    expect(line.closed, isTrue);
    expect(field(t).text, '하나 셋');
    expect(role(t), SendRole.send);
  }, variant: targets);

  testWidgets('sending with the keyboard ends the entry and nothing comes after it', (t) async {
    final (_, hub) = await open(t);
    final line = await listen(t, hub);
    await hear(t, line, '보낼 말');
    await t.tap(draft);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    line.say(' 늦은 말');
    await t.pumpAndSettle();
    expect(line.closed, isTrue);
    expect(hub.actions.single['text'], '보낼 말');
    expect(field(t).text, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('leaving the app or the room closes the microphone', (t) async {
    final (s, hub) = await open(t);
    var line = await listen(t, hub);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    expect(mic, isNotNull, reason: 'the permission question and a split screen only take the focus');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await t.pump();
    expect(mic, isNull);
    expect(line.finished, isTrue);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await hear(t, line, '', '', VoiceEnd.finished);
    line = await listen(t, hub);
    await hear(t, line, '이 방의 말');
    s.chat.openRoom('english');
    await t.pumpAndSettle();
    expect(mic, isNull);
    expect(line.closed, isTrue);
    expect(s.chat.draft, isEmpty);
  }, variant: targets);

  testWidgets('each way it can fail says why and keeps the words', (t) async {
    final (_, hub) = await open(t);
    for (final (end, notice) in [
      (VoiceEnd.dropped, '연결이 끊겨'),
      (VoiceEnd.quota, 'Soniox 잔액'),
      (VoiceEnd.limit, '시간이 지나'),
      (VoiceEnd.unavailable, '시작하지 못했어요'),
    ]) {
      final line = await listen(t, hub);
      await hear(t, line, '남는 말');
      line.say('', '', end);
      await t.pump();
      await t.pump();
      expect(find.textContaining(notice), findsOneWidget);
      expect(mic, isNull);
      expect(field(t).text, '남는 말');
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      await t.enterText(draft, '');
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pumpAndSettle();
    }
  }, variant: targets);

  testWidgets('without the permission nothing is sent and the owner is told where to allow it', (t) async {
    final (_, hub) = await open(t);
    await t.tap(send);
    await t.pump();
    expect(button(t).busy, isTrue);
    mic!.error(code: 'denied');
    await t.pump();
    await t.pump();
    expect(find.textContaining('마이크 권한'), findsOneWidget);
    expect(hub.lines.single.sound, isEmpty);
    expect(hub.lines.single.closed, isTrue);
    expect(role(t), SendRole.listen);
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
  }, variant: targets);
}
