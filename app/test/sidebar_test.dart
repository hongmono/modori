import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:modori/features/chat/presentation/chat_controller.dart';
import 'package:modori/core/state/app_state.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

void main() {
  for (final size in [const Size(410, 920), const Size(880, 900)]) {
    testWidgets('chat channels reopen and stay selectable after repeated collapses at $size', (tester) async {
      final state = await pumpApp(tester, size, hub: ChatHub()..fillChat(2));
      if (size.width < 700) {
        await tester.tap(find.byTooltip('메뉴'));
        await tester.pumpAndSettle();
      }
      final heading = find.text('채널');
      final channel = find.byKey(const ValueKey('channel-english'));
      for (var i = 0; i < 3; i++) {
        expect(channel, findsOneWidget);
        await tester.tap(heading);
        await tester.pumpAndSettle();
        expect(channel, findsNothing);
        await tester.tap(heading);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(channel, findsOneWidget);
      }
      await tester.tap(channel);
      await tester.pumpAndSettle();
      expect(state.chat.roomId, 'english');
    });
  }

  for (final swipe in [false, true]) {
    testWidgets('drawer never restores the keyboard after dismissal or selection, swipe=$swipe', (tester) async {
      final hub = ChatHub()..fillChat(2);
      final state = await pumpApp(tester, const Size(410, 920), hub: hub);
      final field = find.byKey(const ValueKey('draft'));
      Future<void> open() async {
        if (swipe) {
          await tester.dragFrom(const Offset(2, 320), const Offset(320, 0));
        } else {
          await tester.tap(find.byTooltip('메뉴'));
        }
        await tester.pumpAndSettle();
        expect(find.byType(Drawer), findsOneWidget);
        expect(tester.testTextInput.isVisible, isFalse);
      }

      void unfocused() {
        expect(tester.widget<TextField>(field).focusNode!.hasFocus, isFalse);
        expect(tester.testTextInput.isVisible, isFalse);
      }

      await tester.enterText(field, '남겨 둔 초안');
      await tester.pumpAndSettle();
      await open();
      await tester.tapAt(const Offset(400, 380));
      await tester.pumpAndSettle();
      unfocused();
      await tester.tap(field);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      await open();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      unfocused();

      state.chat.replyTo(state.chat.messages.first);
      await tester.pumpAndSettle();
      unfocused();
      for (final id in ['english', 'chat']) {
        await open();
        await tester.tap(find.descendant(of: find.byType(Drawer), matching: find.byKey(ValueKey('channel-$id'))));
        await tester.pumpAndSettle();
        expect(state.chat.roomId, id);
        unfocused();
      }
      expect(tester.widget<TextField>(field).controller!.text, '남겨 둔 초안');
      expect(find.byTooltip('답장 취소'), findsOneWidget);
    });
  }

  for (final size in [const Size(410, 920), const Size(880, 900)]) {
    testWidgets('drag reveals a stationary sidebar beneath the rounded workspace at $size', (tester) async {
      final state = await pumpApp(tester, size);
      if (size.width > 700) {
        state.settings.toggleSidebar();
        await tester.pumpAndSettle();
      }
      final surface = find.byKey(const ValueKey('drawer-surface'));
      final sidebar = find.byKey(const ValueKey('sidebar'));
      final gesture = await tester.startGesture(const Offset(3, 350));
      await gesture.moveBy(const Offset(32, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(94, 0));
      await tester.pump();
      final first = tester.getTopLeft(surface).dx;
      expect(first, inExclusiveRange(50, 180));
      expect(tester.getTopLeft(sidebar).dx, 0);
      expect(tester.widget<PhysicalModel>(surface).elevation, greaterThan(0));
      await gesture.moveBy(const Offset(128, 0));
      await tester.pump();
      expect(tester.getTopLeft(surface).dx, greaterThan(first + 80));
      expect(tester.getTopLeft(sidebar).dx, 0);
      await gesture.up();
      await tester.pumpAndSettle();
      await tester.dragFrom(const Offset(270, 380), const Offset(-255, 0));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(surface).dx, closeTo(0, .01));
    });
  }

  testWidgets('one drawer tap switches directly between non-main channels and tasks', (tester) async {
    final state = await pumpApp(tester, const Size(410, 920));
    final selections = <String>[];
    state.container.listen(chatProvider, (_, _) => selections.add(state.chat.roomId));
    Future<void> pick(String id) async {
      await tester.tap(find.byTooltip('메뉴'));
      await tester.pumpAndSettle();
      final drawer = find.byType(Drawer);
      expect(drawer, findsOneWidget);
      selections.clear();
      await tester.tap(find.descendant(of: drawer, matching: find.byKey(ValueKey('channel-$id'))));
      await tester.pumpAndSettle();
      expect(state.chat.roomId, id);
      expect(state.tab, AppTab.chat);
      expect(selections, isNot(contains('chat')));
      expect(drawer, findsNothing);
    }

    await pick('sky');
    await pick('recipe');
    await pick('videos');
    await tester.tap(find.byTooltip('메뉴'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('channel-tasks')));
    await tester.pumpAndSettle();
    expect((state.tab, state.chat.roomId), (AppTab.tasks, 'chat'));
    expect(find.byType(Drawer), findsNothing);
    await pick('sea');
  });

  testWidgets('wide: one menu button at the screen\'s top left hides and brings back the sidebar, and it is remembered', (tester) async {
    final state = await pumpApp(tester, const Size(880, 900));
    expect(find.byTooltip('메인 채팅 열기'), findsNothing);
    final contentLeft = tester.getTopLeft(find.byKey(const ValueKey('draft'))).dx;
    final sidebar = tester.getRect(find.byKey(const ValueKey('sidebar')));
    final menu = find.byTooltip('메뉴');
    expect(menu, findsOneWidget, reason: 'the sidebar has no menu button of its own');
    final open = tester.getRect(menu);
    expect(open.left - sidebar.right, 12, reason: 'the top left of the screen beside the sidebar');
    expect(find.byKey(const ValueKey('menu-task-dot')), findsNothing, reason: 'the visible 작업 row already has the dot');

    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(state.settings.sidebarOpen, isFalse);
    expect(tester.getRect(menu), open.translate(-sidebar.right, 0), reason: 'same place on the screen, which now starts at the window edge');
    expect(find.byKey(const ValueKey('menu-task-dot')), findsOneWidget);
    expect(find.byKey(const ValueKey('sidebar'), skipOffstage: false), findsNothing, reason: 'closed panel releases its subtree');
    expect(tester.getTopLeft(find.byKey(const ValueKey('draft'))).dx, lessThan(contentLeft), reason: 'chat moves into the freed space');

    final prefs = await tester.runAsync(state.prefs.reload);
    expect(prefs!.getBool('sidebarOpen'), isFalse, reason: 'kept across restarts');

    state.selectTab(AppTab.tasks);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('메뉴'));
    await tester.pumpAndSettle();
    expect(state.settings.sidebarOpen, isTrue);
    await tester.tap(find.byTooltip('메뉴'));
    await tester.pumpAndSettle();
    expect(state.settings.sidebarOpen, isFalse, reason: 'other screens keep the same button while the sidebar is shown');
  });
}
