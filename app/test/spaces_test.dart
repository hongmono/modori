import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:modori/features/navigation/presentation/channel_links.dart';
import 'package:modori/features/chat/presentation/chat_controller.dart';
import 'package:modori/features/spaces/presentation/space_sync.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/spaces/domain/spaces.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/features/chat/presentation/chat.dart';
import 'package:modori/features/spaces/presentation/post_cards.dart';
import 'package:modori/features/spaces/presentation/spaces.dart';

import 'support/mock_adapter.dart';
import 'support/fake_hub.dart';

class _Hub extends FixtureHub implements Conversations, SpaceApi {
  final Json rooms = jsonDecode(File('test/fixtures/hub/conversations.json').readAsStringSync());
  final List<Json> docs = List<Json>.from(jsonDecode(File('test/fixtures/hub/spaces.json').readAsStringSync())['spaces']);
  final actions = <Json>[];
  _Hub() {
    // Legacy custom screens are still supported when connecting to an older hub.
    for (final name in ['week', 'videos']) {
      docs.add({
        'id': 'space-$name',
        'title': '이전 화면 $name',
        'revision': 1,
        'contentVersion': 0,
        'attached': false,
        'visible': true,
        'placement': 'sidebar',
        'screen': {
          'schemaVersion': 1,
          'widgets': [
            {'type': 'section', 'id': 'tasks', 'label': '할 일', 'children': <Json>[]},
            {'type': 'note', 'id': 'memo', 'label': '이번 주 메모', 'text': ''},
            {
              'type': 'form',
              'id': 'add',
              'label': '할 일 추가 요청',
              'fields': [
                {'id': 'task', 'label': '할 일'},
              ],
            },
            {'type': 'button', 'id': 'summary', 'label': '남은 일 정리 요청'},
          ],
        },
      });
    }
    for (final d in docs.where((d) => !d['attached'])) {
      rooms['rooms'].add({'id': d['id'], 'title': d['title'], 'tags': []});
    }
    doc('space-week')['screen']['widgets'][0]['children'].add({'type': 'check', 'id': 'walk', 'label': '산책 준비', 'checked': false});
  }
  Json doc(String id) => docs.firstWhere((d) => d['id'] == id);
  @override
  Future<List<Space>> spaces() async => docs.map(Space.fromJson).toList();
  @override
  Future<Space> space(String id) async => Space.fromJson(doc(id));
  @override
  Future<Space> updateSpace(String id, String command, Json data) async {
    final d = doc(id);
    expect(data['revision'], d['revision']);
    actions.add(data);
    d['revision']++;
    if (command == 'place') {
      d['placement'] = data['placement'];
      d['visible'] = data['placement'] != 'hidden';
      d['schedule'] = data['schedule'];
    } else {
      if (data['widgetId'] == 'walk') d['screen']['widgets'][0]['children'][0]['checked'] = data['value'];
      if (data['widgetId'] == 'memo') d['screen']['widgets'][1]['text'] = data['value'];
    }
    return space(id);
  }

  @override
  Future<RoomDirectory> directory() async => RoomDirectory.fromJson(rooms);

  @override
  Future<void> archiveSpace(String id, int revision) async {
    if (doc(id)['revision'] != revision) throw const HubUnreachable('409');
    actions.add({'archive': id, 'revision': revision});
    docs.removeWhere((d) => d['id'] == id);
    rooms['channels'].removeWhere((c) => c['id'] == id);
  }

  @override
  Future<MessagePage> messages(String room, {int? before}) async => (messages: <ChatMessage>[], more: null);
  @override
  Future<void> action(String room, String command, Json data, {List<PlatformFile> files = const []}) async =>
      actions.add({'room': room, ...data});
}

class _ReadHub extends _Hub implements OwnerReads {
  final reads = <(String, int)>[];
  Json row(String id) => rooms['rooms'].firstWhere((r) => r['id'] == id);
  void addReply(String id, int seq) {
    final room = row(id);
    room.addAll({'lastReply': seq, 'version': 'v$seq', 'unreadCount': room['unreadCount'] + 1});
    final Json sample = rooms['pages']['alerts']['messages'].last;
    rooms['pages'][id]['messages'].insert(0, {...sample, 'seq': seq, 'channelId': id, 'id': 'msg-$seq'});
  }

  @override
  Future<MessagePage> messages(String room, {int? before}) async {
    final all = rooms['pages'][room]?['messages'] ?? [];
    return (messages: [for (final m in all) ChatMessage.fromJson(m)], more: null);
  }

  @override
  Future<void> markRead(String room, int seq) async {
    reads.add((room, seq));
    row(room).addAll({'readSeq': seq, 'unreadCount': 0});
  }
}

class _HtmlHub extends _ReadHub implements HtmlApi {
  final loads = <int>[];
  _HtmlHub() {
    rooms['rooms'].removeWhere((r) => r['forum'] == 'recipe');
    rooms['rooms'].add({'id': 'recipe', 'title': 'HTML', 'tags': [], 'readSeq': 0, 'unreadCount': 1, 'lastReply': 9});
    final room = doc('recipe');
    room.addAll({
      'kind': 'html',
      'htmlVersion': 1,
      'data': <String, dynamic>{'flag': false},
      'contentVersion': 0,
    });
  }

  @override
  Future<String> html(String id, int version) async {
    loads.add(version);
    return '<p>version $version</p>';
  }

  @override
  Future<Space> updateSpace(String id, String command, Json data) async {
    final d = doc(id);
    actions.add({'room': id, 'cmd': command, ...data});
    if (command == 'data') {
      d['contentVersion']++;
      d['data'] = data['patch'];
    }
    return space(id);
  }
}

class _PersonalHub extends _Hub implements NavigationApi, PagedSpaces {
  final pages = <(String, int)>[];
  _PersonalHub() {
    final d = doc('recipe');
    d['posts'] = [for (var i = 0; i < 12; i++) item(i)];
    d['page'] = {
      'total': 26,
      'next': 12,
      'tags': ['저녁'],
    };
  }
  Json item(int i) => {...doc('recipe')['posts'].first as Json, 'id': 'meal$i', 'title': '한 끼 $i'};
  @override
  Future<Space> spacePage(String id, {String query = '', String? tag, int offset = 0, String? focus}) async {
    pages.add((query, offset));
    final rows = [
      for (int i = 0; i < 26; i++)
        if (query.isEmpty || (query == '쪽파' && i == 25)) item(i),
    ];
    return Space.fromJson({
      ...doc('recipe'),
      'page': {
        'total': rows.length,
        'next': offset + 12 < rows.length ? offset + 12 : null,
        'tags': ['저녁'],
      },
      'posts': rows.skip(offset).take(12).toList(),
    });
  }

  @override
  Future<void> saveNavigation(Json change) async {
    actions.add(change);
    final list = rooms['channels'] as List;
    if (change['order'] case final List order) {
      int rank(dynamic row) => order.contains(row['id']) ? order.indexOf(row['id']) : 100;
      final target = change['kind'] == 'space' ? docs : list;
      target.sort((a, b) => rank(a).compareTo(rank(b)));
    } else {
      final id = change['id'];
      if (change['kind'] == 'space') {
        doc(id)['title'] = change['title'];
        doc(id)['revision']++;
      }
      for (final r in list) {
        if (r['id'] == id) r['title'] = change['title'];
      }
    }
  }
}

void main() {
  testWidgets('Mac space controls stay in the toolbar when board and chat share the pane', (tester) async {
    final s = await pumpApp(tester, const Size(900, 680), hub: _Hub());
    addTearDown(s.dispose);
    s.chat.openRoom('space-week');
    await tester.pumpAndSettle();
    expect(find.byTooltip('채널 메뉴'), findsOneWidget);
    await tester.tap(find.byTooltip('채널 대화'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('draft')), '주말 일정');
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(find.byType(SpaceBoard), findsOneWidget);
    expect(find.byType(ChatScreen), findsOneWidget);
    expect(find.byTooltip('화면으로'), findsNothing);
    tester.view.physicalSize = const Size(800, 600);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('화면으로'));
    await tester.pumpAndSettle();
    expect(s.chat.draft, '주말 일정');
    expect(find.byType(SpaceBoard), findsOneWidget);
    s.chat.openRoom('recipe');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('post-pasta')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('대화').last);
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(Dialog), matching: find.byType(ChatScreen)), findsOneWidget);
    await tester.tap(find.byTooltip('목록으로').last);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(s.chat.roomId, 'pasta');
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('recipe scroll requests only new pages and searches the body across pages', (tester) async {
    final hub = _PersonalHub();
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    addTearDown(s.dispose);
    s.chat.openRoom('recipe');
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('board-query'));
    expect(search, findsOneWidget);
    expect(find.textContaining('더 보기'), findsNothing);
    expect(hub.pages, isEmpty);
    await tester.enterText(search, '없는 단어');
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(find.text('검색 결과가 없어요.'), findsOneWidget);
    await tester.enterText(search, '쪽파');
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(find.text('한 끼 25'), findsOneWidget);
    expect(find.text('한 끼 0'), findsNothing);
    await tester.tap(find.byTooltip('검색 지우기'));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    final board = find.byKey(const PageStorageKey('board-recipe'));
    for (int i = 0; i < 12 && find.text('한 끼 25').evaluate().isEmpty; i++) {
      await tester.drag(board, const Offset(0, -520));
      await tester.pumpAndSettle();
    }
    expect(hub.pages.where((p) => p.$1 == '').map((p) => p.$2), [0, 12, 24]);
    expect(find.text('한 끼 25'), findsOneWidget);
    expect(s.boards.postFor(s.boards.detail('recipe')!, 'meal25')?['title'], '한 끼 25');
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(410, 920), const Size(880, 900)]) {
    testWidgets('long press names rows and dragging saves each section independently at $size', (tester) async {
      final hub = _PersonalHub();
      final s = await pumpApp(tester, size, hub: hub);
      addTearDown(s.dispose);
      if (size.width == 410) {
        await tester.tap(find.byTooltip('메뉴'));
        await tester.pumpAndSettle();
      }
      Finder channel(String id) => find.byKey(ValueKey('channel-$id'));
      Future<void> rename(String id, String name) async {
        await tester.longPress(channel(id));
        await tester.pumpAndSettle();
        await tester.tap(find.text('이름 변경'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const ValueKey('rename-input')), name);
        await tester.pump();
        await tester.tap(find.text('저장'));
        await tester.pumpAndSettle();
        expect(find.descendant(of: channel(id), matching: find.text(name)), findsOneWidget);
      }

      await rename('english', '공부방');
      await rename('recipe', '요리책');
      expect(s.boards.summary('recipe')?.title, '요리책');
      expect(hub.actions.last['revision'], 1);
      Future<void> drag(String from, String before) async {
        final gesture = await tester.startGesture(tester.getCenter(channel(from)));
        await tester.pump(const Duration(milliseconds: 600));
        final target = tester.getCenter(channel(before));
        final start = tester.getCenter(channel(from));
        for (int step = 1; step <= 6; step++) {
          await gesture.moveTo(Offset.lerp(start, target, step / 6)!);
          await tester.pump(const Duration(milliseconds: 32));
        }
        await tester.pump(const Duration(milliseconds: 300));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(tester.getCenter(channel(from)).dy, lessThan(tester.getCenter(channel(before)).dy));
        expect(find.text('이름 변경'), findsNothing);
      }

      await drag('sea', 'english');
      expect(hub.actions.last['kind'], 'chat');
      expect(hub.actions.last['order'], ['sea', 'english', 'sky']);
      await drag('recipe', 'videos');
      expect(hub.actions.last['kind'], 'space');
      await s.chat.syncChat();
      await tester.pumpAndSettle();
      expect(s.boards.spaces.first.id, 'recipe');
    });
  }

  testWidgets('a post counts once, detail reads it, and its sheet reads subsequent replies', (tester) async {
    final hub = _ReadHub()
      ..addReply('pasta', 6)
      ..addReply('pasta', 7);
    final s = await pumpApp(tester, const Size(880, 900), hub: hub);
    addTearDown(s.dispose);
    final channel = find.byKey(const ValueKey('channel-recipe'));
    final badge = find.descendant(of: channel, matching: find.byType(Badge));
    expect(s.chat.channelUnreadCount('recipe'), 1);
    expect(tester.widget<Badge>(badge).isLabelVisible, isTrue);
    expect(find.descendant(of: channel, matching: find.text('1')), findsOneWidget);
    await tester.tap(channel);
    await tester.pumpAndSettle();
    expect(hub.row('pasta')['readSeq'], 0);
    expect(s.chat.channelUnreadCount('recipe'), 1);
    s.setActive(false);
    await tester.tap(find.byKey(const ValueKey('post-pasta')));
    await tester.pumpAndSettle();
    expect(hub.row('pasta')['readSeq'], 0);
    s.setActive(true);
    await tester.pumpAndSettle();
    expect(hub.reads.last, ('pasta', 7));
    expect(s.chat.channelUnreadCount('recipe'), 0);
    expect(tester.widget<Badge>(badge).isLabelVisible, isFalse);
    expect(find.descendant(of: channel, matching: find.text('1')), findsNothing);
    expect(s.chat.channelUnreadCount('videos'), 1);
    hub.addReply('pasta', 8);
    await s.chat.syncChat();
    await tester.pumpAndSettle();
    expect(s.chat.channelUnreadCount('recipe'), 1);
    await tester.tap(find.text('대화').last);
    await tester.pumpAndSettle();
    expect(hub.reads.last, ('pasta', 8));
    expect(s.chat.channelUnreadCount('recipe'), 0);
    expect(s.chat.channelUnreadCount('videos'), 1);
  });

  testWidgets('a standalone board clears its own unread room on first display', (tester) async {
    final hub = _ReadHub();
    hub.row('space-week').addAll({'readSeq': 0, 'unreadCount': 2, 'lastReply': 12});
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    addTearDown(s.dispose);
    expect(s.chat.channelUnreadCount('space-week'), 2);
    s.chat.openRoom('space-week');
    await tester.pumpAndSettle();
    expect(hub.reads.last, ('space-week', 12));
    expect(s.chat.channelUnreadCount('space-week'), 0);
    expect(s.chat.channelUnreadCount('alerts'), 2);
  });

  testWidgets('offline WebView loads once, restricts messages to its space and reloads HTML only on document SSE', (tester) async {
    final hub = _HtmlHub(), outgoing = <Json>[];
    var creates = 0, disposals = 0;
    final messenger = tester.binding.defaultBinaryMessenger;
    late MethodChannel channel;
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (call) async {
      if (call.method == 'create') {
        creates++;
        expect(call.arguments['viewType'], 'modori/html');
        channel = MethodChannel('modori/html/${call.arguments['id']}');
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'update') outgoing.add(jsonDecode(call.arguments));
          return null;
        });
        return 1;
      }
      if (call.method == 'dispose') disposals++;
      if (call.method == 'resize') return {'width': call.arguments['width'], 'height': call.arguments['height']};
      return null;
    });
    Future<void> emit(String method, [Json? args]) async {
      final bytes = channel.codec.encodeMethodCall(MethodCall(method, args == null ? null : jsonEncode(args)));
      await messenger.handlePlatformMessage(channel.name, bytes, (_) {});
      await tester.pumpAndSettle();
    }

    Future<void> event() async {
      await tester.runAsync(() async {
        hub.events.add(ScreenChange.spaces);
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pumpAndSettle();
    }

    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    addTearDown(s.dispose);
    s.chat.openRoom('recipe');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.byType(AndroidView), findsOneWidget);
    expect(s.chat.channelUnreadCount('recipe'), 1);
    expect(hub.row('recipe')['readSeq'], 0);
    await emit('ready');
    expect(hub.reads.last, ('recipe', 9));
    expect(s.chat.channelUnreadCount('recipe'), 0);
    expect(outgoing.single['html'], '<p>version 1</p>');
    expect(outgoing.single['theme']['folded'], true);
    expect(outgoing.single.toString(), isNot(contains('hub.test')));
    Future<void> boundary(bool left) => emit('request', {'version': 1, 'id': 0, 'op': 'boundary', 'left': left, 'right': false});
    await boundary(true);
    expect(find.byType(Drawer), findsNothing);
    for (final edge in [false, true]) {
      final drag = await tester.startGesture(const Offset(90, 400));
      await tester.pump();
      await boundary(edge);
      await drag.moveBy(const Offset(210, 1));
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), edge ? findsOneWidget : findsNothing);
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(hub.actions, isEmpty);
    await emit('request', {
      'version': 1,
      'id': 1,
      'op': 'data',
      'contentVersion': 0,
      'patch': {'flag': true},
      'spaceId': 'other',
    });
    expect(hub.actions.single['room'], 'recipe');
    expect(outgoing.firstWhere((m) => m['id'] == 1)['data'], {'flag': true});
    await emit('request', {
      'version': 1,
      'id': 2,
      'op': 'send',
      'name': 'wave',
      'payload': {'x': 2},
    });
    expect(hub.actions.last['name'], 'wave');
    final doc = hub.doc('recipe');
    doc['contentVersion']++;
    doc['data'] = {'flag': false};
    await event();
    expect(outgoing.last['data'], {'flag': false});
    expect(hub.loads, [1]);
    doc['revision']++;
    doc['htmlVersion'] = 2;
    await event();
    expect(hub.loads, [1, 2]);
    expect(outgoing.last['html'], '<p>version 2</p>');
    await emit('request', {'version': 1, 'id': 3, 'op': 'send', 'name': 'stale'});
    await emit('request', {'version': 2, 'id': 4, 'op': 'set-html', 'html': 'bad'});
    await emit('request', {'version': 2, 'id': 5, 'op': 'link', 'url': 'file:///private'});
    expect(hub.actions, hasLength(2));
    expect(find.byType(AlertDialog), findsNothing);
    setSize(tester, const Size(880, 900));
    await tester.pumpAndSettle();
    expect(outgoing.last['theme']['folded'], false);
    expect(hub.loads, [1, 2]);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pumpAndSettle();
    expect(find.byType(AndroidView), findsNothing);
    expect(disposals, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(creates, 2);
    await emit('ready');
    await tester.tap(find.byTooltip('채널 메뉴'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '삭제'));
    await tester.pumpAndSettle();
    expect(s.chat.roomId, 'chat');
    expect(find.byType(AndroidView), findsNothing);
    expect(disposals, 2);
    expect(hub.actions.last, {'archive': 'recipe', 'revision': 2});
    expect(tester.takeException(), isNull);
  });

  test('HTML downloads are bounded UTF-8, versioned, never follow redirects', () async {
    for (final status in [200, 302, 413]) {
      final repo = HttpHubRepository(
        await mockHub((r) async {
          expect(r.url.path, '/v1/spaces/topic/html');
          expect(r.url.query, 'version=5');
          return http.Response.bytes(
            utf8.encode(status == 413 ? 'a' * 1048577 : '안녕'),
            status == 302 ? 302 : 200,
            headers: {'content-type': 'text/html; charset=utf-8'},
          );
        }),
      );
      if (status == 200) {
        expect(await repo.html('topic', 5), '안녕');
      } else {
        await expectLater(repo.html('topic', 5), throwsA(isA<HubUnreachable>()));
      }
    }
  });

  test('HTTP space API reads the contract, writes with owner headers, and filters SSE frames', () async {
    final doc = _Hub().doc('recipe');
    final client = await mockHub((request) async {
      if (request.url.path == '/v1/stream') {
        expect(request.url.query, 'since=latest');
        return http.Response(
          'event: ready\ndata: 42\n\nevent: ping\ndata: \n\nevent: space.updated\ndata: {}\n\nevent: chat.updated\ndata: {}\n\n',
          200,
        );
      }
      if (request.url.path == '/v1/spaces') {
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'spaces': [doc],
            }),
          ),
          200,
        );
      }
      if (request.method == 'POST') {
        expect(request.headers['X-Modori-App'], '1');
        if (request.url.path == '/v1/spaces/recipe/archive') {
          expect(jsonDecode(request.body), {'revision': 2});
          return http.Response('{"id":"recipe","archived":true}', 200);
        }
        expect(request.url.path, '/v1/spaces/recipe/actions');
        expect(jsonDecode(request.body)['revision'], 1);
      }
      return http.Response.bytes(utf8.encode(jsonEncode(doc)), 200);
    });
    final api = HttpHubRepository(client);
    expect((await api.spaces()).single.attached, true);
    expect((await api.space('recipe')).posts.single['title'], '버섯 크림 파스타');
    await api.updateSpace('recipe', 'actions', {'revision': 1, 'widgetId': 'test'});
    await api.archiveSpace('recipe', 2);
    expect(await api.screenChanges().take(3).toList(), [ScreenChange.spaces, ScreenChange.spaces, ScreenChange.chat]);
    final desktop = HttpHubRepository(client, mac: true);
    expect(await desktop.screenChanges().take(4).toList(), [
      ScreenChange.spaces,
      ScreenChange.chat,
      ScreenChange.spaces,
      ScreenChange.chat,
    ]);
  });

  testWidgets('chat SSE refreshes the capsule without waiting for a polling tick', (tester) async {
    final hub = _Hub();
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    addTearDown(s.dispose);
    hub.rooms['rooms'].firstWhere((r) => r['id'] == 'chat')['status'] = '실시간 진행 확인 중';
    await tester.runAsync(() async {
      hub.events.add(ScreenChange.chat);
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    expect(find.text('실시간 진행 확인 중'), findsOneWidget);
  });

  for (final size in const [Size(410, 920), Size(880, 900)]) {
    testWidgets('drawer switches from a space directly to a different space or channel at $size', (tester) async {
      final hub = _Hub();
      final s = await pumpApp(tester, size, hub: hub);
      addTearDown(s.dispose);
      s.chat.openRoom('space-week');
      await tester.pumpAndSettle();
      for (final (key, id) in [('space-space-videos', 'space-videos'), ('channel-english', 'english')]) {
        await tester.dragFrom(Offset(size.width * .3, size.height * .55), const Offset(240, 3));
        await tester.pumpAndSettle();
        await tester.tap(find.descendant(of: find.byType(Drawer), matching: find.byKey(ValueKey(key))));
        await tester.pumpAndSettle();
        expect(s.chat.roomId, id);
        expect(find.byType(Drawer), findsNothing);
      }
    });
  }

  testWidgets('unchanged ticks do not rebuild chat, and pinned channels lead the list', (tester) async {
    final hub = _Hub();
    hub.docs.add({...hub.doc('space-week'), 'id': 'third', 'title': '매우 긴 제목의 세 번째 채널'});
    for (final d in hub.docs.where((d) => !d['attached'])) {
      d['placement'] = 'pinned';
    }
    final s = await pumpApp(tester, const Size(320, 720), hub: hub);
    addTearDown(s.dispose);
    int notifications = 0;
    s.container.listen(spaceProvider, (_, _) => notifications++);
    s.container.listen(chatProvider, (_, _) => notifications++);
    await s.chat.syncChat();
    expect(notifications, 0);
    final pins = {for (final space in s.boards.pins) space.id};
    expect(pins, contains('third'));
    final ids = channelLinks(s).map((link) => link.id).toList();
    expect(ids.take(pins.length).toSet(), pins);
    expect(ids.length, greaterThan(pins.length));
    expect(tester.takeException(), isNull);
  });

  testWidgets('folding preserves the dedicated conversation, renders native controls at four sizes', (tester) async {
    final hub = _Hub();
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    addTearDown(s.dispose);
    s.chat.openRoom('space-week');
    await tester.pumpAndSettle();
    expect(find.byType(ChatScreen), findsNothing);
    await tester.tap(find.text('산책 준비'));
    await tester.pumpAndSettle();
    expect(hub.actions.single['value'], true);
    await tester.tap(find.text('이번 주 메모'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '우산 챙기기');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(find.text('우산 챙기기'), findsOneWidget);
    await tester.tap(find.text('할 일 추가 요청'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '도서 반납');
    await tester.tap(find.text('요청 보내기'));
    await tester.pumpAndSettle();
    expect(hub.actions.last['value'], {'task': '도서 반납'});
    await tester.tap(find.text('남은 일 정리 요청'));
    await tester.pumpAndSettle();
    expect(hub.actions.last['widgetId'], 'summary');
    await tester.tap(find.byTooltip('채널 대화'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('draft')), '주말 일정 바꿔줘');
    for (final size in [const Size(920, 410), const Size(880, 900), const Size(900, 880), const Size(410, 920)]) {
      setSize(tester, size);
      await tester.pumpAndSettle();
      expect(find.byType(SpaceBoard), size.shortestSide >= 700 ? findsOneWidget : findsNothing);
      expect(find.text('주말 일정 바꿔줘'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.byTooltip('화면으로'));
    await tester.pumpAndSettle();
    expect(find.byType(SpaceBoard), findsOneWidget);
    expect(s.chat.draft, '주말 일정 바꿔줘');
  });

  testWidgets('drawer long press asks before removing a pinned forum and its open post', (tester) async {
    final hub = _Hub();
    hub.doc('recipe')['placement'] = 'pinned';
    final s = await pumpApp(tester, const Size(880, 900), hub: hub);
    addTearDown(s.dispose);
    final channel = find.byKey(const ValueKey('channel-recipe'));
    expect(channelLinks(s).first.id, 'recipe');
    await tester.tap(channel);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('post-pasta')));
    await tester.pumpAndSettle();
    expect(s.chat.roomId, 'pasta');
    Future<void> confirm() async {
      await tester.longPress(channel);
      await tester.pumpAndSettle();
      await tester.tap(find.text('삭제'));
      await tester.pumpAndSettle();
      expect(find.textContaining('‘레시피’'), findsOneWidget);
      expect(find.textContaining('글과 대화는 보존'), findsOneWidget);
      expect(s.boards.pins.map((space) => space.id), contains('recipe'));
      expect(hub.actions, isEmpty);
    }

    await confirm();
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(s.chat.roomId, 'pasta');
    await confirm();
    await tester.tap(find.widgetWithText(FilledButton, '삭제'));
    await tester.pumpAndSettle();
    expect(hub.actions.single, {'archive': 'recipe', 'revision': 1});
    expect(s.chat.roomId, 'chat');
    expect(s.boards.detail('recipe'), isNull);
    expect(s.chat.rooms.any((r) => r.id == 'pasta'), isTrue);
    expect(channel, findsNothing);
    expect(find.byKey(const ValueKey('channel-videos')), findsOneWidget);
  });

  testWidgets('all spaces list long press removes a hidden space without navigating away', (tester) async {
    final hub = _Hub();
    hub.doc('space-week').addAll({'placement': 'hidden', 'visible': false});
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    addTearDown(s.dispose);
    s.chat.openRoom('alerts');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('메뉴'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('채널 배치'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('이전 화면 week'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    expect(find.textContaining('‘이전 화면 week’'), findsOneWidget);
    expect(find.textContaining('포럼 전체'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, '삭제'));
    await tester.pumpAndSettle();
    expect(find.text('이전 화면 week'), findsNothing);
    expect(s.chat.roomId, 'alerts');
    expect(s.boards.summary('space-week'), isNull);
  });

  for (final manage in [false, true]) {
    testWidgets('deleting the selected space returns to chat from the phone drawer, management list $manage', (tester) async {
      final hub = _Hub();
      final s = await pumpApp(tester, const Size(410, 920), hub: hub);
      addTearDown(s.dispose);
      s.chat.openRoom('recipe');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('메뉴'));
      await tester.pumpAndSettle();
      if (manage) {
        await tester.tap(find.byTooltip('채널 배치'));
        await tester.pumpAndSettle();
      }
      await tester.longPress(manage ? find.text('레시피').last : find.byKey(const ValueKey('channel-recipe')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('삭제'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '삭제'));
      await tester.pumpAndSettle();
      expect(s.chat.roomId, 'chat');
      expect(find.byType(Drawer), findsNothing);
      expect(find.byKey(const ValueKey('draft')).hitTestable(), findsOneWidget);
    });
  }

  testWidgets('the top menu keeps a changed space on conflict, then archives the current revision', (tester) async {
    final hub = _Hub();
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    addTearDown(s.dispose);
    s.chat.openRoom('videos');
    await tester.pumpAndSettle();
    Future<void> confirm() async {
      await tester.tap(find.byTooltip('채널 메뉴'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('삭제'));
      await tester.pumpAndSettle();
      expect(find.textContaining('글과 대화는 보존'), findsOneWidget);
    }

    await confirm();
    hub.doc('videos')['revision']++;
    await tester.tap(find.widgetWithText(FilledButton, '삭제'));
    await tester.pumpAndSettle();
    expect(s.chat.roomId, 'videos');
    expect(hub.actions, isEmpty);
    expect(find.textContaining('채널이 변경됐어요'), findsOneWidget);
    await confirm();
    await tester.tap(find.widgetWithText(FilledButton, '삭제'));
    await tester.pumpAndSettle();
    expect(hub.actions.single, {'archive': 'videos', 'revision': 2});
    expect(s.chat.roomId, 'chat');
    expect(s.boards.summary('videos'), isNull);
  });

  testWidgets('pin, schedule, hide, recover from management and request a new space', (tester) async {
    final hub = _Hub();
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    addTearDown(s.dispose);
    Future<void> tap(Finder f) async {
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.byTooltip('메뉴'));
    await tap(find.byKey(const ValueKey('space-space-week')));
    await tap(find.byTooltip('채널 메뉴'));
    await tap(find.text('배치 및 예약'));
    await tap(find.text('맨 위에 고정'));
    await tap(find.text('노출 예약'));
    await tap(find.text('저장'));
    expect(hub.actions.last['schedule']['days'], [1, 2, 3, 4, 5]);
    s.chat.openRoom('chat');
    await tester.pumpAndSettle();
    expect(channelLinks(s).first.id, 'space-week');
    await tap(find.byTooltip('메뉴'));
    await tap(find.byKey(const ValueKey('space-space-week')));
    expect(s.chat.roomId, 'space-week');
    await tap(find.byTooltip('채널 메뉴'));
    await tap(find.text('배치 및 예약'));
    await tap(find.text('숨김'));
    await tap(find.text('저장'));
    expect(channelLinks(s).map((link) => link.id), isNot(contains('space-week')));
    await tap(find.byTooltip('메뉴'));
    expect(find.byKey(const ValueKey('space-space-week')), findsNothing);
    await tap(find.byTooltip('채널 배치'));
    expect(find.textContaining('숨김'), findsOneWidget);
    await tap(find.text('만들기'));
    await tester.enterText(find.byType(TextField).last, '다음 여행');
    await tester.pump();
    await tap(find.text('모도리에게 보내기'));
    expect(hub.actions.last, {'room': 'chat', 'text': '채널 만들어줘. 다음 여행'});
    expect(s.chat.roomId, 'chat');
  });

  testWidgets('forum posts follow live document changes, navigate to threads and revert to the default list', (tester) async {
    final hub = _Hub();
    final s = await pumpApp(tester, const Size(880, 900), hub: hub, theme: ThemeMode.dark);
    addTearDown(s.dispose);
    s.chat.openRoom('videos');
    await tester.pumpAndSettle();
    expect(find.text('2026-12-12'), findsOneWidget);
    expect(tester.widget<PostCards>(find.byType(PostCards)).block['layout'], 'timeline');
    s.chat.openRoom('recipe');
    await tester.pumpAndSettle();
    expect(find.textContaining('20분'), findsOneWidget);
    expect(tester.widget<PostCards>(find.byType(PostCards)).block['layout'], 'grid');
    final doc = hub.doc('recipe');
    doc['revision']++;
    doc['screen'] = {
      'schemaVersion': 1,
      'widgets': [
        {'id': 'notice', 'type': 'text', 'label': '오늘의 추천'},
        ...doc['screen']['widgets'],
      ],
    };
    // The subscription was created by pumpApp in the real async zone.
    await tester.runAsync(() async {
      hub.events.add(ScreenChange.spaces);
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    expect(find.text('오늘의 추천'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('post-pasta')));
    await tester.pumpAndSettle();
    expect(s.chat.roomId, 'pasta');
    s.chat.backToParent();
    await tester.pumpAndSettle();
    hub.docs.remove(doc);
    // The subscription was created by pumpApp in the real async zone.
    await tester.runAsync(() async {
      hub.events.add(ScreenChange.spaces);
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const PageStorageKey('forum-recipe')), findsOneWidget);
    expect(find.byType(PostCards), findsNothing);
  });
  testWidgets('forum is a single space, pinned and hidden as one channel', (tester) async {
    final hub = _Hub()..docs.removeWhere((d) => !d['attached']);
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    addTearDown(s.dispose);
    Future<void> tap(Finder f) async {
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.byTooltip('메뉴'));
    expect(find.text('포럼 채널'), findsNothing);
    expect(find.text('레시피'), findsOneWidget);
    await tap(find.byKey(const ValueKey('channel-recipe')));
    await tap(find.byTooltip('채널 메뉴'));
    await tap(find.text('배치 및 예약'));
    await tap(find.text('맨 위에 고정'));
    await tap(find.text('저장'));
    expect(channelLinks(s).first.id, 'recipe');
    expect(s.boards.pins.map((space) => space.id), contains('recipe'));
    await tap(find.byTooltip('채널 메뉴'));
    await tap(find.text('배치 및 예약'));
    await tap(find.text('숨김'));
    await tap(find.text('저장'));
    await tap(find.byTooltip('메뉴'));
    expect(find.byKey(const ValueKey('channel-recipe')), findsNothing);
    await tap(find.byTooltip('채널 배치'));
    expect(find.text('숨김'), findsOneWidget);
  });

  testWidgets('recipe detail keeps its thread, interactions and live layout across folds', (tester) async {
    final hub = _Hub();
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    addTearDown(s.dispose);
    s.chat.openRoom('recipe');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('post-pasta')));
    await tester.pumpAndSettle();
    expect(find.byType(ChatScreen), findsNothing);
    expect(find.textContaining('2인분'), findsOneWidget);
    await tester.tap(find.text('버섯 100g'));
    await tester.pumpAndSettle();
    expect(hub.actions.single['postId'], 'pasta');
    expect(hub.actions.single['value'], true);
    await tester.tap(find.text('3:00 시작'));
    await tester.pump();
    expect(find.byTooltip('타이머 초기화'), findsOneWidget);
    await tester.tap(find.byTooltip('타이머 초기화'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('내 메모'));
    await tester.tap(find.text('내 메모'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '약불');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(hub.actions.last['value'], '약불');
    final doc = hub.doc('recipe');
    doc['revision']++;
    doc['screen']['detail']['blocks'].insert(0, {'type': 'text', 'field': 'custom'});
    doc['posts'][0]['detail']['custom'] = '지금 만든 설명';
    await tester.runAsync(() async {
      hub.events.add(ScreenChange.spaces);
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    expect(find.text('지금 만든 설명'), findsOneWidget);
    for (final size in const [Size(920, 410), Size(880, 900), Size(1344, 900), Size(410, 920)]) {
      setSize(tester, size);
      await tester.pumpAndSettle();
      expect(find.text('팬에서 3분 볶아요.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.text('대화').last);
    await tester.pumpAndSettle();
    expect(find.byType(ChatScreen), findsOneWidget);
    await tester.tap(find.byTooltip('화면으로'));
    await tester.pumpAndSettle();
    expect(find.byType(ChatScreen), findsNothing);
    expect(s.chat.roomId, 'pasta');
  });

  for (final size in const [Size(360, 840), Size(880, 900), Size(920, 410), Size(1350, 820)]) {
    testWidgets('videos pins a summary and shows the same project metrics above the thread at $size', (tester) async {
      final hub = _Hub(), doc = hub.doc('videos');
      doc['summary'] = {
        'groups': [
          {
            'title': '다음 발행',
            'icon': 'calendar',
            'tone': 'link',
            'rows': [
              for (int i = 1; i <= 3; i++) {'title': '발행 순서 $i', 'value': '12/14 19:00'},
            ],
          },
          {
            'title': '최근 성과',
            'icon': 'trending',
            'tone': 'done',
            'rows': [
              for (int i = 1; i <= 3; i++) {'title': '최근 영상 $i', 'value': '조회 3,461', 'detail': '12/14 19:00 게시\n조회 3,461 · 좋아요 20'},
            ],
          },
        ],
        'notes': [
          {'text': '12/14 19:00 수집 · 한국 시간', 'tone': 'muted'},
        ],
      };
      final Json post = doc['posts'][0];
      post['panel'] = {
        'title': '예약 요청 · 12/14 19:00',
        'replaces': ['platforms', 'status', 'date'],
        'rows': [
          {'label': 'YouTube', 'value': '조회 1,300', 'status': '게시 확인', 'tone': 'done', 'time': '12/14 19:00', 'repeated': true},
          {'label': 'TikTok', 'value': '조회 0', 'status': '게시 확인', 'tone': 'done', 'time': '12/14 19:00', 'repeated': true},
          {'label': 'Instagram', 'value': '조회 –', 'status': '미확인', 'tone': 'muted'},
        ],
      };
      for (int i = 0; i < 8; i++) {
        doc['posts'].add({
          ...post,
          'id': 'other$i',
          'panel': null,
          'fields': <String, dynamic>{...post['fields'], 'date': '2026-12-24'},
        });
      }
      final s = await pumpApp(tester, size, hub: hub, theme: ThemeMode.dark);
      addTearDown(s.dispose);
      s.chat.openRoom('videos');
      await tester.pumpAndSettle();
      final pinned = find.byKey(const ValueKey('space-summary'));
      final board = find.byKey(const PageStorageKey('board-videos'));
      expect(pinned, findsOneWidget);
      expect(find.text('다음 발행'), findsOneWidget);
      expect(find.text('최근 성과'), findsOneWidget);
      expect(find.text('조회 3,461'), findsWidgets);
      await tester.tap(pinned);
      await tester.pumpAndSettle();
      final sheet = find.byType(BottomSheet);
      final list = find.descendant(of: sheet, matching: find.byType(Scrollable)).first;
      final pos = tester.state<ScrollableState>(list).position;
      pos.jumpTo(pos.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(find.descendant(of: sheet, matching: find.text('최근 영상 3')).hitTestable(), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      final scroll = tester.state<ScrollableState>(find.descendant(of: board, matching: find.byType(Scrollable)).first);
      scroll.position.jumpTo(540);
      await tester.pumpAndSettle();
      expect(pinned.hitTestable(), findsOneWidget);
      scroll.position.jumpTo(0);
      await tester.pumpAndSettle();
      final tile = find.byKey(const ValueKey('post-walk'));
      for (final line in ['예약 요청 · 12/14 19:00', '조회 1,300', '조회 0', '조회 –']) {
        expect(find.descendant(of: tile, matching: find.text(line)), findsOneWidget);
      }
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      final detail = find.byKey(const PageStorageKey('detail-walk'));
      expect(detail, findsOneWidget);
      for (final line in ['예약 요청 · 12/14 19:00', '조회 1,300', '조회 0', '조회 –', 'YouTube']) {
        expect(find.descendant(of: detail, matching: find.text(line)), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('video review requires confirmation and submits the original thread option only once', (tester) async {
    final hub = _Hub();
    final s = await pumpApp(tester, const Size(410, 920), hub: hub, theme: ThemeMode.dark);
    addTearDown(s.dispose);
    s.chat.openRoom('videos');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('post-walk')));
    await tester.pumpAndSettle();
    for (final name in ['YouTube', 'TikTok', 'Instagram']) {
      expect(find.text(name), findsOneWidget);
    }
    await tester.tap(find.text('검수 승인'));
    await tester.pumpAndSettle();
    expect(hub.actions, isEmpty);
    final doc = hub.doc('videos');
    doc['contentVersion']++;
    doc['posts'][0]['detail']['review']['closed'] = true;
    await tester.tap(find.text('모도리에게 보내기'));
    await tester.pumpAndSettle();
    expect(hub.actions, isEmpty);
    doc['posts'][0]['detail']['review']['closed'] = false;
    doc['contentVersion']++;
    await s.boards.syncSpaces();
    await tester.pumpAndSettle();
    await tester.tap(find.text('검수 승인'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('모도리에게 보내기'));
    await tester.pumpAndSettle();
    expect(hub.actions.single, {
      'room': 'walk',
      'messageId': 'review-id',
      'indices': [0],
    });
    doc['posts'][0]['detail']['review']['closed'] = true;
    doc['contentVersion']++;
    await s.boards.syncSpaces();
    await tester.pumpAndSettle();
    expect(find.text('검수 승인'), findsNothing);
  });
}
