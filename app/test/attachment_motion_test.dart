import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/presentation/attachment_motion.dart';
import 'package:modori/core/ui/motion.dart';

void main() {
  for (final fullscreen in [false, true]) {
    testWidgets('the same preview travels to and from its tapped source, fullscreen=$fullscreen', (tester) async {
      const preview = ValueKey('preview');
      const tile = ValueKey('thumbnail');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(30),
              child: Builder(
                builder: (context) => GestureDetector(
                  onTap: () => showAttachment(context, const SizedBox(key: preview, width: 480, height: 360), fullscreen: fullscreen),
                  child: const ColoredBox(key: tile, color: Colors.blue, child: SizedBox(width: 100, height: 75)),
                ),
              ),
            ),
          ),
        ),
      );
      final start = tester.getCenter(find.byKey(tile));
      await tester.tap(find.byKey(tile));
      await tester.pump();
      await tester.pump(Motion.page ~/ 2);
      final item = find.byKey(preview);
      final render = tester.renderObject(item);
      final middle = tester.getCenter(item);
      await tester.pumpAndSettle();
      final end = tester.getCenter(item);
      expect((middle - Offset.lerp(start, end, Motion.move.transform(.5))!).distance, lessThan(1));
      expect((middle - end).distance, greaterThan(40));
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(Motion.page ~/ 2);
      expect(tester.renderObject(item), same(render));
      expect((tester.getCenter(item) - middle).distance, lessThan(1));
      await tester.pumpAndSettle();
      expect(item, findsNothing);
      expect(tester.getCenter(find.byKey(tile)), start);
    });
  }
}
