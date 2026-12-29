// Native Rive check. Pass RIG and PORTRAIT files produced by the local hub rig test.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/character/character_session.dart';
import 'package:modori/features/chat/presentation/character.dart';
import 'package:rive/rive.dart' as rive;

import '../test/conversations_test.dart' show ChatHub;
import '../test/support/fake_hub.dart';

const rigPath = String.fromEnvironment('RIG'),
    portraitPath = String.fromEnvironment('PORTRAIT'),
    out = String.fromEnvironment('OUT_DIR');
void main() {
  for (final (platform, size) in [
    (TargetPlatform.android, const Size(344, 796)),
    (TargetPlatform.android, const Size(880, 920)),
    (TargetPlatform.macOS, const Size(1200, 810)),
  ]) {
    testWidgets('runtime character replacement and every motion at $size', (t) async {
      final hub = ChatHub()..fillChat(8);
      final app = await pumpApp(t, size, hub: hub);
      final original = await t.runAsync(() async {
        await rive.RiveNative.init();
        return rive.File.asset('assets/character/character.riv', riveFactory: rive.Factory.flutter);
      });
      expect(original, isNotNull);
      CharacterRuntime.file.value = original;
      final rig = await t.runAsync(
        () => CharacterRig.decode('sample', File(rigPath).readAsBytesSync(), File(portraitPath).readAsBytesSync()),
      );
      expect(rig, isNotNull);
      for (final sample in [null, rig]) {
        app.character.replace(sample);
        for (final mood in CharacterMood.values) {
          app.character.signal(mood);
          await t.pump();
          for (int i = 0; i < 26; i++) {
            await t.pump(const Duration(milliseconds: 20));
          }
          final header = find.descendant(of: find.byType(CharacterHeader), matching: find.byType(rive.RiveWidget));
          final player = t.widget<rive.RiveWidget>(header);
          for (final instance in t.widgetList<CharacterPlayer>(find.byType(CharacterPlayer))) {
            expect(instance.file, same(sample?.file ?? original));
          }
          // ignore: deprecated_member_use
          final state = player.controller.stateMachine.number('state')!;
          expect(state.value, mood.track);
          state.dispose();
          expect(t.takeException(), isNull);
          if (out.isEmpty) continue;
          final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
          await t.runAsync(() async {
            final img = await layer.toImage(Offset.zero & size);
            final data = await img.toByteData(format: ui.ImageByteFormat.png);
            Directory(out).createSync(recursive: true);
            File('$out/${size.width.toInt()}-${sample?.id ?? "original"}-${mood.name}.png')
                .writeAsBytesSync(data!.buffer.asUint8List());
            img.dispose();
          });
        }
      }
      app.character.reset();
      CharacterRuntime.file.value = null;
      await t.pump();
      original!.dispose();
    }, variant: TargetPlatformVariant.only(platform));
  }
}
