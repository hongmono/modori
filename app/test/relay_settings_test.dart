import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/navigation/presentation/shell.dart';
import 'package:modori/features/settings/presentation/settings.dart';

import 'support/fake_hub.dart';

final _row = find.byKey(const ValueKey('settings-relay'));
const _relay = 'https://push.example.org';

/// Opens settings with a phone that answers [state] and returns how often it was asked.
Future<List<String>> _settings(WidgetTester tester, String relay, String? state, {String Function()? answer}) async {
  const channel = MethodChannel('modori/alerts');
  final calls = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
    calls.add(call.method);
    return switch (call.method) {
      'relay' => answer?.call() ?? state,
      'configure' => (call.arguments as Map)['enable'],
      _ => null,
    };
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
  await pumpApp(tester, const Size(390, 844));
  final nav = Navigator.of(tester.element(find.byType(AppShell)));
  nav.push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(body: SettingsSheet(relay: relay)),
    ),
  );
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const ValueKey('settings-search')), '알림');
  await tester.pumpAndSettle();
  return calls;
}

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);

  testWidgets('settings say what goes through the relay', (tester) async {
    await _settings(tester, _relay, 'ok');
    expect(find.descendant(of: _row, matching: find.textContaining('push.example.org')), findsOneWidget);
    expect(find.descendant(of: _row, matching: find.textContaining('메시지 내용, 제목, 이름은 보내지 않아요.')), findsOneWidget);
    expect(find.descendant(of: _row, matching: find.byType(Text)), findsNWidgets(2));
  }, variant: android);

  for (final (state, text) in const [
    ('limit', '오전 9시부터'),
    ('unreachable', '알림 서버에 닿지 않아'),
    ('unsupported', '허브를 업데이트'),
    ('unregistered', '등록하고 있어요'),
    ('offline', '허브에 닿지 않아'),
  ]) {
    testWidgets('settings do not hide that the relay is $state', (tester) async {
      await _settings(tester, _relay, state);
      expect(find.descendant(of: _row, matching: find.textContaining(text)), findsOneWidget);
    }, variant: android);
  }

  testWidgets('switching alerts asks the phone again', (tester) async {
    final calls = await _settings(tester, _relay, 'ok');
    final before = calls.where((m) => m == 'relay').length;
    await tester.tap(find.byType(Switch).first);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    expect(calls, contains('configure'));
    expect(calls.where((m) => m == 'relay').length, before + 1);
  }, variant: android);

  testWidgets('settings notice that the phone has registered', (tester) async {
    var state = 'unregistered';
    await _settings(tester, _relay, null, answer: () => state);
    expect(find.textContaining('등록하고 있어요'), findsOneWidget);
    state = 'ok';
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.textContaining('등록하고 있어요'), findsNothing);
  }, variant: android);

  testWidgets('an app with its own Firebase project says nothing about a relay', (tester) async {
    await _settings(tester, _relay, 'direct');
    expect(_row, findsNothing);
  }, variant: android);

  testWidgets('a build without a relay does not ask or show anything', (tester) async {
    final calls = await _settings(tester, '', 'ok');
    expect(_row, findsNothing);
    expect(calls, isNot(contains('relay')));
  }, variant: android);

  testWidgets('an iPhone turns alerts on through the relay and Apple', (tester) async {
    final calls = await _settings(tester, _relay, 'ok');
    expect(find.descendant(of: _row, matching: find.textContaining('push.example.org과 Apple를')), findsOneWidget);
    expect(find.text('이 버전은 백그라운드 알림을 지원하지 않아요.'), findsNothing);
    expect(find.text('알림 미리보기'), findsOneWidget);
    expect(calls, contains('relay'));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('a Mac does not use the relay', (tester) async {
    final calls = await _settings(tester, _relay, 'ok');
    expect(_row, findsNothing);
    expect(calls, isNot(contains('relay')));
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
