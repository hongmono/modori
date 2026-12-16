import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:modori/core/generated/api.dart' show Store;
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/runtime.dart';
import 'package:modori/main.dart';

import 'support/fake_hub.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an unconfigured installation waits for its own hub without contacting the default host', () async {
    const defined = String.fromEnvironment('MODORI_DEFAULT_SERVER', defaultValue: AppState.defaultServer);
    final seed = jsonEncode({if (defined.isNotEmpty) 'serverUrl': ''});
    final app = AppState(prefs: await PreferencesStore.load(await Store.open(path: ':memory:', legacy: seed)), connect: HttpHubRepository.new);
    addTearDown(app.dispose);
    expect(app.serverUrl, isEmpty);
    await app.refresh();
    expect(app.error, '설정에서 설치할 때 받은 허브 주소를 입력해 주세요.');
    expect(app.dashboard, isNull);
  });

  testWidgets('a phone without an address leads to the field for it', (tester) async {
    setSize(tester, const Size(390, 844));
    const defined = String.fromEnvironment('MODORI_DEFAULT_SERVER', defaultValue: AppState.defaultServer);
    final seed = jsonEncode({if (defined.isNotEmpty) 'serverUrl': ''});
    final app = await tester.runAsync(
      () async => AppState(prefs: await PreferencesStore.load(await Store.open(path: ':memory:', legacy: seed)), connect: HttpHubRepository.new),
    );
    await tester.pumpWidget(ModoriApp(state: app!));
    await tester.pumpAndSettle();
    expect(find.text('허브 주소 넣고 시작하기'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('enter-hub-address')));
    await tester.pumpAndSettle();
    // At the top, without searching or scrolling.
    expect(find.byKey(const ValueKey('server-url')).hitTestable(), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    app.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
