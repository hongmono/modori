import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/presentation/diagram.dart';

import 'native_blocks_test.dart' show native;
import 'support/fake_hub.dart';

const flow = {
  'type': 'diagram',
  'title': '알림이 오는 길',
  'nodes': [
    {'id': 'mail', 'label': '메일'},
    {'id': 'chat', 'label': '메신저'},
    {'id': 'web', 'label': '새 글'},
    {'id': 'home', 'label': '집 컴퓨터', 'note': '모두 여기서 받음'},
    {'id': 'rules', 'label': '알림 규칙', 'note': '알릴 것만 고름'},
    {'id': 'me', 'label': '휴대폰'},
    {'id': 'drop', 'label': '기록만 남김'},
  ],
  'edges': [
    {'from': 'mail', 'to': 'home'},
    {'from': 'chat', 'to': 'home'},
    {'from': 'web', 'to': 'home'},
    {'from': 'home', 'to': 'rules'},
    {'from': 'rules', 'to': 'me', 'label': '중요함'},
    {'from': 'rules', 'to': 'drop', 'label': '나머지'},
    {'from': 'me', 'to': 'rules', 'label': '규칙 고치기'},
  ],
};

Rect box(WidgetTester t, String label) =>
    t.getRect(find.ancestor(of: find.text(label), matching: find.byType(DecoratedBox)).first);

void main() {
  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('a diagram on a phone ${theme.name}', (t) async {
      await pumpApp(t, const Size(410, 760), hub: native([flow]), theme: theme);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/diagram-${theme.name}.png'));
    });
  }

  for (final (width, scale) in [(360.0, 1.0), (360.0, 1.3), (1080.0, 1.0)]) {
    testWidgets('boxes follow the arrows and stay apart at $width, text $scale', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpApp(t, Size(width, 900), hub: native([flow]));
      expect(t.takeException(), isNull);
      final names = [for (final n in flow['nodes'] as List) n['label'] as String];
      final boxes = {for (final n in names) n: box(t, n)};
      for (final (a, b) in [('메일', '집 컴퓨터'), ('집 컴퓨터', '알림 규칙'), ('알림 규칙', '휴대폰'), ('알림 규칙', '기록만 남김')]) {
        expect(boxes[a]!.bottom, lessThan(boxes[b]!.top));
      }
      final words = [for (final w in ['중요함', '나머지', '규칙 고치기']) t.getRect(find.text(w))];
      final all = [...boxes.values, ...words];
      for (var i = 0; i < all.length; i++) {
        for (var k = i + 1; k < all.length; k++) {
          expect(all[i].overlaps(all[k]), isFalse, reason: '$i $k');
        }
      }
      final card = t.getRect(find.byType(Diagram));
      for (final r in all) {
        expect(r.left >= card.left && r.right <= card.right, isTrue);
      }
    });
  }

  testWidgets('circles, long words, many boxes and broken values are drawn without errors', (t) async {
    Map<String, Object?> diagram(List nodes, List edges) => {'type': 'diagram', 'nodes': nodes, 'edges': edges};
    final many = [for (var i = 0; i < 30; i++) {'id': '$i', 'label': '상자 $i'}];
    for (final block in [
      diagram([{'id': 'a', 'label': '가'}, {'id': 'b', 'label': '나'}], [{'from': 'a', 'to': 'b'}, {'from': 'b', 'to': 'a'}]),
      diagram([{'id': 'a', 'label': '띄어쓰기없는아주긴이름' * 5, 'note': 'w' * 120}], []),
      diagram(many, []),
      diagram(many, [for (var i = 1; i < 30; i++) {'from': '0', 'to': '$i', 'label': '말 $i'}]),
      diagram(many, [for (var i = 0; i < 60; i++) {'from': '${i % 30}', 'to': '${(i * 7 + 3) % 30}'}]),
      diagram([3, {'id': 'a'}, {'id': 'a', 'label': '또'}, {'label': '없음'}], ['x', {'from': 'a', 'to': 'a'}, {'from': 'a', 'to': 'z'}]),
      diagram([], []),
    ]) {
      await pumpApp(t, const Size(360, 820), hub: native([block]));
      expect(t.takeException(), isNull);
      expect(find.byType(Diagram), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a screen reader hears the words of the hub', (t) async {
    final handle = t.ensureSemantics();
    await pumpApp(t, const Size(360, 820), hub: native([{...flow, 'fallback': '메일 → 집 컴퓨터'}]));
    expect(find.bySemanticsLabel(RegExp('메일 → 집 컴퓨터')), findsWidgets);
    handle.dispose();
  });
}
