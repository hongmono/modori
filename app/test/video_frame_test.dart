import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/presentation/files.dart';
import 'package:modori/core/ui/motion.dart';

void main() {
  const texture = ValueKey('texture');
  const controls = ValueKey('controls');
  const portrait = 1080 / 1708;
  for (final (size, ratio, reduced) in [
    (const Size(410, 920), portrait, false),
    (const Size(880, 900), portrait, false),
    (const Size(920, 410), portrait, false),
    (const Size(880, 900), 16 / 9, false),
    (const Size(410, 920), portrait, true),
  ]) {
    testWidgets('video fits its rounded viewport throughout resize at $size, ratio $ratio, reduced $reduced', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final ready = ValueNotifier(false);
      addTearDown(ready.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(size: size, disableAnimations: reduced),
            child: Dialog(
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                child: ValueListenableBuilder(
                  valueListenable: ready,
                  builder: (_, loaded, _) => loaded
                      ? VideoFrame(
                          aspectRatio: ratio,
                          video: const SizedBox.expand(key: texture),
                          controls: const SizedBox.expand(key: controls),
                        )
                      : const VideoFrame(),
                ),
              ),
            ),
          ),
        ),
      );
      final frame = find.byType(VideoFrame);
      final initial = tester.getSize(frame).height;
      ready.value = true;
      await tester.pump();
      final start = tester.getSize(frame).height;
      final mask = find.descendant(of: frame, matching: find.byType(ClipRRect));
      expect(tester.widget<ClipRRect>(mask).clipBehavior, Clip.antiAlias);
      expect(tester.widget<ClipRRect>(mask).borderRadius, BorderRadius.circular(16));
      void checkFit() {
        final rect = tester.getRect(find.byKey(texture));
        final viewport = tester.getRect(mask);
        expect(rect.size.aspectRatio, closeTo(ratio, .001));
        expect(viewport.inflate(.01).contains(rect.topLeft), isTrue);
        expect(viewport.inflate(.01).contains(rect.bottomRight), isTrue);
        expect(rect.center.dx, closeTo(viewport.center.dx, .01));
        expect(rect.bottom, lessThanOrEqualTo(tester.getTopLeft(find.byKey(controls)).dy + .01));
      }

      checkFit();
      await tester.pump(Motion.standard ~/ 2);
      checkFit();
      final middle = tester.getSize(frame).height;
      await tester.pumpAndSettle();
      checkFit();
      final end = tester.getSize(frame).height;
      expect(end, greaterThan(initial));
      if (reduced) {
        expect(start, end);
      } else {
        expect(start, initial);
        expect(middle, inExclusiveRange(initial, end));
      }
    });
  }
}
