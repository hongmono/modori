import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:modori/core/assistant.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/features/chat/domain/conversations.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';
import 'support/mock_adapter.dart';

/// [days] from today, at [time] or all day.
String _at(int days, [String? time]) {
  final now = DateTime.now();
  final day = DateTime(now.year, now.month, now.day + days).toIso8601String().split('T').first;
  return time == null ? day : '${day}T$time';
}

Json _plan(
  String id,
  String title, {
  String? due,
  String kind = 'todo',
  String? place,
  String? person,
  String? repeat,
  List<int> before = const [-60],
  bool rings = true,
  String state = 'open',
}) => {
  'id': id,
  'title': title,
  'kind': kind,
  'state': state,
  'due': ?due,
  'place': ?place,
  'person': ?person,
  'repeat': ?repeat,
  'before': due == null ? [] : before,
  'remind': [if (due != null && rings) due],
  'at': {'room': 'english', 'seq': 1},
};

class PlansHub extends ChatHub implements PlansApi, OwnerManagement, ProfileApi {
  final changes = <Json>[];
  bool refuses = false;
  List<Json> open = [
    _plan('c_1', '보고서 보내기', due: _at(-1, '18:00'), rings: false),
    _plan('c_2', '영양제 먹기', due: _at(0, '23:59'), repeat: 'daily', before: [0]),
    _plan('c_3', '치과', due: _at(1, '15:00'), kind: 'appointment', place: '강남역', before: [-1440, -30]),
    _plan('c_4', '저녁 약속', due: _at(4, '19:00'), kind: 'appointment', place: '은하 식당', person: '한별'),
    _plan('c_5', '분리수거', due: _at(5), repeat: 'weekly', before: [-180]),
    _plan('c_6', '여권 갱신', due: _at(40), before: [540]),
    _plan('c_7', '겨울옷 드라이 맡기기'),
  ];
  List<Json> past = [
    _plan('c_8', '팀 회의', due: _at(-2, '10:00'), kind: 'appointment', state: 'cancelled', rings: false),
    _plan('c_9', '택배 보내기', due: _at(-3), state: 'done', rings: false),
  ];

  @override
  Future<Plans> plans() async => Plans({'open': open, 'past': past});

  @override
  Future<void> changePlan(Json change) async {
    if (refuses) throw const HubUnreachable('400');
    changes.add(change);
    if (change['action'] != 'save') open = [...open.where((p) => p['id'] != change['id'])];
  }

  @override
  Future<Assistant> assistant() async => Assistant.fromHub(
    'http://hub.test',
    {'assistantId': 'a', 'name': '모도리', 'address': '사용자님', 'tone': ''},
    [
      {
        'id': 'english',
        'name': '영어 공부',
        'surfaces': [
          {'kind': 'chat', 'id': 'english', 'title': '영어-공부'},
        ],
      },
    ],
    today: 2,
    buttons: const [{'id': 'plans'}, {'id': 'knowledge'}],
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('plans are put under the day they are for', () {
    final now = DateTime(2026, 12, 23, 10);
    Plan plan(String? due) => Plan(_plan('c', due ?? '언제든', due: due));
    final groups = grouped([
      for (final due in [
        '2026-12-22',
        '2026-12-23T09:59',
        '2026-12-23',
        '2026-12-23T10:00',
        '2026-12-24T00:00',
        '2026-12-29',
        '2026-12-30',
        null,
      ])
        plan(due),
    ], now);
    expect({for (final g in groups) g.title: g.plans.length}, {'지난 것': 2, '오늘': 2, '내일': 1, '일주일 안': 1, '그 뒤': 1, '날짜 없음': 1});
    expect(plan('2026-12-25T00:05').detail(now, day: true), '12월 25일(금) 오전 12:05');
    expect(plan('2027-01-01T12:00').detail(now, day: true), '2027년 1월 1일(금) 오후 12:00');
    expect(plan('2026-12-23').detail(now), '');
  });

  test('the client reads them and sends changes to the hub', () async {
    final calls = <String>[];
    final api = HttpHubRepository(
      await mockHub((r) async {
        calls.add('${r.method} ${r.url.path} ${r.body}');
        return http.Response.bytes(
          utf8.encode(
            r.method == 'POST'
                ? '{"ok":true}'
                : jsonEncode({
                    'open': [_plan('c_1', '치과', due: '2026-12-25T15:00')],
                    'past': [],
                  }),
          ),
          200,
        );
      }),
    );
    addTearDown(api.close);
    expect((await api.plans()).open.single.due, DateTime(2026, 12, 25, 15));
    await api.changePlan({'action': 'done', 'id': 'c_1'});
    expect(calls, ['GET /v1/commitments ', 'POST /v1/commitments {"action":"done","id":"c_1"}']);
  });

  final both = TargetPlatformVariant({TargetPlatform.macOS, TargetPlatform.android});

  Future<PlansHub> open(WidgetTester tester, {ThemeMode theme = ThemeMode.light, PlansHub? hub, Future<void> Function()? menu}) async {
    hub ??= PlansHub();
    hub.fillChat(1);
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    final state = await pumpApp(tester, mac ? const Size(1000, 900) : const Size(410, 1400), hub: hub, theme: theme);
    await state.refreshChannels();
    await tester.pumpAndSettle();
    if (!mac) {
      await tester.tap(find.byTooltip('메뉴'));
      await tester.pumpAndSettle();
    }
    expect(find.bySemanticsLabel(RegExp('오늘 할 일 2개')), findsOneWidget);
    expect(find.byKey(const ValueKey('sidebar-knowledge')), findsNothing);
    await menu?.call();
    await tester.tap(find.byKey(const ValueKey('sidebar-plans')));
    await tester.pumpAndSettle();
    return hub;
  }

  Finder key(String id) => find.byKey(ValueKey(id));
  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  testWidgets('ticks off, ends and deletes', (tester) async {
    final hub = await open(tester);
    for (final title in ['지난 것', '오늘', '내일', '일주일 안', '그 뒤', '날짜 없음']) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('오후 3:00 · 강남역'), findsOneWidget);
    expect(find.text('팀 회의'), findsNothing);
    await tap(tester, key('plan-done-c_1'));
    expect(hub.changes.removeLast(), {'action': 'done', 'id': 'c_1'});
    expect(find.text('지난 것'), findsNothing);

    hub.refuses = true;
    await tap(tester, key('plan-done-c_7'));
    expect(find.textContaining('저장하지 못했어요'), findsOneWidget);
    expect(find.text('겨울옷 드라이 맡기기'), findsOneWidget);
    hub.refuses = false;

    await tap(tester, key('plan-c_2'));
    expect(find.text('이번 것 완료'), findsOneWidget);
    await tap(tester, find.text('되풀이 끝내기'));
    expect(hub.changes.removeLast(), {'action': 'cancel', 'id': 'c_2'});
    await tap(tester, key('plan-c_3'));
    await tap(tester, key('plan-delete'));
    await tap(tester, key('plan-delete-yes'));
    expect(hub.changes.removeLast(), {'action': 'delete', 'id': 'c_3'});

    await tap(tester, key('plans-past'));
    expect(find.text('팀 회의  취소됨', findRichText: true), findsOneWidget);
    await tap(tester, key('plan-c_8'));
    await tap(tester, key('plan-reopen'));
    expect(hub.changes.removeLast(), {'action': 'reopen', 'id': 'c_8'});
  }, variant: both);

  testWidgets('a change sends only what the owner changed', (tester) async {
    final hub = await open(tester);
    // Late, and still it gets another name.
    await tap(tester, key('plan-c_1'));
    await tester.enterText(key('plan-title'), '보고서 다시 보내기');
    await tap(tester, key('plan-save'));
    expect(hub.changes.removeLast(), {
      'action': 'save',
      'id': 'c_1',
      'title': '보고서 다시 보내기',
      'place': '',
      'person': '',
      'before': [-60],
    });
    // Two reminders set in the chat stay as they are.
    await tap(tester, key('plan-c_3'));
    expect(find.text('대화에서 정한 때 2번'), findsOneWidget);
    await tester.enterText(key('plan-place'), '역삼역');
    await tap(tester, key('plan-save'));
    expect(hub.changes.removeLast(), {'action': 'save', 'id': 'c_3', 'title': '치과', 'place': '역삼역', 'person': ''});
    // Without its time it is for the whole day, with a reminder that fits.
    await tap(tester, key('plan-c_4'));
    await tap(tester, key('plan-time-clear'));
    expect(find.text('그날 오전 9시'), findsOneWidget);
    await tap(tester, key('plan-repeat'));
    await tap(tester, find.text('매달').last);
    await tap(tester, key('plan-save'));
    expect(hub.changes.removeLast(), {
      'action': 'save',
      'id': 'c_4',
      'title': '저녁 약속',
      'place': '은하 식당',
      'person': '한별',
      'due': _at(4),
      'repeat': 'monthly',
      'before': [540],
    });
  }, variant: both);

  testWidgets('adds one with a day and a time', (tester) async {
    final hub = await open(tester);
    await tap(tester, key('plan-add'));
    await tap(tester, key('plan-save'));
    expect(hub.changes, isEmpty);
    await tester.enterText(key('plan-title'), '산책');
    expect(key('plan-time'), findsNothing);
    await tap(tester, key('plan-date'));
    await tap(tester, find.text('확인'));
    await tap(tester, key('plan-time'));
    await tap(tester, find.text('확인'));
    // Nine in the morning of today: an hour before is over in any case, or will be said.
    expect(find.text('1시간 전'), findsOneWidget);
    final over = DateTime.now().hour >= 8;
    expect(find.textContaining('이미 지나서'), over ? findsOneWidget : findsNothing);
    hub.refuses = true;
    await tap(tester, key('plan-save'));
    expect(find.byKey(const ValueKey('plan-title')), findsOneWidget);
    hub.refuses = false;
    await tap(tester, key('plan-save'));
    expect(hub.changes.single, {
      'action': 'save',
      'kind': 'appointment',
      'title': '산책',
      'place': '',
      'person': '',
      'due': _at(0, '09:00'),
      'before': [-60],
    });
  }, variant: both);

  testWidgets('the origin opens in its channel', (tester) async {
    final hub = await open(tester);
    await tap(tester, key('plan-c_4'));
    await tap(tester, find.text('원래 대화 보기'));
    expect(key('plan-add'), findsNothing);
    expect(hub.loads.last, 'english');
  }, variant: both);

  testWidgets('an empty list says how it fills', (tester) async {
    final hub = PlansHub()
      ..open = []
      ..past = [];
    await open(tester, hub: hub);
    expect(find.textContaining('대화에서 말하면'), findsOneWidget);
  });

  // MODORI_SHOTS=<folder> saves pictures of the screens to look at.
  final shots = Platform.environment['MODORI_SHOTS'];
  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets(
      'pictures ${theme.name}',
      (tester) async {
        Future<void> shot(String name) =>
            expectLater(find.byType(MaterialApp), matchesGoldenFile('$shots/$name-${defaultTargetPlatform.name}-${theme.name}.png'));
        await open(tester, theme: theme, menu: () => shot('plans-menu'));
        await shot('plans');
        await tap(tester, key('plan-c_4'));
        await shot('plans-edit');
      },
      variant: both,
      skip: shots == null,
    );
  }
}
