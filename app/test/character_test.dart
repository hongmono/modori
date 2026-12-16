import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/presentation/character.dart';
import 'package:modori/features/chat/presentation/message.dart';
import 'package:modori/features/chat/presentation/rich_message.dart';
import 'package:modori/features/chat/presentation/progress.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

void main() {
  for (final (platform, size) in [
    (TargetPlatform.android, const Size(344, 796)),
    (TargetPlatform.android, const Size(880, 920)),
    (TargetPlatform.macOS, const Size(1200, 810)),
  ]) {
    testWidgets('character follows receipts, streaming, quiet and offline at $size', (t) async {
      final hub = ChatHub()..fillChat(1);
      final room = hub.contract['rooms'].firstWhere((r) => r['id'] == 'chat');
      hub.contract['pages']['chat']['messages'].first['author'] = 'owner';
      final app = await pumpApp(t, size, hub: hub);
      CharacterMood mood() => t.widget<Character>(find.descendant(of: find.byType(CharacterHeader), matching: find.byType(Character))).mood;
      expect(mood(), CharacterMood.idle);
      await t.pump(const Duration(minutes: 5));
      expect(mood(), CharacterMood.sleeping);
      final owner = app.chat.messages.first;
      app.chat.messages = [owner.copyWith(delivered: true)];
      await t.pump();
      expect(mood(), CharacterMood.idle);
      room.addAll({'typing': true, 'status': '읽었어요'});
      app.chat.directory = await hub.directory();
      await t.pumpAndSettle();
      expect(mood(), CharacterMood.thinking);
      final capsule = find.descendant(of: find.byType(ProgressCapsule), matching: find.byType(Character));
      expect(t.widget<Character>(capsule).mood, CharacterMood.thinking);
      expect(find.byWidgetPredicate((w) => w is Character && w.mood == CharacterMood.thinking), findsNWidgets(2));
      room['typing'] = false;
      app.chat.directory = await hub.directory();
      final answer = owner.copyWith(seq: 2, id: 'reply', author: 'engine', text: '답변');
      app.chat.messages = [answer, owner];
      await t.pumpAndSettle();
      expect(mood(), CharacterMood.answering);
      final tile = find.byWidgetPredicate((w) => w is MessageTile && w.message.id == 'reply');
      final body = find.descendant(of: tile, matching: find.byType(RichMessage));
      expect(find.descendant(of: tile, matching: find.byType(AssistantPortrait)), findsNothing);
      expect(t.getTopLeft(body).dx, t.getTopLeft(tile).dx);
      await t.pump(const Duration(seconds: 1));
      app.chat.messages = [answer.copyWith(text: '답변입니다'), owner];
      await t.pump();
      await t.pump(const Duration(milliseconds: 1700));
      expect(mood(), CharacterMood.answering);
      await t.pump(const Duration(seconds: 1));
      expect(mood(), CharacterMood.idle);
      app.chat.chatError = 'offline';
      await t.pumpAndSettle();
      expect(mood(), CharacterMood.sleeping);
      app.chat.chatError = null;
      await t.pumpAndSettle();
      expect(mood(), CharacterMood.idle);
      app.settings.setCharacterMotion(false);
      await t.pump();
      expect(app.prefs.getBool('characterMotion'), isFalse);
      app.chat.openRoom('walk');
      await t.pumpAndSettle();
      expect(find.byType(CharacterHeader), findsNothing);
    }, variant: TargetPlatformVariant.only(platform));
  }
}
