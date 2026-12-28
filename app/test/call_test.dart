import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/call/domain/call.dart';
import 'package:modori/features/call/presentation/call_controller.dart';
import 'package:modori/features/call/presentation/call_screen.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/domain/voice.dart';
import 'package:modori/features/chat/presentation/progress.dart';
import 'package:modori/features/chat/presentation/voice_wave.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

/// The other end of a call. The test says what happens there.
class FakeCall implements CallLine {
  final _events = StreamController<CallEvent>.broadcast();
  CallTicket? ticket;
  bool muted = false, loud = false, hearing = false, closed = false;
  Object? refuses;
  PhoneHand? phone;

  void tell(CallEvent event) => _events.add(event);
  @override
  Stream<CallEvent> get events => _events.stream;
  @override
  Future<void> open(CallTicket ticket, {required bool speaker, PhoneHand? phone}) async {
    this.ticket = ticket;
    this.phone = phone;
    if (refuses case final error?) throw error;
  }

  @override
  Future<void> mute(bool muted) async => this.muted = muted;
  @override
  Future<void> speaker(bool on) async => loud = on;
  @override
  Future<void> hear(bool on) async => hearing = on;
  @override
  Future<void> close() async => closed = true;
}

class CallHub extends ChatHub implements CallApi, VoiceApi {
  int calls = 0;
  bool offline = false;
  @override
  Future<CallTicket> startCall() async {
    calls++;
    if (offline) throw const HubUnreachable('offline');
    return CallTicket(url: 'wss://call.example', token: 'a.b.c', room: 'call-$calls');
  }

  @override
  Future<VoiceLine> dictate() => throw UnimplementedError();

  /// The lines a call leaves in the chat, the newest last.
  void fillCall() {
    fillChat(1);
    final page = contract['pages']['chat'] as Json;
    final Json sample = page['messages'].first;
    Json line(int seq, String author, String text, Json call) => {
      ...sample,
      'id': 'c$seq',
      'seq': seq,
      'author': author,
      'text': text,
      'timestamp': '2026-12-11T12:0$seq:00Z',
      'call': {'id': 'call-1', ...call},
    };
    page['messages'] = [
      line(7, 'engine', '통화 종료', {'kind': 'end', 'seconds': 252}),
      line(6, 'engine', '네, 내일 일곱 시에 깨워 드릴게요.', {'kind': 'turn'}),
      line(5, 'owner', '아 됐어, 고마워.', {'kind': 'turn'}),
      line(4, 'engine', '토요일 오전에는 맑다가 오후부터…', {'kind': 'turn', 'interrupted': true}),
      line(3, 'owner', '주말 날씨는 어때?', {'kind': 'turn'}),
      line(2, 'engine', '통화 시작', {'kind': 'start'}),
    ];
  }
}

/// What the native side of this platform answers to, read from its source.
Set<String> handled() {
  final mac = defaultTargetPlatform == TargetPlatform.macOS;
  final source = File(mac ? 'macos/Runner/Microphone.swift' : 'android/app/src/main/kotlin/app/modori/Calls.kt').readAsStringSync();
  final part = mac ? source.substring(source.indexOf('class CallAccess')) : source;
  final cases = RegExp(mac ? r'case ("\w+"(?:, "\w+")*):' : r'("\w+") ->').allMatches(part);
  return {for (final c in cases) ...RegExp(r'\w+').allMatches(c[1]!).map((m) => m[0]!)};
}

void main() {
  final button = find.byKey(const ValueKey('call-button'));
  final screen = find.byKey(const ValueKey('call-screen'));
  final capsule = find.byKey(const ValueKey('call-capsule'));
  final hangUp = find.byKey(const ValueKey('call-end'));
  final toChat = find.byKey(const ValueKey('call-chat'));
  final both = TargetPlatformVariant(const {TargetPlatform.android, TargetPlatform.macOS});
  final phone = TargetPlatformVariant.only(TargetPlatform.android);
  final mac = TargetPlatformVariant.only(TargetPlatform.macOS);

  late FakeCall line;
  late List<String> native, unanswered;
  late bool allowed;
  bool? devices;
  setUp(() {
    native = [];
    unanswered = [];
    allowed = true;
    devices = null;
    CallController.connect = () => line = FakeCall();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(CallController.channel, (call) async {
      native.add(const {'ear', 'shown'}.contains(call.method) ? '${call.method} ${call.arguments}' : call.method);
      if (!handled().contains(call.method)) {
        unanswered.add(call.method);
        // The test messenger sends this as the reply of a handler that does not know the method.
        throw MissingPluginException(call.method);
      }
      return switch (call.method) {
        'prepare' => allowed,
        'devices' => devices ?? true,
        _ => null,
      };
    });
  });
  tearDown(() => expect(unanswered, isEmpty, reason: 'the app asks for what the native side does not know'));

  void offer(AppState s, {bool call = true, bool phone = false}) {
    final a = s.assistant.value;
    s.assistant.value = Assistant(
      id: a.id,
      name: a.name,
      address: a.address,
      tone: a.tone,
      avatar: a.avatar,
      registry: a.registry,
      voice: true,
      call: call,
      phone: phone,
    );
  }

  Future<(AppState, CallHub)> open(WidgetTester t, {Size? size, CallHub? hub, ThemeMode theme = ThemeMode.light}) async {
    hub ??= CallHub()..fillChat(4);
    final s = await pumpApp(t, size ?? (defaultTargetPlatform == TargetPlatform.macOS ? const Size(1280, 800) : const Size(410, 920)), hub: hub, theme: theme);
    offer(s);
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    return (s, hub);
  }

  /// Dots and waves never settle.
  Future<void> run(WidgetTester t, [int ms = 600]) async {
    for (var at = 0; at < ms; at += 50) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> talk(WidgetTester t) async {
    await t.tap(button);
    await run(t);
    line.tell(const TalkChanged(Talk.listening));
    await run(t);
  }

  /// One loud tenth of a second.
  Uint8List loud() {
    final data = ByteData(3200);
    for (var i = 0; i < 1600; i++) {
      data.setInt16(i * 2, i ~/ 20 % 2 == 0 ? 6000 : -6000, Endian.little);
    }
    return data.buffer.asUint8List();
  }

  testWidgets('a call opens, tells what happens and ends with one tap', (t) async {
    final (s, hub) = await open(t);
    await t.tap(button);
    await run(t);
    expect(screen, findsOneWidget);
    expect(find.text('연결하고 있어요'), findsOneWidget);
    expect(find.byKey(const ValueKey('call-clock')), findsNothing);
    expect(line.ticket!.room, 'call-1');
    expect(native, containsAllInOrder(['prepare', 'start']));

    line.tell(const TalkChanged(Talk.listening));
    line.tell(const Caption('내일 아침', mine: true));
    line.tell(const Caption('내일 아침 일곱 시에 깨워 줄래?', mine: true));
    line.tell(Sound(loud(), mine: true));
    await run(t);
    expect(find.text('듣고 있어요'), findsOneWidget);
    expect(find.text('내일 아침 일곱 시에 깨워 줄래?'), findsOneWidget);
    expect(s.call.mine.recent.last, greaterThan(0));
    expect(line.hearing, isTrue);

    line.tell(const TalkChanged(Talk.thinking));
    await run(t);
    expect(find.text('생각하고 있어요'), findsOneWidget);
    line.tell(const TalkChanged(Talk.speaking));
    line.tell(const Caption('네, 맞춰 둘게요.', mine: false));
    await run(t);
    expect(find.text('말하고 있어요'), findsOneWidget);
    expect(find.text('네, 맞춰 둘게요.'), findsOneWidget);
    expect(t.widget<VoiceWave>(find.byType(VoiceWave).first).color, isNotNull);

    await t.tap(hangUp);
    await t.pumpAndSettle();
    expect(screen, findsNothing);
    expect(capsule, findsNothing);
    expect(line.closed, isTrue);
    expect(native.last, 'stop');
    expect(s.call.phase, CallPhase.off);
    expect(hub.calls, 1);
    expect(t.takeException(), isNull);
  }, variant: both);

  testWidgets('the phone is operated only for a hub that asks for it', (t) async {
    final sent = <String>[];
    const phone = MethodChannel('modori/phone');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(phone, (call) async {
      sent.add('${call.method} ${call.arguments}');
      return '{"code":"ok"}';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(phone, null));
    final (s, _) = await open(t);
    await talk(t);
    expect(line.phone, isNull);
    s.call.hangUp();
    await run(t);
    offer(s, phone: true);
    await talk(t);
    if (defaultTargetPlatform == TargetPlatform.macOS) {
      expect(line.phone, isNull);
    } else {
      expect(await line.phone!('read', '{"turn":1}'), '{"code":"ok"}');
      expect(sent.last, 'run {op: read, args: {"turn":1}}');
    }
    s.call.hangUp();
    await run(t);
  }, variant: both);

  testWidgets('the assistant button of the phone starts a call once the hub is known', (t) async {
    final (s, hub) = await open(t);
    offer(s, call: false);
    await t.binding.defaultBinaryMessenger.handlePlatformMessage('modori/call', const StandardMethodCodec().encodeMethodCall(const MethodCall('assist')), (_) {});
    await run(t);
    expect(hub.calls, 0);
    offer(s);
    await run(t);
    expect(hub.calls, 1);
    expect(screen, findsOneWidget);
    expect(native, contains('shown true'));
    await t.tap(toChat);
    await t.pumpAndSettle();
    expect(native, contains('shown false'));
    s.call.hangUp();
    await run(t);
  }, variant: phone);

  testWidgets('the owner reads the chat during the call and comes back', (t) async {
    final (s, _) = await open(t);
    await talk(t);
    await t.tap(toChat);
    await t.pumpAndSettle();
    expect(screen, findsNothing);
    expect(capsule, findsOneWidget);
    expect(line.hearing, isFalse);
    expect(line.closed, isFalse);
    // The composer lies right below, and speech goes to the call only.
    final composer = t.getRect(find.byKey(const ValueKey('draft')));
    expect(t.getRect(capsule).bottom, lessThan(composer.top));
    expect(find.byTooltip('음성 입력'), findsNothing);
    final before = s.call.seconds.value;
    await t.pump(const Duration(seconds: 1));
    expect(s.call.seconds.value, before + 1);

    await t.tap(button);
    await run(t);
    expect(screen, findsOneWidget);
    expect(line.hearing, isTrue);
    await t.tap(toChat);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('capsule-end')));
    await t.pumpAndSettle();
    expect(capsule, findsNothing);
    expect(line.closed, isTrue);
    expect(find.byTooltip('음성 입력'), findsOneWidget);
  }, variant: both);

  for (final size in const [Size(410, 920), Size(342, 466), Size(880, 900), Size(920, 410)]) {
    testWidgets('the call capsule and the work capsule never overlap at $size', (t) async {
      final (s, hub) = await open(t, size: size);
      hub.contract['rooms'].firstWhere((r) => r['id'] == 'chat')
        ..['typing'] = true
        ..['status'] = '자료를 찾고 있어요';
      hub.contract['rooms'].firstWhere((r) => r['id'] == 'chat')['version'] = 'next';
      await s.chat.syncChat(force: true);
      await run(t);
      await talk(t);
      expect(t.takeException(), isNull);
      await t.tap(toChat);
      await run(t, 1000);
      final work = t.getRect(find.byKey(const ValueKey('progress-pill')));
      final call = t.getRect(capsule);
      expect(find.byType(ProgressCapsule), findsOneWidget);
      expect(work.bottom, lessThanOrEqualTo(call.top));
      expect(call.bottom, lessThan(t.getRect(find.byKey(const ValueKey('draft'))).top));
      expect(t.takeException(), isNull);
      s.call.hangUp();
      await run(t);
    }, variant: phone);
  }

  testWidgets('mute and the speaker change the call and show it', (t) async {
    final (_, _) = await open(t);
    await talk(t);
    await t.tap(find.byKey(const ValueKey('call-mute')));
    await run(t);
    expect(line.muted, isTrue);
    expect(find.text('음소거했어요'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('call-mute')));
    await run(t);
    expect(line.muted, isFalse);
    final speaker = find.byKey(const ValueKey('call-speaker'));
    if (defaultTargetPlatform == TargetPlatform.macOS) {
      expect(speaker, findsNothing);
    } else {
      expect(native, contains('ear true'));
      await t.tap(speaker);
      await run(t);
      expect(line.loud, isTrue);
      expect(native.last, 'ear false');
    }
    await t.tap(hangUp);
    await t.pumpAndSettle();
  }, variant: both);

  testWidgets('a refused microphone never asks the hub and leads to the settings', (t) async {
    allowed = false;
    final (_, hub) = await open(t);
    await t.tap(button);
    await run(t);
    expect(hub.calls, 0);
    expect(find.text('마이크를 쓸 수 없어요'), findsOneWidget);
    await t.tap(find.text('설정 열기').hitTestable(at: Alignment.topCenter), warnIfMissed: false);
    await t.tapAt(t.getCenter(find.text('설정 열기')) - const Offset(0, 40));
    await run(t);
    expect(native, contains('settings'));
    await t.tapAt(t.getCenter(find.text('닫기')) - const Offset(0, 40));
    await t.pumpAndSettle();
    expect(screen, findsNothing);
    expect(capsule, findsNothing);
  }, variant: both);

  testWidgets('a sound device that does not answer ends the attempt, and the next one looks again', (t) async {
    final (s, hub) = await open(t);
    devices = false;
    await t.tap(button);
    await run(t);
    expect(find.text('소리 장치가 응답하지 않아요'), findsOneWidget);
    expect(find.textContaining('다른 마이크나 스피커를 고르고'), findsOneWidget);
    expect(s.call.active, isFalse);
    // No room was asked for, and nothing opened the devices in the app itself.
    expect(hub.calls, 0);
    expect(native, isNot(contains('start')));

    devices = true;
    await t.tap(find.byKey(const ValueKey('call-again')));
    await run(t);
    expect(hub.calls, 1);
    line.tell(const TalkChanged(Talk.listening));
    await run(t);
    expect(find.text('듣고 있어요'), findsOneWidget);
    await t.tap(hangUp);
    await run(t);
  }, variant: mac);

  testWidgets('a call that does not come about says so and can be tried again', (t) async {
    final (_, hub) = await open(t);
    hub.offline = true;
    await t.tap(button);
    await run(t);
    expect(find.text('통화를 연결하지 못했어요'), findsOneWidget);
    hub.offline = false;
    await t.tapAt(t.getCenter(find.text('다시 걸기')) - const Offset(0, 40));
    await run(t);
    expect(find.text('연결하고 있어요'), findsOneWidget);
    // Nobody answers in the room.
    await t.pump(const Duration(seconds: 21));
    await run(t);
    expect(find.text('통화를 연결하지 못했어요'), findsOneWidget);
    expect(line.closed, isTrue);
    await t.tapAt(t.getCenter(find.text('닫기')) - const Offset(0, 40));
    await t.pumpAndSettle();
  }, variant: both);

  testWidgets('a broken connection is restored, or ends the call with a word', (t) async {
    final (s, _) = await open(t);
    await talk(t);
    line.tell(const LinkChanged(up: false));
    await run(t);
    expect(find.text('연결이 끊겨 다시 잇고 있어요'), findsOneWidget);
    line.tell(const LinkChanged(up: true));
    await run(t);
    expect(find.text('듣고 있어요'), findsOneWidget);
    line.tell(const CallOver(ended: false));
    await run(t);
    expect(find.text('연결이 끊겨 통화가 끝났어요'), findsOneWidget);
    expect(native.last, 'stop');
    // Again, but nobody looks at the call.
    await t.tapAt(t.getCenter(find.text('다시 걸기')) - const Offset(0, 40));
    await run(t);
    line.tell(const TalkChanged(Talk.listening));
    await run(t);
    await t.tap(toChat);
    await t.pumpAndSettle();
    line.tell(const CallOver(ended: false));
    await run(t);
    expect(capsule, findsNothing);
    expect(s.call.phase, CallPhase.off);
    expect(find.text('연결이 끊겨 통화가 끝났어요'), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
    await t.pumpAndSettle();
  }, variant: both);

  testWidgets('hanging up while it connects closes what opens later', (t) async {
    final (s, _) = await open(t);
    await t.tap(button);
    await t.pump();
    s.call.hangUp();
    await t.pumpAndSettle();
    expect(screen, findsNothing);
    expect(s.call.phase, CallPhase.off);
    expect(native.last, 'stop');
  }, variant: both);

  testWidgets('the notification ends the call and leads back to it', (t) async {
    final (s, _) = await open(t);
    await talk(t);
    await t.tap(toChat);
    await t.pumpAndSettle();
    Future<void> press(String method) => t.binding.defaultBinaryMessenger.handlePlatformMessage(
      'modori/call',
      const StandardMethodCodec().encodeMethodCall(MethodCall(method)),
      (_) {},
    );
    await press('open');
    await run(t);
    expect(screen, findsOneWidget);
    // Back leaves the screen, not the call.
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(screen, findsNothing);
    expect(s.call.active, isTrue);
    await press('hangUp');
    await t.pumpAndSettle();
    expect(s.call.active, isFalse);
    expect(line.closed, isTrue);
  }, variant: phone);

  testWidgets('on the Mac the sidebar stays and another place puts the call into the capsule', (t) async {
    final (s, _) = await open(t);
    final chat = t.getRect(find.byKey(const ValueKey('mac-workspace')));
    await talk(t);
    final call = t.getRect(screen);
    expect(call.left, closeTo(chat.left, 1));
    s.chat.openRoom('alerts');
    await t.pumpAndSettle();
    expect(screen, findsNothing);
    expect(s.call.active, isTrue);
    s.goHome();
    await t.pumpAndSettle();
    expect(capsule, findsOneWidget);
    s.call.hangUp();
    await t.pumpAndSettle();
  }, variant: mac);

  testWidgets('there is no button where no call is possible', (t) async {
    final (s, _) = await open(t);
    final can = const {TargetPlatform.android, TargetPlatform.macOS}.contains(defaultTargetPlatform);
    expect(button, can ? findsOneWidget : findsNothing);
    offer(s, call: false);
    await t.pumpAndSettle();
    expect(button, findsNothing);
  }, variant: TargetPlatformVariant.all(excluding: const {TargetPlatform.fuchsia}));

  testWidgets('the chat shows where a call began, what was said in it and how long it was', (t) async {
    await open(t, hub: CallHub()..fillCall());
    expect(find.text('통화 시작 · 오후 9:02'), findsOneWidget);
    expect(find.text('통화 종료 · 4분 12초'), findsOneWidget);
    expect(find.text('통화'), findsNWidgets(3));
    expect(find.text('통화 · 끊김'), findsOneWidget);
    expect(t.takeException(), isNull);
  }, variant: TargetPlatformVariant.all(excluding: const {TargetPlatform.fuchsia}));

  testWidgets('the buttons leave the face alone on a narrow phone', (t) async {
    for (final width in const [344.0, 360.0, 410.0]) {
      final (s, _) = await open(t, size: Size(width, 882));
      expect(t.getRect(find.byKey(const ValueKey('tasks-badge'))).left, greaterThanOrEqualTo(t.getCenter(find.byKey(const ValueKey('assistant-face'))).dx + 34));
      expect(t.takeException(), isNull);
      s.dispose();
    }
  }, variant: phone);

  test('times of a call', () {
    expect([callClock(0), callClock(192), callClock(3725)], ['0:00', '3:12', '1:02:05']);
    expect([callLength(0), callLength(60), callLength(252), callLength(3605)], ['0초', '1분', '4분 12초', '1시간 5초']);
  });

  for (final (platform, size) in const [(TargetPlatform.android, Size(410, 920)), (TargetPlatform.macOS, Size(1280, 800))]) {
    for (final theme in const [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('pictures of a call on ${platform.name} ${theme.name}', (t) async {
        final (s, _) = await open(t, size: size, hub: CallHub()..fillCall(), theme: theme);
        final name = 'goldens/call-${platform.name}-${theme.name}';
        await talk(t);
        line.tell(const TalkChanged(Talk.speaking));
        line.tell(const Caption('내일 오후에 비 소식이 있어요. 작은 우산 챙기시면 좋아요.', mine: false));
        for (var i = 0; i < 40; i++) {
          line.tell(Sound(i % 7 < 4 ? loud() : Uint8List(3200), mine: false));
        }
        s.call.seconds.value = 192;
        await run(t);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('$name-screen.png'));
        await t.tap(toChat);
        await run(t, 1000);
        s.call.seconds.value = 192;
        await t.pump();
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('$name-chat.png'));
        s.call.hangUp();
        await t.pumpAndSettle();
      }, variant: TargetPlatformVariant.only(platform));
    }
  }
}
