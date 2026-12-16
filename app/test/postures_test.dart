import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/state/app_state.dart';

import 'support/fake_hub.dart';

// Fold postures in logical px: cover portrait, cover landscape, unfolded portrait/landscape.
const postures = {
  'cover-portrait': Size(410, 920),
  'cover-landscape': Size(920, 410),
  'unfolded-portrait': Size(880, 900),
  'unfolded-landscape': Size(900, 880),
};

Future<void> capture(WidgetTester tester, String name) async {
  final app = find.byType(MaterialApp);
  final context = tester.element(app);
  await tester.runAsync(() async {
    for (final partner in ['sky', 'sea']) {
      await precacheImage(partnerImage(partner), context);
    }
  });
  await tester.pumpAndSettle();
  await expectLater(app, matchesGoldenFile('goldens/$name'));
}

void main() {
  for (final MapEntry(key: name, value: size) in postures.entries) {
    for (final theme in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('chat $name ${theme.name}', (tester) async {
        await pumpApp(tester, size, theme: theme, draft: '내일 오전 일정 정리해 줘');
        await capture(tester, 'chat-$name-${theme.name}.png');
      });

      testWidgets('tasks $name ${theme.name}', (tester) async {
        final state = await pumpApp(tester, size, theme: theme);
        state.selectTab(AppTab.tasks);
        await tester.pumpAndSettle();
        await capture(tester, 'tasks-$name-${theme.name}.png');
      });

      testWidgets('task detail $name ${theme.name}', (tester) async {
        final state = await pumpApp(tester, size, theme: theme);
        state.selectTab(AppTab.tasks);
        state.work.selectTask('mcp:lane-news');
        await tester.pumpAndSettle();
        await capture(tester, 'detail-$name-${theme.name}.png');
      });
    }
  }

  for (final (name, size, mode) in [
    ('phone', const Size(410, 920), ThemeMode.light),
    ('unfolded', const Size(880, 900), ThemeMode.dark),
    ('landscape', const Size(920, 410), ThemeMode.light),
  ]) {
    testWidgets('forum $name', (tester) async {
      final state = await pumpApp(tester, size, theme: mode);
      state.chat.openRoom('videos');
      await tester.pumpAndSettle();
      await capture(tester, 'forum-$name.png');
    });
  }

  testWidgets('portrait puts tabs below the pane and wide windows keep the sidebar', (tester) async {
    for (final MapEntry(key: name, value: size) in postures.entries) {
      await pumpApp(tester, size);
      final phone = name == 'cover-portrait';
      final portrait = name.endsWith('-portrait');
      expect(find.byKey(const ValueKey('tabbar')), portrait ? findsOneWidget : findsNothing, reason: name);
      expect(find.byKey(const ValueKey('rail')), portrait ? findsNothing : findsOneWidget, reason: name);
      expect(find.byKey(const ValueKey('sidebar')), phone ? findsNothing : findsOneWidget, reason: name);
    }
  });

  testWidgets('1200 wide shows the task list and its detail side by side', (tester) async {
    final state = await pumpApp(tester, const Size(1200, 880));
    state.selectTab(AppTab.tasks);
    state.work.selectTask('mcp:lane-news');
    await tester.pumpAndSettle();
    expect(find.text('완료 검사'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('lane-running')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('task-mcp:lane-usage')), findsOneWidget);
  });

  testWidgets('the chat is only the owner and Modori, and needs-input tasks sit in 확인 필요', (tester) async {
    final state = await pumpApp(tester, postures['cover-portrait']!);
    expect(find.text('오늘 저녁 7시에 운동 알림 맞춰 줘'), findsOneWidget);
    expect(find.text('이번 주 일정 정리해 줘'), findsNothing, reason: "Muse's request is not part of the owner's chat");
    state.selectTab(AppTab.tasks);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('확인 필요 2개'), findsOneWidget);
    final review = find.byKey(const ValueKey('lane-review'));
    final photo = find.byKey(const ValueKey('task-mcp:lane-photo'));
    expect(tester.getTopLeft(review).dy, lessThan(tester.getTopLeft(photo).dy));
    expect(tester.getTopLeft(review).dx, lessThan(tester.getTopLeft(find.byKey(const ValueKey('lane-running'))).dx));
    expect(find.byKey(const ValueKey('task-mcp:lane-messenger')), findsNothing, reason: 'done work has its own column');
    await tester.tap(find.byKey(const ValueKey('lane-done')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('task-mcp:lane-messenger')), findsOneWidget);
  });
}
