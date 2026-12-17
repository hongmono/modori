import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/presentation/linked_text.dart';
import 'package:modori/features/chat/presentation/message.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

const _long = 'https://example.com/a/very/long/path/that/never/breaks/on/its/own/0123456789012345678901234567890123456789?q=1&r=2';
const _text = '**여기** 봐 줘 (https://example.com/wiki/A_(b)), 그리고 $_long.\n- 끝';

List<String> _links(String text) => [for (final range in webLinks(text)) range.textInside(text)];

Future<List<String>> _open(WidgetTester tester, Size size, {String text = _text}) async {
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  final opened = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    if (call.method == 'launch') opened.add(call.arguments['url']);
    return true;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  final hub = ChatHub()..fillChat(1);
  (hub.contract['pages']['chat']['messages'] as List).first.addAll({'author': 'owner', 'text': text});
  await pumpApp(tester, size, hub: hub);
  return opened;
}

Finder get _bubble => find.byType(LinkedText);
RenderParagraph _paragraph(WidgetTester tester) => tester.renderObject(find.descendant(of: _bubble, matching: find.byType(RichText)));

Offset _on(WidgetTester tester, String part) {
  final paragraph = _paragraph(tester);
  final start = _text.indexOf(part);
  final box = paragraph.getBoxesForSelection(TextSelection(baseOffset: start, extentOffset: start + part.length)).first;
  return paragraph.localToGlobal(box.toRect().center);
}

void main() {
  test('an address ends before sentence punctuation and keeps its own brackets', () {
    expect(_links('https://a.com. http://b.com/x, https://c.com/y).'), ['https://a.com', 'http://b.com/x', 'https://c.com/y']);
    expect(_links('(https://a.com/wiki/A_(b))'), ['https://a.com/wiki/A_(b)']);
    expect(_links('(https://a.com)를 [https://b.com/?a[]=1]'), ['https://a.com', 'https://b.com/?a[]=1']);
    expect(_links('https://a.com/v1.2,3?q=1#top'), ['https://a.com/v1.2,3?q=1#top']);
    expect(_links('https:// https://... ftp://a.com a.com'), isEmpty);
  });

  for (final (size, platform) in const [(Size(410, 920), TargetPlatform.android), (Size(1280, 800), TargetPlatform.macOS)]) {
    testWidgets('an address opens inside the owner bubble on ${platform.name}', (tester) async {
      final opened = await _open(tester, size);
      expect(find.descendant(of: find.byType(MessageTile), matching: find.byType(TextButton)), findsNothing);
      expect(_paragraph(tester).text.toPlainText(), _text);

      await tester.tapAt(_on(tester, '여기'));
      await tester.pump();
      expect(opened, isEmpty);
      await tester.tapAt(_on(tester, 'example.com/wiki'));
      await tester.pump();
      await tester.tapAt(_on(tester, _long));
      await tester.pump();
      expect(opened, ['https://example.com/wiki/A_(b)', _long]);
    }, variant: TargetPlatformVariant.only(platform));

    testWidgets('links keep the size and line breaks of plain text on ${platform.name}', (tester) async {
      await _open(tester, size);
      final linked = _paragraph(tester);
      final context = tester.element(_bubble);
      final plain = TextPainter(
        text: TextSpan(text: _text, style: DefaultTextStyle.of(context).style.merge(tester.widget<LinkedText>(_bubble).style)),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: linked.constraints.maxWidth);
      addTearDown(plain.dispose);
      expect(linked.size, plain.size);
      for (var i = 0; i < _text.length; i++) {
        final at = TextPosition(offset: i);
        expect(linked.getOffsetForCaret(at, Rect.zero), offsetMoreOrLessEquals(plain.getOffsetForCaret(at, Rect.zero), epsilon: .5));
      }
      final tile = tester.getRect(find.byType(MessageTile)), bubble = tester.getRect(_bubble);
      expect(bubble.left, greaterThanOrEqualTo(tile.left));
      expect(bubble.right, lessThanOrEqualTo(tile.right));
      expect(tester.widget<LinkedText>(_bubble).style.color, context.palette.userBubbleText);
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('a long press on an address opens the message menu only', (tester) async {
    final opened = await _open(tester, const Size(410, 920));
    await tester.longPressAt(_on(tester, _long));
    await tester.pumpAndSettle();
    expect(find.text('텍스트 선택'), findsOneWidget);
    expect(opened, isEmpty);
  });

  testWidgets('a secondary click on an address opens the Mac menu only', (tester) async {
    final opened = await _open(tester, const Size(1280, 800));
    await tester.tapAt(_on(tester, _long), kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(find.text('텍스트 선택'), findsOneWidget);
    expect(opened, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('an edited message opens its new address', (tester) async {
    final opened = await _open(tester, const Size(410, 920));
    Future<void> show(String text) => tester.pumpWidget(
      MaterialApp(home: Center(child: LinkedText(text, style: const TextStyle(fontSize: 17)))),
    );
    await show('https://old.example');
    await show('https://new.example');
    await tester.tap(_bubble);
    expect(opened, ['https://new.example']);
    await show('주소 없음');
    expect(find.text('주소 없음'), findsOneWidget);
  });
}
