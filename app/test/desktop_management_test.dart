import 'dart:convert';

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
import 'package:modori/main.dart';

import 'commands_test.dart' show CommandsHub;
import 'support/fake_hub.dart';

class Managed extends CommandsHub implements OwnerManagement, LibraryApi {
  bool enabled = true, watching = true, showWatchers = true;
  int runs = 0;
  @override
  Future<Assistant> assistant() async => Assistant.fromHub(
    'https://test.ts.net',
    {'assistantId': 'a', 'name': 'A', 'tone': '', 'address': 'owner'},
    [
      {'id': 'library', 'enabled': true},
      {'id': 'watchers', 'enabled': showWatchers, 'name': '감시'},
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
    if (id == 'watchers') {
      showWatchers = value;
      return;
    }
    expect(id, 'recipe');
    enabled = value;
  }

  @override
  Future<void> updateWatcher(String id, {bool? enabled}) async {
    expect(id, '메일');
    if (enabled == null) {
      runs++;
    } else {
      watching = enabled;
    }
  }

  @override
  Future<List<Map<String, dynamic>>> watchers() async => [
    {'id': '메일', 'name': '메일', 'enabled': watching, 'running': watching, 'lastEventAt': '2026-11-11T01:23:00Z'},
  ];
  @override
  Future<List<Map<String, dynamic>>> schedules() async => [
    {'title': '내일 알림', 'at': '2026-11-11T01:23:00Z'},
  ];
  @override
  Future<List<Map<String, dynamic>>> memories(String query) async => [];
  @override
  Future<String> memory(String file) async => '';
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
        if (request.method == 'GET') return http.Response('{"items":[{"id":"m"}]}', 200);
        writes.add([request.url.path, jsonDecode(request.body)]);
        return http.Response('{"ok":true}', 200);
      }),
    );
    addTearDown(api.close);
    expect((await api.watchers()).first['id'], 'm');
    await api.orderExtensions(['a', 'b']);
    await api.setExtension('a', false);
    await api.deleteExtension('a', true);
    await api.updateWatcher('m', enabled: false);
    await api.updateWatcher('m');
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
      [
        '/v1/watchers',
        {'id': 'm', 'enabled': false},
      ],
      [
        '/v1/watchers',
        {'id': 'm', 'run': true},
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
    await tester.tap(find.text('자동으로 하는 일'));
    await tester.pumpAndSettle();
    expect(find.text('메일'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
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
    expect(hubOrigin('modori.tail1234.ts.net'), 'https://modori.tail1234.ts.net:17862');
    expect(hubOrigin('  Modori.Tail1234.ts.net/ '), 'https://modori.tail1234.ts.net:17862');
    expect(hubOrigin('modori.tail1234.ts.net:9000'), 'https://modori.tail1234.ts.net:9000');
    expect(hubOrigin('https://modori.tail1234.ts.net'), 'https://modori.tail1234.ts.net');
    for (final bad in ['', 'modori', 'modori.example.org', 'modori.ts.net/x', 'u@modori.ts.net']) {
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

  for (final platform in [TargetPlatform.macOS, TargetPlatform.windows, TargetPlatform.linux]) {
    testWidgets('desktop navigation, IME and command popup $platform', (tester) async {
      final app = await pumpApp(tester, const Size(1150, 800), hub: CommandsHub()..fillChat(4));
      Future<void> command(LogicalKeyboardKey key) async {
        final mod = platform == TargetPlatform.macOS ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft;
        await tester.sendKeyDownEvent(mod);
        await tester.sendKeyEvent(key);
        await tester.sendKeyUpEvent(mod);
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
    }, variant: TargetPlatformVariant.only(platform));
  }
  testWidgets('hidden watchers stay hidden until explicitly restored in automations', (tester) async {
    final hub = Managed()
      ..showWatchers = false
      ..fillChat(2);
    final app = await pumpApp(tester, const Size(900, 780), hub: hub);
    app.assistant.value = await hub.assistant();
    await tester.pumpAndSettle();
    await tester.tap(find.text('자동으로 하는 일'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('계속 지켜보기'));
    await tester.pumpAndSettle();
    expect(find.text('메일'), findsNothing);
    expect(hub.showWatchers, isFalse);
    await tester.tap(find.textContaining('목록 다시 표시'));
    await tester.pumpAndSettle();
    expect(hub.showWatchers, isTrue);
    expect(find.text('메일'), findsOneWidget);
    expect(hub.runs, 0);
    expect(hub.watching, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('extension and schedule controls change server settings without removing schedules', (tester) async {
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
    await tester.enterText(find.byKey(const ValueKey('settings-search')), '감시');
    await tester.pumpAndSettle();
    await tester.tap(find.text('자동으로 하는 일'));
    await tester.pumpAndSettle();
    expect(find.text('자동으로 하는 일'), findsOneWidget);
    expect(find.text('내일 알림'), findsOneWidget);
    await tester.tap(find.text('계속 지켜보기'));
    await tester.pumpAndSettle();
    expect(find.textContaining('10:23 KST'), findsOneWidget);
    await tester.tap(find.byTooltip('지금 한 번 실행'));
    await tester.pumpAndSettle();
    expect(hub.runs, 1);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('끄기'));
    await tester.pumpAndSettle();
    expect(hub.watching, isFalse);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(hub.watching, isTrue);
    await tester.tap(find.text('시간 맞춰'));
    await tester.pumpAndSettle();
    expect(find.text('내일 알림'), findsOneWidget);
  });
}
