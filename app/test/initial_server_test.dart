import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:modori/core/generated/api.dart' show Store;
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/runtime.dart';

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
}
