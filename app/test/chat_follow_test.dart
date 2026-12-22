import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/features/chat/presentation/chat.dart' show Composer;
import 'package:modori/features/chat/presentation/message.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/features/chat/domain/conversations.dart';

import 'conversations_test.dart' show MotionHub, messageTile;
import 'support/fake_hub.dart';

class _LiveHub extends MotionHub implements OwnerReads {
  final reads = <int>[];

  @override
  Future<void> markRead(String room, int seq) async {
    reads.add(seq);
    chat['readSeq'] = seq;
    chat['unreadCount'] = 0;
  }

  void post(String text) {
    append(text);
    chat['unreadCount'] = chat['lastReply'] - chat['readSeq'];
    events.add(ScreenChange.chat);
  }
}

void main() {
  const desktop = Size(1200, 780);
  final mac = TargetPlatformVariant.only(TargetPlatform.macOS);
  final list = find.byKey(const PageStorageKey('chat'));
  ScrollController controller(WidgetTester tester) => tester.widget<ListView>(list).controller!;

  testWidgets('catch-up builds only a viewport even on the first animation frame', (tester) async {
    final hub = MotionHub()..fillChat(1);
    final app = await pumpApp(tester, const Size(360, 740), hub: hub);
    addTearDown(app.dispose);
    for (int i = 0; i < 49; i++) {
      hub.append('수신 메시지 $i');
    }
    await app.chat.syncChat(force: true);
    await tester.pump();
    expect(app.chat.messages, hasLength(50));
    expect(find.byType(MessageTile).evaluate().length, inInclusiveRange(1, 24));
    expect(imageCache.maximumSizeBytes, 16 << 20);
    await tester.pumpAndSettle();
  });

  testWidgets('minimizing removes the history and preserves the composer draft', (tester) async {
    final hub = MotionHub()..fillChat(8);
    final app = await pumpApp(tester, desktop, hub: hub);
    addTearDown(app.dispose);
    await tester.enterText(find.byType(EditableText), '이어 쓸 초안');
    Future<void> minimize(bool value) async {
      const channel = MacTitleRow.channel;
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('minimized', value)),
        (_) {},
      );
      await tester.pumpAndSettle();
    }
    await minimize(true);
    expect(list, findsNothing);
    expect(imageCache.liveImageCount, 0);
    await minimize(false);
    expect(list, findsOneWidget);
    expect(find.text('이어 쓸 초안'), findsOneWidget);
  }, variant: mac);

  testWidgets('Mac keeps syncing behind another app and while hidden without marking messages read', (tester) async {
    final hub = _LiveHub()..fillChat(2);
    hub.chat.addAll({'readSeq': 2, 'lastReply': 2, 'unreadCount': 0});
    final s = await pumpApp(tester, desktop, hub: hub);
    addTearDown(s.dispose);
    for (final lifecycle in [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
      tester.binding.handleAppLifecycleStateChanged(lifecycle);
      await tester.pump();
      expect(s.active, isFalse);
      if (lifecycle == AppLifecycleState.hidden) {
        expect(list, findsNothing);
        expect(imageCache.currentSizeBytes, 0);
      } else {
        expect(list, findsOneWidget);
      }
      expect(hub.events.hasListener, isTrue);
      await tester.runAsync(() async {
        hub.post(lifecycle.name);
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pumpAndSettle();
      expect(s.chat.messages.first.text, lifecycle.name);
      expect(hub.reads, isEmpty);
    }
    expect(s.chat.channelUnreadCount('chat'), 2);
    hub.append('missed while disconnected');
    hub.chat['unreadCount'] = 3;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(s.chat.messages.first.text, 'missed while disconnected');
    expect(hub.reads.last, 5);
  }, variant: mac);

  testWidgets('Mac opened in background receives messages before the first lifecycle event and catches up on focus', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(MacTitleRow.channel, (call) async => call.method == 'isKey' ? false : null);
    final hub = _LiveHub()..fillChat(2);
    hub.chat.addAll({'readSeq': 2, 'lastReply': 2, 'unreadCount': 0});
    final state = await pumpApp(tester, desktop, hub: hub);
    addTearDown(state.dispose);
    expect(state.active, isFalse);
    await tester.runAsync(() async {
      hub.post('백그라운드 수신');
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    expect(messageTile('m3'), findsOneWidget);
    expect(hub.reads, isEmpty);
    hub.append('복귀 시 최신 글');
    hub.chat['unreadCount'] = 2;
    await messenger.handlePlatformMessage(
      MacTitleRow.channel.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('keyChanged', true)),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(state.active, isTrue);
    expect(messageTile('m4'), findsOneWidget);
    expect(hub.reads.last, 4);
  }, variant: mac);

  testWidgets('Android still cancels the foreground event stream in the background', (tester) async {
    final hub = MotionHub()..fillChat(2);
    final s = await pumpApp(tester, const Size(410, 900), hub: hub);
    addTearDown(s.dispose);
    s.setActive(false);
    expect(hub.events.hasListener, isFalse);
    s.setActive(true);
    expect(hub.events.hasListener, isTrue);
  });

  testWidgets('an incoming reply smoothly makes room even at zero scroll offset', (tester) async {
    final hub = MotionHub()..fillChat(32);
    final state = await pumpApp(tester, const Size(410, 860), hub: hub);
    final previous = messageTile('m32');
    final y = tester.getTopLeft(previous).dy;
    hub.append('새 답장');
    await state.chat.syncChat();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    final during = tester.getTopLeft(previous).dy;
    await tester.pumpAndSettle();
    expect(during, inExclusiveRange(tester.getTopLeft(previous).dy, y));
    expect(controller(tester).offset, 0);
  });

  for (final platform in [TargetPlatform.macOS, TargetPlatform.android]) {
    final size = platform == TargetPlatform.macOS ? desktop : const Size(410, 860);
    testWidgets('near the bottom messages, streaming edits and status follow smoothly', (tester) async {
      final hub = MotionHub()..fillChat(32);
      final s = await pumpApp(tester, size, hub: hub);
      final scroll = controller(tester);
      scroll.jumpTo(60);
      await tester.pumpAndSettle();
      hub.append('시작');
      await s.chat.syncChat();
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(scroll.offset, inExclusiveRange(0, 60));
      await tester.pumpAndSettle();
      expect(scroll.offset, 0);
      scroll.jumpTo(48);
      await tester.pumpAndSettle();
      hub.contract['pages']['chat']['messages'].first['text'] = '긴 답변입니다. ' * 22;
      await s.chat.syncChat(force: true);
      await tester.pumpAndSettle();
      expect(scroll.offset, 0);
      scroll.jumpTo(55);
      await tester.pumpAndSettle();
      hub.chat.addAll({'typing': true, 'status': '확인 중'});
      await s.chat.syncChat();
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(scroll.offset, 0);
      expect(find.byKey(const ValueKey('progress-pill')), findsOneWidget);
    }, variant: TargetPlatformVariant.only(platform));

    testWidgets('history stays at the same line until chip, manual return or send', (tester) async {
      final hub = MotionHub()..fillChat(32);
      final state = await pumpApp(tester, size, hub: hub);
      final scroll = controller(tester);
      scroll.jumpTo(410);
      await tester.pumpAndSettle();
      final anchor = messageTile(isMac ? 'm20' : 'm24');
      final before = tester.getRect(anchor);
      hub.chat.addAll({'typing': true, 'status': '확인 중'});
      await state.chat.syncChat();
      await tester.pumpAndSettle();
      expect(tester.getRect(anchor), before);
      // What the assistant is doing stays in sight above the composer.
      final pill = tester.getRect(find.byKey(const ValueKey('progress-pill')));
      expect(find.text('확인 중').hitTestable(), findsOneWidget);
      expect(tester.getRect(find.byType(Composer)).top - pill.bottom, inInclusiveRange(0, 16));
      hub.chat.addAll({'typing': false, 'status': null});
      hub.contract['pages']['chat']['messages'].first['text'] = '실시간 변경 ' * 200;
      await state.chat.syncChat(force: true);
      await tester.pumpAndSettle();
      expect(tester.getRect(anchor), before);
      expect(find.text('메시지 수정됨'), findsOneWidget);
      hub.append('첫 번째');
      await state.chat.syncChat();
      await tester.pumpAndSettle();
      expect(find.text('새 메시지 1개'), findsOneWidget);
      hub.contract['pages']['chat']['messages'].first['text'] = '내용 추가 ' * 400;
      await state.chat.syncChat(force: true);
      await tester.pumpAndSettle();
      expect(find.text('새 메시지 1개'), findsOneWidget);
      expect(tester.getRect(anchor), before);
      hub.append('두 번째');
      hub.append('세 번째');
      await state.chat.syncChat();
      await tester.pumpAndSettle();
      expect(tester.getRect(anchor), before);
      expect(scroll.offset, 410);
      await tester.tap(find.text('새 메시지 3개'));
      await tester.pumpAndSettle();
      expect(scroll.offset, 0);
      expect(messageTile('m35'), findsOneWidget);
      expect(find.textContaining('새 메시지 '), findsNothing);
      scroll.jumpTo(190);
      await tester.pumpAndSettle();
      hub.append('네 번째');
      await state.chat.syncChat();
      await tester.pumpAndSettle();
      expect(find.text('새 메시지 1개'), findsOneWidget);
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      expect(messageTile('m36'), findsOneWidget);
      expect(find.textContaining('새 메시지 '), findsNothing);
      scroll.jumpTo(170);
      await tester.pumpAndSettle();
      hub.append('다섯 번째');
      await state.chat.syncChat();
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('draft')), '답장');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('send')));
      await tester.pumpAndSettle();
      expect(scroll.offset, 0);
      expect(messageTile('m38'), findsOneWidget);
      expect(find.textContaining('새 메시지 '), findsNothing);
    }, variant: TargetPlatformVariant.only(platform));
  }
}
