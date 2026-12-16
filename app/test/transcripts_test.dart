import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/presentation/chat.dart';
import 'package:modori/features/chat/presentation/message.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

void main() {
  for (final (room, partner) in [('sky', '하늘'), ('sea', '바다')]) {
    testWidgets('read only $room keeps both speakers distinct and updates without actions', (tester) async {
      final hub = ChatHub()..fillChat(1);
      final row = hub.contract['rooms'].firstWhere((r) => r['id'] == room);
      final page = hub.contract['pages'][room];
      void publish(String author, String text, int seq) {
        row['version'] = 'v$seq';
        page['messages'].insert(0, {
          ...hub.contract['pages']['chat']['messages'].first as Map<String, dynamic>,
          'id': 'post$seq',
          'seq': seq,
          'channelId': room,
          'author': author,
          'text': text,
          'reactions': ['👍'],
        });
      }

      publish('engine', '준비됐어요?', 1);
      final s = await pumpApp(tester, const Size(880, 900), hub: hub);
      expect(find.text('모도리 ↔ $partner'), findsWidgets);
      expect(find.image(partnerImage(room)), findsOneWidget);
      s.chat.openRoom(room);
      await tester.pumpAndSettle();
      expect(s.chat.readOnly, isTrue);
      expect(find.text('준비됐어요?'), findsOneWidget);
      publish(room, '네, 준비됐어요.', 2);
      await s.chat.syncChat();
      await tester.pumpAndSettle();
      for (final size in const [Size(410, 920), Size(880, 900), Size(920, 410)]) {
        setSize(tester, size);
        await tester.pumpAndSettle();
        expect(find.byType(Composer), findsNothing);
        expect(find.text('읽기 전용'), findsOneWidget);
        expect(find.text(partner), findsOneWidget);
        final rows = find.byType(MessageTile);
        expect(find.descendant(of: rows, matching: find.byType(CircleAvatar)), findsNothing);
        expect(find.descendant(of: rows, matching: find.image(partnerImage(room))), findsOneWidget);
        expect(find.image(partnerImage(room)), findsWidgets);
        expect(find.text('👍'), findsNothing);
        expect(tester.getCenter(find.text('네, 준비됐어요.')).dx, lessThan(tester.getCenter(find.text('준비됐어요?')).dx));
      }
      await tester.longPress(find.text('네, 준비됐어요.'));
      await tester.pumpAndSettle();
      expect(find.text('답장'), findsNothing);
      s.chat.setDraft('전송하지 않음');
      await s.chat.sendDraft();
      expect(hub.actions, isEmpty);
      s.chat.openRoom('chat');
      await tester.pumpAndSettle();
      expect(find.byType(Composer), findsOneWidget);
    });
  }
}
