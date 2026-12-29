// Renders the real app with sample data on a phone, an unfolded Fold and a Mac window, for style review.
// Nothing opens on the desktop and no hub is contacted. Not part of `flutter test`. Run:
// flutter test tool/style_review_test.dart --dart-define=OUT_DIR=<output> [--dart-define=ONLY=<part of a name>]
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/network/attachments.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/chat/domain/commands.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/message.dart';
import 'package:modori/features/spaces/domain/spaces.dart';

import '../test/channel_look_test.dart' show LookHub;
import 'package:modori/features/navigation/presentation/channels_screen.dart';

import '../test/commands_test.dart' show sampleCommands;
import '../test/support/fake_hub.dart';

const output = String.fromEnvironment('OUT_DIR');
const only = String.fromEnvironment('ONLY');

const devices = {
  '폰': (Size(390, 844), TargetPlatform.android),
  '펼친폴드': (Size(880, 920), TargetPlatform.android),
  '맥': (Size(1280, 800), TargetPlatform.macOS),
};
const screens = ['대화', '사이드바', '설정', '레시피목록', '레시피상세', '작업', '대화상자', '대화-130', '설정-130', '표와파일', '읽는중', '길게누름', '영상', '알림', '채널목록', '사이드바-알림꺼짐', '채널목록-내림', '채널메뉴', '삭제확인', '순서바꾸기', '삭제한채널', '새설치', '새설치-설정', '아래버튼', '버튼창', '채널목록-130'];

const _code = '''표준 입력에서 줄을 읽어 다시 쓰는 코드예요.

```python
items = ["우유", "달걀", "두부"]
for item in items:
    print(f"- {item}")
```''';

/// The shape a hub with extensions sends, with neutral names.
Assistant sampleAssistant({required bool alerts, bool fresh = false, List<Json> buttons = const []}) => Assistant.fromHub('https://sample.test', const {
  'assistantId': 'sample',
  'name': '구름',
  'address': '선생님',
  'tone': '',
}, [
  for (final (id, name, kind, on, deleted) in [
    if (fresh) ('alerts', '알림', 'alerts', false, false) else ...[
    ('tasks', '작업', 'tasks', true, false),
    ('alerts', '알림', 'alerts', alerts, false),
    ('home', '우리 집', 'screen', true, false),
    ('videos', '짧은 영상', 'forum', true, false),
    ('recipe', '레시피', 'forum', true, false),
    ('notes', '독서 노트', 'chat', true, false),
    ('ledger', '가계부', 'screen', true, false),
    ('trip', '제주 여행', 'screen', true, false),
    ('running', '달리기 기록', 'screen', true, false),
    ('garden', '화분 돌보기', 'screen', true, false),
    ('design', '설계', 'chat', false, false),
    ('hello', '연습 화면', 'screen', false, true),
    ('studio', '지난 전시', 'screen', false, true),
    ('map', '옛 구성도', 'screen', false, true),
    ],
  ])
    <String, dynamic>{
      'id': id,
      'name': name,
      'enabled': on,
      if (deleted) 'deleted': true,
      'channels': kind == 'tasks' ? <String>[] : [id],
      'spaces': kind == 'forum' ? [id] : <String>[],
      'features': kind == 'tasks' ? ['tasks', 'sessions'] : <String>[],
      'surfaces': [
        <String, dynamic>{'kind': kind, 'id': id, 'title': name},
      ],
    },
  const {'id': 'usage', 'name': 'AI 사용량', 'enabled': true, 'surfaces': <Object>[]},
], deletes: true, settings: 1, buttons: buttons);

class SampleHub extends LookHub implements SpaceApi, CommandApi, SessionApi, ScreensApi {
  @override
  Future<Json> screen(String id, {String? cursor}) async => jsonDecode(File('../hub/examples/ledger.json').readAsStringSync());
  @override
  Future<void> screenAction(String id, String action, Json values) async {}

  SampleHub() {
    contract['channels'] = [
      {'id': 'chat', 'title': '구름', 'kind': 'chat'},
      {'id': 'alerts', 'title': '알림', 'kind': 'chat'},
      {'id': 'videos', 'title': '짧은 영상', 'kind': 'forum'},
      {'id': 'recipe', 'title': '레시피', 'kind': 'forum'},
      {'id': 'notes', 'title': '독서 노트', 'kind': 'chat'},
    ];
    final rooms = contract['rooms'] as List;
    rooms.removeWhere((r) => const {'design', 'english', 'sky', 'sea'}.contains(r['id']));
    for (final r in rooms) {
      r.addAll({'typing': false, 'status': null, 'readSeq': 99, 'unreadCount': 0});
    }
    Json copy(String id, String title, String forum) => {...rooms.firstWhere((r) => r['id'] == 'pasta'), 'id': id, 'title': title, 'forum': forum};
    rooms.addAll([copy('egg', '토마토 달걀볶음', 'recipe'), copy('soup', '감자 수프', 'recipe'), copy('rice', '두부 덮밥', 'recipe')]);
    rooms.add({...rooms.firstWhere((r) => r['id'] == 'alerts'), 'id': 'notes', 'title': '독서 노트'});
    rooms.firstWhere((r) => r['id'] == 'chat')['title'] = '구름';
    rooms.firstWhere((r) => r['id'] == 'notes').addAll({'readSeq': 0, 'lastReply': 2, 'unreadCount': 2});
    rooms.firstWhere((r) => r['id'] == 'alerts').addAll({'readSeq': 0, 'lastReply': 3, 'unreadCount': 2});
    final look = contract['looks'] as Map;
    for (final (id, icon) in const [('recipe', 'cooking'), ('videos', 'movie'), ('notes', 'book'), ('home', 'home'), ('trip', 'plane'), ('running', 'dumbbell'), ('garden', 'leaf')]) {
      look[id] = <String, dynamic>{'icon': <String, dynamic>{'name': icon}};
    }
    say([
      (true, '장보기 목록을 파일로 만들어 줘.', null, null),
      (false, '파일로 정리했어요. 빠진 게 있으면 말씀해 주세요.', [('장보기 목록.txt', 'text/plain', 640)], null),
      (true, '항목을 하나씩 출력하는 코드도 보여 줘.', null, null),
      (false, _code, null, null),
      (false, '언제 장보기를 알려 드릴까요?', null, ['오늘 저녁', '내일 아침']),
    ]);
    contract['pages']['pasta'] = {...contract['pages']['chat'], 'messages': <Json>[]};
    for (final id in ['egg', 'soup', 'rice', 'notes', 'videos', 'recipe']) {
      contract['pages'][id] = {'messages': <Json>[], 'more': null};
    }
    _plain();
  }

  // Literals above infer narrower map types than decoded JSON has.
  void _plain() {
    final Json plain = jsonDecode(jsonEncode(contract));
    contract
      ..clear()
      ..addAll(plain);
  }

  void say(List<(bool, String, List<(String, String, int)>?, List<String>?)> lines, {List<Json>? blocks}) {
    final all = <Json>[];
    for (final (i, (mine, text, files, options)) in lines.indexed) {
      all.insert(0, {
        'seq': i + 1,
        'id': 'm${i + 1}',
        'channelId': 'chat',
        'author': mine ? 'owner' : 'engine',
        'text': text,
        'timestamp': '2026-12-11T02:${30 + i}:00.000Z',
        'attachments': [
          for (final (n, (name, type, size)) in (files ?? const []).indexed)
            {'id': 'file-$i-$n', 'filename': name, 'contentType': type, 'size': size},
        ],
        'reactions': <String>[],
        if (options != null) 'question': {'key': 'when', 'options': options, 'other': true, 'multi': false},
        if (blocks != null && i == lines.length - 1) 'blocks': blocks,
      });
    }
    contract['pages']['chat'] = {'messages': all, 'more': null};
    _plain();
  }

  late final docs = List<Json>.from(jsonDecode(jsonEncode(_docs())));

  List<Json> _docs() => [
    for (final d in List<Json>.from(jsonDecode(File('test/fixtures/hub/spaces.json').readAsStringSync())['spaces']))
      d['id'] == 'recipe' ? {
        ...d,
        'posts': _recipes(d['posts'][0]),
        'page': {'total': 4, 'next': null, 'tags': ['양식', '간단', '한식']},
      } : {...d, 'title': '짧은 영상', 'summary': _summary},
  ];

  static const _summary = {
    'title': '발행 요약',
    'groups': [
      {
        'title': '다음 발행',
        'icon': 'calendar',
        'tone': 'link',
        'empty': '예정된 발행이 없어요.',
        'rows': [
          {'title': '겨울 산책 영상', 'value': '12월 12일 18:00'},
          {'title': '눈 오는 날', 'value': '12월 14일 18:00'},
        ],
      },
      {
        'title': '최근 조회',
        'icon': 'trending',
        'tone': 'done',
        'empty': '집계된 영상이 없어요.',
        'rows': [
          {'title': '가을 산책 영상', 'value': '조회 1,204'},
        ],
      },
    ],
    'notes': <Json>[],
  };

  List<Json> _recipes(Json base) => [
    for (final (id, title, tag, time, parts) in const [
      ('pasta', '버섯 크림 파스타', '양식', '20분', '버섯 · 생크림 · 마늘'),
      ('egg', '토마토 달걀볶음', '간단', '10분', '토마토 · 달걀 · 대파'),
      ('soup', '감자 수프', '양식', '30분', '감자 · 양파 · 우유'),
      ('rice', '두부 덮밥', '한식', '15분', '두부 · 간장 · 김'),
    ])
      {
        ...base,
        'id': id,
        'title': title,
        'tags': [tag],
        'image': id,
        'fields': {...base['fields'], 'ingredients': parts, 'duration': time},
        'detail': {
          ...base['detail'],
          'title': title,
          'duration': time,
          'media': {'image': id},
          'caption': '',
          'description': '버섯을 먼저 볶아 향을 낸 뒤 생크림을 넣어 천천히 졸여요.',
          'checked': ['a'],
          'items': [
            for (final (i, text) in const [('a', '버섯 100g'), ('b', '생크림 1컵'), ('c', '파스타 면 160g'), ('d', '마늘 3쪽')]) {'id': i, 'text': text, 'group': ''},
          ],
          'steps': [
            {'text': '넓은 팬에 기름을 두르고 버섯을 노릇하게 볶아요.', 'seconds': 180},
            {'text': '생크림과 마늘을 넣고 약한 불에서 졸여요.'},
            {'text': '삶은 면을 넣고 잘 섞은 뒤 바로 접시에 담아요.'},
          ],
          'tips': '면수를 두 숟가락 남겨 두면 농도를 맞추기 쉬워요.',
        },
      },
  ];

  @override
  Future<List<Space>> spaces() async => docs.map(Space.fromJson).toList();
  @override
  Future<Space> space(String id) async => Space.fromJson(docs.firstWhere((d) => d['id'] == id));
  @override
  Future<Space> updateSpace(String id, String command, Json data) async => space(id);
  @override
  Future<List<ChatCommand>> commands() async => sampleCommands;
  @override
  Future<EngineStatus> engine() async => const EngineStatus(provider: 'anthropic-subscription', model: 'claude-opus-5-5', thinking: 'low');

  @override
  Future<SessionSnapshot> sessions() async => (
    rows: [
      for (final (id, title, step, state, age) in const [
        ('s1', '여행 사진 정리', '앨범 이름을 골라 주세요', SessionState.needsInput, 6),
        ('s2', '독서 노트 옮기기', '본문을 나누고 있어요', SessionState.working, 14),
        ('s3', '뉴스 요약 손보기', '문장을 다듬고 있어요', SessionState.working, 32),
        ('s4', '장보기 목록 정리', '다 끝냈어요', SessionState.done, 50),
      ])
        WorkSession(
          id: id,
          title: title,
          progress: step,
          sessionTitle: null,
          model: 'Opus 5.5',
          startedAt: fixedNow.subtract(Duration(minutes: age + 30)),
          updatedAt: fixedNow.subtract(Duration(minutes: age)),
          state: state,
          pending: false,
          link: Uri.parse('https://app.t3.codes/threads/test/$id'),
        ),
    ],
    disconnected: <String>{},
    archivedIds: <String>{},
  );
}

/// A drawn plate instead of a downloaded photo.
Future<Uint8List> _dish(String id) async {
  final (cloth, food) = switch (id) {
    'egg' => (const Color(0xffd9cdb8), const Color(0xffd8603a)),
    'soup' => (const Color(0xffb9c4b4), const Color(0xfff0d48a)),
    'rice' => (const Color(0xffc9b7a6), const Color(0xfff3ead6)),
    _ => (const Color(0xffcbb9a0), const Color(0xffe9d3a4)),
  };
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(const Rect.fromLTWH(0, 0, 700, 500), Paint()..color = cloth);
  canvas.drawCircle(const Offset(350, 262), 190, Paint()..color = const Color(0x22000000));
  canvas.drawCircle(const Offset(350, 250), 190, Paint()..color = const Color(0xfffbf9f5));
  canvas.drawCircle(const Offset(350, 250), 140, Paint()..color = food);
  for (var i = 0; i < 9; i++) {
    final at = Offset(350 + 92.0 * [1, .6, -.2, -.8, -1, -.5, .2, .8, 0][i], 250 + 92.0 * [0, .7, .9, .5, -.2, -.8, -.9, -.5, 0][i]);
    canvas.drawCircle(at, 15, Paint()..color = i.isEven ? const Color(0xff6f8f4e) : const Color(0xff8a6242));
  }
  final image = await recorder.endRecording().toImage(700, 500);
  return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

Future<Uint8List> sampleFile(Uri url, bool excerpt, int limit) async => url.path.contains('file-')
    ? Uint8List.fromList(utf8.encode('- 우유\n- 달걀\n- 두부\n- 대파\n'))
    : _dish(url.pathSegments.last);

void main() {
  for (final MapEntry(key: device, value: (size, platform)) in devices.entries) {
    for (final theme in [ThemeMode.light, ThemeMode.dark]) {
      for (final (index, screen) in screens.indexed) {
        final name = '$device-${'${index + 1}'.padLeft(2, '0')}-$screen-${theme == ThemeMode.light ? '라이트' : '다크'}';
        if (!name.contains(only)) continue;
        testWidgets(name, (t) async {
          final hub = SampleHub();
          if (screen == '표와파일') {
            hub.say(
              [(true, '이번 주 공부 시간을 정리해 줘.', null, null), (false, '정리했어요.', null, null)],
              blocks: [
                {'type': 'text', 'text': '이번 주는 모두 **7시간**이에요. 지난주보다 한 시간 늘었어요.\n\n> 하루 한 시간이면 충분하다'},
                {
                  'type': 'table',
                  'columns': ['요일', '시간', '내용'],
                  'rows': [['월', 2, '읽기'], ['수', 3, '문제 풀이'], ['금', 2, '복습']],
                },
                {'type': 'bar_chart', 'title': '요일별 시간', 'labels': ['월', '수', '금'], 'values': [2, 3, 2], 'unit': '시간'},
              ],
            );
          }
          if (screen == '읽는중') {
            hub.contract['rooms'].firstWhere((r) => r['id'] == 'chat').addAll({'typing': true, 'status': '장보기 알림 준비 중'});
          }
          await runZoned(() => _capture(t, hub, device, size, theme, screen, name), zoneValues: {AttachmentReader: sampleFile});
        }, variant: TargetPlatformVariant.only(platform));
      }
    }
  }
}

Future<void> _capture(WidgetTester t, SampleHub hub, String device, Size size, ThemeMode theme, String screen, String name) async {
  final mac = device == '맥', phone = device == '폰';
  if (!mac) {
    t.view.padding = t.view.viewPadding = const FakeViewPadding(top: 28, bottom: 16);
  }
  Future<void> load([int times = 6]) async {
    for (var i = 0; i < times; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 120));
    }
  }

  // Widget tests draw shadows as solid blocks by default.
  debugDisableShadows = false;
  final s = await pumpApp(t, size, theme: theme, hub: hub);
  s.assistant.value = sampleAssistant(
    alerts: !screen.endsWith('알림꺼짐'),
    fresh: screen.startsWith('새설치'),
    buttons: const {'아래버튼', '버튼창'}.contains(screen)
        ? const [
            {'id': 'usage'},
            {'id': 'ledger', 'title': '가계부', 'icon': 'payments'},
          ]
        : const [],
  );
  await s.boards.syncSpaces();
  await s.work.syncSessions();
  if (screen.endsWith('130')) s.settings.setFont(130);
  await load();
  Future<void> openSettings() async {
    if (mac) {
      await t.tap(find.byKey(const ValueKey('sidebar-settings')));
    } else {
      if (phone) {
        await t.tap(find.byTooltip('메뉴').first);
        await load();
      }
      await t.tap(find.byTooltip('설정').last, warnIfMissed: false);
    }
  }

  switch (screen) {
    case '알림':
      s.chat.openRoom('alerts');
    case '채널목록' || '채널목록-내림' || '채널목록-130' || '삭제한채널':
      if (phone) {
        await t.tap(find.byTooltip('메뉴').first);
        await load();
      }
      await t.tap(find.byTooltip('채널 관리'));
      await load();
      final list = find.descendant(of: find.byType(ChannelsScreen), matching: find.byType(CustomScrollView));
      if (screen == '채널목록-내림') await t.drag(list, const Offset(0, -120));
      if (screen == '삭제한채널') {
        await t.drag(list, const Offset(0, -400));
        await load();
        await t.tap(find.text('삭제한 채널'));
      }
    case '채널메뉴' || '삭제확인' || '순서바꾸기':
      if (phone) {
        await t.tap(find.byTooltip('메뉴').first);
        await load();
      }
      final row = find.byKey(const ValueKey('channel-notes'));
      mac ? await t.tap(row, buttons: 2) : await t.longPress(row);
      await load();
      if (screen == '삭제확인') await t.tap(find.text('삭제'));
      if (screen == '순서바꾸기') await t.tap(find.text('순서 바꾸기'));
    case '새설치' || '아래버튼' || '버튼창':
      if (phone) await t.tap(find.byTooltip('메뉴').first);
      await load();
      if (screen == '버튼창') await t.tap(find.byKey(const ValueKey('sidebar-ledger')));
    case '사이드바' || '사이드바-알림꺼짐':
      if (phone) await t.tap(find.byTooltip('메뉴').first);
      if (!phone) s.chat.openRoom('notes');
    case '설정' || '설정-130' || '새설치-설정':
      await openSettings();
    case '레시피목록' || '레시피상세':
      s.chat.openRoom('recipe');
      await load();
      if (screen == '레시피상세') s.chat.openRoom('pasta');
    case '영상':
      s.chat.openRoom('videos');
    case '작업':
      s.selectTab(AppTab.tasks);
    case '대화상자':
      await t.tap(find.text('직접 입력'));
    case '읽는중':
      final list = find.byKey(const PageStorageKey('chat'));
      final position = t.state<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable)).first).position;
      position.jumpTo(position.maxScrollExtent * .55);
    case '길게누름':
      final tile = find.byWidgetPredicate((w) => w is MessageTile && w.message.id == 'm5');
      final at = t.getRect(tile).topLeft + const Offset(60, 12);
      mac ? await t.tapAt(at, buttons: 2) : await t.longPressAt(at);
  }
  await load(8);
  final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
  await t.runAsync(() async {
    final image = await layer.toImage(Offset.zero & size, pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory(output).createSync(recursive: true);
    File('$output/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 3));
  debugDisableShadows = true;
}
