import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/ui/quiet.dart';

import 'support/fake_hub.dart';

void main() {
  const mac = TargetPlatformVariant({TargetPlatform.macOS});
  Future<void> leaveAlone(WidgetTester t) => t.pump(Quiet.after * 1.5);

  testWidgets('a Mac window that is left alone becomes quiet until something happens', (t) async {
    await pumpApp(t, const Size(1280, 860));
    expect(Quiet.value.value, isFalse);
    await leaveAlone(t);
    expect(Quiet.value.value, isTrue);

    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(400, 400));
    await mouse.moveTo(const Offset(410, 400));
    expect(Quiet.value.value, isFalse);
    await leaveAlone(t);
    expect(Quiet.value.value, isTrue);

    await t.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
    expect(Quiet.value.value, isFalse);
    await mouse.removePointer();
  }, variant: mac);

  testWidgets('a phone never becomes quiet', (t) async {
    await pumpApp(t, const Size(390, 844));
    await leaveAlone(t);
    expect(Quiet.value.value, isFalse);
  }, variant: const TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS}));
}
