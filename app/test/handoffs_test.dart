import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/chat/presentation/message.dart';
import 'package:modori/features/tasks/domain/board.dart';
import 'package:modori/features/tasks/presentation/tasks_panel.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

WorkSession work(
  String id,
  SessionState state, {
  int minutes = 5,
  String? source = '코덱스',
  String progress = '초안을 쓰고 있어요',
  String? waitingOn,
  bool stale = false,
  bool own = false,
  WorkOrigin? origin,
  bool turn = true,
}) => WorkSession(
  id: id,
  title: '일 $id',
  progress: progress,
  sessionTitle: null,
  model: null,
  source: source,
  waitingOn: waitingOn,
  // The session is days old. Its last turn began two hours ago.
  startedAt: fixedNow.subtract(const Duration(days: 2, hours: 22)),
  turnStartedAt: turn ? fixedNow.subtract(const Duration(hours: 2)) : null,
  updatedAt: fixedNow.subtract(Duration(minutes: minutes)),
  progressAt: fixedNow.subtract(Duration(minutes: minutes)),
  state: state,
  pending: false,
  stale: stale,
  own: own,
  origin: origin,
  link: null,
);

class HandoffHub extends ChatHub implements SessionApi {
  List<WorkSession> rows = [];
  bool offline = false;
  @override
  Future<List<Task>> tasks() async => [];
  @override
  Future<SessionSnapshot> sessions() async {
    if (offline) throw const HubUnreachable('offline');
    return (rows: [...rows], disconnected: <String>{}, archivedIds: <String>{});
  }

  // The hub counts what waits for the owner the same way.
  @override
  Future<Dashboard> dashboard() async {
    final asks = rows.where((r) => r.state == SessionState.needsInput || r.state == SessionState.stopped).length;
    return (await super.dashboard()).copyWith(counts: {'needsInput': asks});
  }

  void status(String? text) => contract['rooms'].firstWhere((r) => r['id'] == 'chat').addAll({'typing': text != null, 'status': text});
}

final badge = find.byKey(const ValueKey('tasks-badge'));
final button = find.byKey(const ValueKey('tasks-button'));
final sheet = find.byKey(const ValueKey('tasks-sheet'));
final panel = find.byKey(const ValueKey('tasks-panel'));
final field = find.byType(EditableText);
Finder row(String id) => find.byKey(ValueKey('tasks-row-$id'));
Finder section(Lane lane) => find.byKey(ValueKey('tasks-section-${lane.name}'));
Finder within(Finder parent, String text) => find.descendant(of: parent, matching: find.text(text, findRichText: true));
Finder message(String id) => find.byWidgetPredicate((w) => w is MessageTile && w.message.id == id);
List<String> ids(Finder parent) => [
  for (final w in find.descendant(of: parent, matching: find.byType(TaskPanelRow)).evaluate().map((e) => e.widget as TaskPanelRow)) w.item.id,
];

Future<void> changed(WidgetTester t, HandoffHub hub) async {
  await t.runAsync(() async {
    hub.events.add(ScreenChange.sessions);
    await Future<void>.delayed(Duration.zero);
  });
  await t.pump(const Duration(seconds: 3));
  await t.pumpAndSettle();
}

Future<void> openSheet(WidgetTester t) async {
  await t.tap(badge);
  await t.pumpAndSettle();
  expect(sheet, findsOneWidget);
}

void main() {
  const phone = Size(390, 844);
  const wide = Size(1280, 860);
  final busy = [
    work('a', SessionState.working, minutes: 3),
    work('b', SessionState.waiting, waitingOn: '빌드'),
    work('c', SessionState.needsInput, minutes: 12, progress: '색을 골라 주세요', source: '폴더 작업실'),
  ];

  test('who has the work is said in plain words, and nothing changes without it', () {
    WorkSession by(String? who, {String? source = '코덱스'}) => work('a', SessionState.waiting, progress: '', source: source).copyWith(assignee: who);
    expect([for (final w in ['t3', ' 도우미 ', 'helper', '', null]) by(w).who], ['t3', '도우미', 'helper', null, null]);
    expect(by(null).line, '코덱스 · 기다리는 중');
    expect(by('도우미').line, '도우미 · 코덱스 · 기다리는 중');
    expect(by('도우미', source: '도우미').line, '도우미 · 기다리는 중');
    expect(BoardItem(null, by('helper')).matches('helper'), isTrue);
    // A name to show wins over the id. A blank one does not count.
    WorkSession named(String? id, String? name) => by(id).copyWith(assigneeName: name);
    expect([named('helper', '도우미').who, named('helper', ' ').who, named(null, '도우미').who, named(null, '').who], ['도우미', 'helper', '도우미', null]);
    expect(BoardItem(null, named('helper', '도우미')).matches('도우미'), isTrue);
  });

  test('work that says nothing about itself only tells how long it runs', () {
    final row = work('a', SessionState.working, progress: '');
    expect((row.line, row.ago(fixedNow)), ('코덱스 · 일하는 중', '2시간 0분째'));
    final quiet = work('b', SessionState.working, progress: '', stale: true);
    expect((quiet.line, quiet.ago(fixedNow)), ('확인 못 함 · 코덱스', '마지막 확인 5분 전'));
  });

  test('the time is that of the turn, never of the whole session', () {
    // Without its turn only the last news is known, not the age of the session.
    final unknown = work('a', SessionState.working, progress: '', turn: false);
    expect(unknown.ago(fixedNow), '5분 전');
    expect(BoardItem(null, unknown).ongoing(fixedNow), '5분 전');
    final running = work('b', SessionState.working, progress: '');
    expect(BoardItem(null, running).ongoing(fixedNow), '2시간 0분째');
    // A finished turn says how long it took.
    final done = work('c', SessionState.done, minutes: 30);
    expect(BoardItem(null, done).elapsed(fixedNow), '1시간 30분');
  });

  testWidgets('the conversation keeps only a badge; the work lives in a sheet from the right', (t) async {
    final hub = HandoffHub()
      ..fillChat(20)
      ..rows = [...busy, work('d', SessionState.done), work('me', SessionState.working, own: true)];
    final app = await pumpApp(t, phone, hub: hub);
    // Nothing about handed-over work stands in the conversation itself.
    expect(find.byKey(const ValueKey('handoff-line')), findsNothing);
    expect(find.textContaining('맡긴 일 3개'), findsNothing);
    expect(badge, findsOneWidget);
    expect(t.getRect(badge).right, lessThanOrEqualTo(phone.width - 12 + .5));
    expect(t.getRect(badge).top, lessThan(80));
    expect(find.bySemanticsLabel('맡긴 일 · 확인 필요 1 · 진행 중 2'), findsOneWidget);
    expect(within(badge, '1'), findsOneWidget);
    expect(within(badge, '2'), findsOneWidget);
    final input = t.getRect(field);

    await openSheet(t);
    expect(app.tab, AppTab.chat);
    expect(app.workState.handoffsOpen, isTrue);
    final box = t.getRect(sheet);
    expect(box.width, closeTo(348, .5));
    expect(box.right, closeTo(phone.width - 8, .5));
    // The parts come in order: what needs the owner, what runs, what ended.
    expect(t.getRect(section(Lane.review)).top, lessThan(t.getRect(section(Lane.running)).top));
    expect(t.getRect(section(Lane.running)).top, lessThan(t.getRect(section(Lane.done)).top));
    expect(ids(section(Lane.review)), ['c']);
    expect(ids(section(Lane.running)), ['a', 'b']);
    // What ended is folded until asked for. The assistant's own work is never here.
    expect(ids(section(Lane.done)), isEmpty);
    expect(row('me'), findsNothing);
    expect(within(section(Lane.review), '확인 필요'), findsOneWidget);
    expect(within(section(Lane.running), '진행 중'), findsOneWidget);
    expect(within(row('c'), '답 필요'), findsOneWidget);
    expect(within(row('c'), '폴더 작업실 · 12분 전'), findsOneWidget);
    expect(within(row('a'), '코덱스 · 3분 전'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('tasks-done-toggle')));
    await t.pumpAndSettle();
    expect(ids(section(Lane.done)), ['d']);

    await t.tap(find.byKey(const ValueKey('tasks-close')));
    await t.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(app.workState.handoffsOpen, isFalse);
    expect(t.getRect(field), input, reason: 'the composer never moved');

    // A press beside it puts it away as well.
    await openSheet(t);
    await t.tapAt(const Offset(10, 400));
    await t.pumpAndSettle();
    expect(sheet, findsNothing);
  });

  testWidgets('a swipe from the right edge opens the sheet', (t) async {
    await pumpApp(
      t,
      phone,
      hub: HandoffHub()
        ..fillChat(20)
        ..rows = busy,
    );
    await t.dragFrom(Offset(phone.width - 6, 400), const Offset(-160, 0));
    await t.pumpAndSettle();
    expect(sheet, findsOneWidget);
    expect(row('c'), findsOneWidget);
  });

  testWidgets('a row opens into a card in place, with its steps, link and answer', (t) async {
    final link = Uri.parse('https://example.com/thread/1');
    final hub = HandoffHub()
      ..fillChat(5)
      ..rows = [
        work('c', SessionState.needsInput, progress: '색을 골라 주세요').copyWith(steps: ['색 후보 정리', '자료 모으기'], link: link),
        work('a', SessionState.working, progress: '초안을 쓰고 있어요').copyWith(steps: ['초안 쓰기', '목차 잡기', '자료 읽기']),
      ];
    final app = await pumpApp(t, phone, hub: hub);
    await openSheet(t);
    final above = t.getRect(row('c')).top;
    await t.tap(within(row('a'), '일 a'));
    await t.pumpAndSettle();
    final details = find.byKey(const ValueKey('tasks-details-a'));
    expect(details, findsOneWidget);
    expect(t.getRect(row('c')).top, above, reason: 'it opens where it is');
    expect(within(details, '초안을 쓰고 있어요'), findsOneWidget);
    expect(within(details, '최근 단계'), findsOneWidget);
    // The step going on now has a dot, the ones before it a check.
    expect(find.descendant(of: details, matching: find.byKey(const ValueKey('tasks-step-now'))), findsOneWidget);
    expect(find.descendant(of: details, matching: find.byKey(const ValueKey('tasks-step-done'))), findsNWidgets(2));
    expect(find.descendant(of: details, matching: find.byKey(const ValueKey('tasks-answer'))), findsNothing);

    // One card at a time.
    await t.tap(within(row('c'), '일 c'));
    await t.pumpAndSettle();
    expect(details, findsNothing);
    final asks = find.byKey(const ValueKey('tasks-details-c'));
    expect(find.descendant(of: asks, matching: find.text('답하기')), findsOneWidget);
    expect(find.descendant(of: asks, matching: find.text('코덱스에서 열기')), findsOneWidget);
    final answer = t.widget<FilledButton>(find.descendant(of: asks, matching: find.byKey(const ValueKey('tasks-answer'))));
    expect(answer.style?.backgroundColor, isNull, reason: 'the theme fills it with ink');

    // Its own page is still there, and back leads to the conversation.
    await t.tap(find.descendant(of: asks, matching: find.text('자세히')));
    await t.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(app.tab, AppTab.tasks);
    expect(find.text('작업 상세'), findsOneWidget);
    await t.tap(find.byTooltip('뒤로'));
    await t.pumpAndSettle();
    expect(app.tab, AppTab.chat);
  });

  testWidgets('who has the work filters the list, in the words the hub gave', (t) async {
    WorkSession by(String id, SessionState state, String who, String? place) =>
        work(id, state, source: place).copyWith(assignee: who.toLowerCase(), assigneeName: who);
    final hub = HandoffHub()
      ..fillChat(5)
      ..rows = [
        by('t1', SessionState.working, '도구', '작업실'),
        by('m1', SessionState.needsInput, '뮤', null),
        by('d1', SessionState.working, '듀', null),
        by('d2', SessionState.done, '듀', null),
      ];
    await pumpApp(t, phone, hub: hub);
    await openSheet(t);
    final places = find.byKey(const ValueKey('tasks-places'));
    for (final name in ['전체', '도구', '뮤', '듀']) {
      expect(within(places, name), findsOneWidget);
    }
    expect(within(row('t1'), '작업실 · 도구 · 5분 전'), findsOneWidget);
    await t.tap(within(places, '듀'));
    await t.pumpAndSettle();
    expect(row('t1'), findsNothing);
    expect(row('m1'), findsNothing);
    expect(row('d1'), findsOneWidget);
    expect(section(Lane.review), findsNothing);
    expect(section(Lane.done), findsOneWidget);
    await t.tap(within(places, '전체'));
    await t.pumpAndSettle();
    expect(row('t1'), findsOneWidget);
    expect(row('m1'), findsOneWidget);
  });

  testWidgets('a wide screen puts the work in a panel beside the conversation, with a button that says what waits', (t) async {
    final hub = HandoffHub()
      ..fillChat(20)
      ..rows = busy;
    final app = await pumpApp(t, wide, hub: hub);
    expect(app.settings.sidebarOpen, isTrue);
    expect(panel, findsOneWidget);
    expect(badge, findsNothing);
    expect(t.getSize(panel).width, closeTo(352, .5));
    expect(t.getRect(field).right, lessThan(t.getRect(panel).left));
    expect(find.descendant(of: panel, matching: find.byType(TaskPanelRow)), findsNWidgets(3));
    // A dot for the answer the owner owes; the words say it too.
    expect(find.byKey(const ValueKey('tasks-button-dot')), findsOneWidget);
    expect(find.bySemanticsLabel('맡긴 일 · 확인 필요 1 · 진행 중 2'), findsOneWidget);

    await t.tap(button);
    await t.pumpAndSettle();
    expect(panel, findsNothing);
    expect(app.prefs.getBool('tasksPanel'), isFalse);
    await t.tap(button);
    await t.pumpAndSettle();
    expect(panel, findsOneWidget);

    // Without room for it, the badge and the sheet take over.
    setSize(t, const Size(980, 860));
    await t.pumpAndSettle();
    expect(panel, findsNothing);
    expect(button, findsNothing);
    expect(t.takeException(), isNull);
    await t.tap(badge);
    await t.pumpAndSettle();
    expect(sheet, findsOneWidget);
    await t.tap(find.byKey(const ValueKey('tasks-close')));
    await t.pumpAndSettle();

    setSize(t, wide);
    await t.pumpAndSettle();
    await t.tap(within(panel, '일 c'));
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: panel, matching: find.text('자세히')));
    await t.pumpAndSettle();
    expect(app.workState.selectedTaskId, 'c');
    expect(panel, findsNothing);
  });

  testWidgets('what could not be checked never claims to be running', (t) async {
    final hub = HandoffHub()
      ..fillChat(5)
      ..rows = [work('a', SessionState.working, stale: true, minutes: 9)];
    await pumpApp(t, phone, hub: hub);
    await openSheet(t);
    expect(within(row('a'), '확인 못 함 · 코덱스 · 마지막 확인 9분 전'), findsOneWidget);
    expect(find.textContaining('쓰고 있어요'), findsNothing);
  });

  testWidgets('the sheet follows the work as it changes', (t) async {
    final hub = HandoffHub()
      ..fillChat(5)
      ..rows = [work('a', SessionState.working)];
    await pumpApp(t, phone, hub: hub);
    await openSheet(t);
    expect(section(Lane.review), findsNothing);
    hub.rows = [work('a', SessionState.needsInput)];
    await changed(t, hub);
    expect(ids(section(Lane.review)), ['a']);
    hub.rows = [];
    await changed(t, hub);
    expect(within(sheet, '지금은 없어요'), findsOneWidget);
  });

  testWidgets('the message it came from is one press away, however far back', (t) async {
    final app = await pumpApp(
      t,
      phone,
      hub: HandoffHub()
        ..fillChat(140)
        ..rows = [
          work(
            'a',
            SessionState.working,
            origin: const WorkOrigin(room: 'chat', seq: 12, text: '초안을 맡겨 줘'),
          ),
        ],
    );
    await openSheet(t);
    await t.tap(within(row('a'), '일 a'));
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: sheet, matching: find.text('자세히')));
    await t.pumpAndSettle();
    expect(find.text('초안을 맡겨 줘'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('work-origin')));
    for (var i = 0; i < 60; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.pumpAndSettle();
    expect(app.tab, AppTab.chat);
    expect(message('m12'), findsOneWidget);
    expect(t.getRect(message('m12')).center.dy, inInclusiveRange(100, 744));
  });

  for (final size in [phone, const Size(880, 900), const Size(1200, 850)]) {
    testWidgets('an installation without any tool names none at $size', (t) async {
      final app = await pumpApp(t, size, hub: HandoffHub()..fillChat(3));
      void clean() {
        final words = [
          for (final w in t.allWidgets)
            if (w is Text)
              w.data ?? w.textSpan?.toPlainText() ?? ''
            else if (w is Tooltip)
              w.message ?? ''
            else if (w is RichText)
              w.text.toPlainText(),
        ];
        expect(words.where((w) => RegExp('T3|t3|맥 미니|맥북').hasMatch(w)), isEmpty);
      }

      clean();
      app.selectTab(AppTab.tasks);
      await t.pumpAndSettle();
      expect(find.text('현재 활동 없음'), findsWidgets);
      clean();
    });
  }

  test('no tool or computer is named in what the app can say', () {
    final named = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart'))
          for (final l in f.readAsLinesSync())
            if (RegExp(r'''['"][^'"]*(T3|t3 |맥 미니|맥북)''').hasMatch(l)) '${f.path}: $l',
    ];
    expect(named, isEmpty);
  });

  test('earlier hubs and unknown states are still read', () {
    final row = WorkSession.fromJson({
      'id': 'x',
      'title': '예전 일',
      'state': 'working',
      'progress': '하는 중',
      'sessionTitle': null,
      'model': null,
      'startedAt': '2026-12-11T01:00:00Z',
      'updatedAt': '2026-12-11T02:00:00Z',
      'link': null,
    });
    expect((row.state, row.stale, row.own, row.source, row.origin), (SessionState.working, false, false, null, null));
    final odd = WorkSession.fromJson({
      'id': 'x',
      'title': '새 상태',
      'state': 'working',
      'status': 'sleeping',
      'progress': '',
      'sessionTitle': null,
      'model': null,
      'startedAt': '2026-12-11T01:00:00Z',
      'updatedAt': '2026-12-11T02:00:00Z',
      'link': null,
    });
    expect(odd.state, SessionState.working);
    final items = openHandoffs(sessions: [row], archivedIds: const {}, now: fixedNow);
    expect(handoffSummary(items), '맡긴 일 1개');
  });
}
