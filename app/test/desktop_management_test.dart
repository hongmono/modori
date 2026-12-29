import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'support/mock_adapter.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/core/generated/api.dart' show Store;
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/runtime.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/chat/presentation/mac_rooms.dart';
import 'package:modori/features/settings/presentation/settings.dart';
import 'package:modori/features/navigation/presentation/sidebar.dart';
import 'package:modori/features/settings/data/hub_address.dart';
import 'package:modori/features/navigation/presentation/channels_screen.dart';
import 'package:modori/features/navigation/presentation/sidebar_row.dart';
import 'package:modori/core/ui/widgets.dart';
import 'package:modori/features/chat/domain/conversations.dart' show Json;
import 'package:modori/features/screens/channel_screen.dart';
import 'package:modori/main.dart';

import 'conversations_test.dart' show ChatHub;
import 'commands_test.dart' show CommandsHub;
import 'support/fake_hub.dart';

class Managed extends CommandsHub implements OwnerManagement {
  bool enabled = true;
  @override
  Future<Assistant> assistant() async => Assistant.fromHub(
    'https://test.ts.net',
    {'assistantId': 'a', 'name': 'A', 'tone': '', 'address': 'owner'},
    [
      {'id': 'library', 'enabled': true},
      {'id': 'watchers', 'enabled': true, 'name': '감시'},
      {'id': 'spaces', 'enabled': true},
      {
        'id': 'recipe',
        'enabled': enabled,
        'channels': ['recipe'],
        'spaces': ['recipe'],
        'commands': ['/paint'],
        'name': '레시피 목록',
        'surfaces': [
          {'kind': 'forum', 'id': 'recipe', 'title': '레시피'},
        ],
      },
    ],
  );
  @override
  Future<void> orderExtensions(List<String> order) async {}
  @override
  Future<void> deleteExtension(String id, bool deleted) async {}
  @override
  Future<void> setExtension(String id, bool value) async {
    expect(id, 'recipe');
    enabled = value;
  }
}

class Mixed extends Managed {
  final links = <String, (String, String)>{
    'videos': ('forum', 'videos'),
    'private-sky': ('chat', 'sky'),
    'design': ('chat', 'design'),
    'watchers': ('watchers', 'watchers'),
    'tasks': ('tasks', 'tasks'),
    'approvals': ('approvals', 'approvals'),
  };
  late List<String> order = links.keys.toList();
  @override
  Future<Assistant> assistant() async => Assistant.fromHub(
    'https://test.ts.net',
    {'assistantId': 'a', 'name': 'A', 'tone': '', 'address': 'owner'},
    [
      for (final id in order)
        {
          'id': id,
          'name': id,
          'enabled': id != 'design',
          'surfaces': [
            {'id': links[id]!.$2, 'kind': links[id]!.$1, 'title': id},
          ],
        },
    ],
  );
  @override
  Future<void> orderExtensions(List<String> ids) async {
    expect(ids, ['tasks', 'private-sky', 'videos']);
    order = [...ids.skip(1), 'design', 'watchers', 'tasks', 'approvals'];
  }
}

void main() {
  test('Rust channel bridge uses only the app endpoints with the owner client header', () async {
    final writes = <dynamic>[];
    final api = HttpHubRepository(
      await mockHub((request) async {
        expect(request.headers['x-modori-app'], '1');
        writes.add([request.url.path, jsonDecode(request.body)]);
        return http.Response('{"ok":true}', 200);
      }),
    );
    addTearDown(api.close);
    await api.orderExtensions(['a', 'b']);
    await api.setExtension('a', false);
    await api.deleteExtension('a', true);
    expect(writes, [
      [
        '/v1/extensions',
        {
          'order': ['a', 'b'],
        },
      ],
      [
        '/v1/extensions',
        {'id': 'a', 'enabled': false},
      ],
      [
        '/v1/extensions',
        {'id': 'a', 'deleted': true},
      ],
    ]);
  });
  testWidgets('one list mixes forums, chat and actions, preserving surface ids and main tabs', (tester) async {
    final hub = Mixed()..fillChat(4);
    final app = await pumpApp(tester, const Size(900, 920), hub: hub);
    app.assistant.value = await hub.assistant();
    await tester.pumpAndSettle();
    expect(find.text('채널'), findsOneWidget);
    expect(find.text('채팅 채널'), findsNothing);
    expect(find.text('포럼 채널'), findsNothing);
    expect(desktopChannels(app), ['chat', 'tasks', 'videos', 'sky']);
    Finder channel(String id) => find.byKey(ValueKey('channel-$id'));
    expect(channel('tasks'), findsOneWidget);
    expect(channel('approvals'), findsNothing, reason: 'an older hub still registers it');
    expect(tester.getTopLeft(channel('tasks')).dy, greaterThan(tester.getTopLeft(channel('chat')).dy));
    expect(tester.getTopLeft(channel('tasks')).dy, greaterThan(tester.getTopLeft(find.text('채널')).dy));
    final from = tester.getCenter(channel('sky'));
    final to = tester.getCenter(channel('videos'));
    final gesture = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 600));
    for (int i = 1; i <= 6; i++) {
      await gesture.moveTo(Offset.lerp(from, to, i / 6)!);
      await tester.pump(const Duration(milliseconds: 32));
    }
    await tester.pump(const Duration(milliseconds: 300));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(desktopChannels(app), ['chat', 'tasks', 'sky', 'videos']);
    await tester.tap(channel('sky'));
    await tester.pumpAndSettle();
    expect(app.chat.roomId, 'sky');
    await tester.tap(channel('tasks'));
    await tester.pumpAndSettle();
    expect(app.chat.roomId, 'chat');
    expect(app.tab, AppTab.tasks);
    expect(channel('watchers'), findsNothing);
  });

  test('only HTTPS hub origins are shared, with safe errors', () {
    for (final bad in [
      'https://x.ts.net/?token=x',
      'http://x.ts.net',
      'https://x.ts.net.evil.org',
      'https://u@host.ts.net',
      'https://x.ts.net/file',
    ]) {
      expect(hubOrigin(bad), isNull);
    }
    expect(hubOrigin('https://h.ts.net:9000/'), 'https://h.ts.net:9000');
  });

  test('a bare hub name connects on the default port', () {
    expect(hubOrigin('modori.example.ts.net'), 'https://modori.example.ts.net:17862');
    expect(hubOrigin('  MODORI.example.ts.net/ '), 'https://modori.example.ts.net:17862');
    expect(hubOrigin('modori.example.ts.net:9000'), 'https://modori.example.ts.net:9000');
    expect(hubOrigin('https://modori.example.ts.net'), 'https://modori.example.ts.net');
    for (final bad in ['', 'modori', 'modori.example.org', 'h.ts.net/x', 'u@host.ts.net']) {
      expect(hubOrigin(bad), isNull);
    }
  });
  testWidgets('desktop uses a standalone server and preserves a former local connection', (tester) async {
    setSize(tester, const Size(410, 650));
    final prefs = await tester.runAsync(() async => PreferencesStore.load(await Store.open(path: ':memory:', legacy: '{}')));
    final app = AppState(prefs: prefs!, connect: (_) => FixtureHub(), desktop: true);
    await tester.pumpWidget(ModoriApp(state: app));
    await tester.pumpAndSettle();
    expect(find.text('허브에 연결'), findsOneWidget);
    expect(find.text('이 컴퓨터를 허브로 쓰기'), findsNothing);
    expect(find.text('허브 설치 및 시작'), findsNothing);
    expect(app.serverUrl, isEmpty);
    await tester.runAsync(() async {
      await prefs.setString('desktopMode', 'local');
      await prefs.setString('serverUrl', 'https://old.ts.net:17862');
    });
    final existing = AppState(prefs: prefs, connect: (_) => FixtureHub(), desktop: true);
    expect(existing.setup.value, isFalse);
    expect(existing.serverUrl, 'https://old.ts.net:17862');
    existing.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('desktop navigation, IME and command popup', (tester) async {
    final app = await pumpApp(tester, const Size(1150, 800), hub: CommandsHub()..fillChat(4));
    Future<void> command(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
    }

    final field = find.byKey(const ValueKey('draft'));
    await tester.showKeyboard(field);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: '한', selection: TextSelection.collapsed(offset: 1), composing: TextRange(start: 0, end: 1)),
    );
    await tester.pump();
    await command(LogicalKeyboardKey.comma);
    expect(find.byKey(const ValueKey('settings-done')), findsNothing);
    await tester.enterText(field, '');
    await command(LogicalKeyboardKey.comma);
    expect(find.byKey(const ValueKey('settings-done')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings-done')));
    await tester.pumpAndSettle();
    await command(LogicalKeyboardKey.keyK);
    expect(find.byType(MacRooms), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(MacRooms), findsNothing);
    await command(LogicalKeyboardKey.slash);
    expect(find.byKey(const ValueKey('command-popup')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    final ids = desktopChannels(app);
    await command(LogicalKeyboardKey.digit1);
    expect(app.chat.roomId, ids.first);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('turning a channel off in the full list changes the hub, and the menu has no other pages', (tester) async {
    final hub = Managed()..fillChat(2);
    final app = await pumpApp(tester, const Size(370, 780), hub: hub);
    app.assistant.value = await hub.assistant();
    await tester.pumpAndSettle();
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push(MaterialPageRoute<void>(builder: (_) => const ChannelsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('감시'), findsNothing);
    await tester.tap(find.descendant(of: find.byKey(const ValueKey('entry-recipe')), matching: find.byType(Switch)));
    await tester.pumpAndSettle();
    expect(hub.enabled, isFalse);
    expect(app.assistant.value.hasSpace('recipe'), isFalse);
    expect(app.assistant.value.hasChannel('recipe'), isFalse);
    expect(app.assistant.value.hiddenCommands, contains('/paint'));
    nav.pop();
    await tester.pumpAndSettle();
    showSettings(nav.context);
    await tester.pumpAndSettle();
    await endOfSettings(tester);
    expect(find.text('감시'), findsNothing);
  });

  testWidgets('a new hub has only the conversation in the menu, until a channel is made', (tester) async {
    final hub = _NewHub()..fillChat(1);
    final app = await pumpApp(tester, const Size(410, 920), hub: hub);
    await app.refreshChannels();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('메뉴'));
    await tester.pumpAndSettle();
    final menu = find.byKey(const ValueKey('sidebar'));
    Finder inMenu(Finder what) => find.descendant(of: menu, matching: what);
    expect(inMenu(find.byType(SidebarRow)), findsOneWidget);
    expect(inMenu(find.byKey(const ValueKey('channel-chat'))), findsOneWidget);
    expect(inMenu(find.byType(FloatCircle)), findsOneWidget, reason: 'only the settings');
    expect(inMenu(find.text('채널')), findsNothing);
    hub.chosen = true;
    await app.refreshChannels();
    await tester.pumpAndSettle();
    expect(inMenu(find.byType(SidebarRow)), findsOneWidget, reason: 'a screen with a button is not a channel too');
    await tester.tap(inMenu(find.byTooltip('가계부')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(BottomSheet), matching: find.byType(ChannelScreen)), findsOneWidget);
    expect(app.chat.roomId, 'chat', reason: 'it opens over the conversation');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ChannelScreen), findsNothing);
    await tester.tap(find.byTooltip('메뉴'));
    await tester.pumpAndSettle();
    hub.made = true;
    await app.refreshChannels();
    await tester.pumpAndSettle();
    expect(inMenu(find.byType(SidebarRow)), findsNWidgets(2));
    expect(inMenu(find.text('채널')), findsOneWidget);
  });
}

/// What a hub lists right after it was installed.
class _NewHub extends ChatHub implements OwnerManagement, KnowledgeApi, PlansApi, ScreensApi {
  bool made = false, chosen = false;
  @override
  Future<Json> screen(String id, {String? cursor}) async => jsonDecode(File('../hub/examples/ledger.json').readAsStringSync());
  @override
  Future<Assistant> assistant() async => Assistant.fromHub(
    'https://test.ts.net',
    {'assistantId': 'a', 'name': 'A', 'tone': '', 'address': 'owner'},
    [
      {
        'id': 'alerts',
        'name': '알림',
        'enabled': false,
        'surfaces': [
          {'kind': 'alerts', 'id': 'alerts'},
        ],
      },
      {'id': 'library', 'name': '예약된 일과 기억', 'enabled': true, 'surfaces': []},
      if (chosen)
        {
          'id': 'ledger',
          'name': '가계부',
          'enabled': true,
          'surfaces': [
            {'kind': 'screen', 'id': 'ledger', 'title': '가계부'},
          ],
        },
      if (made)
        {
          'id': 'recipe',
          'name': '레시피',
          'enabled': true,
          'surfaces': [
            {'kind': 'forum', 'id': 'recipe', 'title': '레시피'},
          ],
        },
    ],
    deletes: true,
    waiting: 1,
    today: 1,
    buttons: [if (chosen) {'id': 'ledger', 'title': '가계부', 'icon': 'payments'}],
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
