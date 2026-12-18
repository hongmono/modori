import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:modori/core/generated/api.dart' show Store;
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/runtime.dart';
import 'package:modori/features/settings/presentation/connect_hub.dart';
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
    expect(app.error, '허브를 설치할 때 나온 주소를 넣어 주세요.');
    expect(app.dashboard, isNull);
  });

  testWidgets('a phone without an address opens the same first screen as a computer', (tester) async {
    setSize(tester, const Size(390, 844));
    const defined = String.fromEnvironment('MODORI_DEFAULT_SERVER', defaultValue: AppState.defaultServer);
    final seed = jsonEncode({if (defined.isNotEmpty) 'serverUrl': ''});
    final app = await tester.runAsync(
      () async => AppState(prefs: await PreferencesStore.load(await Store.open(path: ':memory:', legacy: seed)), connect: HttpHubRepository.new),
    );
    await tester.pumpWidget(ModoriApp(state: app!));
    await tester.pumpAndSettle();
    expect(app.setup.value, isTrue);
    expect(find.byType(ConnectHub), findsOneWidget);
    expect(find.text('허브에 연결'), findsOneWidget);
    expect(find.byKey(const ValueKey('hub-address')).hitTestable(), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('hub-address')), 'http://example.org');
    await tester.tap(find.text('연결하기'));
    await tester.pumpAndSettle();
    expect(find.text('허브 이름(…ts.net)이나 설치할 때 나온 주소를 넣어 주세요.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    app.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
