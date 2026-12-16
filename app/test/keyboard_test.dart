import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:modori/features/chat/presentation/composer_files.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:modori/features/chat/presentation/chat.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

void main() {
  const keyboard = 320.0;
  void showKeyboard(WidgetTester tester, bool up) =>
      tester.view.viewInsets = up ? const FakeViewPadding(bottom: keyboard) : FakeViewPadding.zero;

  testWidgets('Android software Enter edits the draft and only the send button submits it', (tester) async {
    final hub = ChatHub()..fillChat(2);
    await pumpApp(tester, const Size(344, 796), hub: hub);
    final field = find.byKey(const ValueKey('draft'));
    await tester.enterText(field, '첫 줄');
    showKeyboard(tester, true);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.setClientArgs!['inputAction'], 'TextInputAction.newline');
    await tester.testTextInput.receiveAction(TextInputAction.newline);
    tester.testTextInput.enterText('첫 줄\n둘째 줄');
    await tester.pumpAndSettle();
    final input = tester.widget<TextField>(field);
    expect(input.focusNode!.hasPrimaryFocus, isTrue);
    expect(input.controller!.text, '첫 줄\n둘째 줄');
    expect(hub.actions, isEmpty);
    await tester.tap(find.byKey(const ValueKey('send')));
    await tester.pumpAndSettle();
    expect(hub.actions.single['text'], '첫 줄\n둘째 줄');
    expect(input.controller!.text, isEmpty);
    expect(input.focusNode!.hasPrimaryFocus, isTrue);
  });

  testWidgets('Android IME key events cannot submit the draft', (tester) async {
    final hub = ChatHub()..fillChat(2);
    await pumpApp(tester, const Size(344, 796), hub: hub);
    final field = find.byKey(const ValueKey('draft'));
    await tester.enterText(field, '안녕');
    await tester.pumpAndSettle();
    for (final type in ['keydown', 'keyup']) {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.keyEvent.name,
        const JSONMessageCodec().encodeMessage({
          'type': type,
          'keymap': 'android',
          'keyCode': 66,
          'scanCode': 28,
          'flags': 2,
          'deviceId': -1,
          'metaState': 0,
          'codePoint': 10,
        }),
        (_) {},
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, '안녕\n');
    expect(hub.actions, isEmpty);
  });

  testWidgets('physical keyboard keeps the editor and Korean composition as software IME disappears', (tester) async {
    final hub = ChatHub()..fillChat(2);
    await pumpApp(tester, const Size(880, 900), hub: hub);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(composerChannel, (call) async {
      if (call.method == 'hasPhysicalKeyboard') return true;
      return null;
    });
    final field = find.byKey(const ValueKey('draft'));
    await tester.enterText(field, '한');
    showKeyboard(tester, true);
    await tester.pumpAndSettle();
    final input = tester.widget<TextField>(field);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: '한글', selection: TextSelection.collapsed(offset: 2), composing: TextRange(start: 1, end: 2)),
    );
    showKeyboard(tester, false);
    await tester.pumpAndSettle();
    expect(input.focusNode!.hasPrimaryFocus, isTrue);
    expect(input.controller!.value.composing, const TextRange(start: 1, end: 2));
    expect(tester.getBottomLeft(find.byType(Composer)).dy, greaterThan(800));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(find.byKey(const ValueKey('send-flight')), findsOneWidget);
    await tester.pumpAndSettle();
    expect(hub.actions.single['text'], '한글');
    expect(input.focusNode!.hasPrimaryFocus, isTrue);
    expect(input.controller!.text, isEmpty);
    await tester.enterText(field, '두');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(input.controller!.text, '두\n');
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    expect(input.controller!.text, '두');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData' ? {'text': ' 번째'} : null,
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(input.controller!.text, '두 번째');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(input.focusNode!.hasFocus, isFalse);
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(input.focusNode!.hasFocus, isFalse);
  });

  testWidgets('a late IME commit and a held Enter cannot resend the hardware draft', (tester) async {
    final hub = ChatHub()..fillChat(2);
    await pumpApp(tester, const Size(880, 900), hub: hub);
    final field = find.byKey(const ValueKey('draft'));
    await tester.showKeyboard(field);
    final input = tester.widget<TextField>(field);
    const korean = TextEditingValue(text: '한글', selection: TextSelection.collapsed(offset: 2), composing: TextRange(start: 1, end: 2));
    tester.testTextInput.updateEditingValue(korean);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    tester.testTextInput.updateEditingValue(korean.copyWith(composing: TextRange.empty));
    await tester.pumpAndSettle();
    expect(input.controller!.text, isEmpty);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(hub.actions.single['text'], '한글');
    expect(input.focusNode!.hasPrimaryFocus, isTrue);
    tester.testTextInput.updateEditingValue(korean);
    await tester.pump();
    expect(input.controller!.text, '한글');
  });

  testWidgets('Android hardware Meta, Shift and Ctrl Enter insert line breaks', (tester) async {
    final hub = ChatHub()..fillChat(2);
    await pumpApp(tester, const Size(880, 900), hub: hub);
    final field = find.byKey(const ValueKey('draft'));
    await tester.enterText(field, '줄');
    final input = tester.widget<TextField>(field);
    for (final modifier in [LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.shiftRight, LogicalKeyboardKey.controlLeft]) {
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(modifier);
      await tester.pump();
    }
    expect(input.controller!.text, '줄\n\n\n');
    expect(hub.actions, isEmpty);
  });

  for (final size in [const Size(410, 920), const Size(880, 900)]) {
    testWidgets('portrait $size hides bottom tabs while typing and restores them on dismiss', (tester) async {
      await pumpApp(tester, size);
      addTearDown(tester.view.resetViewInsets);
      final bar = find.byKey(const ValueKey('tabbar'));
      final field = find.byKey(const ValueKey('draft'));
      expect(tester.getSize(find.ancestor(of: bar, matching: find.byType(ClipRect)).first).height, greaterThan(50));

      showKeyboard(tester, true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      final mid = tester.getSize(find.ancestor(of: bar, matching: find.byType(ClipRect)).first).height;
      expect(mid, inExclusiveRange(0, 74), reason: 'slides, not a jump');
      await tester.pumpAndSettle();
      expect(tester.getSize(find.ancestor(of: bar, matching: find.byType(ClipRect)).first).height, 0);
      expect(find.byTooltip('채팅'), findsNothing);
      expect(find.byKey(const ValueKey('rail')), findsNothing);
      final card = tester.getRect(find.byType(Composer));
      final send = tester.getRect(find.byKey(const ValueKey('send')));
      expect(size.height - keyboard - card.bottom, closeTo(8, 0.1));
      expect(send.center.dy, closeTo(tester.getCenter(field).dy, .5));
      expect(card.height, lessThanOrEqualTo(60));
      expect(send.bottom, inInclusiveRange(card.bottom - 10, card.bottom));

      showKeyboard(tester, false);
      await tester.pumpAndSettle();
      expect(tester.getSize(find.ancestor(of: bar, matching: find.byType(ClipRect)).first).height, greaterThan(50));
    });
  }

  testWidgets('unfolded landscape: the right rail stays put when the keyboard is up', (tester) async {
    await pumpApp(tester, const Size(900, 880));
    addTearDown(tester.view.resetViewInsets);
    showKeyboard(tester, true);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('rail')), findsOneWidget);
    expect(find.byKey(const ValueKey('tabbar')), findsNothing);
  });
  testWidgets('rotation and fold preserve the exact IME connection across stale and zero insets', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(composerChannel, (call) async => false);
    await pumpApp(tester, const Size(410, 920));
    final field = find.byKey(const ValueKey('draft'));
    await tester.enterText(field, '이어 쓰기');
    showKeyboard(tester, true);
    await tester.pumpAndSettle();
    final focus = tester.widget<TextField>(field).focusNode!;
    for (final (size, ime) in [
      (const Size(920, 410), 218.0),
      (const Size(880, 900), 360.0),
      (const Size(900, 880), 300.0),
      (const Size(410, 920), 320.0),
    ]) {
      tester.view.physicalSize = size;
      await tester.pump();
      expect(tester.widget<TextField>(field).focusNode, same(focus));
      expect(tester.getSize(find.byType(Composer)).height, lessThan(size.height));
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pump();
      tester.view.viewInsets = FakeViewPadding(bottom: ime);
      await tester.pumpAndSettle();
      expect(focus.hasFocus && tester.testTextInput.isVisible, isTrue);
      expect(tester.widget<TextField>(field).controller!.text, '이어 쓰기');
      expect(size.height - ime - tester.getBottomLeft(find.byType(Composer)).dy, inInclusiveRange(0, 10));
    }
    showKeyboard(tester, false);
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isFalse);
  });
}
