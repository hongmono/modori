import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/presentation/character.dart';
import 'package:modori/features/chat/presentation/chat.dart' show Composer;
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

  for (final (platform, size, keyboard) in [
    (TargetPlatform.android, const Size(410, 920), 0.0),
    (TargetPlatform.android, const Size(410, 920), 320.0),
    (TargetPlatform.android, const Size(796, 344), 0.0),
    (TargetPlatform.android, const Size(796, 344), 170.0),
    (TargetPlatform.iOS, const Size(393, 852), 0.0),
    (TargetPlatform.android, const Size(880, 900), 0.0),
    (TargetPlatform.macOS, const Size(720, 480), 0.0),
    (TargetPlatform.macOS, const Size(1400, 800), 0.0),
    (TargetPlatform.windows, const Size(1200, 760), 0.0),
    (TargetPlatform.linux, const Size(1200, 760), 0.0),
  ]) {
    testWidgets('the capsule stands right above the composer at $size, keyboard $keyboard', (t) async {
      final hub = ChatHub()..fillChat(32);
      final room = hub.contract['rooms'].firstWhere((r) => r['id'] == 'chat')..addAll({'typing': true, 'status': '공개 상태 확인'});
      final app = await pumpApp(t, size, hub: hub);
      t.view.viewInsets = FakeViewPadding(bottom: keyboard * t.view.devicePixelRatio);
      addTearDown(t.view.resetViewInsets);
      await t.pumpAndSettle();
      final pill = find.byKey(const ValueKey('progress-pill'));
      void above() {
        expect(t.takeException(), isNull);
        final (a, b) = (t.getRect(pill), t.getRect(find.byType(Composer)));
        expect(b.top - a.bottom, inInclusiveRange(0, 16));
        expect(a.left, greaterThanOrEqualTo(b.left));
        expect(a.top, greaterThan(0));
      }

      above();
      final list = t.widget<ListView>(find.byKey(const PageStorageKey('chat'))).controller!;
      list.jumpTo(300);
      await t.pumpAndSettle();
      above();
      // The lines being read stay in place when the pill goes.
      final view = t.getRect(find.byKey(const PageStorageKey('chat')));
      final read = find
          .byType(MessageTile)
          .evaluate()
          .map((e) => e.widget as MessageTile)
          .firstWhere((m) {
            final y = t.getTopLeft(find.byWidget(m)).dy;
            return y > view.top + 90 && y < view.bottom - 60;
          })
          .message
          .id;
      Finder tile() => find.byWidgetPredicate((w) => w is MessageTile && w.message.id == read);
      final y = t.getTopLeft(tile()).dy;
      room['typing'] = false;
      app.chat.directory = await hub.directory();
      await t.pumpAndSettle();
      expect(pill, findsNothing);
      expect(t.getTopLeft(tile()).dy, closeTo(y, .5));
    }, variant: TargetPlatformVariant.only(platform));
  }

  for (final (platform, size) in [(TargetPlatform.android, const Size(344, 796)), (TargetPlatform.macOS, const Size(800, 810))]) {
    testWidgets('progress is a small white capsule beside the face at $size', (t) async {
      final long = '앱 파일과 예약된 일을 하나씩 확인하고 있어요. ' * 6;
      final hub = ChatHub()..fillChat(1);
      for (final room in hub.contract['rooms']) {
        if (room['id'] == 'chat' || room['id'] == 'walk') room.addAll({'typing': true, 'status': '앱 파일 확인 중'});
      }
      final semantics = t.ensureSemantics();
      final app = await pumpApp(t, size, hub: hub);
      final progress = find.byType(ProgressCapsule);
      final pill = find.byKey(const ValueKey('progress-pill'));
      final portrait = find.descendant(of: progress, matching: find.byType(Character));
      final face = t.getRect(portrait);
      final capsule = t.getRect(pill);
      expect(face.width, closeTo(30, .01));
      expect(face.height, closeTo(30, .01));
      expect(capsule.height, closeTo(26, .01));
      expect(capsule.left - face.right, closeTo(6, .01));
      expect(capsule.center.dy, closeTo(face.center.dy, .5));
      final shape = t.widget<Container>(pill).decoration! as ShapeDecoration;
      expect(shape.color?.a, 1, reason: 'a white capsule, without an outline');
      expect((shape.shape as StadiumBorder).side, BorderSide.none);
      expect(shape.shape, isA<StadiumBorder>());

      hub.contract['rooms'].firstWhere((r) => r['id'] == 'chat')['status'] = long;
      app.chat.directory = await hub.directory();
      await t.pumpAndSettle();
      expect(t.getSize(pill).height, closeTo(26, .01));
      expect(t.getRect(pill).right, lessThan(size.width));
      expect(find.bySemanticsLabel(RegExp(RegExp.escape(long.trim()))), findsOneWidget);

      t.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      expect(t.getSize(pill).height, closeTo(35, .01));

      app.chat.openRoom('walk');
      await t.pumpAndSettle();
      expect(pill, findsOneWidget);
      expect(portrait, findsNothing);
      semantics.dispose();
    }, variant: TargetPlatformVariant.only(platform));
  }
}
