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

Json _fact(String id, String field, String value, {bool private = false, int? age, String? until}) => {
  'id': id,
  'field': field,
  'value': value,
  'since': '2026-12-01',
  'private': private,
  'said': true,
  'age': ?age,
  'until': ?until,
  'at': {'room': 'english', 'seq': 1},
};

class KnowledgeHub extends ChatHub implements KnowledgeApi, OwnerManagement, ProfileApi {
  final changes = <Json>[];
  bool refuses = false;
  List<Json> waiting = [
    {'id': 'f_9', 'field': 'job', 'value': '제빵사', 'since': '2026-12-10', 'private': false, 'said': false, 'person': 'owner', 'name': '김하늘'},
    {
      'id': 'm_9',
      'text': '사용자는 아침에 산책하는 것을 좋아하는 것 같다.',
      'since': '2026-12-10',
      'said': false,
      'at': {'room': 'english', 'seq': 1},
    },
  ];

  @override
  Future<Knowledge> knowledge({String query = ''}) async => Knowledge({
    'me': {
      'id': 'owner',
      'name': '김하늘',
      'relation': '',
      'facts': [
        _fact('f_3', 'likes', '바다 수영'),
        _fact('f_1', 'birthday', '1994-03-04', age: 32),
        _fact('f_2', 'home_address', '별빛시 달빛로 1', private: true),
        _fact('f_4', 'job', '요리사', until: '2026-11-30'),
      ],
    },
    'people': [
      {
        'id': 'p_1',
        'name': '한별',
        'relation': '동생',
        'facts': [_fact('f_5', 'allergy', '땅콩'), _fact('f_6', 'phone', '02-000-0000', private: true)],
      },
      {'id': 'p_2', 'name': '이슬', 'relation': '회사 동료', 'facts': []},
    ],
    'waiting': waiting,
    'memories': [
      if (query.isNotEmpty)
        for (final m in past)
          if ('${m['text']}'.contains(query)) m,
    ],
    'kinds': {'event': past.length, 'preference': 1},
  });

  /// 250 of them, over some months.
  final past = <Json>[
    {'id': 'm_1', 'text': '가을에 부산 바다로 여행을 다녀왔다.', 'since': '2026-12-02', 'said': true},
    {'id': 'm_2', 'text': '이슬과 새로 생긴 국숫집에서 점심을 먹었다.', 'since': '2026-12-01', 'said': true},
    {'id': 'm_3', 'text': '한별이 이사하는 것을 도왔다.', 'since': '2026-11-21', 'said': true},
    for (var i = 4; i <= 250; i++) {'id': 'm_$i', 'text': '지난 일 $i', 'since': '2026-${10 - i ~/ 30}-10', 'said': true},
  ];
  final pages = <(String, int)>[];

  @override
  Future<({List<Known> items, int? more})> memoriesOf(String kind, {int skip = 0}) async {
    pages.add((kind, skip));
    if (kind == 'preference') {
      return (
        items: [
          Known({'id': 'm_p', 'text': '여행은 사람이 적은 평일에 가는 편이다.', 'since': '2026-12-03', 'said': true}),
        ],
        more: null,
      );
    }
    return (items: [for (final m in past.skip(skip).take(100)) Known(m)], more: skip + 100 < past.length ? skip + 100 : null);
  }

  @override
  Future<void> changeKnowledge(Json change) async {
    if (refuses) throw const HubUnreachable('400');
    changes.add(change);
    if (change['action'] == 'delete') past.removeWhere((m) => m['id'] == change['id']);
    waiting = [
      for (final w in waiting)
        if (w['id'] != change['id']) w,
    ];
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
      {'id': 'library', 'name': '기억', 'surfaces': []},
    ],
    waiting: waiting.length,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('birthdays are read and written the way people say them', () {
    for (final (typed, value, shown) in [
      ('1994년 3월 4일', '1994-03-04', '1994년 3월 4일'),
      ('1994-03-04', '1994-03-04', '1994년 3월 4일'),
      ('1994.3.4', '1994-03-04', '1994년 3월 4일'),
      ('3월 4일', '--03-04', '3월 4일'),
      ('2월 29일', '--02-29', '2월 29일'),
      ('음력 1960년 2월 30일', 'lunar:1960-02-30', '음력 1960년 2월 30일'),
    ]) {
      expect(birthdayValue(typed), value);
      expect(birthdayText(value), shown);
      expect(birthdayValue(shown), value);
    }
    for (final wrong in ['', '봄', '2월 30일', '1995년 2월 29일', '13월 1일', '음력 3월 4일']) {
      expect(birthdayValue(wrong), isNull, reason: wrong);
    }
    expect(fieldName('shoe_size'), 'shoe size');
  });

  test('the client asks for pages and sends changes to the hub', () async {
    final calls = <String>[];
    final api = HttpHubRepository(
      await mockHub((r) async {
        final asked = [for (final e in r.url.queryParameters.entries) '${e.key}=${e.value}']..sort();
        calls.add('${r.method} ${r.url.path} $asked ${r.body}');
        if (r.method == 'POST') return http.Response('{"ok":true}', 200);
        return http.Response.bytes(
          utf8.encode(
            '{"me":{"id":"owner","name":"","relation":"","facts":[]},"people":[],"waiting":[],"memories":[],"kinds":{"event":3},"more":100}',
          ),
          200,
        );
      }),
    );
    addTearDown(api.close);
    final all = await api.knowledge(query: '바다 & 산');
    expect((all.me.owner, all.kinds['event'], all.kinds['note']), (true, 3, 0));
    expect((await api.memoriesOf('event', skip: 100)).more, 100);
    await api.changeKnowledge({'action': 'confirm', 'id': 'f_1'});
    expect(calls, [
      'GET /v1/knowledge [q=바다 & 산] ',
      'GET /v1/knowledge [kind=event, skip=100] ',
      'POST /v1/knowledge [] {"action":"confirm","id":"f_1"}',
    ]);
  });

  final both = TargetPlatformVariant({TargetPlatform.macOS, TargetPlatform.android});

  Future<KnowledgeHub> open(WidgetTester tester, {ThemeMode theme = ThemeMode.light, Future<void> Function()? menu}) async {
    final hub = KnowledgeHub()..fillChat(1);
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    final state = await pumpApp(tester, mac ? const Size(1000, 900) : const Size(410, 1400), hub: hub, theme: theme);
    await state.refreshChannels();
    await tester.pumpAndSettle();
    if (!mac) {
      await tester.tap(find.byTooltip('메뉴'));
      await tester.pumpAndSettle();
    }
    expect(find.text('기억 보기'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('확인할 기억 2개')), findsOneWidget);
    await menu?.call();
    await tester.tap(find.byKey(const ValueKey('sidebar-knowledge')));
    await tester.pumpAndSettle();
    return hub;
  }

  Future<void> back(WidgetTester tester) async {
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  testWidgets('shows, hides, corrects, ends and deletes what is known', (tester) async {
    final hub = await open(tester);
    // The index shows no private value, only that it is there.
    expect(find.text('1994년 3월 4일 (만 32세)'), findsOneWidget);
    expect(find.text('집 주소'), findsOneWidget);
    expect(find.byKey(const ValueKey('category-health')), findsNothing);
    await tap(tester, find.byKey(const ValueKey('category-contact')));
    expect(find.text('별빛시 달빛로 1'), findsNothing);
    await tap(tester, find.text('보기'));
    expect(find.text('별빛시 달빛로 1'), findsOneWidget);
    expect(find.text('요리사'), findsNothing);
    await back(tester);
    await tap(tester, find.byKey(const ValueKey('category-basic')));
    await tap(tester, find.byKey(const ValueKey('knowledge-past')));
    expect(find.text('요리사'), findsOneWidget);

    await tap(tester, find.byKey(const ValueKey('known-f_1')));
    await tester.enterText(find.byKey(const ValueKey('known-value')), '봄');
    await tap(tester, find.byKey(const ValueKey('known-save')));
    expect(hub.changes, isEmpty);
    await tester.enterText(find.byKey(const ValueKey('known-value')), '음력 1994년 3월 4일');
    await tap(tester, find.byKey(const ValueKey('known-save')));
    expect(hub.changes.removeLast(), {'action': 'correct', 'id': 'f_1', 'value': 'lunar:1994-03-04'});

    await back(tester);
    await tap(tester, find.byKey(const ValueKey('category-taste')));
    expect(find.text('여행은 사람이 적은 평일에 가는 편이다.'), findsOneWidget);
    expect(find.text('2026년 12월'), findsNothing);
    await tap(tester, find.byKey(const ValueKey('known-f_3')));
    await tap(tester, find.byKey(const ValueKey('known-end')));
    expect(hub.changes.removeLast(), {'action': 'end', 'id': 'f_3'});

    await tap(tester, find.text('추가'));
    hub.refuses = true;
    await tester.enterText(find.byKey(const ValueKey('known-value')), '비밀번호는 abcd');
    await tap(tester, find.byKey(const ValueKey('known-save')));
    expect(find.textContaining('비밀번호, 주민등록번호, 카드 번호는 저장하지 않아요'), findsOneWidget);
  }, variant: both);

  testWidgets('memories come by month and page by page', (tester) async {
    final hub = await open(tester);
    expect(find.text('250'), findsOneWidget);
    final top = tester.getTopLeft(find.byType(AppBar).last).dy;
    await tap(tester, find.byKey(const ValueKey('memories-event')));
    expect(tester.getTopLeft(find.byType(AppBar).last).dy, top);
    expect(find.text('2026년 12월'), findsOneWidget);
    expect(find.text('2026년 11월'), findsOneWidget);
    expect(hub.pages, [('event', 0)]);
    for (var i = 0; i < 60; i++) {
      await tester.drag(find.byType(ListView).last, const Offset(0, -600));
      await tester.pumpAndSettle();
    }
    expect(find.text('지난 일 250'), findsOneWidget);
    expect(hub.pages, [('event', 0), ('event', 100), ('event', 200)]);

    // Deleting one keeps the place.
    await tap(tester, find.byKey(const ValueKey('known-m_249')));
    await tap(tester, find.byKey(const ValueKey('known-remove')));
    expect(hub.changes, isEmpty);
    await tap(tester, find.byKey(const ValueKey('known-delete')));
    expect(hub.changes.single, {'action': 'delete', 'id': 'm_249'});
    expect(find.text('지난 일 249'), findsNothing);
    expect(find.text('지난 일 250'), findsOneWidget);
  }, variant: both);

  testWidgets('search looks into facts, people and memories but not into hidden values', (tester) async {
    await open(tester);
    Future<void> search(String text) async {
      await tester.enterText(find.byKey(const ValueKey('knowledge-search')), text);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
    }

    await search('바다');
    expect(find.text('바다 수영'), findsOneWidget);
    expect(find.text('가을에 부산 바다로 여행을 다녀왔다.'), findsOneWidget);
    expect(find.text('한별'), findsNothing);
    await search('땅콩');
    expect(find.textContaining('한별', findRichText: true), findsOneWidget);
    await search('달빛로');
    expect(find.text("'달빛로'에 맞는 기억이 없어요"), findsOneWidget);
    await search('주소');
    expect(find.text('••••••'), findsOneWidget);
  }, variant: both);

  testWidgets('a guess is confirmed, corrected or refused, and the count follows', (tester) async {
    final hub = await open(tester);
    await tap(tester, find.text('확인할 기억 2개'));
    expect(find.text('나 · 직업'), findsOneWidget);
    await tap(tester, find.text('맞아요').first);
    expect(hub.changes.removeLast(), {'action': 'confirm', 'id': 'f_9'});
    expect(find.text('제빵사'), findsNothing);
    await tap(tester, find.text('고치기'));
    expect(find.byKey(const ValueKey('known-remove')), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('known-value')), '사용자는 저녁에 산책한다.');
    await tap(tester, find.byKey(const ValueKey('known-save')));
    expect(hub.changes.removeLast(), {'action': 'correct', 'id': 'm_9', 'value': '사용자는 저녁에 산책한다.'});
    expect(find.text('모두 확인했어요.'), findsOneWidget);
    await back(tester);
    expect(find.textContaining('확인할 기억'), findsNothing);
  }, variant: both);

  testWidgets('a person has a page of their own', (tester) async {
    final hub = await open(tester);
    await tap(tester, find.byKey(const ValueKey('knowledge-people')));
    await tap(tester, find.byKey(const ValueKey('person-p_1')));
    await tap(tester, find.byTooltip('이름과 관계 고치기'));
    await tester.enterText(find.byKey(const ValueKey('person-relation')), '막냇동생');
    await tap(tester, find.byKey(const ValueKey('person-save')));
    expect(hub.changes.removeLast(), {'action': 'correct', 'id': 'p_1', 'value': '한별', 'relation': '막냇동생'});
    await tap(tester, find.byKey(const ValueKey('person-forget')));
    await tap(tester, find.byKey(const ValueKey('known-delete')));
    expect(hub.changes.removeLast(), {'action': 'delete', 'id': 'p_1'});
    expect(find.byKey(const ValueKey('person-forget')), findsNothing);
    await tap(tester, find.text('사람 추가'));
    await tester.enterText(find.byKey(const ValueKey('person-name')), '새벽');
    await tap(tester, find.byKey(const ValueKey('person-save')));
    expect(hub.changes.removeLast(), {'action': 'add', 'value': '새벽'});
  }, variant: both);

  testWidgets('the origin opens in its channel', (tester) async {
    final hub = await open(tester);
    await tap(tester, find.byKey(const ValueKey('category-taste')));
    await tap(tester, find.byKey(const ValueKey('known-f_3')));
    await tap(tester, find.text('원래 대화 보기'));
    expect(find.byKey(const ValueKey('knowledge-search')), findsNothing);
    expect(hub.loads.last, 'english');
  }, variant: both);

  testWidgets('settings lead to the same screen', (tester) async {
    final hub = KnowledgeHub()..fillChat(1);
    final state = await pumpApp(tester, const Size(410, 1400), hub: hub);
    await state.refreshChannels();
    await tester.tap(find.byTooltip('메뉴'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('설정'));
    await tester.pumpAndSettle();
    await tap(tester, find.text('나에 대해 아는 것'));
    expect(find.byKey(const ValueKey('knowledge-search')), findsOneWidget);
  });

  // MODORI_SHOTS=<folder> saves pictures of the screens to look at.
  final shots = Platform.environment['MODORI_SHOTS'];
  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets(
      'pictures ${theme.name}',
      (tester) async {
        Future<void> shot(String name) =>
            expectLater(find.byType(MaterialApp), matchesGoldenFile('$shots/$name-${defaultTargetPlatform.name}-${theme.name}.png'));
        await open(tester, theme: theme, menu: () => shot('menu'));
        await shot('all');
        await tap(tester, find.byKey(const ValueKey('category-taste')));
        await shot('taste');
        await back(tester);
        await tap(tester, find.byKey(const ValueKey('memories-event')));
        await shot('events');
        await back(tester);
        await tap(tester, find.byKey(const ValueKey('knowledge-people')));
        await shot('people');
      },
      variant: both,
      skip: shots == null,
    );
  }
}
