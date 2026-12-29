import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/link_label.dart';
import 'package:modori/features/chat/presentation/rich_message.dart';

/// The link of the text, and what is read there.
Future<(String?, String)> show(WidgetTester tester, String text) async {
  await tester.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.light),
    home: Scaffold(body: MarkdownText(text, key: ValueKey(text), style: const TextStyle(fontSize: 17))),
  ));
  String? url;
  final all = tester.allWidgets.whereType<RichText>().map((r) => r.text).toList();
  // visitChildren passes over a span that only wraps others, as a link does.
  void look(InlineSpan span) {
    if (span is LinkTextSpan) url = span.url;
    if (span is TextSpan) span.children?.forEach(look);
  }

  all.forEach(look);
  return (url, all.map((s) => s.toPlainText()).join());
}

void main() {
  group('linkLabel', () {
    test('keeps the site and the ends of a long path', () {
      expect(linkLabel('https://github.com/example/project/releases/tag/v1.2.3'), 'github.com/example/…/v1.2.3');
    });
    test('a short address loses only its scheme and www', () {
      expect(linkLabel('https://www.modori.net'), 'modori.net');
      expect(linkLabel('http://example.com/a/b'), 'example.com/a/b');
    });
    test('a query or fragment is folded into an ellipsis', () {
      expect(linkLabel('https://youtube.com/watch?v=abc123'), 'youtube.com/watch…');
      expect(linkLabel('https://docs.flutter.dev/ui#layout'), 'docs.flutter.dev/ui…');
    });
    test('a very long last part is cut', () {
      expect(linkLabel('https://example.com/files/a-very-long-file-name-that-goes-on-and-on.pdf'), 'example.com/files/a-very-long-file…');
    });
    test('percent-encoded Korean reads as Korean', () {
      expect(linkLabel('https://namu.wiki/w/%EB%AA%A8%EB%8F%84%EB%A6%AC'), 'namu.wiki/w/모도리');
    });
  });

  testWidgets('a bare address links the whole address under its short label', (tester) async {
    const long = 'https://github.com/example/project/releases/tag/v1.2.3';
    expect(await show(tester, '보세요 $long.'), (long, '보세요 github.com/example/…/v1.2.3.'));
    expect(await show(tester, '(https://a.com/b)'), ('https://a.com/b', '(a.com/b)'));
    expect((await show(tester, 'https://en.wikipedia.org/wiki/Foo_(bar)')).$1, 'https://en.wikipedia.org/wiki/Foo_(bar)');
  });

  testWidgets('a labelled link and code stay as written', (tester) async {
    expect(await show(tester, '[여기](https://a.com/x/y/z/w)'), ('https://a.com/x/y/z/w', '여기'));
    expect(await show(tester, '`https://a.com/x/y/z/w`'), (null, 'https://a.com/x/y/z/w'));
  });
}
