import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/presentation/share_inbox.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/core/network/repository.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

class _Hub extends ChatHub implements LibraryApi {
  @override
  Future<List<Json>> schedules() async => [
    {'title': '주간 확인', 'kind': 'agent', 'intervalSeconds': 300, 'at': '2026-12-13T22:00:00Z', 'label': 'com.example.test', 'note': 'ok'},
    {'title': '결제일', 'kind': 'reminder', 'at': '2026-12-14T10:00:00Z', 'note': '테스트'},
  ];
  @override
  Future<List<Json>> memories(String query) async => [
    if (query.isEmpty) {'file': 'system/human.md', 'title': '기본', 'snippet': '제목'},
    {'file': 'notes/여행.md', 'title': '여행', 'snippet': '부산 바다'},
  ];
  @override
  Future<String> memory(String file) async => '# 여행\n\n**부산 바다**\n\n![외부 이미지](https://example.org/a.png)';
}

void main() {
  testWidgets('Mac library opens over the current channel and can prepare a correction', (tester) async {
    final state = await pumpApp(tester, const Size(900, 680), hub: _Hub()..fillChat(1));
    state.chat.openRoom('english');
    await tester.pumpAndSettle();
    await tester.tap(find.text('자동으로 하는 일'));
    await tester.pumpAndSettle();
    expect(find.text('주간 확인'), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(state.chat.roomId, 'english');
    await tester.tap(find.text('기억 보기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('여행'));
    await tester.pumpAndSettle();
    expect(find.text('부산 바다', findRichText: true), findsWidgets);
    await tester.tap(find.text('고쳐 달라고 하기').last);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(state.chat.draft, '[기억 수정] notes/여행.md: ');
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('settings ignores drawer swipes, closing it restores chat and library navigation', (tester) async {
    final state = await pumpApp(tester, const Size(410, 920), hub: _Hub()..fillChat(1));
    Future<void> swipe({bool opens = true}) async {
      await tester.dragFrom(const Offset(100, 450), const Offset(240, 4));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), opens ? findsOneWidget : findsNothing);
    }

    await swipe();
    await tester.tap(find.byTooltip('설정'));
    await tester.pumpAndSettle();
    await swipe(opens: false);
    await tester.dragFrom(const Offset(370, 450), const Offset(-240, 4));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
    await tester.tap(find.byKey(const ValueKey('settings-done')));
    await tester.pumpAndSettle();
    await swipe();
    await tester.tap(find.text('기억 보기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('여행'));
    await tester.pumpAndSettle();
    await swipe(opens: false);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await swipe();
    await tester.tap(find.byKey(const ValueKey('channel-english')));
    await tester.pumpAndSettle();
    expect(state.chat.roomId, 'english');
    expect(find.byType(Drawer), findsNothing);
    expect(find.byKey(const ValueKey('settings-done')), findsNothing);
    expect(find.byType(SearchBar), findsNothing);
  });

  for (final size in [const Size(360, 800), const Size(880, 940), const Size(920, 410)]) {
    testWidgets('drawer, KST, search, markdown and unsent correction $size', (tester) async {
      final hub = _Hub()..fillChat(1);
      final state = await pumpApp(tester, size, hub: hub);
      Future<void> open(String label) async {
        if (size.width < 700) {
          await tester.tap(find.byTooltip('메뉴'));
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(find.text(label));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await open('자동으로 하는 일');
      for (final key in ['tabbar', 'rail', 'mac-channel-tabs']) {
        expect(find.byKey(ValueKey(key), skipOffstage: false), findsNothing);
      }
      expect(find.textContaining('12월 14일 (월) 07:00 예상'), findsOneWidget);
      expect(find.textContaining('19:00'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await open('기억 보기');
      expect(find.text('기본'), findsOneWidget);
      await tester.enterText(find.descendant(of: find.byType(SearchBar), matching: find.byType(TextField)), '바다');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('기본'), findsNothing);
      await tester.tap(find.text('여행'));
      await tester.pumpAndSettle();
      expect(find.text('부산 바다', findRichText: true), findsWidgets);
      await tester.tap(find.text('고쳐 달라고 하기'));
      await tester.pumpAndSettle();
      expect(state.chat.roomId, 'chat');
      expect(state.chat.draft, '[기억 수정] notes/여행.md: ');
      expect(tester.widget<TextField>(find.byKey(const ValueKey('draft'))).controller!.text, state.chat.draft);
      expect(hub.actions, isEmpty);
    });
  }

  testWidgets('launch and subsequent shares append once to chat with attachments, never send', (tester) async {
    final hub = _Hub()..fillChat(1);
    final state = await pumpApp(tester, const Size(390, 820), hub: hub, draft: '기존');
    state.chat.openRoom('english');
    await tester.pumpAndSettle();
    final queue = <Json>[
      {
        'text': 'https://example.org',
        'files': [
          {'name': '문서.pdf', 'path': '/tmp/doc.pdf'},
          {'name': '기록.txt', 'path': '/tmp/doc.txt'},
        ],
      },
    ];
    final messenger = tester.binding.defaultBinaryMessenger;
    const channel = ShareInbox.channel;
    messenger.setMockMethodCallHandler(channel, (call) async => queue.isEmpty ? null : queue.removeAt(0));
    final inbox = ShareInbox();
    addTearDown(() {
      inbox.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    });
    final errors = <String?>[];
    inbox.start(state, errors.add);
    await tester.pumpAndSettle();
    expect(state.chat.roomId, 'chat');
    expect(state.chat.draft, '기존\nhttps://example.org');
    expect(state.chat.attachments.map((file) => file.name), ['문서.pdf', '기록.txt']);
    expect(state.chat.linkedDraft, '${state.chat.draft}\uFFFC\uFFFC');
    queue.add({'text': '다음', 'files': []});
    await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(const MethodCall('available')), (_) {});
    await tester.pumpAndSettle();
    expect(state.chat.draft, '기존\nhttps://example.org\n다음');
    expect(errors, [null, null]);
    expect(tester.widget<TextField>(find.byKey(const ValueKey('draft'))).controller!.text, '기존\nhttps://example.org\uFFFC\uFFFC\n다음');
    expect(hub.actions, isEmpty);
  });
}
