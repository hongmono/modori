import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/skeleton.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/screens/channel_screen.dart';
import 'package:modori/features/spaces/domain/spaces.dart';
import 'package:modori/features/spaces/presentation/post_cards.dart';

import 'support/fake_hub.dart';

/// Answers at once, except for the rooms and spaces held in [gates].
class _Hub extends FixtureHub implements Conversations, RecentRooms, SpaceApi, HtmlApi {
  final Json rooms = jsonDecode(File('test/fixtures/hub/conversations.json').readAsStringSync());
  final List<Json> docs = List<Json>.from(jsonDecode(File('test/fixtures/hub/spaces.json').readAsStringSync())['spaces']);
  final gates = <String, Completer<void>>{};
  final _pages = <(String, String), MessagePage>{};
  final spaceLoads = <String>[];
  final htmlLoads = <(String, int)>[];

  _Hub() {
    docs.add({
      'id': 'space-week',
      'title': '이번 주',
      'revision': 1,
      'contentVersion': 0,
      'attached': false,
      'visible': true,
      'placement': 'sidebar',
      'screen': {
        'schemaVersion': 1,
        'widgets': [
          {'type': 'note', 'id': 'memo', 'label': '이번 주 메모', 'text': ''},
        ],
      },
    });
    rooms['rooms'].add({'id': 'space-week', 'title': '이번 주', 'tags': []});
  }

  Completer<void> hold(String id) => gates[id] = Completer<void>();
  Future<void> _pass(String id) async => gates[id]?.future;

  @override
  MessagePage? cachedMessages(String room, String version) => _pages[(room, version)];
  @override
  Future<MessagePage> latestMessages(String room, String version) async => _pages[(room, version)] = await messages(room);
  @override
  Future<RoomDirectory> directory() async => RoomDirectory.fromJson(rooms);
  @override
  Future<MessagePage> messages(String room, {int? before}) async {
    await _pass(room);
    final all = rooms['pages'][room]?['messages'] ?? [];
    return (messages: [for (final m in all) ChatMessage.fromJson(m)], more: null);
  }

  @override
  Future<void> action(String room, String command, Json data, {List<PlatformFile> files = const []}) async {}
  @override
  Future<List<Space>> spaces() async => docs.map(Space.fromJson).toList();
  @override
  Future<Space> space(String id) async {
    spaceLoads.add(id);
    await _pass(id);
    return Space.fromJson(docs.firstWhere((d) => d['id'] == id));
  }

  @override
  Future<Space> updateSpace(String id, String command, Json data) => space(id);

  @override
  Future<String> html(String id, int version) async {
    htmlLoads.add((id, version));
    return '<p>$id $version</p>';
  }

  Json room(String id) => (rooms['rooms'] as List).cast<Json>().firstWhere((r) => r['id'] == id);
}

/// A screen channel whose pages wait while [gate] is held.
class _Screens implements ScreensApi {
  Completer<void>? gate;
  var reads = 0;
  @override
  Future<Map<String, dynamic>> screen(String id, {String? cursor}) async {
    reads++;
    await gate?.future;
    return {
      'id': id,
      'root': 'root',
      'components': [
        {'id': 'root', 'component': 'Column', 'children': ['title']},
        {'id': 'title', 'component': 'Heading', 'text': '이번 달 지출'},
      ],
      'data': <String, dynamic>{},
    };
  }

  @override
  Future<void> screenAction(String id, String action, Map<String, dynamic> values) async {}
}

final _chat = find.byKey(const ValueKey('chat-skeleton'));
final _forum = find.byKey(const ValueKey('forum-skeleton'));
final _space = find.byKey(const ValueKey('space-skeleton'));

// Lets the opening transition start without waiting for the endless shimmer.
Future<void> _open(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('a room opened for the first time shows bubbles until its messages arrive, a cached room none', (tester) async {
    final hub = _Hub();
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    addTearDown(s.dispose);
    expect(_chat, findsNothing);

    final gate = hub.hold('english');
    s.chat.openRoom('english');
    await _open(tester);
    expect(_chat, findsOneWidget);
    expect(tester.widget<Skeleton>(_chat).shape, SkeletonShape.bubbles);
    expect(find.bySemanticsLabel('메시지 불러오는 중'), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
    expect(_chat, findsNothing);

    // The main room was read at start and kept in the cache.
    hub.hold('chat');
    s.chat.openRoom('chat');
    await tester.pump();
    expect(s.chat.messages, isNotEmpty);
    expect(_chat, findsNothing);
    await _open(tester);
    expect(_chat, findsNothing);
  });

  testWidgets('a forum shows post cards until its board arrives and not again on the way back', (tester) async {
    final hub = _Hub();
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    addTearDown(s.dispose);

    final gate = hub.hold('recipe');
    s.chat.openRoom('recipe');
    await _open(tester);
    expect(_forum, findsOneWidget);
    expect(tester.widget<Skeleton>(_forum).shape, SkeletonShape.posts);
    expect(find.byType(PostCards), findsNothing);
    // No plain list or empty note flashes in the meantime.
    expect(find.text('아직 글이 없어요'), findsNothing);
    expect(find.byKey(const PageStorageKey('forum-recipe')), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
    expect(_forum, findsNothing);
    expect(find.byType(PostCards), findsOneWidget);

    s.chat.openRoom('pasta');
    await tester.pumpAndSettle();
    final loads = hub.spaceLoads.length;
    hub.hold('recipe');
    s.chat.backToParent();
    await tester.pump();
    expect(_forum, findsNothing);
    await _open(tester);
    expect(_forum, findsNothing);
    expect(find.byType(PostCards), findsOneWidget);
    expect(hub.spaceLoads.length, loads);
  });

  testWidgets('a program space shows cards until its screen arrives', (tester) async {
    final hub = _Hub();
    final s = await pumpApp(tester, const Size(410, 920), hub: hub, theme: ThemeMode.dark);
    addTearDown(s.dispose);

    final gate = hub.hold('space-week');
    s.chat.openRoom('space-week');
    await _open(tester);
    expect(_space, findsOneWidget);
    expect(tester.widget<Skeleton>(_space).shape, SkeletonShape.cards);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
    expect(_space, findsNothing);
    expect(find.text('이번 주 메모'), findsOneWidget);
  });

  testWidgets('an HTML space waits behind cards, not post cards', (tester) async {
    final hub = _Hub();
    hub.docs.firstWhere((d) => d['id'] == 'recipe').addAll({'kind': 'html', 'htmlVersion': 1, 'data': <String, dynamic>{}});
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    addTearDown(s.dispose);

    hub.hold('recipe');
    s.chat.openRoom('recipe');
    await _open(tester);
    final html = find.byKey(const ValueKey('html-skeleton'));
    expect(html, findsOneWidget);
    expect(tester.widget<Skeleton>(html).shape, SkeletonShape.cards);
    expect(_forum, findsNothing);
  });

  testWidgets('a room read before opens on its last page while a newer one loads', (tester) async {
    final hub = _Hub();
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    addTearDown(s.dispose);
    final first = s.chat.messages.first;

    s.chat.openRoom('english');
    await tester.pumpAndSettle();
    // A reply came in while the owner was away, so the cached revision no longer matches.
    hub.room('chat')['version'] = 'example-6';
    final page = hub.rooms['pages']['chat'];
    page['messages'] = [
      {...(page['messages'] as List).first as Json, 'id': 'msg_newer', 'seq': first.seq + 1, 'text': '새로 온 답장'},
      ...page['messages'],
    ];
    await s.chat.syncChat(chatOnly: true);
    final gate = hub.hold('chat');
    s.chat.openRoom('chat');
    await tester.pump();
    expect(s.chat.loadingRoom, isFalse);
    expect(s.chat.messages.first.id, first.id);
    await _open(tester);
    expect(_chat, findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
    expect(_chat, findsNothing);
    expect(s.chat.messages.first.id, 'msg_newer');
  });

  testWidgets('a board seen before opens on its cards after another channel', (tester) async {
    final hub = _Hub();
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    addTearDown(s.dispose);

    for (final (id, skeleton) in [('recipe', _forum), ('space-week', _space)]) {
      s.chat.openRoom(id);
      await tester.pumpAndSettle();
      s.chat.openRoom('english');
      await tester.pumpAndSettle();
      final loads = hub.spaceLoads.length;
      final gate = hub.hold(id);
      s.chat.openRoom(id);
      await tester.pump();
      expect(skeleton, findsNothing, reason: id);
      await _open(tester);
      expect(skeleton, findsNothing, reason: id);
      expect(id == 'recipe' ? find.byType(PostCards) : find.text('이번 주 메모'), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(hub.spaceLoads.length, loads, reason: '$id is unchanged on the hub');
    }
  });

  testWidgets('a grid forum waits behind a grid, a list forum behind post cards', (tester) async {
    final hub = _Hub();
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    addTearDown(s.dispose);
    // Seen once on this device, then opened again in a new session.
    for (final id in ['recipe', 'videos']) {
      s.chat.openRoom(id);
      await tester.pumpAndSettle();
    }
    s.chat.openRoom('english');
    await tester.pumpAndSettle();
    s.boards.resetSpaces();
    await tester.runAsync(s.boards.syncSpaces);
    expect(s.boards.detail('recipe'), isNull);
    for (final (id, shape) in [('recipe', SkeletonShape.grid), ('videos', SkeletonShape.posts)]) {
      final gate = hub.hold(id);
      s.chat.openRoom(id);
      await _open(tester);
      expect(tester.widget<Skeleton>(_forum).shape, shape, reason: id);
      gate.complete();
      await tester.pumpAndSettle();
      expect(_forum, findsNothing);
    }
  });

  for (final (width, columns) in [(378.0, 2), (700.0, 4)]) {
    testWidgets('the grid places $columns columns in $width points as a grid board does', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: width, height: 600, child: const Skeleton(shape: SkeletonShape.grid, label: '글 불러오는 중')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.descendant(of: find.byType(Skeleton), matching: find.byType(RepaintBoundary)),
      );
      final colors = await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final pixels = (await image.toByteData())!;
          // Across the first row of cards, beside the pictures.
          Color at(double x) {
            final i = 4 * (150 * image.width + x.round());
            return Color.fromARGB(pixels.getUint8(i + 3), pixels.getUint8(i), pixels.getUint8(i + 1), pixels.getUint8(i + 2));
          }

          final cell = (width - 12 * (columns - 1)) / columns;
          return [for (var j = 0; j < columns; j++) (at(j * (cell + 12) + 4), j == columns - 1 ? null : at(j * (cell + 12) + cell + 6))];
        } finally {
          image.dispose();
        }
      });
      final p = buildTheme(Brightness.light).extension<Palette>()!;
      for (final (card, gap) in colors!) {
        expect(card, p.card);
        if (gap != null) expect(gap.a, 0);
      }
    });
  }

  group('an HTML space', () {
    final html = find.byKey(const ValueKey('html-skeleton'));
    final cover = find.byKey(const ValueKey('html-cover'));
    final retry = find.text('화면 다시 불러오기');
    late _Hub hub;
    late MethodChannel channel;
    late int creates;

    Future<void> emit(WidgetTester tester, String method, [Json? message]) async {
      final call = MethodCall(method, message == null ? null : jsonEncode(message));
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(call), (_) {});
      await tester.pump();
    }

    Future<void> drawn(WidgetTester tester, [int version = 1]) => emit(tester, 'request', {'op': 'drawn', 'version': version, 'id': 0});

    Future<AppState> start(WidgetTester tester) async {
      hub = _Hub();
      creates = 0;
      hub.docs.firstWhere((d) => d['id'] == 'recipe').addAll({'kind': 'html', 'htmlVersion': 1, 'data': <String, dynamic>{}});
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (call) async {
        if (call.method == 'create') {
          creates++;
          channel = MethodChannel('modori/html/${call.arguments['id']}');
          messenger.setMockMethodCallHandler(channel, (_) async => null);
          return 1;
        }
        if (call.method == 'resize') return {'width': call.arguments['width'], 'height': call.arguments['height']};
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform_views, null));
      final s = await pumpApp(tester, const Size(410, 920), hub: hub);
      addTearDown(s.dispose);
      s.chat.openRoom('recipe');
      await _open(tester);
      return s;
    }

    testWidgets('waits behind cards until its first drawing is on the screen', (tester) async {
      final android = defaultTargetPlatform == TargetPlatform.android;
      final page = android ? AndroidView : UiKitView;
      final s = await start(tester);
      // The board has come, the program has not drawn yet.
      expect(find.byType(page), findsOneWidget);
      expect(html, findsOneWidget);
      // The page has its source, which says nothing about what it shows.
      await emit(tester, 'ready');
      await tester.pump(const Duration(seconds: 3));
      expect(hub.htmlLoads, [('recipe', 1)]);
      expect(html, findsOneWidget);
      // Another version's drawing is not this one's.
      await drawn(tester, 7);
      expect(html, findsOneWidget);
      await drawn(tester);
      expect(cover, findsNothing);
      await tester.pumpAndSettle();

      s.chat.openRoom('english');
      await tester.pumpAndSettle();
      expect(find.byType(page), findsNothing);
      s.chat.openRoom('recipe');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      // A quick reopen: how it looked before, or the page colour where the app
      // has no picture of it. Not the cards.
      final look = find.descendant(of: cover, matching: find.byType(RawImage));
      expect(find.byType(page), findsOneWidget);
      expect(cover, findsOneWidget);
      expect(look, android ? findsOneWidget : findsNothing);
      expect(html, findsNothing);
      expect(_forum, findsNothing);
      await emit(tester, 'ready');
      expect(cover, findsOneWidget);
      // A slow one does not stay blank.
      await tester.pump(const Duration(milliseconds: 600));
      expect(look, android ? findsOneWidget : findsNothing);
      expect(html, android ? findsNothing : findsOneWidget);
      await drawn(tester);
      expect(cover, findsNothing);
      await tester.pumpAndSettle();
      // Its source came from memory.
      expect(hub.htmlLoads, [('recipe', 1)]);
    }, variant: const TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS}));

    testWidgets('left in another size opens behind cards, not a wrong picture', (tester) async {
      final s = await start(tester);
      await emit(tester, 'ready');
      await drawn(tester);
      await tester.pumpAndSettle();
      s.chat.openRoom('english');
      await tester.pumpAndSettle();
      setSize(tester, const Size(500, 920));
      await tester.pumpAndSettle();
      s.chat.openRoom('recipe');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.descendant(of: cover, matching: find.byType(RawImage)), findsNothing);
      expect(html, findsOneWidget);
    });

    testWidgets('that never draws offers to load it again', (tester) async {
      await start(tester);
      await emit(tester, 'ready');
      await tester.pump(const Duration(seconds: 11));
      expect(retry, findsOneWidget);
      expect(cover, findsNothing);

      await tester.tap(retry);
      await _open(tester);
      // The stuck page is given up for a new one.
      expect(creates, 2);
      expect(html, findsOneWidget);
      await emit(tester, 'ready');
      await drawn(tester);
      expect(cover, findsNothing);
      expect(retry, findsNothing);
      await tester.pump(const Duration(seconds: 11));
      expect(retry, findsNothing);
    });

    testWidgets('that draws after all takes the place of the retry button', (tester) async {
      await start(tester);
      await emit(tester, 'ready');
      await tester.pump(const Duration(seconds: 11));
      expect(retry, findsOneWidget);
      await drawn(tester);
      expect(retry, findsNothing);
      expect(cover, findsNothing);
    });

    testWidgets('whose page process ended is covered again until it has drawn', (tester) async {
      await start(tester);
      await emit(tester, 'ready');
      await drawn(tester);
      expect(cover, findsNothing);
      await emit(tester, 'ready');
      expect(cover, findsOneWidget);
      await drawn(tester);
      expect(cover, findsNothing);
    });
  });

  testWidgets('a screen channel shows cards until its first page, and opens on it again', (tester) async {
    final api = _Screens()..gate = Completer<void>();
    final screen = find.byKey(const ValueKey('screen-skeleton'));
    Widget app(ScreensApi? api) => ProviderScope(
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: api == null ? const SizedBox() : ChannelScreen(id: 'ledger', title: '가계부', server: '', api: api, revision: ValueNotifier(0), onMenu: () {}),
        ),
      ),
    );
    await tester.pumpWidget(app(api));
    await tester.pump();
    expect(screen, findsOneWidget);
    expect(tester.widget<Skeleton>(screen).shape, SkeletonShape.cards);
    expect(find.bySemanticsLabel('화면 불러오는 중'), findsOneWidget);
    api.gate!.complete();
    await tester.pumpAndSettle();
    expect(screen, findsNothing);
    expect(find.text('이번 달 지출'), findsOneWidget);

    await tester.pumpWidget(app(null));
    api.gate = Completer<void>();
    await tester.pumpWidget(app(api));
    // Read again in the background, shown at once.
    expect(api.reads, 2);
    expect(screen, findsNothing);
    expect(find.text('이번 달 지출'), findsOneWidget);
    api.gate!.complete();
    await tester.pumpAndSettle();
    expect(screen, findsNothing);
    expect(find.text('이번 달 지출'), findsOneWidget);

    // Another connection has read nothing yet.
    final other = _Screens()..gate = Completer<void>();
    await tester.pumpWidget(app(null));
    await tester.pumpWidget(app(other));
    expect(screen, findsOneWidget);
    other.gate!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('reduced motion holds the placeholder still inside the app', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final hub = _Hub();
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    addTearDown(s.dispose);

    final gate = hub.hold('english');
    s.chat.openRoom('english');
    // Settles although the messages have not come: nothing keeps moving.
    await tester.pumpAndSettle();
    expect(_chat, findsOneWidget);
    expect(tester.binding.transientCallbackCount, 0);
    gate.complete();
    await tester.pumpAndSettle();
    expect(_chat, findsNothing);
  });

  for (final shape in SkeletonShape.values) {
    for (final brightness in Brightness.values) {
      testWidgets('$shape shimmers in $brightness and stops for reduced motion', (tester) async {
        Widget skeleton(bool still) => MaterialApp(
          theme: buildTheme(brightness),
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: still),
            child: Skeleton(shape: shape, label: '불러오는 중', fromBottom: shape == SkeletonShape.bubbles),
          ),
        );
        await tester.pumpWidget(skeleton(false));
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.binding.transientCallbackCount, greaterThan(0));
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(skeleton(true));
        await tester.pumpAndSettle();
        expect(tester.binding.transientCallbackCount, 0);
        expect(find.bySemanticsLabel('불러오는 중'), findsOneWidget);
      });
    }
  }
}
