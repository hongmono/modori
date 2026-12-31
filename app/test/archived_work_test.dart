import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/tasks/domain/board.dart';
import 'package:modori/features/tasks/domain/tasks.dart';

import 'support/fake_hub.dart';
import 'work_thread_test.dart' show WorkHub, id;

/// One piece of work that ended three days ago.
class ArchiveHub extends WorkHub implements SessionApi {
  ArchiveHub({super.state = 'done', bool? archived = false}) : super(status: null) {
    thread['archived'] = archived;
  }

  Map<String, dynamic> get thread => (contract['threads'] as List).first as Map<String, dynamic>;

  @override
  Future<List<Task>> tasks() async => [];
  @override
  Future<SessionSnapshot> sessions() async => (
    rows: [
      if (thread['archived'] != true)
        WorkSession(
          id: id,
          title: '제주 숙소 조사',
          progress: '세 곳을 찾았어요',
          sessionTitle: null,
          state: switch (thread['state']) {
            'working' => SessionState.working,
            'needs_input' => SessionState.needsInput,
            _ => SessionState.done,
          },
          thread: true,
          startedAt: fixedNow.subtract(const Duration(days: 3)),
          updatedAt: fixedNow.subtract(const Duration(days: 3)),
          link: null,
        ),
    ],
    disconnected: <String>{},
    archivedIds: <String>{},
  );

  @override
  Future<void> action(String room, String command, Map<String, dynamic> data, {files = const []}) async {
    if (command != 'archive') return super.action(room, command, data, files: files);
    actions.add({'room': room, 'command': command, ...data});
    thread.addAll({'archived': data['archived'], 'version': 'archived-${data['archived']}'});
  }
}

void main() {
  const phone = Size(390, 844);
  final button = find.byKey(const ValueKey('work-archive'));
  final fold = find.byKey(const ValueKey('archived-toggle'));
  final row = find.byKey(const ValueKey('archived-$id'));
  final card = find.byKey(const ValueKey('session-$id'));

  for (final (size, platform) in [(phone, TargetPlatform.android), (const Size(1100, 760), TargetPlatform.macOS)]) {
    testWidgets('a thread that ended is put away and taken out again on ${platform.name}', (t) async {
      final hub = ArchiveHub();
      final app = await pumpApp(t, size, hub: hub);
      app.chat.openWork(id);
      await t.pumpAndSettle();
      await t.tap(button);
      await t.pumpAndSettle();
      expect(hub.actions.last, {'room': id, 'command': 'archive', 'archived': true});
      expect(app.chat.roomId, 'chat');

      app.chat.openWork(id);
      await t.pumpAndSettle();
      expect(find.byTooltip('보관함에서 꺼내기'), findsOneWidget);
      await t.tap(button);
      await t.pumpAndSettle();
      expect(hub.actions.last, {'room': id, 'command': 'archive', 'archived': false});
      expect(app.chat.roomId, id);
      expect(find.byTooltip('보관하기'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(platform));
  }

  for (final hub in [ArchiveHub(archived: null), ArchiveHub(state: 'working')]) {
    testWidgets('no button to put away: ${hub.thread['state']}, ${hub.thread['archived']}', (t) async {
      final app = await pumpApp(t, phone, hub: hub);
      app.chat.openWork(id);
      await t.pumpAndSettle();
      expect(button, findsNothing);
    });
  }

  testWidgets('a question that nobody wants to answer is put away', (t) async {
    final hub = ArchiveHub(state: 'needs_input');
    final app = await pumpApp(t, phone, hub: hub);
    app.chat.openWork(id);
    await t.pumpAndSettle();
    await t.tap(button);
    await t.pumpAndSettle();
    expect(hub.actions.last, {'room': id, 'command': 'archive', 'archived': true});
    expect(app.chat.roomId, 'chat');
    expect(find.byKey(const ValueKey('waiting-work')), findsNothing);
  });

  testWidgets('the page of work opens a thread and gets it back', (t) async {
    final hub = ArchiveHub();
    final app = await pumpApp(t, const Size(1100, 760), hub: hub);
    app.selectTab(AppTab.tasks);
    await t.pumpAndSettle();
    expect(fold, findsNothing);
    await t.tap(card);
    await t.pumpAndSettle();
    expect((app.tab, app.chat.roomId), (AppTab.chat, id));
    await t.tap(button);
    await t.pumpAndSettle();
    expect(app.tab, AppTab.tasks);
    expect(card, findsNothing);
    expect(row, findsNothing);

    await t.tap(fold);
    await t.pumpAndSettle();
    await t.tap(row);
    await t.pumpAndSettle();
    expect(app.chat.roomId, id);
    await t.tap(find.byTooltip('대화로'));
    await t.pumpAndSettle();
    expect(app.tab, AppTab.tasks);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  for (final (size, platform, open) in [
    (phone, TargetPlatform.android, 'tasks-badge'),
    (const Size(1100, 760), TargetPlatform.macOS, 'tasks-button'),
  ]) {
    testWidgets('the list over the chat opens what was put away on ${platform.name}', (t) async {
      final app = await pumpApp(t, size, hub: ArchiveHub(archived: true));
      await t.tap(find.byKey(ValueKey(open)));
      await t.pumpAndSettle();
      await t.tap(fold);
      await t.pumpAndSettle();
      await t.tap(row);
      await t.pumpAndSettle();
      expect(app.chat.roomId, id);
      expect(button.hitTestable(), findsOneWidget);
      expect(fold, findsNothing);
    }, variant: TargetPlatformVariant.only(platform));
  }

  test('a stopped thread is over, and stays until it is put away', () async {
    WorkSession old(bool thread) => WorkSession(
      id: '$thread',
      title: '',
      progress: '',
      sessionTitle: null,
      state: SessionState.stopped,
      thread: thread,
      link: null, //
      startedAt: fixedNow.subtract(const Duration(days: 5)),
      updatedAt: fixedNow.subtract(const Duration(days: 5)),
    );
    final board = buildBoard(tasks: [], sessions: [old(true), old(false)], archivedIds: {}, now: fixedNow, query: '', today: false);
    expect(
      {
        for (final lane in board.entries)
          for (final i in lane.value) i.id: lane.key,
      },
      {'true': Lane.done},
    );
  });
}
