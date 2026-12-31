import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/arrows.dart';
import 'package:modori/features/chat/presentation/linked_text.dart';
import 'package:modori/features/chat/presentation/rich_message.dart';

void main() {
  test('an arrow to both sides is one sign, and code stays as written', () {
    expect(withArrows('앱 <-> 허브 <-> 폰, 앞 -> 뒤'), '앱 ↔ 허브 ↔ 폰, 앞 -> 뒤');
    expect(withArrows('`a <-> b` <-> c'), '`a <-> b` ↔ c');
    expect(withArrows('```\na <-> b\n```\nc <-> d'), '```\na <-> b\n```\nc ↔ d');
    expect(withArrows('```\na <-> b'), '```\na <-> b');
  });
  testWidgets('both sides of the conversation show it', (tester) async {
    const text = '앱 <-> 허브 https://example.com/a';
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: const Material(
          child: Column(
            children: [
              LinkedText(text, style: TextStyle(fontSize: 15, color: Colors.black)),
              MarkdownText('앱 <-> 폰', style: TextStyle(fontSize: 15, color: Colors.black)),
            ],
          ),
        ),
      ),
    );
    expect(find.textContaining('앱 ↔ 허브 https://example.com/a', findRichText: true), findsOneWidget);
    expect(find.textContaining('앱 ↔ 폰', findRichText: true), findsOneWidget);
  });
}
