import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/product.dart';
import 'package:modori/features/chat/domain/commands.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';
import 'support/mock_adapter.dart';

const model = '/model anthropic-subscription/claude-opus-5-5';
const sampleCommands = [
  ChatCommand('모델', model, 'Opus 5.5', '모도리 모델 바꾸기'),
  ChatCommand('생각 수준', '/thinking high', '생각 높음', '깊게 생각하기'),
  ChatCommand('세션', '/compact', '대화 압축', '요약'),
  ChatCommand('스킬', '/paint', '그리기', '수채화로 만들기', insert: '그리기 스킬 써서 '),
];

class CommandsHub extends ChatHub implements CommandApi {
  int reads = 0;
  Future<List<ChatCommand>>? pending;
  String level = 'low';

  /// Another engine than the terminal's, as the hub describes it.
  EngineStatus? status;
  List<ChatCommand>? list;
  @override
  Future<List<ChatCommand>> commands() async {
    reads++;
    return pending ?? Future.value(list ?? sampleCommands);
  }

  @override
  Future<EngineStatus> engine() async =>
      status ?? EngineStatus(provider: 'anthropic-subscription', model: 'claude-opus-5-5', thinking: level, actualModel: 'openai/gpt-6');
}

/// What the hub offers for Antigravity with Gemini Carbon (High).
const agyCommands = [
  ChatCommand('모델', '/model Gemini Neon', 'Gemini Neon', 'Antigravity 모델 바꾸기'),
  ChatCommand('모델', '/model Gemini Carbon', 'Gemini Carbon', '지금 쓰는 모델'),
  ChatCommand('모델', '/model Orchestrator (Neon)', 'Orchestrator (Neon)', 'Antigravity 모델 바꾸기'),
  ChatCommand('생각 수준', '/thinking low', '생각 수준: 낮음', '답하기 전에 얼마나 깊게 생각할지'),
  ChatCommand('생각 수준', '/thinking high', '생각 수준: 높음', '지금 생각 수준'),
  ChatCommand('스킬', '/paint', '그리기', '수채화로 만들기', insert: '그리기 스킬 써서 '),
];
const agyStatus = EngineStatus(provider: 'agy', model: 'Gemini Carbon', thinking: 'high');

void main() {
  test('product uses the configured Korean and English names', () {
    expect(productName(const Locale('ko', 'KR')), productNameKo);
    expect(productName(const Locale('en', 'US')), productNameEn);
  });

  for (final size in [const Size(320, 700), const Size(880, 900), const Size(900, 410)]) {
    testWidgets('model stays inside the input row with an open IME $size', (tester) async {
      final hub = CommandsHub()..fillChat(3);
      await pumpApp(tester, size, hub: hub);
      final chip = find.byKey(const ValueKey('engine-chip'));
      final send = find.byKey(const ValueKey('send'));
      final draft = find.byKey(const ValueKey('draft'));
      tester.view.viewInsets = FakeViewPadding(bottom: size.height * .4);
      await tester.showKeyboard(draft);
      await tester.pumpAndSettle();
      expect(tester.getCenter(chip).dy, closeTo(tester.getCenter(send).dy, 1));
      expect(tester.getBottomLeft(draft).dy, lessThanOrEqualTo(tester.getTopLeft(chip).dy));
      expect(tester.getBottomLeft(chip).dy, lessThan(size.height * .6));
      await tester.enterText(draft, '한 줄\n두 줄');
      await tester.pumpAndSettle();
      expect(tester.getCenter(chip).dy, closeTo(tester.getCenter(send).dy, 1));
      expect(tester.takeException(), isNull);
    });
  }
  final field = find.byKey(const ValueKey('draft'));
  final popup = find.byKey(const ValueKey('command-popup'));
  final chip = find.byKey(const ValueKey('engine-chip'));
  test('HTTP reads both endpoints, preserving the command and trailing space, skipping unknown actions', () async {
    final repo = HttpHubRepository(
      await mockHub((request) async {
        expect(request.method, 'GET');
        final obj = switch (request.url.path) {
          '/v1/commands' => {
            'commands': [
              {'group': '모델', 'command': model, 'label': 'Opus', 'description': '모델', 'action': 'terminal'},
              {'group': '스킬', 'command': '/art', 'label': 'art', 'description': '그림', 'action': 'compose', 'insert': '그림 '},
              {'group': '기타', 'command': '/bad', 'label': 'bad', 'description': '기타', 'action': 'unknown'},
            ],
          },
          '/v1/engine' => {
            'provider': 'any',
            'model': 'claude-opus-5-5',
            'actualModel': 'any/claude-opus-5-5',
            'thinking': 'low',
            'at': null,
          },
          _ => throw StateError('unexpected'),
        };
        return http.Response.bytes(utf8.encode(jsonEncode(obj)), 200);
      }),
    );
    addTearDown(repo.close);
    final list = await repo.commands();
    expect(list, hasLength(2));
    expect(list.first.command, model);
    expect(list.last.insert, '그림 ');
    final engine = await repo.engine();
    expect(engine.label, 'Opus 5.5 · 낮음');
    expect(engine.fallback, isNull);
  });

  for (final (size, platform) in [(const Size(392, 850), TargetPlatform.android), (const Size(1280, 820), TargetPlatform.macOS)]) {
    testWidgets('chip opens without showing the IME on $platform', (tester) async {
      final hub = CommandsHub()..fillChat(2);
      await pumpApp(tester, size, hub: hub);
      final input = tester.widget<TextField>(field);
      for (final text in ['', '작성 중']) {
        if (text.isNotEmpty) {
          await tester.enterText(field, text);
          input.focusNode!.unfocus();
          await tester.pumpAndSettle();
        }
        final before = tester.getRect(field);
        await tester.tap(chip);
        await tester.pumpAndSettle();
        expect(popup, findsOneWidget);
        expect(input.focusNode!.hasFocus, isFalse);
        expect(tester.testTextInput.isVisible, isFalse);
        expect(tester.getRect(field), before);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(popup, findsNothing);
        await tester.tap(chip);
        await tester.pumpAndSettle();
        await tester.tap(find.text('생각 높음'));
        await tester.pumpAndSettle();
        expect(input.controller!.text, text);
        expect(input.focusNode!.hasFocus, isFalse);
        expect(tester.testTextInput.isVisible, isFalse);
        expect(hub.actions.last['text'], '/thinking high');
      }
    }, variant: TargetPlatformVariant.only(platform));

    testWidgets('slash keyboard and touch on $platform', (tester) async {
      final hub = CommandsHub()..fillChat(2);
      final s = await pumpApp(tester, size, hub: hub);
      final input = tester.widget<TextField>(field);
      expect(find.text('Opus 5.5 · 낮음'), findsOneWidget);
      expect(find.byKey(const ValueKey('engine-fallback')), findsOneWidget);
      expect(tester.getCenter(chip).dy, closeTo(tester.getCenter(find.byKey(const ValueKey('send'))).dy, 1));
      expect(tester.getTopRight(chip).dx, lessThan(tester.getTopLeft(field).dx));
      expect(hub.reads, 0);
      await tester.enterText(field, '일반 /');
      await tester.pumpAndSettle();
      expect(popup, findsOneWidget);
      expect(find.text('생각 수준'), findsNothing);
      await tester.enterText(field, '/');
      await tester.pumpAndSettle();
      expect(find.text('생각 수준'), findsOneWidget);
      expect(tester.getBottomLeft(popup).dy, lessThan(tester.getTopLeft(chip).dy));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(popup, findsNothing);
      expect(input.focusNode!.hasPrimaryFocus, isTrue);
      await tester.enterText(field, '/PAI');
      await tester.pumpAndSettle();
      expect(find.text('그리기'), findsOneWidget);
      await tester.enterText(field, '/수채화');
      await tester.pumpAndSettle();
      expect(hub.reads, 2);
      await tester.tap(find.text('그리기'));
      await tester.pumpAndSettle();
      expect(s.chat.draft, '/paint ');
      expect(input.controller!.selection.extentOffset, s.chat.draft.length);
      expect(input.focusNode!.hasPrimaryFocus, isTrue);
      expect(hub.actions, isEmpty);
      await tester.enterText(field, '/압축');
      await tester.pumpAndSettle();
      expect(find.text('대화 압축'), findsOneWidget);
      await tester.enterText(field, '/');
      await tester.pumpAndSettle();
      // The skill chosen a moment ago is above them.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(hub.actions.single, {'room': 'chat', 'command': 'send', 'text': model});
      expect(input.controller!.text, isEmpty);
      expect(popup, findsNothing);
      await tester.enterText(field, '작성 중');
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(find.text('세션'), findsNothing);
      await tester.tap(find.text('생각 높음'));
      await tester.pumpAndSettle();
      expect(hub.actions.last['text'], '/thinking high');
      expect(s.chat.draft, '작성 중');
      hub.level = 'high';
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.textContaining('Opus 5.5 · 높음'), findsOneWidget);
      s.chat.openRoom('walk');
      await tester.pumpAndSettle();
      expect(chip, findsNothing);
      await tester.enterText(field, '/');
      await tester.pumpAndSettle();
      expect(popup, findsNothing);
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('stale result after Escape stays closed, keyboard selection scrolls in landscape', (tester) async {
    final request = Completer<List<ChatCommand>>();
    final hub = CommandsHub()
      ..fillChat(2)
      ..pending = request.future;
    await pumpApp(tester, const Size(850, 395), hub: hub, theme: ThemeMode.dark);
    await tester.enterText(field, '/');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    request.complete(sampleCommands);
    await tester.pumpAndSettle();
    expect(popup, findsNothing);
    hub.pending = Future.value(List.generate(79, (i) => ChatCommand('스킬', '/skill$i', '항목 $i', '설명', insert: '도구 $i ')));
    tester.view.viewInsets = const FakeViewPadding(bottom: 190);
    await tester.enterText(field, '/s');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(find.text('항목 78').hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, '/skill78 ');
    expect(hub.actions, isEmpty);
  });

  testWidgets('a field in a message closes the models, and the models take the keys from it', (tester) async {
    final hub = CommandsHub();
    final forms = jsonDecode(File('test/fixtures/hub/inputs.json').readAsStringSync());
    hub.contract['pages']['chat']['messages'] = [forms['form']];
    await pumpApp(tester, const Size(1280, 1400), hub: hub);
    final other = find.byWidgetPredicate((w) => w is TextField && w.enabled != false && w.key != const ValueKey('draft')).first;
    FocusNode? focused() => FocusManager.instance.primaryFocus;
    bool inOther() => focused()?.context?.findAncestorWidgetOfExactType<TextField>() == tester.widget(other);
    await tester.tap(chip, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(popup, findsOneWidget);
    await tester.tap(other, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(popup, findsNothing);
    expect(inOther(), isTrue);
    await tester.tap(chip, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(popup, findsOneWidget);
    expect(inOther(), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(popup, findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('the chip reads the engine again when it opens, and offers its models', (tester) async {
    final hub = CommandsHub()..fillChat(2);
    await pumpApp(tester, const Size(392, 850), hub: hub);
    expect(find.text('Opus 5.5 · 낮음'), findsOneWidget);
    // The owner switched to Antigravity in Settings.
    hub
      ..status = agyStatus
      ..list = agyCommands;
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.text('Gemini Carbon · 높음'), findsOneWidget);
    expect(find.byKey(const ValueKey('engine-fallback')), findsNothing);
    for (final label in ['Gemini Neon', 'Orchestrator (Neon)', '생각 수준: 낮음']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('그리기'), findsNothing);
    await tester.tap(find.text('Orchestrator (Neon)'));
    await tester.pumpAndSettle();
    expect(hub.actions.last['text'], '/model Orchestrator (Neon)');
    // A model without levels shows only its name.
    hub.status = const EngineStatus(provider: 'agy', model: 'Orchestrator (Neon)');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Orchestrator (Neon)'), findsOneWidget);
  });
}
