import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/chat/presentation/chat.dart';
import 'package:modori/features/settings/presentation/settings.dart';
import 'package:modori/features/navigation/presentation/shell.dart';

import 'support/fake_hub.dart';

void main() {
  for (final size in [const Size(410, 920), const Size(880, 900), const Size(1200, 840)]) {
    testWidgets('chat fills the window without tabs and system back goes home $size', (tester) async {
      final state = await pumpApp(tester, size, draft: '저장한 초안');
      expect(find.text('승인'), findsNothing);
      expect(size.height - tester.getRect(find.byType(Composer)).bottom, size.width > size.height ? 20 : 12);
      state.selectTab(AppTab.tasks);
      await tester.pumpAndSettle();
      expect(state.chat.roomId, 'chat');
      expect(find.text('작업 추가…'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(state.atHome, isTrue);
      for (final id in ['sky', 'sea', 'english', 'recipe', 'videos', 'pasta', 'alerts']) {
        expect(state.atHome, isTrue);
        state.chat.openRoom(id);
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(state.atHome, isTrue);
        expect(state.chat.draft, '저장한 초안');
      }
    });
  }
  testWidgets('back dismisses a swiped drawer before leaving each pane', (tester) async {
    final state = await pumpApp(tester, const Size(410, 920));
    for (final tab in [AppTab.tasks, AppTab.chat]) {
      state.selectTab(tab);
      await tester.pumpAndSettle();
      await tester.dragFrom(const Offset(104, 430), const Offset(228, 1));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsNothing);
      expect(state.tab, tab);
    }
  });

  testWidgets('a focused editor consumes back before the root hands it to Android', (tester) async {
    await pumpApp(tester, const Size(410, 920));
    final calls = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.tap(find.byKey(const ValueKey('draft')));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus, isFalse);
    expect(calls, isNot(contains('SystemNavigator.pop')));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(calls, contains('SystemNavigator.pop'));
  });
  testWidgets('settings returns to chat, removes size and exposes cache and preview preferences', (tester) async {
    final s = await pumpApp(tester, const Size(410, 920));
    s.selectTab(AppTab.tasks);
    await tester.pumpAndSettle();
    showSettings(tester.element(find.byType(AppShell)));
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('settings-search'));
    await tester.enterText(search, '크기');
    await tester.pumpAndSettle();
    expect(find.text('화면 크기 표시'), findsNothing);
    expect(find.text('글자 크기'), findsOneWidget);
    await tester.enterText(search, '캐시');
    await tester.pumpAndSettle();
    await tester.tap(find.text('이미지 캐시 비우기'));
    await tester.enterText(search, '알림');
    await tester.pumpAndSettle();
    expect(find.text('알림 미리보기'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(s.atHome, isTrue);
  });
}
