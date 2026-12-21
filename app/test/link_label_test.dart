import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/link_label.dart';
import 'package:modori/features/chat/presentation/rich_message.dart';

String html(String text) => md.markdownToHtml(text, extensionSet: md.ExtensionSet.gitHubFlavored, inlineSyntaxes: [ShortLinkSyntax()]);

void main() {
  group('linkLabel', () {
    test('keeps the site and the ends of a long path', () {
      expect(linkLabel('https://github.com/hongmono/modori/releases/tag/v0.2.17'), 'github.com/hongmono/…/v0.2.17');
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

  group('ShortLinkSyntax', () {
    test('a bare address links the whole address under its short label', () {
      expect(html('보세요 https://github.com/hongmono/modori/releases/tag/v0.2.17.'),
          '<p>보세요 <a href="https://github.com/hongmono/modori/releases/tag/v0.2.17">github.com/hongmono/…/v0.2.17</a>.</p>\n');
    });
    test('a labelled link and code stay as written', () {
      expect(html('[여기](https://a.com/x/y/z/w)'), '<p><a href="https://a.com/x/y/z/w">여기</a></p>\n');
      expect(html('`https://a.com/x/y/z/w`'), '<p><code>https://a.com/x/y/z/w</code></p>\n');
    });
    test('a closing parenthesis of the sentence is not part of the address', () {
      expect(html('(https://a.com/b)'), '<p>(<a href="https://a.com/b">a.com/b</a>)</p>\n');
      expect(html('https://en.wikipedia.org/wiki/Foo_(bar)'), contains('href="https://en.wikipedia.org/wiki/Foo_(bar)"'));
    });
    test('an address inside a word is not a link', () {
      expect(html('xhttps://a.com'), '<p>xhttps://a.com</p>\n');
    });
  });

  testWidgets('a tap on the short label opens the whole address', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: const Scaffold(body: MarkdownText('링크 https://github.com/hongmono/modori/releases/tag/v0.2.17 끝', style: TextStyle(fontSize: 17))),
    ));
    final rich = tester.widgetList<RichText>(find.byType(RichText)).map((r) => r.text).whereType<TextSpan>();
    TextSpan? link;
    for (final root in rich) {
      root.visitChildren((span) {
        if (span is TextSpan && span.recognizer is TapGestureRecognizer) link = span;
        return true;
      });
    }
    expect(link?.text, 'github.com/hongmono/…/v0.2.17');
  });
}
