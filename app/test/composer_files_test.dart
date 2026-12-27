import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/presentation/bubble_flight.dart';
import 'package:modori/features/chat/presentation/composer_files.dart';
import 'package:modori/features/chat/presentation/chat.dart';

import 'conversations_test.dart' show ChatHub, messageTile;
import 'support/fake_hub.dart';

void main() {
  final draft = find.byKey(const ValueKey('draft'));
  final send = find.byKey(const ValueKey('send'));
  final calls = <MethodCall>[];
  final photo = File('assets/images/assistant-avatar.png').absolute.path;
  var paste = <Map<String, String>>[];
  setUp(() {
    calls.clear();
    paste = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(composerChannel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'paste' => paste,
        'insert' => [
          {'name': '홈.png', 'path': photo},
        ],
        'dictate' => '음성',
        _ => null,
      };
    });
  });

  testWidgets('long press paste opens document links and keeps private paths out of messages', (tester) async {
    final hub = ChatHub()..fillChat(4);
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    paste = [
      {'name': '제안서.pdf', 'path': '/cache/composer/private.pdf'},
    ];
    await tester.longPress(draft);
    await tester.pumpAndSettle();
    expect(calls.single.method, 'editorFocus'); // No clipboard read until the user chooses Paste.
    await tester.tap(find.text('붙여넣기'));
    await tester.pumpAndSettle();
    expect(s.chat.attachments.single.name, '제안서.pdf');
    expect(s.chat.draft, isEmpty);
    expect(find.byType(InputChip), findsOneWidget);
    // The chat shows kind and number. The stored name stays for opening.
    final link = find.descendant(of: draft, matching: find.text('file1.pdf'));
    expect(link, findsOneWidget);
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(calls.where((call) => call.method == 'open'), hasLength(1));
    await tester.enterText(draft, '같이 볼까요?');
    await tester.pumpAndSettle();
    expect(link, findsOneWidget);
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(hub.actions.last['text'], '같이 볼까요?');
    expect(s.chat.attachments, isEmpty);
    expect(link, findsNothing);
  });

  testWidgets('keyboard inserts an image, preview opens and deletion removes its linked name', (tester) async {
    final s = await pumpApp(tester, const Size(880, 900), hub: ChatHub()..fillChat(3));
    await tester.enterText(draft, '사진');
    final field = tester.widget<TextField>(draft);
    final input = field.contentInsertionConfiguration!;
    expect(input.allowedMimeTypes, contains('image/png'));
    await tester.runAsync(() async {
      for (final size in [640, 3072]) {
        await precacheImage(
          ResizeImage(FileImage(File(photo)), width: size, height: size, policy: ResizeImagePolicy.fit),
          tester.element(draft),
        );
      }
    });
    input.onContentInserted(KeyboardInsertedContent(mimeType: 'image/png', uri: 'content://ime/1', data: Uint8List.fromList([1, 2])));
    await tester.pump();
    expect(calls.last.arguments['bytes'], [1, 2]);
    expect(calls.last.arguments['remaining'], 10);
    expect(field.controller!.text, '사진\uFFFC');
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.byType(DraftPhoto)).dy, lessThan(tester.getTopLeft(draft).dy));
    await tester.tap(find.descendant(of: draft, matching: find.text('image1.png')));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: draft, matching: find.text('image1.png')));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsNothing);
    expect(s.chat.attachments, hasLength(1));
    await tester.tap(find.byTooltip('image1.png 빼기'));
    await tester.pumpAndSettle();
    expect(s.chat.attachments, isEmpty);
    expect(field.controller!.text, '사진');
    expect(find.text('image1.png'), findsNothing);
  });

  for (final size in const [Size(475, 709), Size(342, 466), Size(880, 900)]) {
    testWidgets('Android drops at the last caret without sending or crossing rooms at $size', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      int? target;
      var claims = 0;
      messenger.setMockMethodCallHandler(dropChannel, (call) async {
        if (call.method == 'target') {
          target = call.arguments;
          return null;
        }
        expect(call.method, 'take');
        expect(call.arguments['remaining'], 10);
        claims++;
        return [
          {'name': '캡처.png', 'path': photo},
          {'name': '노트.pdf', 'path': '/cache/note.pdf'},
        ];
      });
      final hub = ChatHub()..fillChat(4);
      final s = await pumpApp(tester, size, hub: hub);
      final id = target;
      expect(id, isNotNull);
      await tester.enterText(draft, '앞뒤');
      final c = tester.widget<TextField>(draft).controller!;
      c.selection = const TextSelection.collapsed(offset: 1);
      await messenger.handlePlatformMessage(dropChannel.name, dropChannel.codec.encodeMethodCall(MethodCall('start', id)), (_) {});
      c.selection = const TextSelection.collapsed(offset: -1);
      Future<void> drop() async {
        await messenger.handlePlatformMessage(dropChannel.name, dropChannel.codec.encodeMethodCall(MethodCall('drop', id)), (_) {});
        await tester.pumpAndSettle();
      }

      await drop();
      expect(c.text, '앞\uFFFC\uFFFC뒤');
      expect(c.selection.extentOffset, 3);
      expect(s.chat.attachments.map((f) => f.name), ['캡처.png', '노트.pdf']);
      expect(find.byType(DraftPhoto), findsOneWidget);
      expect(find.byType(InputChip), findsOneWidget);
      expect(s.chat.draft, '앞뒤');
      expect(hub.actions, isEmpty);
      s.chat.openRoom('english');
      await tester.pumpAndSettle();
      expect(target, isNot(id));
      await drop();
      expect(s.chat.attachments, isEmpty);
      expect(claims, 1);
      s.chat.openRoom('alerts');
      await tester.pumpAndSettle();
      expect(target, isNull);
    });
  }

  testWidgets('file paste follows the caret, keeps adjacent links ordered, and sends only plain text', (tester) async {
    final hub = ChatHub()..fillChat(4);
    final s = await pumpApp(tester, const Size(410, 920), hub: hub);
    await tester.enterText(draft, '가나다');
    final c = tester.widget<TextField>(draft).controller!;
    Future<void> insert(int at, String name) async {
      c.selection = TextSelection.collapsed(offset: at);
      paste = [
        {'name': name, 'path': '/cache/$name'},
      ];
      Actions.invoke(tester.element(find.byType(EditableText)), const PasteTextIntent(SelectionChangedCause.keyboard));
      await tester.pumpAndSettle();
      expect(c.selection.extentOffset, at + 1);
    }

    await insert(2, '둘.pdf');
    expect(c.text, '가나\uFFFC다');
    await insert(1, '하나.pdf');
    expect(c.text, '가\uFFFC나\uFFFC다');
    expect(s.chat.attachments.map((f) => f.name), ['하나.pdf', '둘.pdf']);
    s.chat.removeAttachment(0);
    await tester.pumpAndSettle();
    expect(c.text, '가나\uFFFC다');
    s.chat.openRoom('english');
    await tester.pumpAndSettle();
    s.chat.openRoom('chat');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(draft).controller!.text, '가나\uFFFC다');
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(hub.actions.last['text'], '가나다');
  });

  testWidgets('plain paste replaces selection, and microphone inserts at caret', (tester) async {
    final s = await pumpApp(tester, const Size(410, 920), hub: ChatHub()..fillChat(2));
    await tester.enterText(draft, '가나다');
    tester.widget<TextField>(draft).controller!.selection = const TextSelection(baseOffset: 1, extentOffset: 2);
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => call.method == 'Clipboard.getData' ? {'text': '하'} : null);
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    Actions.invoke(tester.element(find.byType(EditableText)), const PasteTextIntent(SelectionChangedCause.keyboard));
    await tester.pumpAndSettle();
    expect(s.chat.draft, '가하다');
    await tester.tap(find.byTooltip('음성 입력'));
    await tester.pumpAndSettle();
    expect(s.chat.draft, '가하음성다');
    expect(s.chat.attachments, isEmpty);
  });

  testWidgets('quote, file, composing Korean and keyboard fit together on the landscape cover', (tester) async {
    final s = await pumpApp(tester, const Size(920, 410), hub: ChatHub()..fillChat(4), theme: ThemeMode.dark);
    s.chat.replyTo(s.chat.messages.first);
    await tester.pumpAndSettle();
    await tester.tap(draft);
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    await tester.pumpAndSettle();
    paste = [
      {'name': '긴 문서 이름입니다 아주아주아주아주 긴 문서.pdf', 'path': '/cache/document.pdf'},
    ];
    Actions.invoke(tester.element(find.byType(EditableText)), const PasteTextIntent(SelectionChangedCause.keyboard));
    await tester.pumpAndSettle();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: '한글 입력', selection: TextSelection.collapsed(offset: 5), composing: TextRange(start: 4, end: 5)),
    );
    await tester.pumpAndSettle();
    final value = tester.widget<TextField>(draft).controller!.value;
    expect(value.composing.textInside(value.text), '력');
    expect(s.chat.draft, '한글 입력');
    expect(tester.getBottomLeft(send).dy, lessThan(170));
    expect(tester.getTopLeft(find.byTooltip('답장 취소')).dy, greaterThanOrEqualTo(0));
    expect(tester.getTopLeft(find.byType(InputChip)).dy, greaterThanOrEqualTo(tester.getTopLeft(find.byType(Composer)).dy));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/chat-attachments-landscape.png'));
  });

  for (final (size, ime) in [
    (const Size(410, 920), 320.0),
    (const Size(880, 900), 384.0),
    (const Size(900, 880), 360.0),
    (const Size(920, 410), 240.0),
  ]) {
    testWidgets('button row stays anchored and long drafts scroll internally in $size', (tester) async {
      await pumpApp(tester, size, hub: ChatHub()..fillChat(12));
      final plus = find.byTooltip('파일 첨부');
      await tester.tap(plus);
      await tester.pumpAndSettle();
      for (final name in ['갤러리에서 불러오기', '파일에서 불러오기', '사진 찍기']) {
        expect(find.text(name), findsOneWidget);
      }
      Navigator.pop(tester.element(find.text('사진 찍기')));
      await tester.pumpAndSettle();
      await tester.enterText(draft, '하나');
      tester.view.viewInsets = FakeViewPadding(bottom: ime);
      await tester.pumpAndSettle();
      final card = find.byType(Composer);
      final origin = tester.getRect(card);
      final last = tester.getBottomLeft(messageTile('m12')).dy;
      final buttons = [plus, find.byTooltip('음성 입력'), send];
      final centers = buttons.map(tester.getCenter).toList();
      expect(origin.bottom, closeTo(size.height - ime, 10));
      await tester.enterText(draft, '하나\n둘\n셋');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 65));
      final mid = tester.getRect(card);
      await tester.pumpAndSettle();
      final grown = tester.getRect(card);
      expect(mid.height, inExclusiveRange(origin.height, grown.height));
      expect(mid.bottom, origin.bottom);
      expect(grown.bottom, origin.bottom);
      expect(grown.top, lessThan(origin.top));
      expect(last - tester.getBottomLeft(messageTile('m12')).dy, closeTo(origin.top - grown.top, 0.1));
      await tester.enterText(draft, '아주 긴 글\n' * 20);
      await tester.pumpAndSettle();
      final max = tester.getRect(card);
      await tester.enterText(draft, '아주 긴 글\n' * 40);
      await tester.pumpAndSettle();
      expect(tester.getRect(card), max);
      for (final (index, button) in buttons.indexed) {
        expect(tester.getCenter(button).dy, centers[index].dy);
        expect((tester.getCenter(button).dx - centers[index].dx).abs(), lessThanOrEqualTo(3));
      }
      final scroll = tester.state<ScrollableState>(find.descendant(of: draft, matching: find.byType(Scrollable)));
      expect(scroll.position.maxScrollExtent, greaterThan(0));
      await tester.enterText(draft, '길게 쓰면 자동으로 줄바꿈 ' * 6);
      await tester.pumpAndSettle();
      expect(tester.getSize(card).height, greaterThan(origin.height));
      await tester.enterText(draft, '짧게');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 55));
      expect(tester.getSize(card).height, greaterThan(origin.height));
      await tester.pumpAndSettle();
      expect(tester.getRect(card), origin);
      expect(tester.widget<TextField>(draft).focusNode!.hasFocus, isTrue);
    });
  }
}
