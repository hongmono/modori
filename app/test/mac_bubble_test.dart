import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/navigation/presentation/reveal_drawer.dart';
import 'package:modori/features/chat/presentation/message.dart';
import 'package:modori/features/chat/presentation/native_blocks.dart';
import 'package:modori/features/chat/presentation/rich_message.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

void main() {
  testWidgets('Mac keeps question receipts, long bubbles and block controls inside the current pane', (tester) async {
    final hub = ChatHub()..fillChat(2);
    final messages = hub.contract['pages']['chat']['messages'] as List;
    hub.contract['rooms'].firstWhere((r) => r['id'] == 'chat')['lastReply'] = 2;
    messages[0].addAll({
      'question': {
        'key': 'calendar',
        'options': ['무시'],
      },
      'answer': '무시',
      'closed': true,
      'edited': true,
      'deliveredAt': '2026-12-14T01:00:00Z',
      'text': '📅 메신저 일정 후보 · **모임**\n\n> 일정이 맞는지 참석자와 확인해 보세요. 긴 문장도 대화창 안에서 보여야 합니다.',
    });
    messages[1].addAll({
      'question': {
        'key': 'plan',
        'options': ['일정 확인 후 등록', '나중에 다시 알려 줘'],
      },
      'blocks': [
        {'type': 'heading', 'text': '이번 주 일정'},
        {
          'type': 'table',
          'columns': ['날짜', '장소', '시간', '인원'],
          'rows': [
            ['12월 14일', '마을 도서관 1층 세미나실', '오전 10시', '3명'],
          ],
        },
        {'type': 'buttons'},
      ],
    });
    await pumpApp(tester, const Size(1280, 980), hub: hub);
    for (final width in [430.0, 780.0, 910.0, 1410.0]) {
      setSize(tester, Size(width, 980));
      await tester.pumpAndSettle();
      for (int i = 0; i < 2; i++) {
        final paw = tester.getRect(find.byKey(const ValueKey('delivery-paw')));
        final tile = tester.getRect(find.byType(MessageTile).first);
        final bubble = tester.getRect(find.byType(RichMessage));
        expect(paw.left, greaterThanOrEqualTo(tile.left));
        expect(paw.right, lessThanOrEqualTo(tester.getRect(find.text('✓ 무시')).left));
        expect(bubble.right, lessThanOrEqualTo(tile.right));
        for (final item in [find.byType(NativeBlocks), find.text('일정 확인 후 등록'), find.text('나중에 다시 알려 줘')]) {
          final rect = tester.getRect(item);
          expect(rect.left, greaterThanOrEqualTo(tile.left));
          expect(rect.right, lessThanOrEqualTo(tile.right));
        }
        expect(tile.right, lessThanOrEqualTo(width));
        final drawer = tester.state<RevealDrawerState>(find.byType(RevealDrawer).first);
        drawer.toggle();
        await tester.pumpAndSettle();
      }
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
