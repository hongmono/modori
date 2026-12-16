import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/product.dart';
import 'package:modori/features/navigation/presentation/shell.dart';
import 'package:modori/features/settings/presentation/settings.dart';

import 'support/fake_hub.dart';

const _page = 'https://example.org/sponsors/moon';
final _row = find.byKey(const ValueKey('settings-sponsor'));

Future<void> _settings(WidgetTester tester, Size size, String sponsor) async {
  await pumpApp(tester, size);
  final nav = Navigator.of(tester.element(find.byType(AppShell)));
  nav.push(MaterialPageRoute<void>(builder: (_) => Scaffold(body: SettingsSheet(sponsor: sponsor))));
  await tester.pumpAndSettle();
  // The last group is built only once it is near the screen.
  await tester.enterText(find.byKey(const ValueKey('settings-search')), '후원');
  await tester.pumpAndSettle();
}

void main() {
  for (final (size, platform) in const [(Size(390, 844), TargetPlatform.android), (Size(1200, 760), TargetPlatform.macOS)]) {
    testWidgets('the sponsor row opens the browser without asking on ${platform.name}', (tester) async {
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return true;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
      await _settings(tester, size, _page);
      expect(find.text('앱 정보'), findsOneWidget);
      expect(find.descendant(of: _row, matching: find.text('개발자 후원하기')), findsOneWidget);
      expect(calls, isEmpty);
      await tester.tap(_row);
      await tester.pumpAndSettle();
      expect(calls.single.method, 'launch');
      expect(calls.single.arguments, containsPair('url', _page));
      expect(calls.single.arguments, containsPair('useWebView', false));
      expect(find.byType(Dialog), findsNothing);
      expect(_row, findsOneWidget);
    }, variant: TargetPlatformVariant.only(platform));

    testWidgets('a build without a sponsor page has no row on ${platform.name}', (tester) async {
      await _settings(tester, size, '');
      expect(_row, findsNothing);
      expect(find.text('개발자 후원하기'), findsNothing);
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('iOS never shows the sponsor row', (tester) async {
    await _settings(tester, const Size(390, 844), _page);
    expect(_row, findsNothing);
    expect(find.text('개발자 후원하기'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('settings take the sponsor page from branding.json', (tester) async {
    await pumpApp(tester, const Size(390, 844));
    showSettings(tester.element(find.byType(AppShell)));
    await tester.pumpAndSettle();
    expect(tester.widget<SettingsSheet>(find.byType(SettingsSheet)).sponsor, sponsorUrl);
    expect(sponsorUrl, anyOf(isEmpty, startsWith('https://')));
  });
}
