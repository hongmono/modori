import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:modori/core/assistant.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/features/chat/presentation/character.dart';
import 'package:modori/features/chat/presentation/message.dart';
import 'package:modori/features/chat/presentation/progress.dart';
import 'package:modori/features/settings/presentation/profile.dart';
import 'package:modori/features/settings/presentation/settings.dart';
import 'package:modori/features/navigation/presentation/shell.dart';

import 'desktop_management_test.dart' show Managed;
import 'support/mock_adapter.dart';
import 'support/fake_hub.dart';

class PersonalHub extends Managed implements ProfileApi {
  final profile = <String, dynamic>{'assistantId': 'demo', 'name': '루나', 'address': '선생님', 'tone': '짧게', 'receiptIcon': 'heart'};
  @override
  Future<Assistant> assistant() async => Assistant.fromHub('https://example.com', profile, []);
  @override
  Future<void> updateProfile(Map<String, dynamic> changes) async {
    profile.addAll(changes);
  }

  @override
  Future<String> avatar(String name, String? path, Uint8List? bytes) async => throw UnimplementedError();
}

void main() {
  test('native client posts declared screen values, partial profile and a standalone photo', () async {
    final paths = <String>[];
    final api = HttpHubRepository(
      await mockHub((r) async {
        expect(r.headers['x-modori-app'], '1');
        paths.add(r.url.path);
        switch (r.url.path) {
          case '/v1/screens/ledger':
            expect(r.url.queryParameters['cursor'], 'a & b');
            return http.Response('{"id":"ledger","components":[]}', 200);
          case '/v1/screens/ledger/actions':
            expect(jsonDecode(r.body), {
              'action': 'add',
              'values': {'amount': '8500'},
            });
            return http.Response('{"ok":true}', 200);
          case '/v1/profile/avatar':
            expect(r.headers['content-type'], contains('multipart/form-data'));
            expect(latin1.decode(r.bodyBytes), contains('name="file"'));
            return http.Response('{"avatar":"/v1/files/image"}', 200);
          default:
            expect(jsonDecode(r.body), {'receiptIcon': 'heart'});
            return http.Response('{"name":"Luna"}', 200);
        }
      }),
    );
    addTearDown(api.close);
    await api.screen('ledger', cursor: 'a & b');
    await api.screenAction('ledger', 'add', {'amount': '8500'});
    await api.updateProfile({'receiptIcon': 'heart'});
    expect(await api.avatar('sample.png', null, Uint8List.fromList([1, 2, 3])), '/v1/files/image');
    expect(paths, ['/v1/screens/ledger', '/v1/screens/ledger/actions', '/v1/profile', '/v1/profile/avatar']);
  });
  for (final size in [const Size(350, 760), const Size(880, 900), const Size(1200, 760)]) {
    testWidgets('active character replaces the legacy portrait without changing the saved photo at $size', (t) async {
      final hub = PersonalHub()..fillChat(1);
      hub.profile.addAll({'avatar': '/v1/files/old-photo', 'receiptIcon': 'avatar'});
      hub.contract['pages']['chat']['messages'].first['author'] = 'owner';
      final app = await pumpApp(t, size, hub: hub);
      app.assistant.value = await hub.assistant();
      app.chat.messages = [app.chat.messages.first.copyWith(delivered: true, seq: 999)];
      await t.pumpAndSettle();
      Finder charactersIn(Finder parent) => find.descendant(of: parent, matching: find.byType(Character));
      expect(charactersIn(find.byType(CharacterHeader)), findsOneWidget);
      expect(charactersIn(find.byKey(const ValueKey('delivery-paw'))), findsOneWidget);
      expect(charactersIn(find.byType(MessageTile)), findsOneWidget);
      if (size.width == 350) {
        await t.dragFrom(const Offset(96, 320), const Offset(224, 0));
        await t.pumpAndSettle();
        expect(charactersIn(find.byType(Drawer)), findsNWidgets(2));
      }
      expect(charactersIn(find.byKey(const ValueKey('channel-chat'))), findsOneWidget);
      if (size.width == 350) {
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
      }
      app.settings.setCharacterMotion(false);
      await t.pumpAndSettle();
      expect(find.image(const AssetImage('assets/character/idle.png')), findsWidgets);
      expect(find.image(app.assistant.value.image!), findsNothing);
      showSettings(t.element(find.byType(AppShell)));
      await t.pumpAndSettle();
      expect(charactersIn(find.byType(SettingsSheet)), findsOneWidget);
      await t.tap(find.text('비서 프로필'));
      await t.pumpAndSettle();
      expect(charactersIn(find.byType(ProfileEditor)), findsOneWidget);
      expect(find.image(app.assistant.value.image!), findsNothing);
      expect(find.text('사진 고르기'), findsNothing);
      await t.enterText(find.byKey(const ValueKey('profile-name')), '별이');
      await t.tap(find.text('저장'));
      await t.pumpAndSettle();
      expect(hub.profile['avatar'], '/v1/files/old-photo');
      expect(hub.profile['name'], '별이');
    }, variant: TargetPlatformVariant.only(size.width == 1200 ? TargetPlatform.macOS : TargetPlatform.android));

    testWidgets('profile is shared and appearance is local at $size', (t) async {
      final hub = PersonalHub()..fillChat(1);
      final app = await pumpApp(t, size, hub: hub);
      app.assistant.value = await hub.assistant();
      await t.pumpAndSettle();
      showSettings(t.element(find.byType(AppShell)));
      await t.pumpAndSettle();
      await t.tap(find.text('비서 프로필'));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('profile-name')), '보리');
      await t.tap(find.text('저장'));
      await t.pumpAndSettle();
      expect(app.assistant.value.name, '보리');
      expect(app.assistant.value.receiptIcon, 'heart');
      expect(hub.profile['tone'], '짧게');
      final search = find.byKey(const ValueKey('settings-search'));
      await t.enterText(search, '전달');
      await t.pumpAndSettle();
      await t.tap(find.text('전달 표시'));
      await t.pumpAndSettle();
      await t.tap(find.text(receiptStyles['check']!), warnIfMissed: false);
      await t.pumpAndSettle();
      expect(hub.profile['receiptIcon'], 'check');
      await t.enterText(search, '글자');
      await t.pumpAndSettle();
      await t.tap(find.text('글자 크기'));
      await t.pumpAndSettle();
      await t.tap(find.text('120%'), warnIfMissed: false);
      await t.pumpAndSettle();
      expect(app.prefs.getInt('fontPercent'), 120);
      expect(hub.profile.containsKey('fontPercent'), isFalse);
      await t.tap(find.byKey(const ValueKey('settings-done')));
      await t.pumpAndSettle();
    }, variant: TargetPlatformVariant.only(size.width == 1200 ? TargetPlatform.macOS : TargetPlatform.android));
  }
}
