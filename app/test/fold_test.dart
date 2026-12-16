import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/state/app_state.dart';

import 'support/fake_hub.dart';

void main() {
  testWidgets('fold → unfold → fold keeps the selected task, the draft and back-to-list', (tester) async {
    final state = await pumpApp(tester, const Size(410, 920), draft: '접기 전에 쓰던 글');

    await tester.tap(find.text('작업').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('task-mcp:lane-photo')));
    await tester.pumpAndSettle();
    expect(find.text('완료 검사'), findsOneWidget);

    setSize(tester, const Size(880, 900));
    await tester.pumpAndSettle();
    expect(state.workState.selectedTaskId, 'mcp:lane-photo');
    expect(find.byKey(const ValueKey('sidebar')), findsOneWidget);
    expect(find.text('완료 검사'), findsOneWidget, reason: 'unfolding keeps the open detail');

    setSize(tester, const Size(410, 920));
    await tester.pumpAndSettle();
    expect(find.text('완료 검사'), findsOneWidget, reason: 'folding again keeps the open detail');

    await tester.tap(find.byTooltip('뒤로'));
    await tester.pumpAndSettle();
    expect(state.workState.selectedTaskId, isNull);
    expect(find.byKey(const ValueKey('task-mcp:lane-photo')), findsOneWidget, reason: 'back returns to the list');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    setSize(tester, const Size(900, 880));
    await tester.pumpAndSettle();
    expect(find.text('접기 전에 쓰던 글'), findsOneWidget);
    expect(state.tab, AppTab.chat);
  });

  testWidgets('channel tabs retain chat and kanban positions and the approval section independently', (tester) async {
    await pumpApp(tester, const Size(410, 920), hub: _LongTabs());
    Future<void> tab(String name) async {
      await tester.tap(find.byKey(ValueKey('tab-$name')));
      await tester.pumpAndSettle();
    }

    ScrollPosition position(String key) => tester.state<ScrollableState>(
      find.descendant(of: find.byKey(PageStorageKey(key)), matching: find.byType(Scrollable)).first,
    ).position;

    position('chat').jumpTo(375);
    await tester.pumpAndSettle();
    await tab('tasks');
    await tester.tap(find.byKey(const ValueKey('lane-running')));
    await tester.pumpAndSettle();
    position('cards-running').jumpTo(284);
    await tester.pumpAndSettle();
    await tab('approvals');
    await tester.tap(find.text('기록'));
    await tester.pumpAndSettle();
    await tab('chat');
    expect(position('chat').pixels, closeTo(375, 1));
    expect(find.byKey(const ValueKey('to-bottom')).hitTestable(), findsOneWidget);
    await tab('approvals');
    expect(find.text('승인 기록 없음'), findsOneWidget);
    await tab('tasks');
    expect(position('cards-running').pixels, closeTo(284, 1));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(position('chat').pixels, closeTo(375, 1));
  });

  testWidgets('scrolling back reaches the first legacy app request beyond sixty entries', (tester) async {
    await pumpApp(tester, const Size(410, 920), hub: _LongChat());
    final list = find.byKey(const PageStorageKey('chat'));
    await tester.drag(list, const Offset(0, 20000));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('질문 0')).dy, greaterThanOrEqualTo(tester.getBottomLeft(find.byKey(const ValueKey('chat-top-fade'))).dy));
  });

  testWidgets('the chat keeps its scroll offset across unfold and fold', (tester) async {
    await pumpApp(tester, const Size(410, 920), hub: _LongChat());
    ScrollPosition pos() =>
        tester.state<ScrollableState>(find.descendant(of: find.byKey(const PageStorageKey('chat')), matching: find.byType(Scrollable))).position;
    await tester.drag(find.byKey(const PageStorageKey('chat')), const Offset(0, 250));
    await tester.pumpAndSettle();
    final before = pos().pixels;
    expect(before, greaterThan(100), reason: 'scrolled up into older messages');

    setSize(tester, const Size(880, 900));
    await tester.pumpAndSettle();
    final unfolded = pos().pixels;
    expect(unfolded, greaterThan(0), reason: 'not reset to the newest message');
    expect(unfolded, closeTo(before < pos().maxScrollExtent ? before : pos().maxScrollExtent, 1));

    setSize(tester, const Size(410, 920));
    await tester.pumpAndSettle();
    expect(pos().pixels, closeTo(unfolded, 1));
  });
}

class _LongChat extends FixtureHub {
  @override
  Future<List<AssistantRequest>> requests() async => [
        for (var i = 0; i < 61; i++)
          AssistantRequest(
            id: 'req_app_long$i',
            at: DateTime.utc(2026, 12, 11, 0, i * 3),
            source: 'app',
            title: '질문 $i',
            text: '질문 $i',
            thread: null,
            state: RequestState.answered,
            answer: '답 $i: 확인했어요. 내일 아침에 다시 알려 드릴게요.',
            answeredAt: DateTime.utc(2026, 12, 11, 0, i * 3 + 1),
          ),
      ];
}

class _LongTabs extends _LongChat {
  @override
  Future<List<Task>> tasks() async {
    final items = await super.tasks();
    return [
      ...items,
      for (var i = 0; i < 32; i++)
        items.first.copyWith(id: 'mcp:long-$i', title: '진행 중인 작업 $i', needsInput: false),
    ];
  }
}
