import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/presentation/share_inbox.dart';
import 'package:modori/features/chat/domain/conversations.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

void main() {
  testWidgets('settings ignores drawer swipes, closing it restores chat navigation', (tester) async {
    final state = await pumpApp(tester, const Size(410, 920), hub: ChatHub()..fillChat(1));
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
    await tester.tap(find.byKey(const ValueKey('channel-english')));
    await tester.pumpAndSettle();
    expect(state.chat.roomId, 'english');
    expect(find.byType(Drawer), findsNothing);
    expect(find.byKey(const ValueKey('settings-done')), findsNothing);
  });

  testWidgets('launch and subsequent shares append once to chat with attachments, never send', (tester) async {
    final hub = ChatHub()..fillChat(1);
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
