import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:modori/core/domain/models.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';

import 'support/mock_adapter.dart';
import 'support/fake_hub.dart';

const official = 'https://app.t3.codes/threads/abc/mcp%3Alane-photo';
Map<String, dynamic> sample(String status) => {
  'id': 'mcp:lane-photo',
  'title': '사진 전송 애니메이션 다듬는 중',
  'model': 'gpt-6.3-astra',
  'sessionTitle': '모도리 사진 편집',
  'requests': [
    {'text': '사진 첨부와 전송 모션을 더 자연스럽게 바꿔 줘.\n여러 장도 함께 보내고 싶어.', 'state': status},
    {'text': '채팅 화면에 검색을 넣어 줘', 'state': 'done'},
  ],
  'steps': ['펼친 화면에서 전송 속도를 확인하고 있어요.', '변경 사항 적용 중'],
  'state': status,
  'progress': '펼친 화면에서 전송 속도를 확인하고 있어요.',
  'link': official,
  'startedAt': '2026-12-10T23:30:00Z',
  'turnStartedAt': '2026-12-11T23:30:00Z',
  'updatedAt': '2026-12-12T00:05:00Z',
};

class _LiveHub extends FixtureHub implements SessionApi {
  int calls = 0;
  bool sleeping = false;
  String status = 'working';
  @override
  Future<SessionSnapshot> sessions() async {
    calls++;
    if (status == 'offline') throw const HubUnreachable('offline');
    return (
      rows: [if (status != 'archived') WorkSession.fromJson(sample(status))],
      disconnected: {if (sleeping) '책상 컴퓨터'},
      archivedIds: {if (status == 'archived') 'mcp:lane-photo'},
    );
  }
}

class _SlowTasks extends _LiveHub {
  int taskCalls = 0;
  final rows = Completer<List<Task>>();
  final first = Completer<List<WorkSession>>();
  final next = Completer<List<WorkSession>>();

  @override
  Future<List<Task>> tasks() async => ++taskCalls == 1 ? [] : rows.future;

  @override
  Future<SessionSnapshot> sessions() async =>
      (rows: await (++calls == 1 ? first.future : next.future), disconnected: <String>{}, archivedIds: <String>{});
}

Future<void> lane(WidgetTester tester, String name) async {
  if (find.byKey(const ValueKey('board-pages')).evaluate().isNotEmpty) {
    await tester.tap(find.byKey(ValueKey('lane-$name')));
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('a sleeping computer does not hide the live board', (tester) async {
    final hub = _LiveHub()..sleeping = true;
    final state = await pumpApp(tester, const Size(410, 920), hub: hub);
    state.selectTab(AppTab.tasks);
    await tester.pumpAndSettle();
    expect(find.text('책상 컴퓨터 연결 안 됨'), findsOneWidget);
    expect(find.textContaining('갱신하지 못했어요'), findsNothing);
  });

  for (final size in [const Size(410, 920), const Size(880, 900)]) {
    testWidgets('one tap shows a loading state, independent tasks and T3, then keeps cached rows at $size', (tester) async {
      final hub = _SlowTasks();
      final state = await pumpApp(tester, size, hub: hub);
      state.selectTab(AppTab.tasks);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('현재 활동 없음'), findsNothing);
      final skeleton = find.byKey(const ValueKey('tasks-skeleton'));
      expect(skeleton, findsOneWidget);
      hub.rows.complete(await FixtureHub().tasks());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 130));
      for (final child in [skeleton, find.byKey(const ValueKey('tasks-content'))]) {
        final fade = find.ancestor(of: child, matching: find.byType(FadeTransition)).first;
        expect(tester.widget<FadeTransition>(fade).opacity.value, closeTo(.5, .02));
      }
      await tester.pumpAndSettle();
      expect(skeleton, findsNothing, reason: 'Available tasks render without waiting for T3');
      expect(find.byKey(const ValueKey('task-mcp:lane-photo')), findsOneWidget);
      expect(hub.taskCalls, 2);
      expect(hub.calls, 1);
      hub.first.complete([WorkSession.fromJson(sample('working'))]);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tasks-skeleton')), findsNothing);
      await lane(tester, 'running');
      expect(find.byKey(const ValueKey('session-mcp:lane-photo')), findsOneWidget);
      expect(find.byKey(const ValueKey('task-mcp:lane-photo')), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      state.selectTab(AppTab.tasks);
      await tester.pumpAndSettle();
      expect(hub.calls, 2);
      await lane(tester, 'running');
      expect(find.byKey(const ValueKey('session-mcp:lane-photo')), findsOneWidget);
      expect(find.byKey(const ValueKey('tasks-skeleton')), findsNothing);
      hub.next.complete([WorkSession.fromJson(sample('done'))]);
      await tester.pumpAndSettle();
      await lane(tester, 'done');
      expect(find.text('끝남'), findsOneWidget);
      expect(find.byKey(const ValueKey('session-mcp:lane-photo')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    });
  }

  for (final size in [const Size(410, 920), const Size(880, 900), const Size(1200, 850), const Size(920, 410)]) {
    testWidgets('session opens live request detail before external navigation at $size', (tester) async {
      final hub = _LiveHub();
      final state = await pumpApp(tester, size, hub: hub);
      state.selectTab(AppTab.tasks);
      await tester.pumpAndSettle();
      await lane(tester, 'running');
      expect(find.text('모도리 사진 편집'), findsOneWidget);
      expect(find.text('열기'), findsNothing);
      await tester.tap(find.text('사진 전송 애니메이션 다듬는 중').first);
      await tester.pumpAndSettle();
      expect(find.text('작업 상세'), findsOneWidget);
      // This turn began at 08:30 KST. The session is a day older.
      expect(find.text('시작 12/12 08:30'), findsOneWidget);
      expect(find.textContaining('12/11 08:30'), findsNothing);
      expect(find.text('사진 전송 애니메이션 다듬는 중'), findsWidgets);
      expect(find.text('펼친 화면에서 전송 속도를 확인하고 있어요.'), findsWidgets);
      expect(tester.getTopLeft(find.text('펼친 화면에서 전송 속도를 확인하고 있어요.').last).dy, lessThan(tester.getTopLeft(find.text('현재 요청')).dy));
      expect(find.text('현재 요청'), findsOneWidget);
      expect(find.textContaining('여러 장도 함께'), findsWidgets);
      expect(find.text('열기'), findsOneWidget);
      if (size.width == 410) {
        expect(find.text('변경 사항 적용 중'), findsOneWidget);
        expect(find.text('요청 기록 · 2'), findsOneWidget);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/session-detail.png'));
        await tester.tap(find.text('채팅 화면에 검색을 넣어 줘'));
        await tester.pumpAndSettle();
        expect(find.text('채팅 화면에 검색을 넣어 줘'), findsNWidgets(2));
      }
      hub.status = 'needs_input';
      await tester.runAsync(() async {
        hub.events.add(ScreenChange.sessions);
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('사용자님 답 필요'), findsWidgets);
      hub.status = 'archived';
      await tester.runAsync(() async {
        hub.events.add(ScreenChange.sessions);
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('작업 상세'), findsNothing);
      state.selectTab(AppTab.chat);
      await tester.pumpAndSettle();
    });
  }

  test('opens any https link, and nothing that could mislead', () async {
    final repo = HttpHubRepository(
      await mockHub((request) async {
        expect(request.url.path, '/v1/sessions');
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'sessions': [sample('working')],
            }),
          ),
          200,
        );
      }),
    );
    final row = (await repo.sessions()).rows.single;
    expect(row.link.toString(), official);
    expect(WorkSession.fromJson({...sample('working'), 'link': 'https://work.example/run/7'}).link.toString(), 'https://work.example/run/7');
    for (final value in [null, 'http://work.example/run/7', 'https://app.t3.codes@evil.example/', 'javascript:alert(1)', 'https://']) {
      expect(WorkSession.fromJson({...sample('working'), 'link': value}).link, isNull);
    }
  });

  testWidgets('task tab updates statuses, search, KST and visibility without refreshing the chat', (tester) async {
    final hub = _LiveHub();
    final state = await pumpApp(tester, const Size(410, 920), hub: hub, theme: ThemeMode.dark);
    expect(hub.calls, 1, reason: 'the conversation has a line about them');
    state.selectTab(AppTab.tasks);
    await tester.pumpAndSettle();
    expect(hub.calls, 2);
    await tester.pump(const Duration(seconds: 12));
    expect(hub.calls, 2, reason: 'No periodic session polling');
    await lane(tester, 'running');
    expect(find.byKey(const ValueKey('session-mcp:lane-photo')), findsOneWidget);
    expect(find.text('gpt-6.3-astra'), findsOneWidget);
    expect(find.byTooltip('시작 12/12 08:30 · 갱신 12/12 09:05 KST'), findsOneWidget);
    expect(find.byTooltip('완료 검사와 실행 기록'), findsOneWidget);
    expect(find.byKey(const ValueKey('task-mcp:lane-photo')), findsNothing);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/tasks-sessions-dark.png'));
    for (final size in const [Size(880, 900), Size(920, 410), Size(1200, 850)]) {
      setSize(tester, size);
      await tester.pumpAndSettle();
      expect(find.text('펼친 화면에서 전송 속도를 확인하고 있어요.'), findsOneWidget);
    }
    state.work.setTaskQuery('없는 제목');
    await tester.pumpAndSettle();
    expect(find.text('찾는 작업이 없어요'), findsOneWidget);
    state.work.setTaskQuery(null);
    for (final (status, label) in [('needs_input', 'review'), ('done', 'done')]) {
      hub.status = status;
      await tester.runAsync(() async {
        hub.events.add(ScreenChange.sessions);
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      final card = find.byKey(const ValueKey('session-mcp:lane-photo'));
      expect(card, findsOneWidget);
      expect(find.ancestor(of: card, matching: find.byKey(PageStorageKey('cards-$label'))), findsOneWidget);
    }
    state.setActive(false);
    final paused = hub.calls;
    hub.events.add(ScreenChange.sessions);
    await tester.pump(const Duration(seconds: 5));
    expect(hub.calls, paused);
    hub.status = 'archived';
    state.setActive(true);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('session-mcp:lane-photo')), findsNothing);
    expect(find.byKey(const ValueKey('task-mcp:lane-photo')), findsNothing);
    state.selectTab(AppTab.chat);
    await tester.pumpAndSettle();
    final stopped = hub.calls;
    hub.events.add(ScreenChange.sessions);
    await tester.pump(const Duration(seconds: 5));
    expect(hub.calls, stopped + 1, reason: 'the line in the conversation follows changes');
  });
}
