import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:modori/core/ui/skeleton.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/spaces/domain/spaces.dart';
import 'package:modori/features/spaces/presentation/post_cards.dart';

import 'support/fake_hub.dart';

/// Answers at once, except for the rooms and spaces held in [gates].
class _Hub extends FixtureHub implements Conversations, RecentRooms, SpaceApi {
  final Json rooms = jsonDecode(File('test/fixtures/hub/conversations.json').readAsStringSync());
  final List<Json> docs = List<Json>.from(jsonDecode(File('test/fixtures/hub/spaces.json').readAsStringSync())['spaces']);
  final gates = <String, Completer<void>>{};
  final _pages = <(String, String), MessagePage>{};
  final spaceLoads = <String>[];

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
