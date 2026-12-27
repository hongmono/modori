import 'dart:io';

import 'package:file_picker/file_picker.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/presentation/composer_files.dart';
import 'package:modori/features/chat/presentation/keyboard_swipe.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

void main() {
  final draft = find.byKey(const ValueKey('draft'));
  const keyboard = FakeViewPadding(bottom: 320);

  ScrollPosition fieldScroll(WidgetTester tester) =>
      tester.state<ScrollableState>(find.descendant(of: draft, matching: find.byType(Scrollable)).first).position;

  FocusNode focus(WidgetTester tester) => tester.widget<TextField>(draft).focusNode!;

  bool caretVisible(WidgetTester tester) {
    final editable = tester.state<EditableTextState>(find.descendant(of: draft, matching: find.byType(EditableText))).renderEditable;
    final caret = editable.getLocalRectForCaret(editable.selection!.extent);
    // The rect is relative to the visible part of the field.
    // Two pixels of slack covers the caret's own offset and pixel snapping.
    return caret.top >= -2 && caret.bottom <= editable.size.height + 2;
  }

  void type(WidgetTester tester, String text) => tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    ),
  );

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(composerChannel, (call) async {
      return call.method == 'paste' ? <Object>[] : null;
    });
  });

  group('caret', () {
    testWidgets('stays visible while the composer grows for each new line', (tester) async {
      await pumpApp(tester, const Size(344, 796), hub: ChatHub()..fillChat(2));
      await tester.showKeyboard(draft);
      tester.view.viewInsets = keyboard;
      await tester.pumpAndSettle();
      var text = '';
      for (var i = 0; i < 14; i++) {
        text += '${i == 0 ? '' : '\n'}줄 $i';
        type(tester, text);
        // Check every frame of the height animation, not only the end.
        for (var frame = 0; frame < 16; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(caretVisible(tester), isTrue, reason: 'line $i frame $frame');
        }
      }
      expect(fieldScroll(tester).pixels, greaterThan(0));
    });

    testWidgets('follows a long paste and an automatic wrap', (tester) async {
      await pumpApp(tester, const Size(344, 796), hub: ChatHub()..fillChat(2));
      await tester.showKeyboard(draft);
      tester.view.viewInsets = keyboard;
      await tester.pumpAndSettle();
      final text = List.filled(30, '한글은 가로로 넘치면 자동으로 다음 줄로 내려가요').join(' ');
      type(tester, text);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(caretVisible(tester), isTrue);
      type(tester, '$text 끝');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(caretVisible(tester), isTrue);
      await tester.pumpAndSettle();
      expect(caretVisible(tester), isTrue);
    });

    testWidgets('leaves a manual scroll alone', (tester) async {
      await pumpApp(tester, const Size(344, 796), hub: ChatHub()..fillChat(2));
      await tester.showKeyboard(draft);
      tester.view.viewInsets = keyboard;
      await tester.pumpAndSettle();
      type(tester, List.generate(20, (i) => '줄 $i').join('\n'));
      await tester.pumpAndSettle();
      expect(fieldScroll(tester).pixels, greaterThan(0));
      fieldScroll(tester).jumpTo(0);
      for (var frame = 0; frame < 30; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(fieldScroll(tester).pixels, 0);
    });
  });

  group('swipe down', () {
    Future<void> open(WidgetTester tester, {String text = '안녕'}) async {
      await pumpApp(tester, const Size(344, 796), hub: ChatHub()..fillChat(12));
      await tester.showKeyboard(draft);
      type(tester, text);
      tester.view.viewInsets = keyboard;
      await tester.pumpAndSettle();
      expect(focus(tester).hasPrimaryFocus, isTrue);
    }

    testWidgets('on the message list closes the keyboard', (tester) async {
      await open(tester);
      await tester.dragFrom(const Offset(172, 160), const Offset(0, 40));
      await tester.pumpAndSettle();
      expect(focus(tester).hasPrimaryFocus, isTrue, reason: 'a short drag only scrolls');
      await tester.dragFrom(const Offset(172, 160), const Offset(-50, 70));
      await tester.pumpAndSettle();
      expect(focus(tester).hasPrimaryFocus, isTrue, reason: 'a slanted drag is not a swipe down');
      await tester.dragFrom(const Offset(172, 160), const Offset(0, -120));
      await tester.pumpAndSettle();
      expect(focus(tester).hasPrimaryFocus, isTrue, reason: 'a swipe up keeps the keyboard');
      await tester.dragFrom(const Offset(172, 160), const Offset(0, 120));
      await tester.pumpAndSettle();
      expect(focus(tester).hasFocus, isFalse);
    });

    testWidgets('on the composer closes the keyboard', (tester) async {
      await open(tester);
      await tester.dragFrom(tester.getCenter(draft), const Offset(0, 90));
      await tester.pumpAndSettle();
      expect(focus(tester).hasFocus, isFalse);
    });

    testWidgets('on a scrolled draft scrolls it instead', (tester) async {
      await open(tester, text: List.generate(20, (i) => '줄 $i').join('\n'));
      final before = fieldScroll(tester).pixels;
      expect(before, greaterThan(0));
      await tester.dragFrom(tester.getCenter(draft), const Offset(0, 90));
      await tester.pumpAndSettle();
      expect(focus(tester).hasPrimaryFocus, isTrue);
      expect(fieldScroll(tester).pixels, lessThan(before));
    });

    testWidgets('a slow drag keeps the keyboard for text selection', (tester) async {
      await open(tester);
      await tester.timedDragFrom(tester.getCenter(draft), const Offset(0, 90), const Duration(milliseconds: 900));
      await tester.pumpAndSettle();
      expect(focus(tester).hasPrimaryFocus, isTrue);
    });

    testWidgets('does nothing without the keyboard', (tester) async {
      setSize(tester, const Size(344, 796));
      final node = FocusNode();
      addTearDown(node.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KeyboardSwipeDismiss(
              child: ListView(
                children: [
                  TextField(focusNode: node),
                  const SizedBox(height: 2000),
                ],
              ),
            ),
          ),
        ),
      );
      node.requestFocus();
      await tester.pump();
      // A physical keyboard keeps the editor focused without an inset.
      await tester.dragFrom(const Offset(172, 300), const Offset(0, 120));
      await tester.pumpAndSettle();
      expect(node.hasPrimaryFocus, isTrue);
      tester.view.viewInsets = keyboard;
      await tester.pump();
      await tester.dragFrom(const Offset(172, 300), const Offset(0, 120));
      await tester.pumpAndSettle();
      expect(node.hasFocus, isFalse);
    });
  });

  group('long paste', () {
    test('only a single long insertion qualifies', () {
      final long = 'ㄱ' * (longPasteLimit + 1);
      TextEditingValue v(String text) => TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      expect(longInsertion(v(''), v('ㄱ' * longPasteLimit)), isNull);
      expect(longInsertion(v('앞 뒤'), v('앞 $long뒤')), long);
      expect(longInsertion(v(long), v('$long한')), isNull, reason: 'typing after a long draft');
      expect(longInsertion(v('$long한'), v(long)), isNull, reason: 'deleting');
      expect(longInsertion(v('a${LinkedDraft.marker}b'), v('a$long${LinkedDraft.marker}b')), long);
      expect(longInsertion(v('x😀'), v('x😀😀$long')), '😀$long');
    });

    Future<String> read(WidgetTester tester, PlatformFile file) async => (await tester.runAsync(() => File(file.path!).readAsString()))!;

    // Writing the file is real IO, outside the fake clock.
    Future<void> settleIo(WidgetTester tester, [bool Function()? done]) async {
      for (var i = 0; i < (done == null ? 5 : 200) && !(done?.call() ?? false); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    testWidgets('from the keyboard becomes a text file and never touches the draft', (tester) async {
      final s = await pumpApp(tester, const Size(344, 796), hub: ChatHub()..fillChat(2));
      await tester.showKeyboard(draft);
      type(tester, '요약해 줘 ');
      await tester.pump();
      final long = List.filled(400, '아주 긴 글이에요.').join('\n');
      expect(long.length, greaterThan(longPasteLimit));
      type(tester, '요약해 줘 $long');
      await settleIo(tester, () => s.chat.attachments.isNotEmpty);
      expect(s.chat.draft, '요약해 줘 ');
      expect(s.chat.attachments.single.name, '붙여넣은 글.txt');
      expect(await read(tester, s.chat.attachments.single), long);
      expect(find.text('긴 글이라 파일로 붙였어요.'), findsOneWidget);
      // The stored name says what it is. The chat shows it like any other file.
      expect(find.descendant(of: draft, matching: find.text('file1.txt')), findsOneWidget);

      final text = tester.widget<TextField>(draft).controller!.text;
      type(tester, '$text$long');
      await settleIo(tester, () => s.chat.attachments.length > 1);
      expect(s.chat.attachments.map((f) => f.name), ['붙여넣은 글.txt', '붙여넣은 글 2.txt']);
    });

    testWidgets('from the paste menu becomes a text file', (tester) async {
      final long = 'x' * (longPasteLimit + 10);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        return call.method == 'Clipboard.getData' ? {'text': long} : null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final s = await pumpApp(tester, const Size(344, 796), hub: ChatHub()..fillChat(2));
      await tester.longPress(draft);
      await tester.pumpAndSettle();
      await tester.tap(find.text('붙여넣기'));
      await settleIo(tester, () => s.chat.attachments.isNotEmpty);
      expect(s.chat.draft, isEmpty);
      expect(s.chat.attachments.single.name, '붙여넣은 글.txt');
      expect(await read(tester, s.chat.attachments.single), long);
      expect(find.text('긴 글이라 파일로 붙였어요.'), findsOneWidget);
    });

    testWidgets('from the paste menu keeps the keyboard, a tap outside closes it', (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        return call.method == 'Clipboard.getData' ? {'text': '안녕'} : null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final s = await pumpApp(tester, const Size(344, 796), hub: ChatHub()..fillChat(2));
      await tester.showKeyboard(draft);
      await tester.longPress(draft);
      await tester.pumpAndSettle();
      await tester.tap(find.text('붙여넣기'));
      await settleIo(tester, () => s.chat.draft.isNotEmpty);
      expect(s.chat.draft, '안녕');
      expect(focus(tester).hasPrimaryFocus, isTrue);
      await tester.tapAt(const Offset(172, 300));
      await tester.pumpAndSettle();
      expect(focus(tester).hasFocus, isFalse);
    });

    testWidgets('typing past the limit stays text', (tester) async {
      final start = '가' * (longPasteLimit + 200);
      final s = await pumpApp(tester, const Size(344, 796), hub: ChatHub()..fillChat(2), draft: start);
      await tester.showKeyboard(draft);
      type(tester, '$start나');
      await settleIo(tester);
      expect(s.chat.draft, '$start나');
      expect(s.chat.attachments, isEmpty);
    });

    testWidgets('a short paste stays text', (tester) async {
      final s = await pumpApp(tester, const Size(344, 796), hub: ChatHub()..fillChat(2));
      await tester.showKeyboard(draft);
      type(tester, 'y' * longPasteLimit);
      await settleIo(tester);
      expect(s.chat.draft.length, longPasteLimit);
      expect(s.chat.attachments, isEmpty);
    });
  });
}
