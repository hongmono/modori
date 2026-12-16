import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/state/app_state.dart';

import 'support/fake_hub.dart';

void main() {
  testWidgets('task search narrows the list, says when nothing matches, and closes back to everything', (tester) async {
    final state = await pumpApp(tester, const Size(410, 920));
    state.selectTab(AppTab.tasks);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('task-mcp:lane-photo')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('task-search')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('task-search-field')), '뉴스');
    await tester.pumpAndSettle();
    expect(find.text('뉴스 요약 개선'), findsOneWidget);
    expect(find.byKey(const ValueKey('task-mcp:lane-photo')), findsNothing);

    await tester.enterText(find.byKey(const ValueKey('task-search-field')), '큰 파일');
    await tester.pumpAndSettle();
    expect(find.text('메신저 브리지 큰 파일 전송'), findsOneWidget, reason: 'a resolved match shows without expanding 해결됨');
    expect(find.text('조용한 하루'), findsNothing);

    await tester.enterText(find.byKey(const ValueKey('task-search-field')), '없는 이름');
    await tester.pumpAndSettle();
    expect(find.text('찾는 작업이 없어요'), findsOneWidget);
    expect(find.text('조용한 하루'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('task-search')));
    await tester.pumpAndSettle();
    expect(state.workState.taskQuery, isNull);
    expect(find.byKey(const ValueKey('task-mcp:lane-photo')), findsOneWidget);
  });
}
