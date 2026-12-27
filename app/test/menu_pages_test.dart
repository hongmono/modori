import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/navigation/presentation/reveal_drawer.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

/// Answers what the menus ask for only while [gate] is open.
class _Hub extends ChatHub implements KnowledgeApi, PlansApi, LibraryApi, OwnerManagement, ProfileApi {
  _Hub({this.knows = false, this.library = true});
  final bool knows, library;
  Completer<void> gate = Completer();
  String word = '처음';

  @override
  Future<List<Json>> schedules() async {
    await gate.future;
    return [for (var i = 0; i < 8; i++) {'title': '$word 작업 $i', 'kind': 'reminder', 'at': '2026-12-14T10:00:00Z', 'note': '테스트'}];
  }

  @override
  Future<List<Json>> memories(String query) async {
    await gate.future;
    return [for (var i = 0; i < 8; i++) {'file': 'notes/$i.md', 'title': '$word 기억 $i', 'snippet': '부산 바다'}];
  }

  @override
  Future<List<Json>> watchers() async {
    await gate.future;
    return [for (var i = 0; i < 8; i++) {'id': 'w$i', 'name': '$word 소식 $i', 'enabled': true}];
  }

  @override
  Future<Plans> plans() async {
    await gate.future;
    return Plans({
      'open': [for (var i = 0; i < 8; i++) {'id': 'c$i', 'title': '$word 할 일 $i', 'kind': 'todo', 'state': 'open', 'before': [], 'remind': []}],
      'past': [],
    });
  }

  @override
  Future<Knowledge> knowledge({String query = ''}) async {
    await gate.future;
    return Knowledge({
      'me': {
        'id': 'owner',
        'name': '김하늘',
        'relation': '',
        'facts': [{'id': 'f', 'field': 'likes', 'value': word, 'since': '2026-12-01', 'said': true}],
      },
      'people': [{'id': 'p', 'name': '$word 사람', 'relation': '동생', 'facts': []}],
      'waiting': [],
      'memories': [],
      'kinds': {'event': 3},
    });
  }

  @override
  Future<Assistant> assistant() async => Assistant.fromHub(
    'http://hub.test',
    {'assistantId': 'a', 'name': '모도리', 'address': '사용자님', 'tone': ''},
    [
      {'id': library ? 'library' : 'watchers', 'name': '기억', 'surfaces': []},
    ],
    today: 2,
    waiting: knows ? 0 : null,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// How far the darkest hundredth of the screen under the title is from its
/// ground, of 765. Near nothing on a blank screen.
Future<int> _contrast(WidgetTester tester) async {
  final view = tester.binding.renderViews.first;
  final image = (view.debugLayer! as OffsetLayer).toImageSync(Offset.zero & view.size, pixelRatio: .5);
  final bytes = (await tester.runAsync(() => image.toByteData(format: ui.ImageByteFormat.rawRgba)))!;
  final light = [
    for (var y = 45; y < image.height - 20; y++)
      for (var x = 4; x < image.width - 4; x++)
        for (final at in [(y * image.width + x) * 4]) bytes.getUint8(at) + bytes.getUint8(at + 1) + bytes.getUint8(at + 2),
  ]..sort();
  image.dispose();
  return light[light.length ~/ 2] - light[light.length ~/ 100];
}

Future<void> _tap(WidgetTester tester, String menu) async {
  tester.state<RevealDrawerState>(find.byType(RevealDrawer).first).open();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  final row = find.descendant(of: find.byType(Drawer), matching: find.text(menu));
  await tester.scrollUntilVisible(row, 80, scrollable: find.descendant(of: find.byType(Drawer), matching: find.byType(Scrollable)).first);
  await tester.tap(row);
}

/// The faintest picture of [length] after the tap, frame by frame.
Future<int> _faintest(WidgetTester tester, Duration length) async {
  var least = 765;
  const frame = Duration(milliseconds: 16);
  for (var at = Duration.zero; at < length; at += frame) {
    await tester.pump(at == Duration.zero ? null : frame);
    final now = await _contrast(tester);
    if (now < least) least = now;
  }
  return least;
}

void main() {
  const phone = Size(410, 920);
  for (final (menu, item, knows, library) in [
    ('자동으로 하는 일', '작업 0', false, true),
    ('자동으로 하는 일', '소식 0', false, false),
    ('기억 보기', '기억 0', false, true),
    ('약속과 할 일', '할 일 0', false, true),
    ('나에 대해 아는 것', '사람', true, true),
  ]) {
    testWidgets('$menu ($item) is never blank on the way in, and opens again on what it showed', (tester) async {
      final hub = _Hub(knows: knows, library: library);
      final AppState s = await pumpApp(tester, phone, hub: hub);
      addTearDown(s.dispose);
      await s.refreshChannels();
      await tester.pumpAndSettle();

      await _tap(tester, menu);
      // The hub takes its time.
      expect(await _faintest(tester, const Duration(milliseconds: 640)), greaterThan(20));
      hub.gate.complete();
      expect(await _faintest(tester, const Duration(milliseconds: 320)), greaterThan(20));
      expect(find.text('처음 $item'), findsOneWidget);

      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      hub
        ..gate = Completer()
        ..word = '새';
      await _tap(tester, menu);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text('처음 $item'), findsOneWidget);
      expect(await _faintest(tester, const Duration(milliseconds: 400)), greaterThan(20));
      hub.gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('처음 $item'), findsNothing);
      expect(find.text('새 $item'), findsOneWidget);
    });
  }

  testWidgets('the profile is never blank on the way in or out', (tester) async {
    final s = await pumpApp(tester, phone, hub: _Hub());
    addTearDown(s.dispose);
    s.chat.openRoom('english');
    await tester.pumpAndSettle();
    s.chat.openRoom('chat');
    await tester.pumpAndSettle();
    final home = await _contrast(tester);
    await tester.tap(find.byKey(const ValueKey('assistant-face')));
    expect(await _faintest(tester, const Duration(milliseconds: 400)), greaterThan(home ~/ 3));
    expect(find.text('비서 프로필'), findsOneWidget);
    await tester.binding.handlePopRoute();
    expect(await _faintest(tester, const Duration(milliseconds: 400)), greaterThan(home ~/ 3));
    expect(find.text('비서 프로필'), findsNothing);
  });
}
