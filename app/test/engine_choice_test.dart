import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/features/settings/presentation/settings.dart';

import 'support/fake_hub.dart';

class EngineHub extends FixtureHub implements EnginesApi {
  EngineHub({this.fixed = false, this.fails = false});
  final bool fixed, fails;
  String current = 'claude';
  final chosen = <String>[];

  @override
  Future<EngineChoices?> engines() async => fixed
      ? null
      : (
          current: current,
          engines: [
            (id: 'claude', name: 'Claude Code', installed: true, signedIn: true),
            (id: 'codex', name: 'Codex', installed: true, signedIn: false),
            (id: 'omo', name: 'omo', installed: false, signedIn: null),
            (id: 'agy', name: 'Antigravity', installed: true, signedIn: true),
          ],
        );
  @override
  Future<void> chooseEngine(String id) async {
    chosen.add(id);
    if (fails) throw const HubUnreachable('no');
    current = id;
  }
}

void main() {
  final row = find.byKey(const ValueKey('settings-engine'));
  Future<void> open(WidgetTester tester, EngineHub hub) async {
    await pumpApp(tester, const Size(410, 920), hub: hub);
    final nav = Navigator.of(tester.element(find.byType(Scaffold).first));
    nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: SettingsSheet())));
    await tester.pumpAndSettle();
  }

  testWidgets('the owner chooses the AI after reading what changes', (tester) async {
    final hub = EngineHub();
    await open(tester, hub);
    expect(find.descendant(of: row, matching: find.text('Claude Code')), findsOneWidget);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('Codex · 로그인 필요'), findsOneWidget);
    expect(find.text('Antigravity'), findsOneWidget);
    await tester.tap(find.text('omo · 설치 안 됨'));
    await tester.pumpAndSettle();
    expect(hub.chosen, isEmpty);

    await tester.tap(find.text('Codex · 로그인 필요'));
    await tester.pumpAndSettle();
    expect(find.text('Codex로 바꿀까요?'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(hub.chosen, isEmpty);

    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Codex · 로그인 필요'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('바꾸기'));
    await tester.pumpAndSettle();
    expect(hub.chosen, ['codex']);
    expect(find.descendant(of: row, matching: find.text('Codex')), findsOneWidget);
    expect(find.text('허브 컴퓨터에서 로그인해 주세요.'), findsOneWidget);
  });

  testWidgets('Antigravity on the hub computer is one of the choices', (tester) async {
    final hub = EngineHub();
    await open(tester, hub);
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Antigravity'));
    await tester.pumpAndSettle();
    expect(find.text('Antigravity로 바꿀까요?'), findsOneWidget);
    await tester.tap(find.text('바꾸기'));
    await tester.pumpAndSettle();
    expect(hub.chosen, ['agy']);
    expect(find.descendant(of: row, matching: find.text('Antigravity')), findsOneWidget);
  });

  testWidgets('a failed change keeps the AI in use and says so', (tester) async {
    await open(tester, EngineHub(fails: true));
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Codex · 로그인 필요'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('바꾸기'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: row, matching: find.text('Claude Code')), findsOneWidget);
    expect(find.textContaining('AI를 바꾸지 못했어요'), findsOneWidget);
  });

  testWidgets('a hub with its own engine shows no choice', (tester) async {
    await open(tester, EngineHub(fixed: true));
    expect(row, findsNothing);
    expect(find.text('연결된 AI'), findsNothing);
  });
}
