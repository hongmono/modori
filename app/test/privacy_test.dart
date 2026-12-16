import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/product.dart';
import 'package:modori/features/navigation/presentation/shell.dart';
import 'package:modori/features/settings/presentation/settings.dart';

import 'support/fake_hub.dart';

const _page = 'https://example.org/privacy';
final _row = find.byKey(const ValueKey('settings-privacy'));

Future<void> _settings(WidgetTester tester, Size size, String privacy) async {
  await pumpApp(tester, size);
  final nav = Navigator.of(tester.element(find.byType(AppShell)));
  nav.push(MaterialPageRoute<void>(builder: (_) => Scaffold(body: SettingsSheet(privacy: privacy))));
  await tester.pumpAndSettle();
  // The last group is built only once it is near the screen.
  await tester.enterText(find.byKey(const ValueKey('settings-search')), '개인정보');
  await tester.pumpAndSettle();
}

void main() {
  for (final (size, platform) in const [
    (Size(390, 844), TargetPlatform.android),
    (Size(390, 844), TargetPlatform.iOS),
    (Size(1200, 760), TargetPlatform.macOS),
  ]) {
    testWidgets('the privacy notice opens in the browser on ${platform.name}', (tester) async {
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return true;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
      await _settings(tester, size, _page);
      expect(find.descendant(of: _row, matching: find.text('개인정보 안내')), findsOneWidget);
      await tester.tap(_row);
      await tester.pumpAndSettle();
      expect(calls.single.method, 'launch');
      expect(calls.single.arguments, containsPair('url', _page));
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('a build without a notice has no row', (tester) async {
    await _settings(tester, const Size(390, 844), '');
    expect(_row, findsNothing);
  });

  testWidgets('settings take the notice from branding.json', (tester) async {
    await pumpApp(tester, const Size(390, 844));
    showSettings(tester.element(find.byType(AppShell)));
    await tester.pumpAndSettle();
    expect(tester.widget<SettingsSheet>(find.byType(SettingsSheet)).privacy, privacyUrl);
  });
}
