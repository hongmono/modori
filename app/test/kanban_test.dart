import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/attachment_motion.dart';
import 'package:modori/features/tasks/domain/board.dart';
import 'package:modori/features/tasks/domain/tasks.dart';

import 'support/fake_hub.dart';

WorkSession sample(String id, SessionState state, {bool pending = false, int minutes = 0}) => WorkSession(
  id: id,
  title: '테스트 $id',
  progress: '확인하고 있어요',
  sessionTitle: null,
  model: 'gpt-6.3-astra',
  startedAt: fixedNow.subtract(const Duration(days: 2)),
  updatedAt: fixedNow.subtract(Duration(minutes: minutes)),
  state: state,
  pending: pending,
  link: Uri.parse('https://app.t3.codes/threads/test/$id'),
);

class _BoardHub extends FixtureHub implements SessionApi {
  @override
  Future<SessionSnapshot> sessions() async =>
      (rows: [sample('live', SessionState.working)], disconnected: <String>{}, archivedIds: <String>{});
}

void main() {
  test('sessions take precedence over tasks, archived IDs and completions older than one day are hidden', () async {
    final tasks = await FixtureHub().tasks();
    final board = buildBoard(
      tasks: tasks,
      sessions: [
        sample(tasks.first.id, SessionState.working),
        sample('approval', SessionState.needsInput, pending: true),
        sample('idle', SessionState.done, pending: true),
        sample('queued', SessionState.working, pending: true),
        sample('recent', SessionState.done, minutes: 1439),
        sample('old', SessionState.done, minutes: 1441),
      ],
      archivedIds: {tasks[1].id},
      now: fixedNow,
      query: '',
      today: false,
    );
    expect(board[Lane.review]!.map((item) => item.id), ['approval']);
    expect(board[Lane.running]!.first.id, tasks.first.id);
    expect(board[Lane.pending]!.map((item) => item.id), containsAll(['idle', 'queued']));
    expect(board[Lane.done]!.map((item) => item.id), contains('recent'));
    final ids = board.values.expand((list) => list).map((item) => item.id);
    expect(ids, isNot(contains('old')));
    expect(ids, isNot(contains(tasks[1].id)));
    expect(ids.length, ids.toSet().length);
  });
  testWidgets('phone swipe, card flight, back to the same lane and explicit archive request', (tester) async {
    final hub = _BoardHub();
    final app = await pumpApp(tester, const Size(410, 920), hub: hub);
    app.selectTab(AppTab.tasks);
    await tester.pumpAndSettle();
    final pages = find.byKey(const ValueKey('board-pages'));
    await tester.drag(pages, const Offset(-320, 0));
    await tester.pumpAndSettle();
    await tester.drag(pages, const Offset(320, 0));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
    await tester.drag(pages, const Offset(230, 0));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.drag(pages, const Offset(-320, 0));
    await tester.pumpAndSettle();
    final live = find.byKey(const ValueKey('session-live'));
    expect(live, findsOneWidget);
    await tester.tap(live);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.byType(AttachmentMotion), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('T3에서 열기'), findsOneWidget);
    await tester.dragFrom(const Offset(105, 420), const Offset(245, 3));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
    await tester.tap(find.byTooltip('뒤로'));
    await tester.pumpAndSettle();
    expect(live, findsOneWidget);
    await tester.longPress(live);
    await tester.pumpAndSettle();
    expect(find.text('T3에서 열기'), findsOneWidget);
    expect(hub.sent, isEmpty);
    await tester.tap(find.text('모도리에게 보관 요청'));
    await tester.pumpAndSettle();
    expect(hub.sent.single, contains('작업 ID live'));
    expect(live, findsOneWidget, reason: 'the session still decides its own state');
  });
  testWidgets('unfolded board displays all four lists at once', (tester) async {
    final app = await pumpApp(tester, const Size(880, 900));
    app.selectTab(AppTab.tasks);
    await tester.pumpAndSettle();
    double previous = -1;
    for (final lane in Lane.values) {
      final list = find.byKey(PageStorageKey('cards-${lane.name}'));
      expect(list, findsOneWidget);
      final left = tester.getTopLeft(list).dx;
      expect(left, greaterThan(previous));
      previous = left;
    }
  });
}
