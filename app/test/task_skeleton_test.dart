import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/features/tasks/presentation/task_skeleton.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/theme.dart';

import 'support/fake_hub.dart';

class _RefreshingHub extends FixtureHub implements SessionApi {
  final pending = Completer<List<WorkSession>>();
  int calls = 0;
  @override
  Future<List<Task>> tasks() async => [];
  @override
  Future<SessionSnapshot> sessions() async =>
      (rows: ++calls <= 2 ? <WorkSession>[] : await pending.future, disconnected: <String>{}, archivedIds: <String>{});
}

/// Holds every read of handed-off work until [answer] is completed.
class _SlowHub extends FixtureHub implements SessionApi {
  var answer = Completer<void>();
  @override
  Future<List<Task>> tasks() async => [];
  @override
  Future<SessionSnapshot> sessions() async {
    await answer.future;
    return (rows: <WorkSession>[], disconnected: <String>{}, archivedIds: <String>{});
  }
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('title highlight moves right in $brightness', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(brightness),
          home: const Center(child: SizedBox(width: 320, height: 340, child: TaskSkeleton())),
        ),
      );
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.descendant(of: find.byType(TaskSkeleton), matching: find.byType(RepaintBoundary)),
      );
      // Compare two points on the first title line, keeping the rest of the
      // gradient independent of exact theme colours.
      Future<int?> contrast() => tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final pixels = (await image.toByteData())!;
          int red(int x) => pixels.getUint8(4 * (104 * image.width + x));
          return red(50) - red(160);
        } finally {
          image.dispose();
        }
      });
      await tester.pump(const Duration(milliseconds: 525));
      expect(await contrast(), greaterThan(0));
      await tester.pump(const Duration(milliseconds: 350));
      expect(await contrast(), lessThan(0));
    });
  }

  testWidgets('reduced motion gives one static, labelled loading surface', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: const MediaQuery(data: MediaQueryData(disableAnimations: true), child: TaskSkeleton()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('작업 불러오는 중'), findsOneWidget);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('an empty task list read once stays on pull to refresh and background events', (tester) async {
    final hub = _RefreshingHub();
    final state = await pumpApp(tester, const Size(920, 410), hub: hub);
    state.selectTab(AppTab.tasks);
    await tester.pumpAndSettle();
    final skeleton = find.byKey(const ValueKey('tasks-skeleton'));
    expect(find.text('현재 활동 없음'), findsOneWidget);
    hub.events.add(ScreenChange.sessions);
    await tester.pump(const Duration(seconds: 3));
    expect(hub.calls, 3);
    state.work.setTaskQuery('');
    await tester.pumpAndSettle();
    expect(skeleton, findsNothing);
    state.work.setTaskQuery(null);
    await tester.pumpAndSettle();
    await tester.drag(find.text('현재 활동 없음'), const Offset(0, 260));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 300));
    // The refresh is under way, but the list has answered before.
    expect(state.workState.loadingSessions, isTrue);
    expect(skeleton, findsNothing);
    expect(find.text('현재 활동 없음'), findsOneWidget);
    hub.pending.complete([]);
    await tester.pumpAndSettle();
    expect(skeleton, findsNothing);
    expect(find.text('현재 활동 없음'), findsOneWidget);
    state.selectTab(AppTab.chat);
    await tester.pumpAndSettle();
  });

  testWidgets('the task list shimmers before its first answer, not when the tab is opened again', (tester) async {
    final hub = _SlowHub();
    final state = await pumpApp(tester, const Size(920, 410), hub: hub);
    final skeleton = find.byKey(const ValueKey('tasks-skeleton'));
    state.selectTab(AppTab.tasks);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(skeleton, findsOneWidget);
    hub.answer.complete();
    await tester.pumpAndSettle();
    expect(skeleton, findsNothing);
    expect(find.text('현재 활동 없음'), findsOneWidget);

    state.selectTab(AppTab.chat);
    await tester.pumpAndSettle();
    hub.answer = Completer<void>();
    state.selectTab(AppTab.tasks);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(state.workState.loadingSessions, isTrue);
    expect(skeleton, findsNothing);
    expect(find.text('현재 활동 없음'), findsOneWidget);
    hub.answer.complete();
    await tester.pumpAndSettle();
    state.selectTab(AppTab.chat);
    await tester.pumpAndSettle();
  });
}
