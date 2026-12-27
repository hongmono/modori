import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/domain/models.dart';

import 'handoffs_test.dart' show HandoffHub, changed, panel, sheet, work;
import 'support/fake_hub.dart';

WorkSession helper(String id, {int minutes = 12, String step = '자료 읽는 중', SessionState state = SessionState.working, bool stale = false}) {
  final start = fixedNow.subtract(Duration(minutes: minutes));
  return work('omo:st_$id', state, progress: step, source: '모도리', stale: stale).copyWith(startedAt: start, turnStartedAt: start);
}

final pill = find.byKey(const ValueKey('progress-pill'));

/// What the capsule says, from left to right.
String said(WidgetTester t) =>
    t.widgetList<Text>(find.descendant(of: pill, matching: find.byType(Text))).map((w) => w.data).join();

/// Ends the helpers, so that no timer is left behind.
Future<void> end(WidgetTester t, HandoffHub hub) async {
  hub
    ..offline = false
    ..rows = [];
  await changed(t, hub);
  expect(pill, findsNothing);
}

void main() {
  const phone = Size(390, 844);
  HandoffHub hubWith(List<WorkSession> rows, {String? status}) => HandoffHub()
    ..fillChat(20)
    ..status(status)
    ..rows = rows;

  testWidgets('one helper shows its step and how long it has run', (t) async {
    final hub = hubWith([helper('a')]);
    await pumpApp(t, phone, hub: hub);
    expect(said(t), '자료 읽는 중 · 12분째');
    hub.rows = [helper('a', step: '시험 돌리는 중')];
    await changed(t, hub);
    expect(said(t), '시험 돌리는 중 · 12분째');
    // A hub that knows no step still names the work.
    hub.rows = [helper('a', step: '', minutes: 0)];
    await changed(t, hub);
    expect(said(t), '일 omo:st_a · 방금 시작');
    await end(t, hub);
  });

  testWidgets('of several helpers the longest running one speaks and the rest are counted', (t) async {
    final hub = hubWith([helper('new', minutes: 2, step: '새 일'), helper('old', minutes: 75, step: '오래된 일'), helper('mid', minutes: 9)]);
    await pumpApp(t, phone, hub: hub);
    expect(said(t), '오래된 일 · 1시간 15분째 외 2개');
    await end(t, hub);
  });

  testWidgets('sessions in other tools never stand in the capsule', (t) async {
    final hub = hubWith([for (final id in ['t3:1', 'ask:2', 'chat:3', 'work-omo:4', 'own:5']) work(id, SessionState.working)]);
    await pumpApp(t, phone, hub: hub);
    expect(pill, findsNothing);
  });

  testWidgets('a helper that ended, failed or could not be checked leaves nothing behind', (t) async {
    final hub = hubWith([]);
    await pumpApp(t, phone, hub: hub);
    expect(pill, findsNothing);
    for (final gone in [
      <WorkSession>[],
      [helper('a', state: SessionState.done)],
      [helper('a', state: SessionState.stopped)],
      [helper('a', stale: true)],
    ]) {
      hub.rows = [helper('a')];
      await changed(t, hub);
      expect(pill, findsOneWidget);
      hub.rows = gone;
      await changed(t, hub);
      expect(pill, findsNothing);
    }
    await end(t, hub);
  });

  testWidgets('a hub that is gone is noticed without its word, and so is its return', (t) async {
    final hub = hubWith([helper('a')]);
    final app = await pumpApp(t, phone, hub: hub);
    // Read once more under the test's clock.
    await app.work.syncSessions(quiet: true);
    await t.pump();
    expect(pill, findsOneWidget);
    hub.offline = true;
    await t.pump(const Duration(minutes: 1));
    await t.pumpAndSettle();
    expect(pill, findsNothing);
    hub.offline = false;
    await t.pump(const Duration(minutes: 1));
    await t.pumpAndSettle();
    expect(pill, findsOneWidget);
    await end(t, hub);
  });

  testWidgets('the status of the session comes first and the capsule stays in its place', (t) async {
    final hub = hubWith([helper('a'), helper('b', minutes: 3)], status: '답을 쓰는 중');
    final app = await pumpApp(t, phone, hub: hub);
    expect(said(t), '답을 쓰는 중 · 뒤에서 2개 · 12분째');
    final before = t.getRect(pill), newest = t.getRect(find.text('대화 20'));
    hub.status(null);
    await t.runAsync(app.refresh);
    await t.pumpAndSettle();
    expect(said(t), '자료 읽는 중 · 12분째 외 1개');
    expect(pill, findsOneWidget);
    expect((t.getRect(pill).topLeft, t.getRect(pill).height), (before.topLeft, before.height));
    expect(t.getRect(find.text('대화 20')), newest);
    hub
      ..status('답을 쓰는 중')
      ..rows = [];
    await t.runAsync(app.refresh);
    await changed(t, hub);
    expect(said(t), '답을 쓰는 중');
    hub.status(null);
    await t.runAsync(app.refresh);
    await t.pumpAndSettle();
    expect(pill, findsNothing);
  });

  testWidgets('a tap opens the list of the work', (t) async {
    final hub = hubWith([helper('a')]);
    await pumpApp(t, phone, hub: hub);
    await t.tap(pill);
    await t.pumpAndSettle();
    expect(sheet, findsOneWidget);
    // It tells the same time as the capsule, not how long ago the last step was.
    expect(find.descendant(of: sheet, matching: find.text('모도리 · 12분째')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('tasks-close')));
    await t.pumpAndSettle();
    await end(t, hub);
  });

  testWidgets('the session\'s own status alone opens nothing', (t) async {
    final hub = hubWith([], status: '답을 쓰는 중');
    await pumpApp(t, phone, hub: hub);
    await t.tap(pill, warnIfMissed: false);
    await t.pumpAndSettle();
    expect(sheet, findsNothing);
  });

  testWidgets('with the work beside the conversation a tap keeps it there', (t) async {
    final hub = hubWith([helper('a')]);
    await pumpApp(t, const Size(1280, 860), hub: hub);
    expect(panel, findsOneWidget);
    await t.tap(pill, warnIfMissed: false);
    await t.pumpAndSettle();
    expect(panel, findsOneWidget);
    await end(t, hub);
  });

  testWidgets('the minutes go on without a word from the hub', (t) async {
    var now = fixedNow;
    final hub = hubWith([helper('a', minutes: 0)]);
    await pumpApp(t, phone, hub: hub, clock: () => now);
    expect(said(t), '자료 읽는 중 · 방금 시작');
    for (final minute in ['1분째', '2분째']) {
      now = now.add(const Duration(minutes: 1));
      await t.pump(const Duration(minutes: 1));
      await t.pump();
      expect(said(t), '자료 읽는 중 · $minute');
    }
    await end(t, hub);
  });

  testWidgets('a long step is cut, never the time and the count, also with large text', (t) async {
    final hub = hubWith([helper('a', step: '아주 긴 단계 이름을 가진 일이라서 한 줄에 다 들어가지 않는 글', minutes: 754), helper('b')]);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(t, const Size(320, 640), hub: hub);
    expect(t.takeException(), isNull);
    t.platformDispatcher.textScaleFactorTestValue = 1;
    await t.pumpAndSettle();
    final tail = t.renderObject<RenderParagraph>(find.descendant(of: find.byKey(const ValueKey('progress-helpers')), matching: find.byType(RichText)));
    expect(said(t), endsWith(' · 12시간 34분째 외 1개'));
    expect(tail.didExceedMaxLines, isFalse);
    expect(t.getRect(pill).right, lessThanOrEqualTo(320));
    await end(t, hub);
  });
}
