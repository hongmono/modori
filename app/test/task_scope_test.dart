import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/ui/theme.dart';

import 'support/fake_hub.dart';

Future<void> openSettings(WidgetTester tester) async {
  await tester.tap(find.byTooltip('메뉴').first);
  await tester.pumpAndSettle();
  await tester.tap(find.descendant(of: find.byKey(const ValueKey('sidebar')), matching: find.byTooltip('설정')));
  await tester.pumpAndSettle();
}

class _QuietHub extends FixtureHub {
  @override
  Future<List<Task>> tasks() async => [
    for (final t in await super.tasks())
      if (!t.needsInput) t,
  ];
}

void main() {
  final later = DateTime.utc(2026, 12, 20, 3);

  testWidgets('오늘 keeps what moved today and what still waits; 전체 has everything', (tester) async {
    final state = await pumpApp(tester, const Size(410, 920), now: later);
    state.selectTab(AppTab.tasks);
    state.work.setTaskScope(TaskScope.today);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('task-mcp:lane-photo')), findsOneWidget, reason: 'a task waiting since last week stays on 오늘');
    await tester.tap(find.byKey(const ValueKey('lane-running')));
    await tester.pumpAndSettle();
    expect(find.text('사용량 알림 정리'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('scope-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lane-running')));
    await tester.pumpAndSettle();
    expect(find.text('사용량 알림 정리'), findsOneWidget);
    expect(find.bySemanticsLabel('확인 필요 2개'), findsOneWidget);
  });

  testWidgets('a quiet 오늘 says so in the middle, and search still finds older tasks', (tester) async {
    final state = await pumpApp(tester, const Size(410, 920), now: later, hub: _QuietHub());
    state.selectTab(AppTab.tasks);
    state.work.setTaskScope(TaskScope.today);
    await tester.pumpAndSettle();
    expect(find.text('현재 활동 없음'), findsOneWidget);
    expect(find.text('오늘은 새로운 항목이 없습니다'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('task-search')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('task-search-field')), '뉴스');
    await tester.pumpAndSettle();
    expect(find.text('뉴스 요약 개선'), findsOneWidget);
  });

  testWidgets('settings has one door: the drawer, not the tab bar', (tester) async {
    await pumpApp(tester, const Size(410, 920));
    expect(find.byTooltip('설정'), findsNothing);
  });

  testWidgets('the settings button opens the sheet, its search narrows rows, and 완료 closes it', (tester) async {
    await pumpApp(tester, const Size(410, 920));
    await openSettings(tester);
    expect(find.text('화면 모드'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('settings-search')), '서버 주소');
    await tester.pumpAndSettle();
    expect(find.text('허브 서버 주소'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('settings-search')), '다크');
    await tester.pumpAndSettle();
    expect(find.text('화면 모드'), findsOneWidget);
    expect(find.text('허브 서버 주소'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('settings-done')));
    await tester.pumpAndSettle();
    expect(find.text('설정 검색'), findsNothing);
  });

  testWidgets('switching to light inside the sheet repaints the sheet itself', (tester) async {
    await pumpApp(tester, const Size(410, 920), theme: ThemeMode.dark);
    await openSettings(tester);
    Color sheet() => tester.widget<Material>(find.descendant(of: find.byType(BottomSheet), matching: find.byType(Material)).first).color!;
    expect(sheet(), Palette.dark.sidebar);

    await tester.tap(find.text('화면 모드'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('라이트').last);
    await tester.pumpAndSettle();
    expect(sheet(), Palette.light.sidebar);
  });

  testWidgets("the drawer's round button closes the drawer and opens settings", (tester) async {
    await pumpApp(tester, const Size(410, 920));
    await tester.tap(find.byTooltip('메뉴').first);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byKey(const ValueKey('sidebar')), matching: find.byTooltip('설정')));
    await tester.pumpAndSettle();
    expect(find.text('설정 검색'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('settings-done')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sidebar')), findsNothing);
  });
}
