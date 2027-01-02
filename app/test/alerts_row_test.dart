import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/features/chat/presentation/mac_rooms.dart';
import 'package:modori/features/navigation/presentation/channel_links.dart';
import 'package:modori/features/navigation/presentation/sidebar.dart' show desktopChannels;
import 'package:modori/features/navigation/presentation/channels_screen.dart';
import 'package:modori/features/settings/presentation/settings.dart';

import 'conversations_test.dart' show ReadHub;
import 'support/fake_hub.dart';

/// What the hub answers for the installation, with one switch per extension.
class _Managed extends ReadHub implements OwnerManagement {
  _Managed({this.on = true}) {
    fillChat(2);
  }
  bool on;

  @override
  Future<Dashboard> dashboard() async {
    final board = await super.dashboard();
    return board.copyWith(counts: {...board.counts, 'needsInput': 0});
  }

  @override
  Future<Assistant> assistant() async => Assistant.fromHub(
    'https://example.test',
    {'assistantId': 'a', 'name': '모도리', 'address': '사용자님', 'tone': ''},
    [
      {
        'id': 'alerts',
        'name': '알림',
        'description': '새 소식 모음. 꺼도 기록은 남아요',
        'enabled': on,
        'channels': ['alerts'],
        'surfaces': [
          {'kind': 'alerts', 'id': 'alerts', 'title': '알림'},
        ],
      },
      {
        'id': 'tasks',
        'name': '작업 보드',
        'enabled': true,
        'features': ['tasks'],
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
  @override
  Future<void> setExtension(String id, bool enabled) async {
    expect(id, 'alerts');
    on = enabled;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final row = find.byKey(const ValueKey('channel-alerts'));
  final phone = const Size(410, 920);
  final layouts = [
    (TargetPlatform.android, phone),
    (TargetPlatform.android, const Size(880, 900)),
    (TargetPlatform.macOS, const Size(1100, 760)),
  ];

  for (final (platform, size) in layouts) {
    testWidgets('alerts are one counted row under tasks, and nothing replaces the bell, at $size', (t) async {
      final hub = _Managed();
      final s = await pumpApp(t, size, hub: hub);
      await s.refreshChannels();
      await t.pumpAndSettle();
      expect(find.byTooltip('알림'), findsNothing);
      expect(find.byKey(const ValueKey('menu-task-dot')), findsNothing, reason: 'unread alerts alone never light the menu dot');
      if (size == phone) {
        await t.tap(find.byTooltip('메뉴'));
      } else {
        s.settings.toggleSidebar();
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('menu-task-dot')), findsNothing);
        s.settings.toggleSidebar();
      }
      await t.pumpAndSettle();
      expect(row, findsOneWidget);
      expect(find.descendant(of: row, matching: find.text('알림')), findsOneWidget);
      expect(find.descendant(of: row, matching: find.text('2')), findsOneWidget);
      double top(Finder f) => t.getTopLeft(f).dy;
      expect(top(row), greaterThan(top(find.byKey(const ValueKey('channel-tasks')))));
      expect(top(row), greaterThan(top(find.text('채널'))));
      expect(channelLinks(s).map((link) => link.id), ['tasks', 'alerts', 'english']);
      expect(desktopChannels(s), ['chat', 'tasks', 'alerts', 'english']);

      await t.tap(row);
      await t.pumpAndSettle();
      expect(s.chat.roomId, 'alerts');
      expect(hub.reads.last, ('alerts', 3));
      expect(find.byTooltip('대화로'), findsNothing);
      expect(s.chat.channelUnreadCount('alerts'), 0);
      if (size != phone) expect(find.descendant(of: row, matching: find.text('2')), findsNothing);
    }, variant: TargetPlatformVariant.only(platform));

    testWidgets('turning alerts off hides the row and keeps what was stored, at $size', (t) async {
      final hub = _Managed();
      final s = await pumpApp(t, size, hub: hub);
      await s.refreshChannels();
      s.chat.openRoom('alerts');
      await t.pumpAndSettle();
      final stored = s.chat.messages.length;
      expect(stored, 2);

      await s.toggleExtension('alerts', false);
      await t.pumpAndSettle();
      expect(s.atHome, isTrue);
      if (size == phone) {
        await t.tap(find.byTooltip('메뉴'));
        await t.pumpAndSettle();
      }
      expect(row, findsNothing);
      expect(desktopChannels(s), ['chat', 'tasks', 'english']);

      await s.toggleExtension('alerts', true);
      await t.pumpAndSettle();
      expect(row, findsOneWidget);
      await t.tap(row);
      await t.pumpAndSettle();
      expect(s.chat.messages, hasLength(stored));
      expect(t.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('a tapped notification opens alerts only while the extension is on', (t) async {
    const channel = MethodChannel('modori/alerts');
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => call.method == 'configure' ? true : null);
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      channel.setMethodCallHandler(null);
    });
    final s = await pumpApp(t, phone, hub: _Managed());
    await s.refreshChannels();
    await t.runAsync(s.initNotifications);
    Future<void> tapped(String room) async {
      await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(MethodCall('openRoom', room)), (_) {});
      await t.pumpAndSettle();
    }

    await tapped('alerts');
    expect(s.chat.roomId, 'alerts');
    await s.toggleExtension('alerts', false);
    await t.pumpAndSettle();
    await tapped('alerts');
    expect(s.atHome, isTrue);
    await tapped('english');
    expect(s.chat.roomId, 'english');
    await tapped('chat');
    expect(s.atHome, isTrue);
    showSettings(t.element(find.byType(Scaffold).first));
    await t.pumpAndSettle();
    expect(find.byType(SettingsSheet), findsOneWidget);
    await tapped('english');
    expect(find.byType(SettingsSheet), findsNothing, reason: 'nothing may stay in front of the channel');
    expect(s.chat.roomId, 'english');
    await t.tap(find.byTooltip('메뉴'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('channel-english')), findsOneWidget);
    await tapped('chat');
    expect(find.byKey(const ValueKey('channel-english')), findsNothing);
  });

  testWidgets('command K and the number shortcut follow the extension', (t) async {
    final s = await pumpApp(t, const Size(1100, 760), hub: _Managed());
    await s.refreshChannels();
    await t.pumpAndSettle();
    Future<void> command(LogicalKeyboardKey key) async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await t.sendKeyEvent(key);
      await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await t.pumpAndSettle();
    }

    final found = find.descendant(of: find.byType(MacRooms), matching: find.text('알림'));
    await command(LogicalKeyboardKey.keyK);
    expect(found, findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    await command(LogicalKeyboardKey.digit3);
    expect(s.chat.roomId, 'alerts');
    await s.toggleExtension('alerts', false);
    await t.pumpAndSettle();
    await command(LogicalKeyboardKey.digit3);
    expect(s.chat.roomId, 'english');
    await command(LogicalKeyboardKey.keyK);
    expect(found, findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('the channel list offers alerts as a switch, off on a new installation', (t) async {
    final s = await pumpApp(t, phone, hub: _Managed(on: false));
    await s.refreshChannels();
    await t.pumpAndSettle();
    Navigator.of(t.element(find.byType(Scaffold).first)).push<void>(MaterialPageRoute(builder: (_) => const ChannelsScreen())).ignore();
    await t.pumpAndSettle();
    final tile = find.descendant(of: find.byKey(const ValueKey('entry-alerts')), matching: find.byType(Switch));
    expect(t.widget<Switch>(tile).value, isFalse);
    await t.tap(tile);
    await t.pumpAndSettle();
    expect(s.assistant.value.alerts, isTrue);
  });

  testWidgets('a hub without an extension registry still lists its alerts once', (t) async {
    final s = await pumpApp(t, const Size(880, 900), hub: ReadHub());
    s.assistant.value = const Assistant(id: 'a', name: '모도리', address: '', tone: '');
    await t.pumpAndSettle();
    expect(row, findsOneWidget);
    expect(channelLinks(s).where((link) => link.id == 'alerts'), hasLength(1));
  });
}
