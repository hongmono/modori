// Run after dart run rive_native:setup --platform macos.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/presentation/character.dart';
import 'package:modori/features/chat/presentation/progress.dart';
import 'package:modori/features/navigation/presentation/shell.dart';
import 'package:modori/features/settings/presentation/profile.dart';
import 'package:modori/features/settings/presentation/settings.dart';
import 'package:rive/rive.dart' as rive;

import '../test/character_studio_test.dart' show StudioHub;
import '../test/support/fake_hub.dart';

void main() {
  rive.File? original;
  for (final (platform, size) in [
    (TargetPlatform.android, const Size(344, 796)),
    (TargetPlatform.android, const Size(880, 920)),
    (TargetPlatform.macOS, const Size(1200, 810)),
  ]) {
    testWidgets('one live rig across the profile, list, header and delivery badge at $size', (t) async {
      final hub = StudioHub()..fillChat(1);
      hub.profile['receiptIcon'] = 'avatar';
      hub.contract['pages']['chat']['messages'].first['author'] = 'owner';
      final app = await pumpApp(t, size, hub: hub);
      app.assistant.value = await hub.assistant();
      app.chat.messages = [app.chat.messages.first.copyWith(delivered: true, seq: 999)];
      await t.pumpAndSettle();
      await t.runAsync(CharacterRuntime.load);
      final file = original ??= CharacterRuntime.file.value!;
      CharacterRuntime.file.value = file;
      addTearDown(() => CharacterRuntime.file.value = null);
      Future<void> advance() async {
        await t.pump();
        for (var i = 0; i < 30; i++) {
          await t.pump(const Duration(milliseconds: 20));
        }
        for (final instance in t.widgetList<CharacterPlayer>(find.byType(CharacterPlayer))) {
          expect(instance.file, same(file));
        }
        expect(t.takeException(), isNull);
      }

      Finder playersIn(Finder node) => find.descendant(of: node, matching: find.byType(rive.RiveWidget));
      await advance();
      expect(playersIn(find.byType(CharacterHeader)), findsOneWidget);
      // The receipt and the sidebar show the same face, but only one moves.
      expect(find.byType(rive.RiveWidget), findsOneWidget);
      if (size.width == 344) {
        await t.dragFrom(const Offset(90, 340), const Offset(230, 0));
        await advance();
        expect(playersIn(find.byType(Drawer)), findsNothing);
      }
      expect(playersIn(find.byKey(const ValueKey('channel-chat'))), findsNothing);
      if (size.width == 344) {
        await t.tap(find.descendant(of: find.byType(Drawer), matching: find.byType(CloseButton)));
        await advance();
      }
      showSettings(t.element(find.byType(AppShell)));
      await advance();
      expect(playersIn(find.byType(DeliveryBadge)), findsNothing);
      expect(playersIn(find.byType(SettingsSheet)), findsOneWidget);
      await t.tap(find.text('비서 프로필'));
      await advance();
      expect(playersIn(find.byType(ProfileEditor)), findsOneWidget);
      await t.tap(find.byKey(const ValueKey(CharacterMood.happy)));
      await advance();
      expect(t.widget<CharacterPlayer>(find.byType(CharacterPlayer)).mood, CharacterMood.happy);
      app.settings.setCharacterMotion(false);
      await advance();
      expect(find.byType(rive.RiveWidget), findsNothing);
      expect(playersIn(find.byType(SettingsSheet)), findsNothing);
      expect(find.descendant(of: find.byType(ProfileEditor), matching: find.byType(AssistantPortrait)), findsOneWidget);
    }, variant: TargetPlatformVariant.only(platform));
  }
  tearDownAll(() => original?.dispose());
}
