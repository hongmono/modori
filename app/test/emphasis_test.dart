import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/emphasis.dart';
import 'package:modori/features/chat/presentation/rich_message.dart';

String html(String text) => md.markdownToHtml(joinKoreanEmphasis(text), extensionSet: md.ExtensionSet.gitHubFlavored).trim();

void main() {
  group('joinKoreanEmphasis', () {
    test('closes bold before a particle after a bracket', () {
      // Plain CommonMark leaves the stars on screen.
      expect(md.markdownToHtml('**실시간 작업 캡슐(0.2.16)**은 좋아요'), contains('**'));
      final out = html('**실시간 작업 캡슐(0.2.16)**은 좋아요');
      expect(out, contains('<strong>실시간 작업 캡슐(0.2.16)\u200B</strong>은'));
      expect(out, isNot(contains('**')));
    });

    for (final (mark, particle) in const [(')', '는'), (')', '이'), (']', '가'), ('"', '을'), ("'", '를'), ('」', '의'), ('.', '에'), ('!', '도'), ('》', '로')]) {
      test('closes bold between $mark and $particle', () {
        final out = html('앞 **굵은 말$mark**$particle 뒤');
        expect(out, contains('<strong>'), reason: out);
        expect(out, isNot(contains('**')), reason: out);
      });
    }

    test('opens bold after a word and before a bracket', () {
      final out = html('이건**(중요)**한 일');
      expect(out, contains('<strong>'));
      expect(out, isNot(contains('**')));
    });

    test('leaves text that already works untouched', () {
      for (final text in const ['**굵게** 보통', '**굵게**는', '보통 **굵게(1)** 끝', '*기울임*', '***둘 다***', 'a ** b']) {
        expect(joinKoreanEmphasis(text), text);
      }
    });

    test('several runs on one line', () {
      final out = html('**하나(1)**은 **둘(2)**는');
      expect('<strong>'.allMatches(out), hasLength(2));
      expect(out, isNot(contains('**')));
    });

    test('never changes code', () {
      const fenced = '```dart\nfinal a = "**값(1)**은";\n```';
      expect(joinKoreanEmphasis(fenced), fenced);
      const tilde = '~~~\n**값(1)**은\n~~~';
      expect(joinKoreanEmphasis(tilde), tilde);
      const inline = '코드 `**값(1)**은` 그대로';
      expect(joinKoreanEmphasis(inline), inline);
      const indented = '설명\n\n    **값(1)**은\n    다음';
      expect(joinKoreanEmphasis(indented), indented);
      // Text after the fence is fixed again.
      expect(joinKoreanEmphasis('```\nx\n```\n**값(1)**은'), contains('\u200B'));
    });

    test('keeps escaped stars', () {
      const text = r'\**값(1)**은';
      expect(joinKoreanEmphasis(text), isNot(contains('\u200B**은')));
    });
  });

  testWidgets('chat shows the bold without its stars', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: const Scaffold(body: MarkdownText('**실시간 작업 캡슐(0.2.16)**은 끝났어요', style: TextStyle(fontSize: 16))),
      ),
    );
    final text = tester.widgetList<RichText>(find.byType(RichText)).map((r) => r.text.toPlainText()).join();
    expect(text, isNot(contains('**')));
    expect(text, contains('실시간 작업 캡슐(0.2.16)'));
  });
}
