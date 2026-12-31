import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/work_thread.dart';

import 'conversations_test.dart' show MotionHub, messageTile;
import 'support/fake_hub.dart';

const id = 'work-1';

/// The main conversation names one piece of work, which has a thread of its own.
class WorkHub extends MotionHub {
  WorkHub({String state = 'working', String? status = '후보 비교하는 중'}) {
    fillChat(3);
    final sample = {...(contract['pages']['chat']['messages'] as List).first as Json};
    (contract['pages']['chat']['messages'] as List).first['works'] = [
      {'id': id, 'title': '제주 숙소 조사'},
      {'id': 'work-old', 'title': '오래된 일'},
    ];
    contract['threads'] = [
      {
        'id': id,
        'title': '제주 숙소 조사',
        'forum': null,
        'tags': <String>[],
        'version': 'w1',
        'activity': 9,
        'lastReply': 0,
        'readSeq': null, //
        'typing': status != null,
        'status': status,
        'state': state,
        'ai': 'Claude Code',
        'startedAt': fixedNow.subtract(const Duration(minutes: 12)).toUtc().toIso8601String(),
        'updatedAt': fixedNow.toUtc().toIso8601String(),
      },
    ];
    Json message(int seq, String text, Json more) => {...sample, 'id': 'w$seq', 'seq': seq, 'channelId': id, 'text': text, ...more};
    contract['pages'][id] = {
      'messages': [
        message(12, '후보 비교하는 중', {
          'author': 'engine',
          'steps': ['숙소 24곳 찾음', '후보 비교하는 중'],
        }),
        message(11, '주차되는 곳만 봐줘', {'author': 'owner', 'order': false}),
        message(10, '다음 달 제주 숙소를 알아본다', {'author': 'owner', 'order': true}),
      ],
      'more': null,
    };
  }

  @override
  Future<void> action(String room, String command, Json data, {files = const []}) async {
    actions.add({'room': room, 'command': command, ...data});
    if (command != 'stop') return;
    (contract['threads'] as List).first.addAll({'state': 'stopped', 'typing': false, 'status': null, 'version': 'w2'});
  }
}

class ReadWorkHub extends WorkHub implements OwnerReads {
  final reads = <(String, int)>[];
  @override
  Future<void> markRead(String room, int seq) async => reads.add((room, seq));
}

void main() {
  const phone = Size(390, 844);
  final link = find.byKey(const ValueKey('work-link-$id'));

  testWidgets('a message about work opens its thread, and back leads to the conversation', (t) async {
    final hub = WorkHub();
    final app = await pumpApp(t, phone, hub: hub);
    expect(find.descendant(of: link, matching: find.text('Claude Code에 맡겼어요 · 후보 비교하는 중')), findsOneWidget);
    // Too old to be opened: its name is all there is.
    expect(find.text('오래된 일'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('work-link-work-old')));
    await t.pumpAndSettle();
    expect(app.chat.roomId, 'chat');

    await t.tap(link);
    await t.pumpAndSettle();
    expect(app.chat.roomId, id);
    expect(find.text('Claude Code · 12분째'), findsOneWidget);
    expect(find.text('이 작업에 말하기'), findsOneWidget);
    expect(find.byType(WorkOrder), findsOneWidget);
    // Only the step that goes on is without its check.
    expect(find.descendant(of: find.byType(WorkSteps), matching: find.byType(Icon)), findsOneWidget);
    // The capsule does not repeat it.
    expect(find.text('후보 비교하는 중'), findsOneWidget);
    // It is no channel.
    expect(app.chat.channels.any((c) => c.id == id), isFalse);
    await t.tap(find.byTooltip('대화로'));
    await t.pumpAndSettle();
    expect(app.chat.roomId, 'chat');
  });

  testWidgets('the row says that the work waits for an answer', (t) async {
    await pumpApp(t, phone, hub: WorkHub(state: 'needs_input'));
    expect(find.descendant(of: link, matching: find.text('답을 기다리는 중')), findsOneWidget);
  });

  final waiting = find.byKey(const ValueKey('waiting-work'));
  testWidgets('a question of a thread is named above the composer until it is answered', (t) async {
    final hub = WorkHub(state: 'needs_input', status: null);
    final app = await pumpApp(t, phone, hub: hub);
    expect(find.descendant(of: waiting, matching: find.text('답을 기다려요 · 제주 숙소 조사')), findsOneWidget);
    await t.tap(waiting);
    await t.pumpAndSettle();
    expect(app.chat.roomId, id);
    expect(waiting, findsNothing);
    app.chat.backToParent();
    await t.pumpAndSettle();
    expect(waiting, findsOneWidget);
    (hub.contract['threads'] as List).first.addAll({'state': 'working', 'version': 'w2'});
    await app.chat.syncChat();
    await t.pumpAndSettle();
    expect(waiting, findsNothing);
  });

  testWidgets('several questions are chosen from a list, without those put away', (t) async {
    final hub = WorkHub(state: 'needs_input', status: null);
    final threads = hub.contract['threads'] as List;
    threads.add({...threads.first as Json, 'id': 'work-2', 'title': '항공권 조사'});
    threads.add({...threads.first as Json, 'id': 'work-3', 'title': '렌터카 조사', 'archived': true});
    final app = await pumpApp(t, phone, hub: hub);
    expect(find.text('답을 기다리는 일 2개'), findsOneWidget);
    await t.tap(waiting);
    await t.pumpAndSettle();
    expect(find.text('렌터카 조사'), findsNothing);
    await t.tap(find.text('항공권 조사'));
    await t.pumpAndSettle();
    expect(app.chat.roomId, 'work-2');
  });

  testWidgets('what is seen of a thread counts as read', (t) async {
    final hub = ReadWorkHub();
    (hub.contract['threads'] as List).first.addAll({'readSeq': 0, 'lastReply': 12, 'unreadCount': 1});
    final app = await pumpApp(t, phone, hub: hub);
    app.chat.openWork(id);
    await t.pumpAndSettle();
    expect(hub.reads.last, (id, 12));
  });

  testWidgets('a Mac window names the work once and stops it', (t) async {
    final hub = WorkHub();
    final app = await pumpApp(t, const Size(1100, 760), hub: hub);
    app.chat.openWork(id);
    await t.pumpAndSettle();
    expect(find.text('제주 숙소 조사'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('work-stop')));
    await t.pumpAndSettle();
    expect(hub.actions.last['command'], 'stop');
    await t.tap(find.byTooltip('대화로'));
    await t.pumpAndSettle();
    expect(app.chat.roomId, 'chat');
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('the owner writes to the work and stops it', (t) async {
    final hub = WorkHub();
    final app = await pumpApp(t, phone, hub: hub);
    app.chat.openWork(id);
    await t.pumpAndSettle();
    await t.enterText(find.byType(EditableText).first, '애월 쪽으로');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('send')));
    await t.pumpAndSettle();
    expect(hub.actions.last, containsPair('room', id));
    expect(hub.actions.last, containsPair('text', '애월 쪽으로'));
    await t.tap(find.byKey(const ValueKey('work-stop')));
    await t.pumpAndSettle();
    expect(hub.actions.last, {'room': id, 'command': 'stop'});
    expect(find.text('Claude Code · 멈춤'), findsOneWidget);
    expect(find.byKey(const ValueKey('work-stop')), findsNothing);
  });

  testWidgets('the capsule about one piece of work opens it', (t) async {
    final hub = WorkHub();
    hub.chat.addAll({'typing': true, 'status': '제주 숙소 조사 진행 중', 'thread': id});
    final app = await pumpApp(t, phone, hub: hub);
    await t.tap(find.byKey(const ValueKey('progress-pill')));
    await t.pumpAndSettle();
    expect(app.chat.roomId, id);
  });

  testWidgets('messages of a thread cannot be changed or reacted to', (t) async {
    final app = await pumpApp(t, phone, hub: WorkHub());
    app.chat.openWork(id);
    await t.pumpAndSettle();
    await t.longPress(find.descendant(of: messageTile('w11'), matching: find.textContaining('주차')));
    await t.pumpAndSettle();
    expect(find.text('답장'), findsOneWidget);
    expect(find.text('메시지 수정'), findsNothing);
    expect(find.byKey(const ValueKey('react-👍')), findsNothing);
  });

  testWidgets('a call is a thread that is only read', (t) async {
    final hub = WorkHub();
    final contract = hub.contract, sample = {...(contract['pages'][id]['messages'] as List).last as Json};
    (contract['threads'] as List).add({
      ...(contract['threads'] as List).first as Json,
      'id': 'call-1',
      'title': '생일 묻기 · 45초',
      'state': 'done',
      'typing': false,
      'status': null,
      'ai': null,
      'input': false,
    });
    contract['pages']['call-1'] = {
      'messages': [
        for (final (seq, author, text, kind) in [(22, 'engine', '5월 3일이에요', 'turn'), (21, 'owner', '내 생일이 언제야?', 'turn'), (20, 'engine', '통화 시작', 'start')])
          {
            ...sample,
            'id': 'c$seq',
            'seq': seq,
            'channelId': 'call-1',
            'author': author,
            'order': false,
            'text': text,
            'call': {'id': 'call-1', 'kind': kind, 'interrupted': false},
          },
      ],
      'more': null,
    };
    final app = await pumpApp(t, phone, hub: hub);
    app.chat.openWork('call-1');
    await t.pumpAndSettle();
    expect(find.text('생일 묻기 · 45초'), findsOneWidget);
    expect(find.textContaining('내 생일이 언제야?'), findsOneWidget);
    expect(find.textContaining('통화 시작'), findsOneWidget);
    // Every line of it was said in the call, so none has to say so.
    expect(find.text('통화'), findsNothing);
    expect(find.byType(EditableText), findsNothing);
    expect(find.byKey(const ValueKey('work-stop')), findsNothing);
    expect(find.byKey(const ValueKey('work-archive')), findsNothing);
  });

  testWidgets('a hub without threads shows none', (t) async {
    final app = await pumpApp(t, phone, hub: MotionHub()..fillChat(2));
    expect(app.chat.directory.threads, isEmpty);
    expect(find.byType(WorkLink), findsNothing);
  });
}
