import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/state/app_state.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';
import 'native_blocks_test.dart' show native;

void main() {
  final surface = find.byKey(const ValueKey('drawer-surface'));
  for (final size in const [Size(410, 920), Size(880, 900), Size(920, 410)]) {
    testWidgets('chat follows a center swipe both ways and settles by distance or velocity at $size', (tester) async {
      final state = await pumpApp(tester, size, hub: ChatHub()..fillChat(35));
      if (tester.getTopLeft(surface).dx > 0) {
        state.settings.toggleSidebar();
        await tester.pumpAndSettle();
      }
      final messenger = tester.binding.defaultBinaryMessenger;
      final taps = <String>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') taps.add(call.arguments);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final start = Offset(size.width * .4, size.height * .45);
      final drag = await tester.startGesture(start);
      await drag.moveBy(const Offset(70, 3));
      await tester.pump();
      expect(tester.getTopLeft(surface).dx, inInclusiveRange(45, 95));
      await drag.up();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(surface).dx, closeTo(0, .01));
      expect(taps, isEmpty);
      await tester.flingFrom(start, const Offset(86, 0), 1250);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(surface).dx, greaterThan(180));
      await tester.dragFrom(Offset(size.width * .86, start.dy), const Offset(-245, 6));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(surface).dx, closeTo(0, .01));
      expect(taps, List.filled(2, 'HapticFeedbackType.selectionClick'));
    });
  }

  testWidgets('Android back edges, diagonal motion, vertical scrolling and editing do not open the drawer', (tester) async {
    tester.view.systemGestureInsets = const FakeViewPadding(left: 25, right: 25);
    await pumpApp(tester, const Size(410, 920), hub: ChatHub()..fillChat(40), draft: '드래그로 글자 선택');
    for (final movement in [
      (const Offset(6, 360), const Offset(255, 0)),
      (const Offset(80, 330), const Offset(215, 195)),
      (const Offset(127, 255), const Offset(14, 350)),
      (tester.getCenter(find.byType(EditableText)), const Offset(192, 0)),
    ]) {
      await tester.dragFrom(movement.$1, movement.$2, touchSlopX: 0, touchSlopY: 0);
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsNothing);
    }
    await tester.tap(find.byTooltip('메뉴'));
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(405, 360), const Offset(-282, 0));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
  });

  testWidgets('channels, forum indexes and approvals reveal the drawer but post details do not', (tester) async {
    final state = await pumpApp(tester, const Size(410, 920), hub: ChatHub());
    for (final id in ['english', 'videos', 'recipe', 'approvals', 'pasta']) {
      if (id == 'approvals') {
        state.selectTab(AppTab.approvals);
      } else {
        state.chat.openRoom(id);
      }
      await tester.pumpAndSettle();
      await tester.dragFrom(const Offset(120, 440), const Offset(235, 6));
      await tester.pumpAndSettle();
      if (id == 'pasta') {
        expect(find.byType(Drawer), findsNothing);
      } else {
        expect(find.byType(Drawer), findsOneWidget, reason: id);
        await tester.dragFrom(const Offset(360, 440), const Offset(-240, 4));
        await tester.pumpAndSettle();
        expect(find.byType(Drawer), findsNothing);
      }
    }
  });

  testWidgets('docked sidebar both ways on the unfolded board and forum, no swipe from a detail', (tester) async {
    final state = await pumpApp(tester, const Size(1200, 850), hub: ChatHub());
    Future<void> swipe(double dx, bool open) async {
      await tester.dragFrom(const Offset(620, 460), Offset(dx, 4));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(surface).dx, open ? greaterThan(150) : closeTo(0, .01));
    }

    state.selectTab(AppTab.tasks);
    await tester.pumpAndSettle();
    await swipe(-260, false);
    await swipe(260, true);
    state.chat.openRoom('videos');
    await tester.pumpAndSettle();
    await swipe(-260, false);
    await swipe(260, true);
    await swipe(-260, false);
    state.chat.openRoom('pasta');
    await tester.pumpAndSettle();
    await swipe(260, false);
  });

  testWidgets('only outward drags that begin at the table boundary open the drawer', (tester) async {
    final hub = native([
      {
        'type': 'table',
        'columns': ['A', 'B', 'C', 'D', 'E'],
        'rows': [
          ['first', 2, 3, 4, 5],
        ],
      },
    ]);
    await pumpApp(tester, const Size(380, 820), hub: hub);
    final cell = find.text('first');
    final x = tester.getTopLeft(cell).dx;
    final start = Offset(110, tester.getCenter(cell).dy);
    await tester.dragFrom(start, const Offset(-92, 0));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(cell).dx, lessThan(x - 40));
    await tester.dragFrom(start, const Offset(220, 0));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
    await tester.dragFrom(start, const Offset(220, 0));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
  });
}
