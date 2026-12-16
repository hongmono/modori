import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/state/app_state.dart';

import 'support/fake_hub.dart';

class _HubWithNewRequest extends FixtureHub {
  @override
  Future<List<AssistantRequest>> requests() async => [
        AssistantRequest.fromJson({
          'id': 'req_app_new0009',
          'at': '2026-12-11T02:55:00.000Z',
          'source': 'app',
          'title': '새 요청',
          'text': '방금 보낸 새 요청',
          'thread': null,
          'state': 'queued',
          'answer': null,
          'answeredAt': null,
        }),
        ...await super.requests(),
      ];
}

double _opacityOf(WidgetTester tester, Finder f) =>
    tester.widget<FadeTransition>(find.ancestor(of: f, matching: find.byType(FadeTransition)).first).opacity.value;

Future<void> _arrive(WidgetTester tester, AppState state) async {
  state.repository = _HubWithNewRequest();
  await state.refresh();
  await tester.pump();
}

void main() {
  testWidgets('a message that arrives on refresh fades in; ones already there stay still', (tester) async {
    final state = await pumpApp(tester, const Size(410, 920));
    await _arrive(tester, state);
    await tester.pump(const Duration(milliseconds: 100));
    final o = _opacityOf(tester, find.text('방금 보낸 새 요청'));
    expect(o, greaterThan(0));
    expect(o, lessThan(1));
    expect(_opacityOf(tester, find.text('오늘 저녁 7시에 운동 알림 맞춰 줘')), 1);
    await tester.pumpAndSettle();
    expect(_opacityOf(tester, find.text('방금 보낸 새 요청')), 1);
  });

  testWidgets('tabs crossfade in place while their controls stay fixed', (tester) async {
    await pumpApp(tester, const Size(410, 920));
    await tester.tap(find.text('작업').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final content = find.byKey(const ValueKey('channel-content'));
    final fades = tester.widgetList<FadeTransition>(find.descendant(of: content, matching: find.byType(FadeTransition)));
    expect(fades.where((f) => f.opacity.value > 0 && f.opacity.value < 1).length, greaterThanOrEqualTo(2));
    expect(find.byKey(const ValueKey('tabbar')), findsOneWidget);
    expect(find.byKey(const ValueKey('draft')), findsOneWidget, reason: 'outgoing chat still fading out');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('draft')), findsNothing);
  });

  testWidgets('with reduced motion, arrivals and tab switches land in one frame', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final state = await pumpApp(tester, const Size(410, 920));
    await _arrive(tester, state);
    await tester.pump();
    expect(_opacityOf(tester, find.text('방금 보낸 새 요청')), 1);
    await tester.tap(find.text('작업').last);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('draft')), findsNothing);
  });
}
