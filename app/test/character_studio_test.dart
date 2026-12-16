import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:modori/core/network/repository.dart';
import 'package:modori/features/chat/presentation/character.dart';
import 'package:modori/features/navigation/presentation/shell.dart';
import 'package:modori/features/settings/presentation/character_preview.dart';
import 'package:modori/features/settings/presentation/profile.dart';
import 'package:modori/features/settings/presentation/settings.dart';
import 'package:modori/features/settings/presentation/character_studio.dart';

import 'profile_screen_test.dart' show PersonalHub;
import 'support/fake_hub.dart';
import 'support/mock_adapter.dart';

class StudioHub extends PersonalHub implements CharacterApi {
  final changes = <Map<String, dynamic>>[];
  Map<String, dynamic>? work = {'running': 1, 'waiting': 0, 'completed': null};
  @override
  Future<Map<String, dynamic>> character([Map<String, dynamic>? change]) async {
    if (change != null) changes.add(change);
    return {'work': work, 'busy': false, 'enabled': true, 'failed': changes.isNotEmpty};
  }
}

void main() {
  test('native character transport uses fixed endpoint, app header and no extra POST', () async {
    final methods = <String>[];
    final api = HttpHubRepository(
      await mockHub((r) async {
        expect(r.url.path, '/v1/character');
        expect(r.headers['x-modori-app'], '1');
        methods.add(r.method);
        if (r.method == 'POST') expect(jsonDecode(r.body)['prompt'], '달토끼');
        return http.Response('{"enabled":true}', 200);
      }),
    );
    expect((await api.character())!['enabled'], true);
    await api.character({'action': 'generate', 'prompt': '달토끼'});
    expect(methods, ['GET', 'POST']);
    api.close();
  });
  for (final size in [const Size(344, 796), const Size(880, 920), const Size(1200, 810)]) {
    testWidgets('profile previews each gesture locally and replays the same selection at $size', (t) async {
      final hub = StudioHub()..fillChat(1);
      final app = await pumpApp(t, size, hub: hub, theme: size.width == 880 ? ThemeMode.dark : ThemeMode.light);
      showSettings(t.element(find.byType(AppShell)));
      await t.pumpAndSettle();
      await t.tap(find.text('비서 프로필'));
      await t.pumpAndSettle();
      final card = find.byType(CharacterPreview);
      final actor = find.descendant(of: card, matching: find.byType(Character));
      const labels = ['대기', '생각 중', '답하는 중', '잠자기', '인사', '기쁨', '놀람', '축하', '당황', '기다림', '귀 기울이기', '감독'];
      expect(CharacterMood.values.map((m) => m.description.$1), labels);
      final explanations = <String>{};
      for (final mood in CharacterMood.values) {
        final button = find.byKey(ValueKey(mood));
        await t.ensureVisible(button);
        await t.pumpAndSettle();
        await t.tap(button);
        await t.pumpAndSettle();
        expect(t.widget<Character>(actor).mood, mood);
        expect(find.descendant(of: card, matching: find.text(mood.description.$2)), findsOneWidget);
        explanations.add(mood.description.$2);
      }
      expect(explanations, hasLength(12));
      final previous = t.element(actor);
      await t.tap(find.byKey(const ValueKey(CharacterMood.supervising)));
      await t.pumpAndSettle();
      expect(t.element(actor), isNot(same(previous)));
      expect(app.character.pulse.value, isNull);
      expect(hub.changes, isEmpty);
      expect(hub.actions, isEmpty);
    }, variant: TargetPlatformVariant.only(size.width == 1200 ? TargetPlatform.macOS : TargetPlatform.android));

    testWidgets('horizontal drags stay inside settings, profile and character studio $size', (t) async {
      await pumpApp(t, size, hub: StudioHub()..fillChat(1));
      Future<void> checkPage(Type page) async {
        await t.pumpAndSettle();
        final rect = t.getRect(find.byType(page));
        for (final direction in [1, -1]) {
          final delta = Offset(direction * 246.0, 0);
          final drag = await t.startGesture(rect.center - delta / 2);
          await drag.moveBy(delta);
          await t.pump();
          expect(find.byType(Drawer), findsNothing);
          await drag.up();
          await t.pumpAndSettle();
          expect(find.byType(Drawer), findsNothing);
          expect(t.getRect(find.byType(page)), rect);
        }
      }

      showSettings(t.element(find.byType(AppShell)));
      await checkPage(SettingsSheet);
      await t.tap(find.text('비서 프로필'));
      await checkPage(ProfileEditor);
      await t.tap(find.text('대화 캐릭터'));
      await checkPage(CharacterStudio);
    }, variant: TargetPlatformVariant.only(size.width == 1200 ? TargetPlatform.macOS : TargetPlatform.android));

    testWidgets('working → listening → waiting → celebration → idle and no false completion $size', (t) async {
      final api = StudioHub()..fillChat(1);
      final app = await pumpApp(t, size, hub: api);
      CharacterMood mood() =>
          t.widget<Character>(find.descendant(of: find.byType(CharacterHeader), matching: find.byType(Character))).mood;
      expect(mood(), CharacterMood.supervising);
      app.chat.setDraft('작업');
      await t.pump();
      expect(mood(), CharacterMood.listening);
      app.chat.setDraft('');
      await t.pump();
      expect(mood(), CharacterMood.supervising);
      api.work!['waiting'] = 1;
      app.character.refresh();
      await t.pumpAndSettle();
      expect(mood(), CharacterMood.waiting);
      api.work = {'running': 0, 'waiting': 0, 'completed': 'done'};
      app.character.refresh();
      await t.pumpAndSettle();
      expect(mood(), CharacterMood.celebrating);
      await t.pump(const Duration(seconds: 3));
      expect(mood(), CharacterMood.idle);
      api.work = null;
      app.character.refresh();
      await t.pumpAndSettle();
      expect(mood(), CharacterMood.idle);
      app.character.reset();
    }, variant: TargetPlatformVariant.only(size.width == 1200 ? TargetPlatform.macOS : TargetPlatform.android));

    testWidgets('character editor confirms one charge and leaves existing rig on error $size', (t) async {
      final hub = StudioHub()..fillChat(1);
      final app = await pumpApp(t, size, hub: hub);
      showSettings(t.element(find.byType(AppShell)));
      await t.pumpAndSettle();
      await t.tap(find.text('비서 프로필'));
      await t.pumpAndSettle();
      await t.tap(find.text('대화 캐릭터'));
      await t.pumpAndSettle();
      expect(find.byType(CharacterStudio), findsOneWidget);
      await t.enterText(find.byType(TextField).last, '구름');
      await t.pumpAndSettle();
      final generate = find.text('미리보기 만들기');
      await t.ensureVisible(generate);
      await t.pumpAndSettle();
      await t.tap(generate);
      await t.pumpAndSettle();
      expect(hub.changes, isEmpty);
      await t.tap(find.text('한 번 생성'));
      await t.pumpAndSettle();
      expect(hub.changes.single, {'action': 'generate', 'prompt': '구름'});
      expect(find.textContaining('기존 캐릭터는 그대로'), findsOneWidget);
      expect(find.text('모든 기기에 적용'), findsNothing);
      app.character.reset();
    }, variant: TargetPlatformVariant.only(size.width == 1200 ? TargetPlatform.macOS : TargetPlatform.android));
  }
}
