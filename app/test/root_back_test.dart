import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/features/settings/presentation/settings.dart';
import 'package:modori/features/navigation/presentation/shell.dart';

import 'support/fake_hub.dart';

void main() {
  for (final size in [const Size(410, 920), const Size(880, 900), const Size(1200, 840)]) {
    testWidgets('Modori has three persistent tabs and system back goes home $size', (tester) async {
      final state = await pumpApp(tester, size, draft: '저장한 초안');
      final tabs = find.byKey(ValueKey(size.width > size.height ? 'rail' : 'tabbar'));
      final origin = tester.getRect(tabs);
      final group = tester.element(tabs);
      for (final tab in [AppTab.tasks, AppTab.approvals, AppTab.chat, AppTab.approvals, AppTab.tasks]) {
        await tester.tap(find.byKey(ValueKey('tab-${tab.name}')));
        await tester.pumpAndSettle();
        expect(tester.element(tabs), same(group));
        expect(tester.getRect(tabs), origin);
        expect(state.tab, tab);
        expect(state.chat.roomId, 'chat');
        expect(tester.widget<SlidingHighlight>(find.descendant(of: tabs, matching: find.byType(SlidingHighlight))).selected, tab.index);
        for (final entry in AppTab.values) {
          expect(find.byKey(ValueKey('tab-${entry.name}')), findsOneWidget);
        }
      }
      for (final tab in [AppTab.tasks, AppTab.approvals]) {
        state.selectTab(tab);
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(state.atHome, isTrue);
      }
      for (final id in ['sky', 'sea', 'english', 'recipe', 'videos', 'pasta', 'alerts']) {
        expect(state.atHome, isTrue);
        expect(find.byKey(const ValueKey('tab-tasks')), findsOneWidget);
        expect(find.byKey(const ValueKey('tab-approvals')), findsOneWidget);
        state.chat.openRoom(id);
        await tester.pumpAndSettle();
        for (final key in ['tabbar', 'rail', 'tab-chat', 'tab-tasks', 'tab-approvals']) {
          expect(find.byKey(ValueKey(key)), findsNothing);
        }
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(state.atHome, isTrue);
        expect(state.chat.draft, '저장한 초안');
      }
    });
  }
  testWidgets('back dismisses a swiped drawer before leaving each tab', (tester) async {
    final state = await pumpApp(tester, const Size(410, 920));
    for (final tab in [AppTab.tasks, AppTab.approvals, AppTab.chat]) {
      await tester.tap(find.byKey(ValueKey('tab-${tab.name}')));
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
    s.selectTab(AppTab.approvals);
    await tester.pumpAndSettle();
    showSettings(tester.element(find.byType(AppShell)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tabbar')), findsNothing);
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
