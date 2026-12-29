import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/presentation/calendar_block.dart';

import 'native_blocks_test.dart' show native;
import 'support/fake_hub.dart';

const week = {
  'type': 'calendar',
  'day': '2027-01-08',
  'fallback': '1월 8일 (금)',
  'days': [
    {
      'date': '2027-01-04',
      'events': [
        {'start': '10:00', 'title': '주간 회의'},
      ],
    },
    {'date': '2027-01-05', 'events': []},
    {'date': '2027-01-06', 'events': []},
    {
      'date': '2027-01-07',
      'events': [
        {'title': '연차'},
      ],
    },
    {
      'date': '2027-01-08',
      'events': [
        {'start': '14:30', 'end': '15:30', 'title': '디자인 검토', 'state': 'clash'},
        {'start': '15:00', 'end': '16:00', 'title': '치과', 'place': '서울역', 'state': 'new'},
        {'start': '19:00', 'title': '저녁 약속'},
      ],
    },
    {'date': '2027-01-09', 'events': []},
    {'date': '2027-01-10', 'events': []},
  ],
};
const buttons = {
  'type': 'buttons',
  'key': 'k',
  'options': ['등록', '다른 시간', '무시'],
  'multi': false,
  'other': true,
};

void main() {
  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('a week with a new appointment on a phone ${theme.name}', (t) async {
      final hub = native([
        {'type': 'text', 'text': '금요일 3시에 치과 약속이 잡힌 것 같아요. 디자인 검토와 30분 겹쳐요.'},
        week,
        buttons,
      ]);
      await pumpApp(t, const Size(410, 760), hub: hub, theme: theme);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/calendar-${theme.name}.png'));
    });
  }

  testWidgets('another day is shown when it is pressed', (t) async {
    await pumpApp(t, const Size(410, 760), hub: native([week]));
    expect(find.text('치과'), findsOneWidget);
    await t.tap(find.descendant(of: find.byType(CalendarBlock), matching: find.text('7')));
    await t.pumpAndSettle();
    expect(find.text('1월 7일 (목)'), findsOneWidget);
    expect(find.text('연차'), findsOneWidget);
    expect(find.text('치과'), findsNothing);
    await t.tap(find.descendant(of: find.byType(CalendarBlock), matching: find.text('5')));
    await t.pumpAndSettle();
    expect(find.text('일정이 없어요'), findsOneWidget);
  });

  for (final (width, scale) in [(320.0, 1.0), (320.0, 2.0), (1080.0, 1.0)]) {
    testWidgets('a week fits at $width, text $scale', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpApp(t, Size(width, 900), hub: native([week]));
      expect(t.takeException(), isNull);
      expect(find.text('치과'), findsOneWidget);
    });
  }
}
