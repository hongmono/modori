import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/composer_files.dart';
import 'package:modori/features/tasks/presentation/reply_field.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

class _Hub extends ChatHub {
  Object? error;
  Completer<void>? gate;
  @override
  Future<void> action(String room, String command, Json data, {List<PlatformFile> files = const []}) async {
    await gate?.future;
    if (error case final error?) throw error;
    await super.action(room, command, data, files: files);
  }
}

const phone = Size(410, 860), desk = Size(1080, 760);
final add = find.byKey(const ValueKey('task-add')), addSend = find.byKey(const ValueKey('task-add-send'));
final reply = find.byKey(const ValueKey('task-reply')), replySend = find.byKey(const ValueKey('task-reply-send'));
const mac = TargetPlatformVariant({TargetPlatform.macOS}), both = TargetPlatformVariant({TargetPlatform.android, TargetPlatform.macOS});
Size get screen => defaultTargetPlatform == TargetPlatform.macOS ? desk : phone;
String written(WidgetTester t, Finder field) => t.widget<TextField>(field).controller!.text;

void main() {
  Future<(AppState, _Hub, Task)> open(WidgetTester t, {bool detail = false, Size? size}) async {
    final hub = _Hub()..fillChat(3);
    final s = await pumpApp(t, size ?? screen, hub: hub);
    s.selectTab(AppTab.tasks);
    await t.pumpAndSettle();
    final task = s.workState.tasks!.first;
    if (detail) {
      s.work.selectTask(task.id);
      await t.pumpAndSettle();
    }
    return (s, hub, task);
  }

  testWidgets('a new task is asked for in the main chat, whose draft stays', (t) async {
    final (s, hub, _) = await open(t);
    s.chat.setDraft('쓰던 글');
    expect(find.text('작업 추가…'), findsOneWidget);
    await t.tap(addSend);
    await t.pumpAndSettle();
    expect(hub.actions, isEmpty, reason: 'nothing is written yet');
    await t.enterText(add, ' 우유 사기 ');
    await t.pump();
    await t.tap(addSend);
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(hub.actions, [
      {'room': 'chat', 'command': 'send', 'text': '[작업 추가] 새 작업으로 추가해 주세요.\n\n우유 사기'},
    ]);
    expect(written(t, add), '');
    expect(s.chat.draft, '쓰던 글');
    expect(find.textContaining('보냈어요'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
  }, variant: both);

  testWidgets('an answer names its task', (t) async {
    final (_, hub, task) = await open(t, detail: true);
    await t.enterText(reply, '두 번째로 해 주세요');
    await t.pump();
    await t.tap(replySend);
    await t.pumpAndSettle();
    expect(hub.actions.single, {
      'room': 'chat',
      'command': 'send',
      'text': '[작업에 답하기] ${task.title}\n작업 id: ${task.id}\n\n두 번째로 해 주세요',
    });
    expect(written(t, reply), '');
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
  }, variant: both);

  testWidgets('the paste menu keeps the keyboard, a tap outside closes it', (t) async {
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      return switch (call.method) {
        'Clipboard.hasStrings' => {'value': true},
        'Clipboard.getData' => {'text': '우유'},
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await open(t);
    final focus = t.widget<TextField>(add).focusNode!;
    await t.showKeyboard(add);
    await t.longPress(add);
    await t.pumpAndSettle();
    await t.tap(find.textContaining(RegExp('붙여넣기|Paste')));
    await t.pumpAndSettle();
    expect(written(t, add), '우유');
    expect(focus.hasPrimaryFocus, isTrue);
    await t.tapAt(const Offset(205, 300));
    await t.pumpAndSettle();
    expect(focus.hasFocus, isFalse);
  });

  testWidgets('two presses send once', (t) async {
    final (_, hub, _) = await open(t);
    hub.gate = Completer();
    await t.enterText(add, '한 번만');
    await t.pump();
    await t.tap(addSend);
    await t.tap(addSend);
    await t.pump(const Duration(milliseconds: 200));
    await t.tap(addSend);
    await t.pump();
    expect(find.descendant(of: addSend, matching: find.byType(CircularProgressIndicator)), findsOneWidget);
    expect(t.widget<TextField>(add).readOnly, isTrue);
    hub.gate!.complete();
    await t.pumpAndSettle();
    expect(hub.actions, hasLength(1));
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
  }, variant: both);

  testWidgets('a failure keeps the text, also after leaving the page, and can be tried again', (t) async {
    final (s, hub, task) = await open(t, detail: true);
    hub
      ..gate = Completer()
      ..error = const HubUnreachable('메시지를 보낼 수 없어요 (500).');
    await t.enterText(reply, '사라지면 안 되는 글');
    await t.pump();
    await t.tap(replySend);
    await t.pump();
    s.work.closeDetail();
    await t.pumpAndSettle();
    hub.gate!.complete();
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('보내지 못했어요. 쓴 글은 그대로 있어요.'), findsOneWidget);
    expect(written(t, add), '', reason: 'the other field has its own text');
    await t.pump(const Duration(seconds: 5));
    s.work.selectTask(task.id);
    await t.pumpAndSettle();
    expect(written(t, reply), '사라지면 안 되는 글');
    hub.error = null;
    await t.tap(replySend);
    await t.pumpAndSettle();
    expect(hub.actions, hasLength(1));
    expect(written(t, reply), '');
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
  }, variant: both);

  testWidgets('a message kept for later is not sent twice', (t) async {
    final (_, hub, _) = await open(t);
    hub.error = const HubUnreachable('전송 대기 중입니다. 다시 연결되면 자동으로 보냅니다.');
    await t.enterText(add, '나중에');
    await t.pump();
    await t.tap(addSend);
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(written(t, add), '');
    expect(find.textContaining('전송 대기 중'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
  }, variant: both);

  testWidgets('Enter sends on the Mac and Shift+Enter breaks the line', (t) async {
    final (_, hub, _) = await open(t);
    await t.enterText(add, '첫 줄');
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.pump();
    expect(written(t, add), '첫 줄\n');
    expect(hub.actions, isEmpty);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(hub.actions, hasLength(1));
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
  }, variant: mac);

  testWidgets('the microphone writes into the field and is not shown where it cannot', (t) async {
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(composerChannel, (call) async => call.method == 'dictate' ? '말한 글' : null);
    addTearDown(() => messenger.setMockMethodCallHandler(composerChannel, null));
    await open(t);
    final mic = find.descendant(of: find.byType(ReplyField), matching: find.byIcon(Symbols.mic));
    expect(find.descendant(of: find.byType(ReplyField), matching: find.byIcon(Symbols.add)), findsNothing);
    if (defaultTargetPlatform != TargetPlatform.android) return expect(mic, findsNothing);
    await t.tap(mic);
    await t.pumpAndSettle();
    expect(written(t, add), '말한 글');
  }, variant: TargetPlatformVariant.all());

  for (final (size, keyboard) in const [(phone, 330.0), (Size(860, 400), 210.0), (Size(370, 420), 0.0)]) {
    testWidgets('long text fits at $size over a keyboard of $keyboard', (t) async {
      final (s, _, task) = await open(t, size: size);
      t.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await t.enterText(add, List.filled(9, '여러 줄로 쓴 글').join('\n'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(t.getRect(addSend).bottom, lessThanOrEqualTo(size.height - keyboard));
      s.work.selectTask(task.id);
      await t.pumpAndSettle();
      await t.enterText(reply, List.filled(9, '여러 줄로 쓴 글').join('\n'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(t.getRect(replySend).bottom, lessThanOrEqualTo(size.height - keyboard));
    }, variant: both);
  }
}
