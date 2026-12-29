import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/chat/presentation/chat.dart';
import 'package:modori/features/tasks/presentation/reply_field.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

void main() {
  testWidgets('a channel without a place to write still has buttons to press', (tester) async {
    final hub = ChatHub();
    final row = hub.contract['rooms'].firstWhere((r) => r['id'] == 'english')
      ..['input'] = false
      ..['version'] = 'v1';
    hub.contract['pages']['english']['messages'] = [
      {
        ...hub.contract['pages']['chat']['messages'].first as Map<String, dynamic>,
        'id': 'ask',
        'seq': 1,
        'channelId': 'english',
        'author': 'engine',
        'text': '일정에 넣을까요?',
        'question': {'key': 'k', 'options': ['넣기', '무시'], 'other': false, 'multi': false},
      },
    ];
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    s.chat.openRoom('english');
    await tester.pumpAndSettle();
    for (final size in const [Size(410, 920), Size(880, 900), Size(920, 410)]) {
      setSize(tester, size);
      await tester.pumpAndSettle();
      expect(find.byType(Composer), findsNothing);
      expect(find.text('읽기 전용'), findsNothing);
      expect(find.text('넣기'), findsOneWidget);
    }
    await tester.longPress(find.text('일정에 넣을까요?'));
    await tester.pumpAndSettle();
    expect(find.text('복사'), findsOneWidget);
    expect(find.text('답장'), findsNothing);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('넣기'));
    await tester.pumpAndSettle();
    expect(hub.actions.single, containsPair('indices', [0]));
    row['input'] = true;
    row['version'] = 'v2';
    await s.chat.syncChat();
    await tester.pumpAndSettle();
    expect(find.byType(Composer), findsOneWidget);
  });

  testWidgets('the list of tasks can do without a place to write', (tester) async {
    final s = await pumpApp(tester, const Size(410, 860), hub: ChatHub()..fillChat(1));
    s.selectTab(AppTab.tasks);
    await tester.pumpAndSettle();
    expect(find.byType(ReplyField), findsOneWidget);
    s.assistant.value = Assistant.fromHub('', {'assistantId': 'a', 'name': '모도리', 'address': '', 'tone': ''}, [
      {
        'id': 'tasks',
        'name': '작업',
        'enabled': true,
        'surfaces': [
          {'kind': 'tasks', 'id': 'tasks', 'title': '작업', 'input': false},
        ],
      },
    ]);
    await tester.pumpAndSettle();
    expect(find.byType(ReplyField), findsNothing);
  });
}
