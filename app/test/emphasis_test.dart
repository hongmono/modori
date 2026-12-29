import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/presentation/rich_message.dart';

Future<String> shown(WidgetTester tester, String text, {bool streaming = false}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: MarkdownText(text, key: ValueKey(text), streaming: streaming, style: const TextStyle(fontSize: 16)),
      ),
    ),
  );
  return tester.allWidgets.whereType<RichText>().map((r) => r.text.toPlainText()).join();
}

void main() {
  // A Korean particle sits right behind the word, where CommonMark does not close the bold.
  testWidgets('bold closes between a mark and a Korean particle', (tester) async {
    for (final (mark, particle) in const [(')', '는'), (']', '가'), ('"', '을'), ("'", '를'), ('」', '의'), ('.', '에'), ('!', '도'), ('》', '로')]) {
      final text = await shown(tester, '앞 **굵은 말$mark**$particle 뒤');
      expect(text, contains('앞 굵은 말$mark$particle 뒤'));
    }
    expect(await shown(tester, '**하나(1)**은 **둘(2)**는'), contains('하나(1)은 둘(2)는'));
  });

  testWidgets('code keeps its stars', (tester) async {
    expect(await shown(tester, '코드 `**값(1)**은` 그대로'), contains('**값(1)**은'));
  });

  testWidgets('what is still being written shows no loose marks', (tester) async {
    const whole = '오늘은 **치과(3시)**가 있고 `modori status`로 봐요';
    for (var end = 1; end <= whole.length; end++) {
      final text = await shown(tester, whole.substring(0, end), streaming: true);
      expect(text, isNot(anyOf(contains('**'), contains('`'))), reason: whole.substring(0, end));
      expect(tester.takeException(), isNull);
    }
  });
}
