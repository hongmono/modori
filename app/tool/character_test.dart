// Native integration check. Run dart run rive_native:setup --platform macos first,
// then flutter test tool/character_test.dart --dart-define=OUT_DIR=/tmp/character.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/presentation/character.dart';
import 'package:modori/features/chat/presentation/progress.dart';
import 'package:rive/rive.dart' as rive;

import '../test/conversations_test.dart' show ChatHub;
import '../test/support/fake_hub.dart';

const output = String.fromEnvironment('OUT_DIR');

void main() {
  rive.File? file;
  for (final (platform, size) in [
    (TargetPlatform.android, const Size(344, 796)),
    (TargetPlatform.android, const Size(880, 920)),
    (TargetPlatform.macOS, const Size(1200, 810)),
  ]) {
    testWidgets('native character $size', (t) async {
      final hub = ChatHub()..fillChat(50);
      final room = hub.contract['rooms'].firstWhere((r) => r['id'] == 'chat');
      final app = await pumpApp(t, size, hub: hub, theme: size.width == 880 ? ThemeMode.dark : ThemeMode.light);
      if (file == null) {
        await t.runAsync(CharacterRuntime.load);
        file = CharacterRuntime.file.value!;
      }
      CharacterRuntime.file.value = file;
      addTearDown(() => CharacterRuntime.file.value = null);
      final allPlayers = find.byType(rive.RiveWidget);
      final players = find.descendant(
        of: find.byWidgetPredicate((w) => w is CharacterHeader || w is ProgressCapsule),
        matching: allPlayers,
      );
      Future<void> check(CharacterMood mood) async {
        for (int i = 0; i < 24; i++) {
          await t.pump(const Duration(milliseconds: 16));
        }
        expect(allPlayers, findsOneWidget);
        for (final widget in t.widgetList<rive.RiveWidget>(players)) {
          // ignore: deprecated_member_use
          final input = widget.controller.stateMachine.number('state')!;
          expect(input.value, mood.index.toDouble());
          input.dispose();
        }
        if (output.isEmpty) return;
        final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
        await t.runAsync(() async {
          final img = await layer.toImage(Offset.zero & size);
          final data = await img.toByteData(format: ui.ImageByteFormat.png);
          Directory(output).createSync(recursive: true);
          File('$output/${size.width.toInt()}-${mood.name}.png').writeAsBytesSync(data!.buffer.asUint8List());
          img.dispose();
        });
      }

      await check(CharacterMood.idle);
      room.addAll({'typing': true, 'status': '내용을 정리하고 있어요'});
      app.chat.directory = await hub.directory();
      await check(CharacterMood.thinking);
      final controller = t.widget<ListView>(find.byKey(const PageStorageKey('chat'))).controller!;
      controller.jumpTo(450);
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));
      expect(players, findsOneWidget);
      controller.jumpTo(0);
      await t.pump();
      room['typing'] = false;
      app.chat.directory = await hub.directory();
      app.chat.messages = [app.chat.messages.first.copyWith(seq: 51, id: 'reply', text: '확인했어요.'), ...app.chat.messages];
      await check(CharacterMood.answering);
      await t.pump(const Duration(minutes: 6));
      await check(CharacterMood.sleeping);
      CharacterRuntime.powerSaving.value = true;
      await t.pump();
      expect(allPlayers, findsNothing);
      app.settings.setCharacterMotion(true);
      await t.pump();
      expect(players, findsOneWidget);
      CharacterRuntime.powerSaving.value = false;
      t.binding.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.binding.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await t.pump();
      expect(allPlayers, findsNothing);
      t.binding.platformDispatcher.clearAccessibilityFeaturesTestValue();
      app.settings.setCharacterMotion(false);
      await t.pump();
      expect(allPlayers, findsNothing);
    }, variant: TargetPlatformVariant.only(platform));
  }
  tearDownAll(() => file?.dispose());
}
