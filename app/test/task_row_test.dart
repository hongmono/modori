import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/chat/presentation/mac_rooms.dart';
import 'package:modori/features/navigation/presentation/channel_glyph.dart';
import 'package:modori/features/navigation/presentation/channel_links.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

class _Board extends ChatHub {
  int waiting = 2;
  @override
  Future<Dashboard> dashboard() async {
    final board = await super.dashboard();
    return board.copyWith(counts: {...board.counts, 'needsInput': waiting});
  }
}

Assistant _assistant({required bool tasks}) => Assistant.fromHub(
  'https://example.test',
  {'assistantId': 'a', 'name': '모도리', 'address': '사용자님', 'tone': ''},
  [
    {
      'id': 'tasks',
      'name': '작업 보드',
      'enabled': tasks,
      'features': ['sessions', 'tasks', 't3'],
      'surfaces': [
        {'kind': 'tasks', 'id': 'tasks', 'title': '작업 보드'},
      ],
    },
    {
      'id': 'english',
      'name': '영어-공부',
      'channels': ['english'],
      'surfaces': [
        {'kind': 'chat', 'id': 'english', 'title': '영어-공부'},
      ],
    },
  ],
);

void main() {
  final row = find.byKey(const ValueKey('channel-tasks'));
  final rowDot = find.byKey(const ValueKey('task-dot'));
  bool menuDot(WidgetTester t) => t.any(find.byKey(const ValueKey('menu-task-dot')));

  for (final (platform, size) in [
    (TargetPlatform.android, const Size(410, 920)),
    (TargetPlatform.android, const Size(880, 900)),
    (TargetPlatform.macOS, const Size(1100, 760)),
  ]) {
    testWidgets('waiting tasks mark the row, or the menu while the sidebar is hidden, at $size', (t) async {
      final semantics = t.ensureSemantics();
      final hub = _Board()..fillChat(2);
      final s = await pumpApp(t, size, hub: hub);
      s.assistant.value = _assistant(tasks: true);
      await t.pumpAndSettle();
      final phone = size.width < 700;
      final menu = platform == TargetPlatform.macOS ? find.byKey(const ValueKey('mac-sidebar-toggle')) : find.byTooltip('메뉴');
      if (!phone) {
        expect(rowDot, findsOneWidget);
        expect(menuDot(t), isFalse);
        s.settings.toggleSidebar();
        await t.pumpAndSettle();
      }
      expect(menuDot(t), isTrue);
      expect(find.bySemanticsLabel('확인이 필요한 작업 2개'), findsNothing);
      expect(find.semantics.byValue('확인이 필요한 작업 2개'), findsOne);

      await t.tap(menu);
      await t.pumpAndSettle();
      expect(row, findsOneWidget);
      expect(find.descendant(of: row, matching: rowDot), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('작업\n확인이 필요한 작업 2개')), findsOneWidget);
      expect(t.getTopLeft(row).dy, greaterThan(t.getTopLeft(find.byKey(const ValueKey('channel-chat'))).dy));
      expect(t.getTopLeft(row).dy, lessThan(t.getTopLeft(find.text('채널')).dy));
      expect(channelLinks(s).map((link) => link.id), isNot(contains('tasks')));

      await t.tap(row);
      await t.pumpAndSettle();
      expect(s.tab, AppTab.tasks);
      if (phone) {
        expect(find.byTooltip('메뉴'), findsOneWidget);
        expect(menuDot(t), isTrue);
      }

      hub.waiting = 0;
      await t.runAsync(() async {
        hub.events.add(ScreenChange.tasks);
        await Future<void>.delayed(Duration.zero);
      });
      await t.pumpAndSettle();
      expect(rowDot, findsNothing);
      expect(menuDot(t), isFalse);
      semantics.dispose();
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('turning the extension off removes the row, the dot and the open board', (t) async {
    final s = await pumpApp(t, const Size(880, 900), hub: _Managed());
    await s.refreshChannels();
    s.selectTab(AppTab.tasks);
    await t.pumpAndSettle();
    expect(row, findsOneWidget);
    expect(find.text('작업 추가…'), findsOneWidget);
    await s.toggleExtension('tasks', false);
    await t.pumpAndSettle();
    expect(s.atHome, isTrue);
    expect(row, findsNothing);
    s.selectTab(AppTab.tasks);
    expect(s.tab, AppTab.chat);
    s.settings.toggleSidebar();
    await t.pumpAndSettle();
    expect(menuDot(t), isFalse);
    expect(t.takeException(), isNull);
  });

  for (final (platform, size) in [(TargetPlatform.android, const Size(880, 900)), (TargetPlatform.macOS, const Size(1100, 760))]) {
    testWidgets('the tasks row shares the channel picture column at $size', (t) async {
      final s = await pumpApp(t, size, hub: _Board()..fillChat(2));
      s.assistant.value = _assistant(tasks: true);
      await t.pumpAndSettle();
      final channel = find.byKey(const ValueKey('channel-english'));
      Rect icon(Finder at) => t.getRect(find.descendant(of: at, matching: find.byType(ChannelGlyph)));
      Rect name(Finder at, String text) => t.getRect(find.descendant(of: at, matching: find.text(text)));
      expect(t.getRect(row).left, t.getRect(channel).left);
      expect(t.getSize(row), t.getSize(channel));
      expect(icon(row).left, icon(channel).left);
      expect(icon(row).size, icon(channel).size);
      expect(name(row, '작업').left, name(channel, '영어-공부').left);
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('command K finds the tasks screen without taking over Enter', (t) async {
    final s = await pumpApp(t, const Size(1100, 760), hub: _Board()..fillChat(2));
    s.assistant.value = _assistant(tasks: true);
    await t.pumpAndSettle();
    Future<void> open() async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyK);
      await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await t.pumpAndSettle();
    }

    final list = find.byType(MacRooms);
    await open();
    expect(find.descendant(of: list, matching: find.text('작업')), findsOneWidget);
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(list, findsNothing);
    expect(s.tab, AppTab.chat);
    await open();
    await t.enterText(find.descendant(of: list, matching: find.byType(TextField)), '작업');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(s.tab, AppTab.tasks);
    s.assistant.value = _assistant(tasks: false);
    s.goHome();
    await t.pumpAndSettle();
    await open();
    expect(find.descendant(of: list, matching: find.text('작업')), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}

class _Managed extends _Board implements OwnerManagement {
  bool tasksOn = true;
  @override
  Future<Assistant> assistant() async => _assistant(tasks: tasksOn);
  @override
  Future<void> setExtension(String id, bool enabled) async => tasksOn = enabled;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
