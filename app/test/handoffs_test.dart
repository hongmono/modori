import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/chat/presentation/message.dart';
import 'package:modori/features/tasks/domain/board.dart';
import 'package:modori/features/tasks/presentation/work_row.dart';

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

final line = find.byKey(const ValueKey('handoff-line'));
final list = find.byKey(const ValueKey('handoff-list'));
final rows = find.descendant(of: list, matching: find.byType(WorkRow));
final chat = find.byKey(const PageStorageKey('chat'));
final field = find.byType(EditableText);

ScrollPosition position(WidgetTester t) => t.widget<ListView>(chat).controller!.position;
Finder message(String id) => find.byWidgetPredicate((w) => w is MessageTile && w.message.id == id);

Future<void> changed(WidgetTester t, HandoffHub hub) async {
  await t.runAsync(() async {
    hub.events.add(ScreenChange.sessions);
    await Future<void>.delayed(Duration.zero);
  });
  await t.pump(const Duration(seconds: 3));
  await t.pumpAndSettle();
}

void main() {
  const phone = Size(390, 844);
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

  testWidgets('work handed to another assistant has a row of its own and no thread to open', (t) async {
    // What the hub serves for a row that names only its title, state, turn and who has it.
    Map<String, dynamic> row(String id, String title, String state, String who, {String? status, String? name}) => {
      'id': id,
      'title': title,
      'state': state,
      'status': ?status,
      'pending': status == 'waiting',
      'progress': '',
      'sessionTitle': null,
      'steps': [],
      'requests': [],
      'assignee': who,
      'assigneeName': ?name,
      'turnStartedAt': fixedNow.subtract(const Duration(minutes: 40)).toIso8601String(),
      'progressAt': fixedNow.toIso8601String(),
      'startedAt': fixedNow.subtract(const Duration(days: 3)).toIso8601String(),
      'updatedAt': fixedNow.toIso8601String(),
      'link': null,
    };
    final hub = HandoffHub()
      ..fillChat(5)
      ..rows = [
        WorkSession.fromJson(row('d1', '설계 검토', 'working', 'helper', name: '도우미')),
        WorkSession.fromJson(row('m1', '이름 짓기', 'needs_input', 'assistant')),
        WorkSession.fromJson(row('t1', '사진 정리', 'working', 'designer', status: 'waiting')),
      ];
    final app = await pumpApp(t, phone, hub: hub);
    await t.tap(line);
    await t.pumpAndSettle();
    Finder text(String s) => find.descendant(of: list, matching: find.text(s, findRichText: true));
    expect(text('답 필요 · assistant'), findsOneWidget);
    expect(text('도우미 · 일하는 중'), findsOneWidget);
    expect(text('designer · 기다리는 중'), findsOneWidget);
    // The turn, not the three days of the session.
    expect(text(' · 40분째'), findsOneWidget);
    expect(find.textContaining('3일'), findsNothing);

    await t.tap(find.descendant(of: list, matching: find.text('설계 검토')));
    await t.pumpAndSettle();
    expect(app.tab, AppTab.tasks);
    expect(find.text('작업 상세'), findsOneWidget);
    expect(find.text('맡은 쪽  도우미', findRichText: true), findsOneWidget);
    expect(find.text('열기'), findsNothing);

    // The board says it where the time stands.
    app.work.closeDetail();
    app.selectTab(AppTab.tasks);
    await t.pumpAndSettle();
    if (find.byKey(const ValueKey('board-pages')).evaluate().isNotEmpty) {
      await t.tap(find.byKey(const ValueKey('lane-running')));
      await t.pumpAndSettle();
    }
    expect(find.byWidgetPredicate((w) => w is Tooltip && (w.message ?? '').startsWith('맡은 쪽 도우미 · 시작 ')), findsOneWidget);
  });

  testWidgets('one line opens the list in place, the owed answer first, and closes it again', (t) async {
    final hub = HandoffHub()
      ..fillChat(20)
      ..rows = [...busy, work('d', SessionState.done), work('me', SessionState.working, own: true)];
    final app = await pumpApp(t, phone, hub: hub);
    expect(find.text('맡긴 일 3개 · 답 필요 1'), findsOneWidget);
    expect(list, findsNothing);
    final at = t.getRect(line), input = t.getRect(field);

    await t.tap(line);
    await t.pumpAndSettle();
    expect(app.tab, AppTab.chat);
    expect(list, findsOneWidget);
    expect(t.getRect(line), at, reason: 'the line stays under the finger');
    expect(t.getRect(field), input);
    expect(t.getRect(list).bottom, lessThanOrEqualTo(at.top));
    expect(t.widgetList<WorkRow>(rows).map((r) => r.item.id), ['c', 'a', 'b']);
    Finder text(String s) => find.descendant(of: list, matching: find.text(s, findRichText: true));
    expect(text('일 c'), findsOneWidget);
    expect(text('답 필요 · 폴더 작업실 · 색을 골라 주세요'), findsOneWidget);
    expect(text(' · 12분 전'), findsOneWidget);
    expect(text('코덱스 · 초안을 쓰고 있어요'), findsOneWidget);
    expect(text('코덱스 · 빌드 기다리는 중'), findsOneWidget);

    await t.tap(line);
    await t.pumpAndSettle();
    expect(list, findsNothing);
    expect(t.getRect(line), at);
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

  testWidgets('a row opens its detail, and back leads to the open list', (t) async {
    final app = await pumpApp(
      t,
      phone,
      hub: HandoffHub()
        ..fillChat(5)
        ..rows = busy,
    );
    await t.tap(line);
    await t.pumpAndSettle();
    await t.tap(rows.first);
    await t.pumpAndSettle();
    expect(app.tab, AppTab.tasks);
    expect(find.text('작업 상세'), findsOneWidget);
    expect(find.text('폴더 작업실', findRichText: true), findsNothing);
    expect(find.textContaining('폴더 작업실', findRichText: true), findsOneWidget);
    await t.tap(find.byTooltip('뒤로'));
    await t.pumpAndSettle();
    expect(app.tab, AppTab.chat);
    expect(list, findsOneWidget);
  });

  testWidgets('nothing handed over, no line; it comes and goes without leaving the list open', (t) async {
    final hub = HandoffHub()
      ..fillChat(5)
      ..rows = [work('d', SessionState.done), work('me', SessionState.working, own: true)];
    final app = await pumpApp(t, phone, hub: hub);
    expect(line, findsNothing);
    final input = t.getRect(field);
    hub.rows = busy;
    await changed(t, hub);
    expect(find.text('맡긴 일 3개 · 답 필요 1'), findsOneWidget);
    expect(t.getRect(field), input);
    await t.tap(line);
    await t.pumpAndSettle();
    hub.rows = [];
    await changed(t, hub);
    expect(line, findsNothing);
    expect(app.workState.handoffsOpen, isFalse);
    hub.rows = busy;
    await changed(t, hub);
    expect(line, findsOneWidget);
    expect(list, findsNothing);
  });

  testWidgets('much work scrolls inside a limited height, also above the keyboard', (t) async {
    await pumpApp(
      t,
      phone,
      hub: HandoffHub()
        ..fillChat(20)
        ..rows = [for (var i = 0; i < 20; i++) work('$i', SessionState.working, minutes: i)],
    );
    await t.tap(line);
    await t.pumpAndSettle();
    expect(t.getSize(list).height, lessThanOrEqualTo(264));
    final inner = t.state<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable))).position;
    expect(inner.maxScrollExtent, greaterThan(0));
    final before = position(t).pixels;
    await t.drag(list, const Offset(0, -120));
    await t.pumpAndSettle();
    expect(inner.pixels, greaterThan(0));
    expect(position(t).pixels, before, reason: 'the conversation does not scroll along');

    for (final size in [phone, const Size(360, 640)]) {
      setSize(t, size);
      t.view.viewInsets = const FakeViewPadding(bottom: 320);
      await t.pumpAndSettle();
      if (list.evaluate().isNotEmpty) {
        // The newest message keeps its place above the list, the field below it.
        expect(t.getRect(message('m20')).bottom, lessThanOrEqualTo(t.getRect(list).top + 1));
        expect(t.getRect(message('m20')).bottom, greaterThan(0));
        expect(t.getRect(list).bottom, lessThanOrEqualTo(t.getRect(field).top));
      }
      expect(t.getRect(field).bottom, lessThanOrEqualTo(size.height - 320));
      expect(t.takeException(), isNull);
    }
    expect(list, findsOneWidget);
  });

  testWidgets('a long draft makes room for the list', (t) async {
    await pumpApp(
      t,
      phone,
      hub: HandoffHub()
        ..fillChat(20)
        ..rows = [for (var i = 0; i < 20; i++) work('$i', SessionState.working)],
    );
    t.view.viewInsets = const FakeViewPadding(bottom: 320);
    await t.enterText(field, List.filled(20, '긴 초안').join('\n'));
    await t.tap(line);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(t.getRect(list).top, greaterThan(0));
    expect(t.getRect(field).bottom, lessThanOrEqualTo(844 - 320));
  });

  testWidgets('messages fade out above the line and are covered behind it', (t) async {
    final hub = HandoffHub()
      ..fillChat(20)
      ..rows = busy;
    await pumpApp(t, phone, hub: hub);
    final band = find.byKey(const ValueKey('chat-fade-band'));
    final area = find.byKey(const ValueKey('chat-bottom-fade'));
    Color edge() => ((t.widget<DecoratedBox>(band).decoration as BoxDecoration).gradient! as LinearGradient).colors.last;
    // With the newest message against the composer, nothing covers it.
    expect(edge().a, 0);
    t.widget<ListView>(chat).controller!.jumpTo(120);
    await t.pumpAndSettle();
    // Scrolled up, messages fade out over the band, as under the header.
    final gradient = (t.widget<DecoratedBox>(band).decoration as BoxDecoration).gradient! as LinearGradient;
    expect(gradient.colors.first.a, 0);
    expect(edge().a, closeTo(.92, 0.01));
    final label = t.getRect(find.text('맡긴 일 3개 · 답 필요 1'));
    expect(t.getRect(band).bottom, lessThanOrEqualTo(label.top + 0.1));
    // Covered by the middle of the line and below it.
    final cover = (t.widget<DecoratedBox>(area).decoration as BoxDecoration).gradient! as LinearGradient;
    final rect = t.getRect(area);
    expect(rect.top + rect.height * cover.stops!.last, lessThanOrEqualTo(label.center.dy + 1));
    expect(cover.colors.last.a, 1);
    expect(rect.bottom, greaterThanOrEqualTo(t.getRect(field).bottom));
  });

  testWidgets('the message being read does not move on any frame', (t) async {
    await pumpApp(
      t,
      phone,
      hub: HandoffHub()
        ..fillChat(45)
        ..rows = busy,
    );
    position(t).jumpTo(900);
    await t.pumpAndSettle();
    final tile = message(t.widgetList<MessageTile>(find.byType(MessageTile)).elementAt(4).message.id);
    final at = t.getTopLeft(tile).dy;
    for (var press = 0; press < 2; press++) {
      await t.tap(line);
      for (var i = 0; i < 24; i++) {
        await t.pump(const Duration(milliseconds: 16));
        expect(t.getTopLeft(tile).dy, closeTo(at, .5));
      }
    }
  });

  testWidgets('the assistant at work and the handed-over work are both there, one below the other', (t) async {
    final hub = HandoffHub()
      ..fillChat(8)
      ..status('장보기 목록 정리 중')
      ..rows = busy;
    final app = await pumpApp(t, phone, hub: hub);
    final pill = find.byKey(const ValueKey('progress-pill'));
    void apart() {
      expect(pill, findsOneWidget);
      expect(line, findsOneWidget);
      expect(t.getRect(pill).overlaps(t.getRect(line)), isFalse);
      if (list.evaluate().isNotEmpty) expect(t.getRect(pill).overlaps(t.getRect(list)), isFalse);
    }

    apart();
    await t.tap(line);
    for (var i = 0; i < 24; i++) {
      await t.pump(const Duration(milliseconds: 16));
      apart();
    }
    // The assistant's own line changes; the other one stays as it is.
    final at = t.getRect(line);
    for (final status in ['가게 찾는 중', null, '정리하는 중']) {
      hub.status(status);
      app.chat.directory = await hub.directory();
      for (var i = 0; i < 24; i++) {
        await t.pump(const Duration(milliseconds: 16));
        expect(t.getRect(line), at);
      }
    }
    await t.pumpAndSettle();
    apart();
  });

  testWidgets('what could not be checked never claims to be running', (t) async {
    final hub = HandoffHub()
      ..fillChat(5)
      ..rows = [work('a', SessionState.working, stale: true, minutes: 9)];
    await pumpApp(t, phone, hub: hub);
    expect(find.text('맡긴 일 1개 · 확인 못 함 1'), findsOneWidget);
    await t.tap(line);
    await t.pumpAndSettle();
    expect(find.text('확인 못 함 · 코덱스'), findsOneWidget);
    expect(find.text(' · 마지막 확인 9분 전'), findsOneWidget);
    expect(find.textContaining('쓰고 있어요'), findsNothing);
    await t.tap(rows.first);
    await t.pumpAndSettle();
    expect(find.text('확인 못 함'), findsOneWidget);
    expect(find.text('작업 중'), findsNothing);
    await t.tap(find.byTooltip('뒤로'));
    await t.pumpAndSettle();
    // The same when the hub itself does not answer.
    hub.rows = [work('a', SessionState.working)];
    await changed(t, hub);
    expect(find.text('맡긴 일 1개'), findsOneWidget);
    hub.offline = true;
    await changed(t, hub);
    expect(find.text('맡긴 일 1개 · 확인 못 함 1'), findsOneWidget);
  });

  testWidgets('a session that asks lights the dot and says so in the conversation', (t) async {
    final hub = HandoffHub()
      ..fillChat(5)
      ..rows = [work('a', SessionState.working)];
    await pumpApp(t, const Size(880, 900), hub: hub);
    final dot = find.byKey(const ValueKey('task-dot'));
    expect(find.text('맡긴 일 1개'), findsOneWidget);
    expect(dot, findsNothing);
    hub.rows = [work('a', SessionState.needsInput)];
    await changed(t, hub);
    expect(dot, findsOneWidget);
    expect(find.text('맡긴 일 1개 · 답 필요 1'), findsOneWidget);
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
    await t.tap(line);
    await t.pumpAndSettle();
    await t.tap(rows.first);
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

  testWidgets('a wide screen shows the same list beside the conversation instead of the line', (t) async {
    final hub = HandoffHub()
      ..fillChat(20)
      ..rows = busy;
    final app = await pumpApp(t, const Size(880, 900), hub: hub);
    final dock = find.byKey(const ValueKey('work-dock'));
    // With the sidebar there is no room for a third column.
    expect(app.settings.sidebarOpen, isTrue);
    expect(dock, findsNothing);
    expect(line, findsOneWidget);
    app.settings.toggleSidebar();
    await t.pumpAndSettle();
    expect(dock, findsOneWidget);
    expect(line, findsNothing);
    expect(find.descendant(of: dock, matching: find.byType(WorkRow)), findsNWidgets(3));
    expect(t.getRect(field).right, lessThan(t.getRect(dock).left));
    hub.rows = [];
    await changed(t, hub);
    expect(dock, findsNothing);
    hub.rows = busy;
    await changed(t, hub);
    await t.tap(find.descendant(of: dock, matching: find.byType(WorkRow)).first);
    await t.pumpAndSettle();
    expect(app.workState.selectedTaskId, 'c');
    expect(dock, findsNothing);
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
      expect(line, findsNothing);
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
