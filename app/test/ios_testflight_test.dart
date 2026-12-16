import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/navigation/presentation/shell.dart';
import 'package:modori/features/settings/presentation/settings.dart';

import 'support/fake_hub.dart';

void main() {
  for (final size in [const Size(390, 844), const Size(834, 1194)]) {
    testWidgets('iOS uses TestFlight and omits unsupported notification controls at $size', (tester) async {
      await pumpApp(tester, size);
      expect(find.byTooltip('음성 입력'), findsNothing);
      showSettings(tester.element(find.byType(AppShell)));
      await tester.pumpAndSettle();
      final search = find.byKey(const ValueKey('settings-search'));
      await tester.enterText(search, '알림 푸시');
      await tester.pumpAndSettle();
      expect(find.text('이 버전은 백그라운드 알림을 지원하지 않아요.'), findsOneWidget);
      expect(find.byType(Switch), findsNothing);
      await tester.enterText(search, '앱 업데이트');
      await tester.pumpAndSettle();
      expect(find.text('TestFlight에서 새 버전을 확인해 주세요.'), findsOneWidget);
      expect(find.text('업데이트 확인'), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  }
}
