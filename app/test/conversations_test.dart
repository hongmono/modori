import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/chat/presentation/composer_files.dart' show composerChannel;
import 'package:modori/features/chat/presentation/rich_message.dart';
import 'package:modori/features/chat/presentation/linked_text.dart';
import 'package:modori/features/chat/presentation/message.dart';
import 'package:modori/features/chat/presentation/bubble_flight.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/features/chat/presentation/chat.dart';

import 'support/mock_adapter.dart';
import 'support/fake_hub.dart';

class ChatHub extends FixtureHub implements Conversations, RecentRooms {
  final _pages = <(String, String), MessagePage>{};
  @override
  MessagePage? cachedMessages(String room, String version) => _pages[(room, version)];
  @override
  Future<MessagePage> latestMessages(String room, String version) async => _pages[(room, version)] = await messages(room);
  final Json contract = jsonDecode(File('test/fixtures/hub/conversations.json').readAsStringSync());
  final actions = <Json>[];
  final loads = <String>[];
  @override
  Future<List<AssistantRequest>> requests() async => [];
  @override
  Future<RoomDirectory> directory() async => RoomDirectory.fromJson(contract);
  void fillChat(int count) {
    contract['rooms'].firstWhere((r) => r['id'] == 'chat')['typing'] = false;
    final Json sample = contract['pages']['chat']['messages'][0]..remove('question');
    contract['pages']['chat']['messages'] = [
      for (var n = count; n > 0; n--) {...sample, 'id': 'm$n', 'seq': n, 'text': '대화 $n'},
    ];
  }

  @override
  Future<MessagePage> messages(String room, {int? before}) async {
    loads.add(room);
    final all = [
      for (final m in contract['pages'][room]['messages'])
        if (before == null || m['seq'] < before) ChatMessage.fromJson(m),
    ];
    return (messages: all.take(50).toList(), more: all.length > 50 ? all[49].seq : null);
  }

  @override
  Future<void> action(String room, String command, Json data, {List<PlatformFile> files = const []}) async {
    actions.add({'room': room, 'command': command, ...data});
    final list = contract['pages'][room]['messages'] as List;
    if (command == 'answer') {
      list.first['answer'] = data['text'] ?? (data['values'] != null ? '입력 완료' : list.first['question']['options'][data['indices'][0]]);
      list.first['closed'] = true;
    }
  }
}

class ReadHub extends ChatHub implements OwnerReads {
  final reads = <(String, int)>[];
  bool offline = false;
  Json get chat => contract['rooms'].firstWhere((r) => r['id'] == 'chat');
  @override
  Future<void> markRead(String room, int seq) async {
    reads.add((room, seq));
    if (offline) throw const HubUnreachable('offline');
    final row = contract['rooms'].firstWhere((r) => r['id'] == room);
    row['readSeq'] = seq;
    row['unreadCount'] = row['lastReply'] - seq;
  }
}

final class _Document extends PlatformFile {
  @override
  String get name => '문서.pdf';
  @override
  String? get path => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class MotionHub extends ChatHub {
  Json get chat => contract['rooms'].firstWhere((r) => r['id'] == 'chat');
  void append(String text, {bool mine = false, List<PlatformFile> files = const []}) {
    final list = contract['pages']['chat']['messages'] as List<Json>;
    final seq = list.first['seq'] + 1;
    list.insert(0, {
      ...list.first,
      'author': mine ? 'owner' : 'engine',
      'id': 'm$seq',
      'seq': seq,
      'text': text,
      'attachments': [
        for (final f in files)
          {'id': 'f', 'filename': f.name, 'size': 20, 'contentType': f.name.endsWith('.pdf') ? 'application/pdf' : 'image/png'},
      ],
    });
    chat.addAll({'version': 'v$seq', 'activity': seq, 'typing': false, 'status': null, if (!mine) 'lastReply': seq});
  }

  @override
  Future<void> action(String room, String command, Json data, {List<PlatformFile> files = const []}) async {
    append(data['text'], mine: true, files: files);
  }
}

// A delivered receipt starts a second read while the POST refresh is
// still waiting on the directory. Each read sees the version at its start.
class ReceiptHub extends MotionHub {
  bool slow = false;

  @override
  Future<RoomDirectory> directory() async {
    final snapshot = await super.directory();
    if (slow) await Future<void>.delayed(const Duration(milliseconds: 55));
    return snapshot;
  }

  @override
  Future<MessagePage> messages(String room, {int? before}) async {
    if (slow) await Future<void>.delayed(const Duration(milliseconds: 40));
    return super.messages(room, before: before);
  }

  void deliver() {
    contract['pages']['chat']['messages'].first['deliveredAt'] = '2026-12-13T12:08:22.015Z';
    chat['version'] = 'delivered';
  }
}

class SlowSend extends ChatHub {
  final gate = Completer<void>();
  @override
  Future<void> action(String room, String command, Json data, {List<PlatformFile> files = const []}) async {
    await gate.future;
    await super.action(room, command, data, files: files);
  }
}

Finder messageTile(String id) => find.byWidgetPredicate((w) => w is MessageTile && w.message.id == id);

double composerGap(WidgetTester tester, String id) {
  final tile = messageTile(id);
  final bubble = find.descendant(of: tile, matching: find.byType(RichMessage)).first;
  return tester.getTopLeft(find.byType(Composer)).dy - tester.getBottomLeft(bubble).dy;
}

Future<void> scrollToFirst(WidgetTester tester) async {
  final list = tester.widget<ListView>(find.byKey(const PageStorageKey('chat')));
  final position = list.controller!.position;
  // Lazy children refine the maximum as the oldest messages are laid out.
  for (var i = 0; i < 3 && position.extentAfter > 0; i++) {
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
  }
  expect(position.extentAfter, 0);
}

void main() {
  testWidgets('foreground delivery pulses once, keeps the forum open and marks a chat unread', (tester) async {
    final hub = ChatHub()..fillChat(3);
    final state = await pumpApp(tester, const Size(880, 900), hub: hub);
    const alerts = MethodChannel('modori/alerts');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(alerts, (call) async => call.method == 'configure' ? true : null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') calls.add(call.arguments as String);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(alerts, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      alerts.setMethodCallHandler(null);
    });
    await tester.runAsync(state.initNotifications);
    state.chat.openRoom('recipe');
    await tester.pumpAndSettle();
    final chat = hub.contract['rooms'].firstWhere((r) => r['id'] == 'chat');
    chat['activity'] = 40;
    chat['version'] = 'changed';
    Future<void> receive() async {
      await messenger.handlePlatformMessage(
        alerts.name,
        alerts.codec.encodeMethodCall(const MethodCall('foregroundMessage', 'chat')),
        (_) {},
      );
      await tester.pumpAndSettle();
    }

    await receive();
    expect(calls, ['HapticFeedbackType.lightImpact']);
    expect(state.chat.roomId, 'recipe');
    expect(state.chat.channelUnreadCount('chat'), isPositive);
    state.chat.openRoom('chat');
    await tester.pumpAndSettle();
    chat['activity'] = 41;
    chat['version'] = 'next';
    // In the open room the new reply itself is felt, once.
    final list = hub.contract['pages']['chat']['messages'] as List;
    list.insert(0, {...list.first as Json, 'id': 'new', 'seq': 999, 'author': 'engine', 'timestamp': fixedNow.toUtc().toIso8601String()}..remove('question'));
    await receive();
    await receive();
    expect(calls, ['HapticFeedbackType.lightImpact', 'HapticFeedbackType.lightImpact']);
    expect(state.chat.channelUnreadCount('chat'), 0);
    expect(state.chat.roomId, 'chat');
  });

  testWidgets('share opens the Android chooser with the pressed message text', (tester) async {
    final hub = ChatHub()..fillChat(3);
    await pumpApp(tester, const Size(410, 920), hub: hub);
    const alerts = MethodChannel('modori/alerts');
    MethodCall? share;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(alerts, (call) async {
      share = call;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(alerts, null));
    await tester.longPress(find.descendant(of: messageTile('m3'), matching: find.byType(RichMessage)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('공유'));
    await tester.pumpAndSettle();
    expect(share?.method, 'share');
    expect(share?.arguments, {'text': '대화 3'});
  });

  testWidgets('Back with the keyboard up keeps the selected thread and clears focus', (tester) async {
    final s = await pumpApp(tester, const Size(410, 920), hub: ChatHub());
    s.chat.openRoom('walk');
    await tester.pumpAndSettle();
    final draft = find.byKey(const ValueKey('draft'));
    await tester.tap(draft);
    addTearDown(tester.view.resetViewInsets);
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(s.chat.roomId, 'walk');
    expect(tester.widget<TextField>(draft).focusNode!.hasFocus, isFalse);
  });

  testWidgets('outside taps and Android keyboard dismissal release only the composer focus', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(composerChannel, (call) async => false);
    await pumpApp(tester, const Size(410, 920), hub: ChatHub()..fillChat(3));
    addTearDown(tester.view.resetViewInsets);
    final draft = find.byKey(const ValueKey('draft'));
    bool focused() => tester.widget<TextField>(draft).focusNode!.hasFocus;
    await tester.tap(draft);
    await tester.pumpAndSettle();
    expect(focused(), isTrue);
    await tester.tapAt(const Offset(24, 220));
    await tester.pumpAndSettle();
    expect(focused(), isFalse);
    await tester.tap(draft);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(focused(), isTrue);
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(focused(), isFalse);
  });

  testWidgets('send keeps the IME connected, preserves the following draft, and respects an outside tap', (tester) async {
    final hub = SlowSend()..fillChat(2);
    final state = await pumpApp(tester, const Size(410, 920), hub: hub);
    addTearDown(tester.view.resetViewInsets);
    final draft = find.byKey(const ValueKey('draft'));
    final send = find.byKey(const ValueKey('send'));
    final focus = tester.widget<TextField>(draft).focusNode!;
    await tester.enterText(draft, '하나');
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    await tester.tap(send);
    await tester.pump();
    expect(focus.hasFocus && tester.testTextInput.isVisible, isTrue);
    expect(tester.widget<TextField>(draft).controller!.text, isEmpty);
    tester.testTextInput.enterText('둘');
    await tester.pump();
    hub.gate.complete();
    await tester.pumpAndSettle();
    expect(state.chat.draft, '둘');
    expect(focus.hasFocus && tester.testTextInput.isVisible, isTrue);
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(hub.actions.map((a) => a['text']), ['하나', '둘']);
    expect(focus.hasFocus && tester.testTextInput.isVisible, isTrue);
    await tester.tapAt(const Offset(24, 200));
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isFalse);
  });

  for (final (size, keyboard, receiptMs) in [(const Size(410, 920), 300.0, 15), (const Size(880, 900), 0.0, 70)]) {
    testWidgets('a delivery refresh during the send read keeps one paragraph until landing at $size', (tester) async {
      final hub = ReceiptHub()..fillChat(8);
      final state = await pumpApp(tester, size, hub: hub);
      const text = '오늘 일정 알려 줘';
      await tester.enterText(find.byKey(const ValueKey('draft')), text);
      addTearDown(tester.view.resetViewInsets);
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await tester.pumpAndSettle();
      hub.slow = true;
      await tester.tap(find.byKey(const ValueKey('send')));
      await tester.pump();
      final layer = find.byType(FlightLayer);
      final flying = find.descendant(of: layer, matching: find.text(text));
      final original = tester.renderObject(flying);
      final flight = tester.widget<FlightLayer>(layer).flight;
      var elapsed = 0;
      for (final ms in [15, 55, 70, 95, 110, 125, 165, 210, sendDuration.inMilliseconds - 1]) {
        await tester.pump(Duration(milliseconds: ms - elapsed));
        elapsed = ms;
        if (ms == receiptMs) {
          hub.deliver();
          unawaited(state.chat.syncChat(chatOnly: true));
        }
        expect(layer, findsOneWidget, reason: 'flight lost at ${ms}ms');
        expect(tester.renderObject(flying), same(original));
        final tile = find.ancestor(of: find.byKey(flight.target), matching: find.byType(FadeTransition)).first;
        expect(tester.widget<FadeTransition>(tile).opacity.value, 0);
      }
      expect(flight.messageId, 'm9');
      expect(state.chat.messages.first.delivered, isTrue);
      final landing = tester.getRect(find.byKey(flight.target));
      await tester.pump(const Duration(milliseconds: 2));
      expect(layer, findsNothing);
      expect(find.text(text), findsOneWidget);
      expect(tester.getRect(find.byKey(flight.target)), landing);
      await tester.pumpAndSettle();
    });
  }

  testWidgets('a late delivery replaces the landed local tile without a second entrance', (tester) async {
    final hub = SlowSend()..fillChat(2);
    final state = await pumpApp(tester, const Size(410, 920), hub: hub);
    const text = '도착 확인';
    await tester.enterText(find.byKey(const ValueKey('draft')), text);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('send')));
    await tester.pump();
    hub.gate.complete();
    await tester.pumpAndSettle();
    expect(state.chat.sending, isFalse);
    expect(find.byType(FlightLayer), findsNothing);
    final end = tester.getRect(find.text(text));
    final list = hub.contract['pages']['chat']['messages'] as List<Json>;
    list.insert(0, {...list.first, 'author': 'owner', 'id': 'm3', 'seq': 3, 'text': text});
    await state.chat.syncChat(force: true);
    await tester.pump();
    expect(tester.getRect(find.text(text)), end);
    final fade = find.ancestor(of: messageTile('m3'), matching: find.byType(FadeTransition)).first;
    expect(tester.widget<FadeTransition>(fade).opacity.value, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('a failed upload removes the flight and restores the draft', (tester) async {
    final hub = SlowSend()..fillChat(2);
    final state = await pumpApp(tester, const Size(410, 920), hub: hub);
    final field = find.byKey(const ValueKey('draft'));
    await tester.enterText(field, '다시 보내기');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('send')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    expect(find.byType(FlightLayer), findsOneWidget);
    hub.gate.completeError(Exception('offline'));
    await tester.pumpAndSettle();
    expect(find.byType(FlightLayer), findsNothing);
    expect(state.chat.draft, '다시 보내기');
    expect(tester.widget<TextField>(field).controller!.text, state.chat.draft);
    expect(state.chat.messages.length, 2);
  });

  for (final (size, keyboard, text) in [
    (const Size(410, 920), 300.0, '안녕'),
    (const Size(410, 920), 300.0, '저녁에는 공원에 산책하러 갈까 하는데 몇 시에 나가면 좋을까?'),
    (const Size(880, 900), 340.0, '세 줄짜리\n메시지를\n보냈어요'),
    (const Size(920, 410), 140.0, '긴 메시지 ' * 100),
    (const Size(1200, 850), 0.0, '넓은 화면'),
  ]) {
    testWidgets('the draft lifts from the IME into the measured owner bubble at $size', (tester) async {
      final hub = MotionHub()..fillChat(32);
      final state = await pumpApp(tester, size, hub: hub);
      final field = find.byKey(const ValueKey('draft'));
      await tester.enterText(field, text);
      addTearDown(tester.view.resetViewInsets);
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await tester.pumpAndSettle();
      final start = tester.getRect(field);
      await tester.tap(find.byKey(const ValueKey('send')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(state.chat.draft, isEmpty);
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      final layer = tester.widget<FlightLayer>(find.byType(FlightLayer));
      final flight = layer.flight;
      expect(flight.label, isNotEmpty);
      if (text == '안녕') expect(flight.from.width, lessThan(start.width / 2));
      expect(flight.from.shift(tester.getTopLeft(find.byKey(layer.surface))).overlaps(start), isTrue);
      expect(flight.messageId, 'm33');
      expect(flight.draft?.partial, text.length > 100);
      if (text == '안녕') {
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/draft-in-flight.png'));
      }
      final flyingText = find.descendant(of: find.byType(FlightLayer), matching: find.text(text.trim()));
      final paragraph = tester.renderObject(flyingText);
      final measured = tester.getSize(flyingText);
      final landing = find.descendant(of: find.byKey(flight.target), matching: find.text(text.trim()));
      expect(measured, tester.getSize(landing));
      expect(tester.widget<Text>(flyingText).style, tester.widget<Text>(landing).style);
      expect(find.byKey(const ValueKey('sending')), findsNothing);
      final tileFade = find.ancestor(of: messageTile('m33'), matching: find.byType(FadeTransition)).first;
      expect(tester.widget<FadeTransition>(tileFade).opacity.value, 0);
      await tester.pump(sendDuration - const Duration(milliseconds: 101));
      expect(tester.renderObject(flyingText), same(paragraph));
      expect(tester.getSize(flyingText), measured);
      expect((tester.getTopLeft(flyingText) - tester.getTopLeft(landing)).distance, lessThan(.1));
      expect(tester.widget<FadeTransition>(tileFade).opacity.value, 0);
      expect(layer.clock.value, inExclusiveRange(0, 1));
      expect(sendDuration.inMilliseconds, inInclusiveRange(350, 450));
      final end = tester.getRect(find.byKey(flight.target));
      expect(end.bottom, lessThanOrEqualTo(tester.getTopLeft(find.byType(Composer)).dy));
      await tester.pumpAndSettle();
      expect(find.byType(FlightLayer), findsNothing);
      expect(tester.getRect(find.byKey(flight.target)), end);
      expect(tester.widget<FadeTransition>(tileFade).opacity.value, 1);
      expect(find.text(text.trim()), findsOneWidget);
    });
  }

  testWidgets('a tall message sent from scrollback still lands at the end', (tester) async {
    final hub = MotionHub()..fillChat(40);
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    await scrollToFirst(tester);
    s.chat.attach([_Document(), _Document(), _Document()]);
    await tester.pumpAndSettle();
    final scroll = tester.widget<ListView>(find.byKey(const PageStorageKey('chat'))).controller!;
    await tester.tap(find.byKey(const ValueKey('send')));
    await tester.pump();
    expect(scroll.offset, 0);
    await tester.pumpAndSettle();
    expect(scroll.offset, 0);
  });

  testWidgets('sending from scrollback returns to the bottom and a file-only transfer lands on the attachment', (tester) async {
    final hub = MotionHub()..fillChat(40);
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    await scrollToFirst(tester);
    s.chat.attach([_Document()]);
    await tester.pumpAndSettle();
    final scroll = tester.widget<ListView>(find.byKey(const PageStorageKey('chat'))).controller!;
    final initial = scroll.offset;
    expect(initial, greaterThan(0));
    await tester.tap(find.byKey(const ValueKey('send')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(scroll.offset, 0);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.pump(const Duration(milliseconds: 80));
    final layer = tester.widget<FlightLayer>(find.byType(FlightLayer));
    expect(layer.flight.fileOnly, isTrue);
    expect(layer.flight.label, 'file1.pdf');
    expect(find.byKey(layer.flight.target), findsOneWidget);
    expect(tester.widget<ListView>(find.byKey(const PageStorageKey('chat'))).controller!.offset, 0);
    await tester.pumpAndSettle();
    expect(find.byType(FlightLayer), findsNothing);
    expect(find.text('file1.pdf'), findsOneWidget);
  });

  testWidgets('a capsule expands from its last position and replies without a capsule rise in order', (tester) async {
    final hub = MotionHub()..fillChat(4);
    hub.chat.addAll({'typing': true, 'status': '확인 중'});
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    final pill = tester.getRect(find.byKey(const ValueKey('progress-pill')));
    hub.append('답장입니다');
    await s.chat.syncChat();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    final layer = tester.widget<FlightLayer>(find.byType(FlightLayer));
    expect(layer.flight.from.shift(tester.getTopLeft(find.byKey(layer.surface))), pill);
    expect(layer.flight.messageId, 'm5');
    expect(find.byKey(layer.flight.target), findsOneWidget);
    double opacity(String id) =>
        tester.widget<FadeTransition>(find.ancestor(of: messageTile(id), matching: find.byType(FadeTransition)).first).opacity.value;
    expect(opacity('m5'), 0);
    await tester.pump(const Duration(milliseconds: 120));
    expect(opacity('m5'), inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(find.byType(FlightLayer), findsNothing);
    hub.append('하나');
    hub.append('둘');
    await s.chat.syncChat();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 42));
    expect(opacity('m6'), inExclusiveRange(0, 1));
    expect(opacity('m7'), 0);
    await tester.pumpAndSettle();
    expect(opacity('m7'), 1);
  });

  testWidgets('reduced motion skips both transfers and jumps straight to the latest message', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final hub = MotionHub()..fillChat(32);
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    await scrollToFirst(tester);
    await tester.enterText(find.byKey(const ValueKey('draft')), '바로');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('send')));
    await tester.pump();
    await tester.pump();
    expect(find.byType(FlightLayer), findsNothing);
    expect(messageTile('m33'), findsOneWidget);
    hub.chat.addAll({'typing': true, 'status': '확인 중'});
    await s.chat.syncChat();
    await tester.pumpAndSettle();
    hub.append('완료');
    await s.chat.syncChat();
    await tester.pump();
    expect(find.byType(FlightLayer), findsNothing);
    expect(messageTile('m34'), findsOneWidget);
  });

  testWidgets('read follows actual visibility, clears only the visible room and retries after offline', (tester) async {
    final hub = ReadHub()..fillChat(32);
    hub.chat.addAll({'lastReply': 32, 'unreadCount': 32, 'activity': 32});
    const alerts = MethodChannel('modori/alerts');
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(alerts, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(alerts, null));
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    expect(hub.reads, [('chat', 32)]);
    expect(calls.single.method, 'readThrough');
    expect(calls.single.arguments['room'], 'chat');
    expect(calls.single.arguments['seq'], 32);
    expect(s.chat.channelUnreadCount('chat'), 0);
    expect(s.chat.channelUnreadCount('alerts'), 2);
    await scrollToFirst(tester);
    hub.fillChat(33);
    hub.chat.addAll({'lastReply': 33, 'activity': 33, 'version': 'next', 'unreadCount': 1});
    await s.chat.syncChat();
    await tester.pumpAndSettle();
    expect(hub.reads, [('chat', 32)], reason: 'a message outside the viewport is not read');
    expect(s.chat.channelUnreadCount('chat'), 1);
    s.setActive(false);
    tester.widget<ListView>(find.byKey(const PageStorageKey('chat'))).controller!.jumpTo(0);
    await tester.pumpAndSettle();
    expect(calls, hasLength(1));
    hub.offline = true;
    s.setActive(true);
    await tester.pumpAndSettle();
    expect(hub.reads.last, ('chat', 33));
    expect(calls.last.arguments['seq'], 33);
    hub.offline = false;
    await s.chat.syncChat();
    await tester.pumpAndSettle();
    expect(hub.chat['readSeq'], 33);
    expect(calls, hasLength(2));
    expect(s.chat.channelUnreadCount('alerts'), 2);
  });

  for (final size in [const Size(410, 920), const Size(880, 900)]) {
    testWidgets('opening alerts, design and forum posts clears only visible badges at $size', (tester) async {
      final hub = ReadHub()..fillChat(1);
      final rows = hub.contract['rooms'] as List;
      final pages = hub.contract['pages'];
      rows.firstWhere((r) => r['id'] == 'design').addAll({'lastReply': 6, 'unreadCount': 1, 'activity': 6, 'version': 'design1'});
      pages['design'] = {
        'messages': [
          {...pages['chat']['messages'].first as Json, 'seq': 6, 'channelId': 'design', 'id': 'd'},
        ],
      };
      const alerts = MethodChannel('modori/alerts');
      final dismissed = <(String, int, int)>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(alerts, (call) async {
        final args = call.arguments;
        if (call.method == 'readThrough') dismissed.add((args['room'], args['seq'], args['count']));
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(alerts, null));
      final state = await pumpApp(tester, size, hub: hub);
      Future<void> open(String id) async {
        final button = find.byKey(ValueKey('channel-$id'));
        if (button.evaluate().isEmpty) {
          await tester.tap(find.byTooltip('메뉴'));
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(state.chat.roomId, id);
      }

      await open('alerts');
      expect(hub.reads.last, ('alerts', 3));
      expect(state.chat.channelUnreadCount('alerts'), 0);
      expect(state.chat.channelUnreadCount('design'), 1);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(state.atHome, isTrue);
      state.chat.openRoom('design'); // hidden, old links and history remain readable
      await tester.pumpAndSettle();
      expect(hub.reads.last, ('design', 6));
      expect(state.chat.channelUnreadCount('design'), 0);
      await open('videos');
      expect(state.chat.channelUnreadCount('videos'), 1);
      await tester.tap(find.byKey(const ValueKey('post-walk')));
      await tester.pumpAndSettle();
      expect(hub.reads.last, ('walk', 5));
      expect(dismissed, [('chat', 1, 0), ('alerts', 3, 0), ('design', 6, 0), ('walk', 5, 0)]);
      expect(state.chat.channelUnreadCount('videos'), 0);
      expect(state.chat.channelUnreadCount('recipe'), 1);
    });
  }

  testWidgets('reopening alerts shows new items even with a saved scroll position', (tester) async {
    final hub = ReadHub()..fillChat(1);
    void update(int n) {
      final row = hub.contract['rooms'].firstWhere((r) => r['id'] == 'alerts');
      row.addAll({'lastReply': n, 'unreadCount': n - row['readSeq'], 'activity': n, 'version': 'v$n'});
      final Json base = hub.contract['pages']['chat']['messages'].first;
      hub.contract['pages']['alerts']['messages'] = [
        for (int i = n; i > 1; i--) {...base, 'channelId': 'alerts', 'seq': i, 'id': 'a$i'},
      ];
    }

    update(40);
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    s.chat.openRoom('alerts');
    await tester.pumpAndSettle();
    expect(hub.reads.last, ('alerts', 40));
    final list = find.byKey(const PageStorageKey('alerts'));
    await tester.drag(list, const Offset(0, -1300));
    await tester.pumpAndSettle();
    s.chat.openRoom('chat');
    await tester.pumpAndSettle();
    update(41);
    await s.chat.syncChat();
    await tester.pumpAndSettle();
    expect(s.chat.channelUnreadCount('alerts'), 1);
    s.chat.openRoom('alerts');
    await tester.pumpAndSettle();
    expect(hub.reads.last, ('alerts', 41));
    expect(s.chat.channelUnreadCount('alerts'), 0);
  });

  testWidgets('the drawer hides a new message until the conversation is uncovered', (tester) async {
    final hub = ReadHub()..fillChat(1);
    final state = await pumpApp(tester, const Size(410, 920), hub: hub);
    expect(hub.reads, [('chat', 1)]);
    await tester.tap(find.byTooltip('메뉴'));
    await tester.pumpAndSettle();
    hub.fillChat(2);
    hub.chat.addAll({'version': 'new', 'activity': 2, 'lastReply': 2, 'unreadCount': 1});
    await state.chat.syncChat();
    await tester.pumpAndSettle();
    expect(hub.reads, [('chat', 1)]);
    expect(state.chat.channelUnreadCount('chat'), 1);
    await tester.tapAt(const Offset(400, 380));
    await tester.pumpAndSettle();
    expect(hub.reads.last, ('chat', 2));
    expect(state.chat.channelUnreadCount('chat'), 0);
  });

  testWidgets('cached room is immediately readable without another request, read again on version changes', (tester) async {
    final hub = ChatHub()..fillChat(25);
    final state = await pumpApp(tester, const Size(880, 900), hub: hub);
    expect(find.byType(MessageTile).evaluate().length, lessThan(25));
    state.chat.openRoom('alerts');
    await tester.pumpAndSettle();
    state.chat.openRoom('chat');
    expect(state.chat.messages.first.id, 'm25');
    await tester.pumpAndSettle();
    expect(hub.loads.where((s) => s == 'chat').length, 1);
    expect(find.textContaining('모도리가 받았어요'), findsNothing);
    state.chat.openRoom('recipe');
    await tester.pumpAndSettle();
    final chat = hub.contract['rooms'].firstWhere((r) => r['id'] == 'chat');
    chat['version'] = 'new';
    chat['activity'] = 27;
    hub.contract['pages']['chat']['messages'][0].addAll({'author': 'owner', 'deliveredAt': '2026-12-11T03:10:00Z'});
    chat['typing'] = true;
    await state.chat.syncChat();
    expect(state.chat.channelUnreadCount('chat'), isPositive);
    state.chat.openRoom('chat');
    // The last page stands in, without the cache's revision, until the new one arrives.
    expect(state.chat.messages.first.id, 'm25');
    expect(state.chat.loadingRoom, isFalse);
    await tester.pumpAndSettle();
    expect(state.chat.channelUnreadCount('chat'), 0);
    expect(find.byKey(const ValueKey('delivery-paw')), findsOneWidget);
    expect(find.text('메시지 확인 중'), findsOneWidget);
    expect(hub.loads.where((s) => s == 'chat').length, 2);
  });

  testWidgets('receipt pops onto its bubble, one capsule updates in place, and a reply clears both', (tester) async {
    final hub = ChatHub()..fillChat(1);
    final chat = hub.contract['rooms'].firstWhere((r) => r['id'] == 'chat');
    final list = hub.contract['pages']['chat']['messages'] as List<Json>;
    final owner = list.first..addAll({'author': 'owner', 'text': '앱 세션에 전달해 줘'});
    chat['lastReply'] = 0;
    final state = await pumpApp(tester, const Size(410, 920), hub: hub);
    final paw = find.byKey(const ValueKey('delivery-paw'));
    final pill = find.byKey(const ValueKey('progress-pill'));
    expect(paw, findsNothing);
    expect(pill, findsNothing);
    owner['deliveredAt'] = '2026-12-11T03:10:00Z';
    chat['version'] = 'delivered';
    await state.chat.syncChat();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getRect(paw).width, lessThan(26));
    await tester.pumpAndSettle();
    expect(find.text('모도리가 받았어요'), findsNothing);
    expect(pill, findsNothing);
    owner['receivedAt'] = '2026-12-11T03:10:20Z';
    chat.addAll({'version': 'read', 'typing': true, 'status': '읽었어요, 생각 중…'});
    await state.chat.syncChat();
    await tester.pumpAndSettle();
    expect(paw, findsOneWidget);
    final pillElement = tester.element(pill);
    chat['status'] = '앱 세션에 전달할 내용 정리 중';
    await state.chat.syncChat();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 70));
    expect(find.text('읽었어요, 생각 중…'), findsOneWidget);
    expect(find.text(chat['status']), findsOneWidget);
    expect(tester.element(pill), same(pillElement));
    await tester.pumpAndSettle();
    expect(find.text('읽었어요, 생각 중…'), findsNothing);
    expect(hub.loads, ['chat', 'chat', 'chat'], reason: 'summary changes do not reload message pages');
    for (final size in const [Size(410, 920), Size(920, 410), Size(880, 900), Size(900, 880)]) {
      setSize(tester, size);
      await tester.pumpAndSettle();
      final bubble = tester.getRect(
        find.byWidgetPredicate((w) => w is Container && w.child is LinkedText && (w.child as LinkedText).text == owner['text']),
      );
      final badge = tester.getRect(paw);
      expect(badge.overlaps(bubble), isTrue);
      expect(badge.left, closeTo(bubble.left - 14, 0.01));
      expect(badge.bottom, closeTo(bubble.bottom + 3, 0.01));
      expect(tester.getTopLeft(pill).dy, greaterThan(badge.bottom));
      expect(tester.getBottomLeft(pill).dy, lessThan(tester.getTopLeft(find.byType(Composer)).dy));
      if (size.width == 410) await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/chat-progress.png'));
    }
    chat.addAll({'typing': false, 'status': null});
    await state.chat.syncChat();
    await tester.pumpAndSettle();
    expect(paw, findsOneWidget, reason: 'idle expiry keeps the receipt');
    expect(pill, findsNothing);
    chat.addAll({'typing': true, 'status': '전달 중'});
    await state.chat.syncChat();
    await tester.pumpAndSettle();
    list.insert(0, {...owner, 'author': 'engine', 'text': '전달했어요', 'id': 'm2', 'seq': 2, 'receivedAt': null});
    chat.addAll({'version': 'answered', 'lastReply': 2, 'typing': false, 'status': null});
    await state.chat.syncChat();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(paw, findsOneWidget, reason: 'fades before removal');
    expect(pill, findsOneWidget);
    await tester.pumpAndSettle();
    expect(paw, findsNothing);
    expect(pill, findsNothing);
    expect(messageTile('m1'), findsOneWidget);
    expect(messageTile('m2'), findsOneWidget);
  });

  testWidgets('long press previews one bubble and keeps every menu action reachable after rotation', (tester) async {
    final hub = ChatHub()..fillChat(3);
    await pumpApp(tester, const Size(410, 920), theme: ThemeMode.dark, hub: hub);
    expect(find.textContaining('···'), findsNothing);
    await tester.longPress(find.descendant(of: messageTile('m3'), matching: find.byType(RichMessage)));
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(find.text('콘텐츠 신고'), findsNothing);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/chat-menu.png'));
    for (final size in const [Size(410, 920), Size(880, 900), Size(920, 410), Size(320, 600)]) {
      setSize(tester, size);
      await tester.pumpAndSettle();
      for (final item in ['답장', '복사', '텍스트 선택', '공유', '❤️', '👍', '👎', '😂', '‼️', '❓']) {
        final rect = tester.getRect(find.text(item));
        expect(rect.top, greaterThanOrEqualTo(0));
        expect(rect.bottom, lessThanOrEqualTo(size.height));
        expect(rect.right, lessThanOrEqualTo(size.width));
      }
    }
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(find.text('공유'), findsNothing);
    await tester.longPress(find.descendant(of: messageTile('m3'), matching: find.byType(RichMessage)));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('답장'), findsNothing);
    expect(hub.actions, isEmpty);
  });

  testWidgets('reaction, selectable text and quoted reply with one send haptic', (tester) async {
    final hub = ChatHub()..fillChat(3);
    final state = await pumpApp(tester, const Size(410, 920), hub: hub);
    Future<void> choose(String label) async {
      await tester.longPress(find.descendant(of: messageTile('m3'), matching: find.byType(RichMessage)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await choose('❤️');
    expect(hub.actions.single, {'command': 'react', 'emoji': '❤️', 'room': 'chat', 'messageId': 'm3'});
    await choose('텍스트 선택');
    expect(find.byType(SelectableText), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await choose('답장');
    expect(state.chat.quote?.id, 'm3');
    expect(find.byTooltip('답장 취소'), findsOneWidget);
    final haptics = <dynamic>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.enterText(find.byKey(const ValueKey('draft')), '네!');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('send')));
    await tester.pumpAndSettle();
    expect(state.chat.quote, isNull);
    expect(hub.actions.last, {'command': 'send', 'room': 'chat', 'text': '네!', 'replyTo': 'm3'});
    expect(haptics, ['HapticFeedbackType.lightImpact']);
  });

  for (final (name, size, status, ime) in [
    ('cover', const Size(410, 920), 40.0, 320.0),
    ('cover landscape', const Size(920, 410), 24.0, 240.0),
    ('unfolded', const Size(880, 900), 36.0, 384.0),
    ('unfolded landscape', const Size(900, 880), 32.0, 360.0),
  ]) {
    for (final keyboard in [false, true]) {
      testWidgets('chat scroll limits $name, keyboard $keyboard', (tester) async {
        final hub = ChatHub();
        hub.fillChat(32);
        tester.view.padding = FakeViewPadding(top: status);
        addTearDown(tester.view.resetPadding);
        addTearDown(tester.view.resetViewInsets);
        await pumpApp(tester, size, hub: hub);
        if (keyboard) {
          await tester.tap(find.byKey(const ValueKey('draft')));
          tester.view.viewInsets = FakeViewPadding(bottom: ime);
          await tester.pumpAndSettle();
        }
        final gap = composerGap(tester, 'm32');
        final bottom = tester.getRect(find.byKey(const ValueKey('chat-bottom-fade')));
        final list = find.byKey(const PageStorageKey('chat'));
        expect(tester.getBottomLeft(list).dy, closeTo(bottom.bottom, 0.1));
        expect((tester.widget<ListView>(list).padding! as EdgeInsets).bottom, closeTo(bottom.height, 0.1));
        expect(tester.getBottomLeft(messageTile('m32')).dy, lessThanOrEqualTo(bottom.top + 0.1));
        tester.widget<ListView>(list).controller!.jumpTo(42);
        await tester.pumpAndSettle();
        expect(tester.getRect(messageTile('m32')).overlaps(bottom), isTrue);
        expect(find.byType(BackdropFilter), findsNothing);
        expect(
          tester.getTopLeft(messageTile('m32')).dy,
          greaterThanOrEqualTo(tester.getBottomLeft(find.byKey(const ValueKey('chat-top-fade'))).dy),
        );
        await scrollToFirst(tester);
        final first = tester.getRect(messageTile('m1'));
        final fade = tester.getRect(find.byKey(const ValueKey('chat-top-fade')));
        expect(first.top, greaterThanOrEqualTo(fade.bottom), reason: 'first message under the fade, composer gap $gap');
        expect(first.bottom, lessThanOrEqualTo(tester.getTopLeft(find.byType(Composer)).dy));
        expect(gap, inInclusiveRange(0, 16), reason: 'gap from the last bubble to the composer');
        await tester.tap(find.byKey(const ValueKey('to-bottom')));
        await tester.pumpAndSettle();
        expect(composerGap(tester, 'm32'), closeTo(gap, 0.1));
      });
    }
  }

  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('fade follows a growing composer and keeps history visible underneath in ${theme.name}', (tester) async {
      final hub = ChatHub()..fillChat(32);
      await pumpApp(tester, const Size(410, 920), hub: hub, theme: theme);
      final fade = find.byKey(const ValueKey('chat-bottom-fade'));
      final initial = tester.getSize(fade).height;
      final list = find.byKey(const PageStorageKey('chat'));
      final composer = find.byType(Composer);
      final box = tester.widget<Container>(find.descendant(of: composer, matching: find.byType(Container)).first);
      expect((box.decoration! as ShapeDecoration).color!.a, 1);
      expect(tester.getBottomLeft(fade).dy, 920);
      tester.widget<ListView>(list).controller!.jumpTo(40);
      await tester.pumpAndSettle();
      expect(tester.getRect(messageTile('m32')).overlaps(tester.getRect(composer)), isTrue);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/chat-dim-${theme.name}.png'));
      tester.widget<ListView>(list).controller!.jumpTo(0);
      await tester.enterText(find.byKey(const ValueKey('draft')), '하나\n둘\n셋\n넷');
      await tester.pumpAndSettle();
      expect(tester.getSize(fade).height, greaterThan(initial));
      expect(composerGap(tester, 'm32'), inInclusiveRange(0, 16));
      expect(tester.getBottomLeft(list).dy, tester.getBottomLeft(fade).dy);
    });
  }

  testWidgets('older page button and first loaded message clear the floating header', (tester) async {
    final hub = ChatHub();
    hub.fillChat(51);
    await pumpApp(tester, const Size(410, 920), hub: hub);
    await scrollToFirst(tester);
    final older = find.text('이전 메시지 보기');
    final edge = tester.getBottomLeft(find.byKey(const ValueKey('chat-top-fade'))).dy;
    expect(tester.getTopLeft(older).dy, greaterThanOrEqualTo(edge));
    await tester.tap(older);
    await tester.pumpAndSettle();
    await scrollToFirst(tester);
    expect(older, findsNothing);
    expect(tester.getTopLeft(messageTile('m1')).dy, greaterThanOrEqualTo(edge));
  });

  testWidgets('update banner leaves both ends accessible as the landscape keyboard opens and closes', (tester) async {
    final hub = ChatHub()
      ..fillChat(32)
      ..release = AppRelease(versionName: '0.2.0', versionCode: 100, sha256: '0' * 64, size: 1024);
    final state = await pumpApp(tester, const Size(920, 410), hub: hub, installer: FakeInstaller(28, ''));
    addTearDown(tester.view.resetViewInsets);
    await tester.runAsync(state.updates.checkUpdate);
    await tester.pumpAndSettle();
    final banner = find.byKey(const ValueKey('update-banner'));
    expect(banner, findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    await tester.pumpAndSettle();
    expect(banner, findsNothing);
    expect(composerGap(tester, 'm32'), inInclusiveRange(0, 16));
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(composerGap(tester, 'm32'), inInclusiveRange(0, 16));
    await scrollToFirst(tester);
    expect(tester.getTopLeft(messageTile('m1')).dy, greaterThanOrEqualTo(tester.getBottomLeft(banner).dy));
  });

  testWidgets('a single chat message stays against the composer', (tester) async {
    final hub = ChatHub()..fillChat(1);
    await pumpApp(tester, const Size(410, 920), hub: hub);
    expect(composerGap(tester, 'm1'), inInclusiveRange(0, 16));
  });

  testWidgets('unfolded portrait puts choices below the question and keeps the draft across tasks and rotation', (tester) async {
    final state = await pumpApp(tester, const Size(880, 900), hub: ChatHub(), draft: '쓰던 말');
    final question = find.textContaining('어느 버전', findRichText: true).first;
    final send = find.byKey(const ValueKey('send'));
    for (final label in ['첫 번째', '두 번째', '직접 입력']) {
      final option = find.text(label);
      expect(tester.getTopLeft(option).dy, greaterThan(tester.getBottomLeft(question).dy));
      expect(tester.getBottomLeft(option).dy, lessThan(tester.getTopLeft(send).dy));
    }
    for (final tab in [AppTab.tasks, AppTab.chat]) {
      state.selectTab(tab);
      await tester.pumpAndSettle();
    }
    setSize(tester, const Size(900, 880));
    await tester.pumpAndSettle();
    expect(find.text('쓰던 말'), findsOneWidget);
  });

  testWidgets('button closes the question and the owner sees the answer', (tester) async {
    final hub = ChatHub();
    await pumpApp(tester, const Size(410, 920), hub: hub);
    expect(find.text('메시지 확인 중'), findsOneWidget);
    await tester.tap(find.text('두 번째'));
    await tester.pumpAndSettle();
    expect(hub.actions.single['indices'], [1]);
    expect(find.text('✓ 두 번째'), findsOneWidget);
    expect(find.text('첫 번째'), findsNothing);
  });
  testWidgets('text reply is scoped to the question, not the draft', (tester) async {
    final hub = ChatHub();
    final state = await pumpApp(tester, const Size(880, 900), hub: hub, draft: '쓰던 말');
    await tester.tap(find.text('직접 입력'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '다른 버전');
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(state.chat.draft, '쓰던 말');
    expect(hub.actions.single['text'], '다른 버전');
    expect(find.text('✓ 다른 버전'), findsOneWidget);
  });
  testWidgets('feed newest first, thread keeps its draft through folding, chat stays separate', (tester) async {
    final hub = ChatHub();
    final state = await pumpApp(tester, const Size(410, 920), hub: hub, draft: '메인 채팅용');
    await tester.tap(find.byTooltip('메뉴'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('channel-design')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('channel-alerts')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('draft')), findsNothing);
    double top(String text) => tester.getTopLeft(find.textContaining(text, findRichText: true).first).dy;
    expect(top('내일 오전 회의'), lessThan(top('새 메일')));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(state.chat.roomId, 'chat');
    setSize(tester, const Size(880, 900));
    await tester.pumpAndSettle();
    expect(find.text('겨울 산책 영상'), findsNothing);
    expect(find.text('레시피'), findsOneWidget);
    await tester.tap(find.text('영상-제작'));
    await tester.pumpAndSettle();
    expect(find.text('검수대기'), findsOneWidget);
    expect(find.text('버섯 크림 파스타'), findsNothing);
    expect(find.byKey(const ValueKey('draft')), findsNothing);
    expect(state.chat.chatError, isNull);
    await tester.tap(find.text('겨울 산책 영상'));
    await tester.pumpAndSettle();
    expect(state.chat.draft, isEmpty);
    await tester.enterText(find.byKey(const ValueKey('draft')), '확인했어요');
    setSize(tester, const Size(410, 920));
    await tester.pumpAndSettle();
    expect(find.text('확인했어요'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('send')));
    await tester.pumpAndSettle();
    expect(hub.actions.single, {'room': 'walk', 'command': 'send', 'text': '확인했어요'});
    expect(hub.sent, isEmpty);
    await tester.tap(find.byTooltip('글 목록으로'));
    await tester.pumpAndSettle();
    expect(state.chat.roomId, 'videos');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(state.chat.roomId, 'chat');
    await tester.pumpAndSettle();
    expect(state.chat.draft, '메인 채팅용');
  });
  testWidgets('new channels appear on sync, groups collapse, empty forums accept no messages', (tester) async {
    final hub = ChatHub();
    final state = await pumpApp(tester, const Size(880, 900), hub: hub);
    hub.contract['channels'].addAll([
      {'id': 'new', 'kind': 'chat', 'title': '새 대화'},
      {'id': 'books', 'kind': 'forum', 'title': '독서 기록'},
    ]);
    await state.chat.syncChat();
    await tester.pumpAndSettle();
    expect(find.text('새 대화'), findsOneWidget);
    await tester.tap(find.text('채널'));
    await tester.pumpAndSettle();
    expect(find.text('새 대화'), findsNothing);
    expect(find.text('독서 기록'), findsNothing);
    await tester.tap(find.text('채널'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('독서 기록'));
    await tester.pumpAndSettle();
    expect(find.text('아직 글이 없어요'), findsOneWidget);
    expect(state.chat.chatError, isNull);
    expect(find.byKey(const ValueKey('draft')), findsNothing);
    hub.contract['rooms'].add({'id': 'book', 'title': '첫 독서', 'forum': 'books', 'tags': []});
    await state.chat.syncChat();
    await tester.pumpAndSettle();
    expect(find.text('첫 독서'), findsOneWidget);
    expect(find.text('겨울 산책 영상'), findsNothing);
  });

  testWidgets('recipe list survives rotation, a notification opens the post and parent navigation restores its forum', (tester) async {
    final hub = ChatHub();
    for (var n = 2; n <= 20; n++) {
      hub.contract['rooms'].add({'id': 'recipe-$n', 'title': '레시피 $n', 'forum': 'recipe', 'tags': []});
    }
    final state = await pumpApp(tester, const Size(320, 780), hub: hub);
    await tester.tap(find.byTooltip('메뉴'));
    await tester.pumpAndSettle();
    expect(find.text('버섯 크림 파스타'), findsNothing);
    await tester.tap(find.text('레시피'));
    await tester.pumpAndSettle();
    expect(find.text('글 20개'), findsOneWidget);
    expect(find.text('겨울 산책 영상'), findsNothing);
    expect(find.text('버섯 크림 파스타'), findsOneWidget);
    final list = find.byKey(const PageStorageKey('forum-recipe'));
    await tester.drag(list, const Offset(0, -450));
    await tester.pumpAndSettle();
    setSize(tester, const Size(920, 410));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('레시피 7')).dy, lessThan(220));
    state.chat.openRoom('pasta');
    await tester.pumpAndSettle();
    expect(state.chat.activeChannel?.id, 'recipe');
    expect(find.textContaining('버섯을 볶아요', findRichText: true), findsOneWidget);
    setSize(tester, const Size(1200, 800));
    await tester.pumpAndSettle();
    expect(list, findsOneWidget);
    expect(find.byKey(const ValueKey('draft')), findsOneWidget);
    state.chat.backToParent();
    await tester.pumpAndSettle();
    expect(state.chat.roomId, 'recipe');
    expect(find.byKey(const ValueKey('draft')), findsNothing);
  });

  test('legacy rooms remain grouped if the hub rolls back', () {
    final old = ChatHub().contract..remove('channels');
    final result = RoomDirectory.fromJson(old);
    expect(result.channels.where((c) => c.isForum).map((c) => c.id), unorderedEquals(['videos', 'recipe']));
    expect(result.channels.any((c) => c.id == 'walk'), isFalse);
  });

  testWidgets('login uses obscured fields and leaves no value on the card', (tester) async {
    final hub = ChatHub();
    final Json card = hub.contract['pages']['chat']['messages'][0];
    card.remove('question');
    card['login'] = {
      'fields': [
        {'name': 'code', 'label': '코드'},
      ],
    };
    await pumpApp(tester, const Size(410, 920), hub: hub);
    await tester.tap(find.text('비공개 입력'));
    await tester.pumpAndSettle();
    final input = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
    expect(tester.widget<TextField>(input).obscureText, isTrue);
    await tester.enterText(input, 'dummy');
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(hub.actions.single['values'], {'code': 'dummy'});
    expect(find.textContaining('dummy'), findsNothing);
    expect(find.text('✓ 입력 완료'), findsOneWidget);
  });
  test('HTTP adapter reads exported room contract and sends owner actions only', () async {
    final fixture = ChatHub().contract;
    final repo = HttpHubRepository(
      await mockHub((request) async {
        if (request.method == 'POST') {
          expect(request.headers['X-Modori-App'], '1');
          expect(request.url.path, '/v1/rooms/walk/send');
          expect(jsonDecode(utf8.decode(request.bodyBytes)), {'text': '테스트'});
          return http.Response('{}', 200);
        }
        final data = request.url.path == '/v1/rooms' ? fixture : fixture['pages']['chat'];
        return http.Response.bytes(utf8.encode(jsonEncode(data)), 200);
      }),
    );
    expect((await repo.directory()).rooms.first.title, '겨울 산책 영상');
    expect((await repo.messages('chat')).messages.single.question!['key'], 'preview');
    await repo.action('walk', 'send', {'text': '테스트'});
  });
}
