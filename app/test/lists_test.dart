import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/domain/lists.dart';
import 'package:modori/features/chat/presentation/bubble_flight.dart';
import 'package:modori/features/chat/presentation/linked_text.dart';

import 'conversations_test.dart' show ChatHub, MotionHub;
import 'support/fake_hub.dart';

List<String> _items(String text) => [
  for (final p in listParts(text))
    if (p.words > p.start) text.substring(p.start, p.end),
];

/// Presses Enter at `|`.
String _enter(String text) {
  final at = text.indexOf('|'), plain = text.replaceFirst('|', '');
  final item = continueList(plain, at);
  if (item == null) return '-';
  return '${plain.substring(0, item.from)}${item.insert}|${plain.substring(at)}';
}

void main() {
  test('only a mark at the start of a line makes an item', () {
    expect(_items('살 것\n- 우유\n  * 저지방\n1. 빵\n끝'), ['- 우유', '  * 저지방', '1. 빵']);
    expect(_items('-우유\n1.5배\n2026. 12. 31. 회의\n12. 31. 회의\n- \n a - b\n--- 줄\n*별* 셋\n**굵게** 씀\n2 * 3'), isEmpty);
    expect(_items('```\n- a\n```\n- b\n```\n- c'), ['- b']);
    const text = '\n앞\n\n- 하나\n- 둘\n뒤\n';
    expect(listParts(text).map((p) => text.substring(p.start, p.end)).join('\n'), text);
  });

  test('a line break begins the next item and an empty item ends the list', () {
    expect(_enter('- 우유|'), '- 우유\n- |');
    expect(_enter('  * 우유|'), '  * 우유\n  * |');
    expect(_enter('* 우유\n* |'), '* 우유\n|');
    expect(_enter('앞\n  9. 빵|\n뒤'), '앞\n  9. 빵\n  10. |\n뒤');
    expect(_enter('- 우|유'), '- 우\n- |유');
    expect(_enter('- 우유\n- |'), '- 우유\n|');
    expect(_enter('- 우유\n2. |\n뒤'), '- 우유\n|\n뒤');
    for (final text in ['우유|', '|- 우유', '-| 우유', '99. 끝|', '2026. 12. 31.|', '12. 31. 회의|', '```\n- a|', '|', '\n|', '|\n']) {
      expect(_enter(text), '-', reason: text);
    }
  });

  final draft = find.byKey(const ValueKey('draft'));
  TextEditingValue value(WidgetTester t) => t.widget<TextField>(draft).controller!.value;

  testWidgets('Shift and Enter go on with a list, and Enter sends what was written', (t) async {
    final hub = ChatHub()..fillChat(2);
    await pumpApp(t, const Size(900, 680), hub: hub);
    Future<void> line() async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pump();
    }

    await t.enterText(draft, '1. 한');
    // The last syllable is still being composed.
    t.testTextInput.updateEditingValue(
      const TextEditingValue(text: '1. 한글', selection: TextSelection.collapsed(offset: 5), composing: TextRange(start: 4, end: 5)),
    );
    await line();
    expect(value(t).text, '1. 한글\n2. ');
    expect(value(t).selection, const TextSelection.collapsed(offset: 9));
    await line();
    expect(value(t).text, '1. 한글\n');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(hub.actions.single['text'], '1. 한글');
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('the keyboard on the screen goes on with a list too', (t) async {
    await pumpApp(t, const Size(410, 920), hub: ChatHub()..fillChat(2));
    await t.enterText(draft, '- 우유');
    void type(String text) =>
        t.testTextInput.updateEditingValue(TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length)));
    type('- 우유\n');
    await t.pump();
    expect(value(t).text, '- 우유\n- ');
    type('- 우유\n- \n');
    await t.pump();
    expect(value(t).text, '- 우유\n');
    type('- 우유\n\n');
    await t.pump();
    expect(value(t).text, '- 우유\n\n');
    // Taken back, the mark does not return by itself.
    type('- 우유\n');
    await t.pump();
    expect(value(t).text, '- 우유\n');
  }, variant: const TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS}));

  final long = '긴 항목이라 다음 줄로 넘어가요 ' * 4;
  for (final text in ['살 것 <-> 목록\n- 우유\n- $long\n10. 빵\n끝', List.filled(16, '- 하나 <-> 둘').join('\n')]) {
    testWidgets('a list of ${text.length} flies into the bubble as it lands', (t) async {
      final hub = MotionHub()..fillChat(12);
      await pumpApp(t, const Size(880, 900), hub: hub);
      await t.enterText(draft, text);
      await t.pumpAndSettle();
      final before = t.getRect(draft);
      await t.tap(find.byKey(const ValueKey('send')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 1));
      final flight = t.widget<FlightLayer>(find.byType(FlightLayer)).flight;
      final flying = find.descendant(of: find.byType(FlightLayer), matching: find.byType(LinkedText));
      final landing = find.descendant(of: find.byKey(flight.target), matching: find.byType(LinkedText));
      expect(t.getSize(flying), t.getSize(landing));
      // The first words that were seen start where they were.
      final box = t.renderObject<RenderBox>(flying);
      final seen = box.localToGlobal(glyphRect(box, flight.label, flight.draft!.start, flight.draft!.end)!.topLeft);
      expect(seen.dy, inInclusiveRange(before.top - 4, before.top + 30));
      await t.pump(sendDuration - const Duration(milliseconds: 2));
      expect((t.getTopLeft(flying) - t.getTopLeft(landing)).distance, lessThan(.1));
      await t.pumpAndSettle();
      expect(landing, findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('further lines of an item begin under its words', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(width: 200, child: LinkedText('* $long\n끝', style: const TextStyle(fontSize: 15, height: 1.5))),
        ),
      ),
    );
    final mark = t.getRect(find.text('• ')), words = t.getRect(find.text(long)), end = t.getRect(find.text('끝'));
    expect(words.left, greaterThanOrEqualTo(mark.right));
    expect(words.top, mark.top);
    expect(words.height, greaterThan(mark.height * 2));
    expect(end.left, mark.left);
    expect(end.top, words.bottom);
  });
}
