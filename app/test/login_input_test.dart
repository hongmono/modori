import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/presentation/login_field.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

Future<ChatHub> openLogin(WidgetTester tester, TargetPlatform platform, List<Map<String, dynamic>> fields) async {
  final hub = ChatHub()..fillChat(1);
  final card = hub.contract['pages']['chat']['messages'].first;
  card['login'] = {'fields': fields};
  card['text'] = '로그인';
  await pumpApp(tester, platform == TargetPlatform.macOS ? const Size(1024, 720) : const Size(360, 800), hub: hub);
  await tester.tap(find.text('비공개 입력'));
  await tester.pumpAndSettle();
  return hub;
}

Finder get inputs => find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));

void compose(WidgetTester tester, String text) => tester.testTextInput.updateEditingValue(
  TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
    composing: TextRange(start: text.length - 1, end: text.length),
  ),
);

void main() {
  test('two-set mapping includes compound vowels, final clusters, jamo and mixed ASCII', () {
    expect(loginKeys('ㅂㅃ안녕') == 'qQdkssud', isTrue);
    expect(loginKeys('값왜갔ㄳㅢ') == 'rkqtdhorkTrtml', isTrue);
    expect(loginKeys('안녕') == 'dkssud', isTrue);
    expect(loginKeys('Aa9!@#-+_🧪') == 'Aa9!@#-+_🧪', isTrue);
  });

  testWidgets('Mac uses letter positions and preserves shortcuts, shift and selected ranges', (tester) async {
    final hub = await openLogin(tester, TargetPlatform.macOS, [
      {'name': 'pw', 'label': '비밀번호'},
    ]);
    await tester.enterText(inputs, 'abc');
    final c = tester.widget<TextField>(inputs).controller!;
    c.selection = const TextSelection(baseOffset: 2, extentOffset: 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyQ, character: 'ㅂ');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyQ, character: 'ㅃ');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(c.text == 'aqQc', isTrue);
    expect(c.selection.baseOffset, 3);
    await tester.tap(find.byTooltip('비밀번호 보기'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(inputs).obscureText, isFalse);
    expect(c.text == 'aqQc', isTrue);
    await tester.tap(find.byTooltip('비밀번호 숨기기'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(inputs).obscureText, isTrue);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(hub.actions.isEmpty, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  for (final platform in [TargetPlatform.android, TargetPlatform.macOS]) {
    testWidgets('paste and commit preserve case, symbols, cursor and non-credential fields on $platform', (tester) async {
      final hub = await openLogin(tester, platform, [
        {'name': 'id', 'label': '아이디'},
        {'name': 'code', 'label': '인증번호'},
        {'name': 'password', 'label': '긴 글', 'long': true},
        {'name': 'note', 'label': '메모'},
      ]);
      expect(find.byTooltip('비밀번호 보기'), findsNothing);
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => call.method == 'Clipboard.getData' ? {'text': 'ㅂㅃ안녕9!'} : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await tester.enterText(inputs.first, 'Ab');
      final c = tester.widget<TextField>(inputs.first).controller!;
      c.selection = const TextSelection.collapsed(offset: 1);
      final mod = platform == TargetPlatform.macOS ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(mod);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(mod);
      await tester.pumpAndSettle();
      expect(c.text == 'AqQdkssud9!b', isTrue);
      expect(c.selection.baseOffset, 11);
      await tester.showKeyboard(inputs.at(1));
      compose(tester, '안');
      await tester.pump();
      final code = tester.widget<TextField>(inputs.at(1)).controller!;
      expect(code.value.composing.isCollapsed, isFalse);
      tester.testTextInput.updateEditingValue(code.value.copyWith(composing: TextRange.empty));
      await tester.pump();
      expect(code.text == 'dks', isTrue);
      compose(tester, 'dks녕');
      await tester.pump();
      await tester.enterText(inputs.at(2), '안녕');
      expect(code.text == 'dkssud', isTrue);
      await tester.enterText(inputs.at(3), '안녕');
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      final values = hub.actions.single['values'];
      expect(values['id'] == 'AqQdkssud9!b' && values['code'] == 'dkssud', isTrue);
      expect(values['password'] == '안녕' && values['note'] == '안녕', isTrue);
    }, variant: TargetPlatformVariant.only(platform));

    testWidgets('login converts IME replacements and final pending composition once on $platform', (tester) async {
      final hub = await openLogin(tester, platform, [
        {'name': 'pw', 'label': '비밀번호'},
      ]);
      await tester.showKeyboard(inputs);
      for (final text in ['ㅇ', '아', '안', '안ㄴ', '안녀', '안녕']) {
        compose(tester, text);
        await tester.pump();
      }
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      expect(hub.actions.single['values']['pw'] == 'dkssud', isTrue, reason: 'IME to QWERTY mapping');
    }, variant: TargetPlatformVariant.only(platform));
  }
}
