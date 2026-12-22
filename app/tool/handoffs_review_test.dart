// Renders the handed-over work with the day beside it, the sidebar's buttons and what they open,
// on every kind of device, light and dark.
// Nothing opens on the desktop and no hub is contacted. Not part of `flutter test`. Run:
// flutter test tool/handoffs_review_test.dart --dart-define=OUT_DIR=<output> [--dart-define=ONLY=<part of a name>]
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/network/attachments.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/settings/domain/settings.dart';
import 'package:modori/features/settings/presentation/server_update.dart';
import 'package:modori/features/tasks/domain/tasks.dart';

import '../test/support/fake_hub.dart';
import 'style_review_test.dart' show SampleHub, sampleAssistant, sampleFile;

const output = String.fromEnvironment('OUT_DIR');
const only = String.fromEnvironment('ONLY');

const devices = {
  '폰': (Size(410, 920), TargetPlatform.android),
  '아이폰': (Size(390, 844), TargetPlatform.iOS),
  '가로폰': (Size(920, 410), TargetPlatform.android),
  '펼친폴드': (Size(880, 900), TargetPlatform.android),
  '맥': (Size(1280, 800), TargetPlatform.macOS),
  '좁은맥': (Size(860, 640), TargetPlatform.macOS),
  '윈도': (Size(1280, 800), TargetPlatform.windows),
  '리눅스': (Size(1280, 800), TargetPlatform.linux),
};
const screens = ['패널', '패널-많음', '펼침', '비서일하는중', '사이드바', '허브상태', '사용량', '상세'];

class _Hub extends SampleHub implements TodayApi, MachineApi, QuotaApi, ServerUpdates {
  @override
  Future<Today> today() async => Today(
    events: [
      TodayEvent(title: '치과 예약', at: fixedNow.add(const Duration(hours: 2)), place: '시청역 2번 출구'),
      TodayEvent(title: '저녁 약속', at: fixedNow.add(const Duration(hours: 6)), link: Uri.parse('https://cal.example/1')),
      TodayEvent(title: '분기 회고', at: fixedNow.add(const Duration(hours: 23))),
    ],
    notices: [
      MissedNotice(title: '계약서 검토를 부탁받았어요', text: '금요일까지 답장이 필요해요', source: '메일', at: fixedNow.subtract(const Duration(minutes: 40)), link: Uri.parse('https://mail.example/1')),
      MissedNotice(title: '하늘 님이 약속 시간을 물었어요', source: '카카오톡', at: fixedNow.subtract(const Duration(hours: 3))),
    ],
  );
  @override
  Future<HubMachine?> machine() async => HubMachine(
    name: 'mini.local',
    os: 'macOS 27.2',
    chip: 'Apple M6',
    cores: 12,
    cpu: 38,
    memory: (used: 21 << 30, total: 32 << 30),
    disk: (used: 463000000000, total: 494000000000),
    temperature: 61,
    startedAt: fixedNow.subtract(const Duration(days: 7, hours: 16)),
  );
  @override
  Future<Usage> usage() async => Usage.fromJson({
    'stale': false,
    'five': {'pct': 0},
    'week': {'pct': 0},
    'providers': [
      for (final (id, five, week) in [('claude', null, 62), ('codex', 80, 41), ('agy', 98, 8)])
        {
          'id': id,
          'at': fixedNow.toIso8601String(),
          'five': {'remaining': five, 'resetsAt': '2026-12-11T06:00:00.000Z'},
          'week': {'remaining': week, 'resetsAt': '2026-12-14T06:00:00.000Z'},
        },
    ],
  });
  @override
  Future<Map<String, dynamic>?> serverUpdate({String? version}) async => {'managed': true, 'version': '0.2.22', 'latest': '0.2.23', 'phase': 'idle'};
  bool many = false;

  @override
  Future<SessionSnapshot> sessions() async => (
    rows: [
      for (final (id, title, source, step, waiting, state, age, stale) in [
        ('s1', '여행 사진 정리', '사진 도우미', '앨범 이름을 골라 주세요', null, SessionState.needsInput, 6, false),
        ('s2', '독서 노트 옮기기', '글 도우미', '셋째 장을 나누고 있어요', null, SessionState.working, 2, false),
        ('s3', '가계부 화면 손보기', '코드 도우미', '', '자동 시험', SessionState.waiting, 14, false),
        ('s4', '뉴스 요약 손보기', '글 도우미', '문장을 다듬고 있어요', null, SessionState.working, 38, true),
        if (many)
          for (var i = 0; i < 6; i++) ('m$i', '레시피 ${i + 1}쪽 옮기기', '글 도우미', '사진을 맞추고 있어요', null, SessionState.working, 20 + i, false),
        ('s9', '장보기 목록 정리', '글 도우미', '다 끝냈어요', null, SessionState.done, 50, false),
      ])
        WorkSession(
          id: id,
          title: title,
          progress: step,
          sessionTitle: null,
          model: null,
          source: source,
          waitingOn: waiting,
          startedAt: fixedNow.subtract(Duration(minutes: age + 30)),
          updatedAt: fixedNow.subtract(Duration(minutes: age)),
          progressAt: fixedNow.subtract(Duration(minutes: age)),
          state: state,
          pending: false,
          stale: stale,
          origin: id == 's1' ? const WorkOrigin(room: 'chat', seq: 1, text: '여행 사진을 날짜별로 정리해 줘.') : null,
          link: Uri.parse('https://work.example/$id'),
        ),
    ],
    disconnected: <String>{},
    archivedIds: <String>{},
  );
}

void main() {
  for (final MapEntry(key: device, value: (size, platform)) in devices.entries) {
    for (final theme in [ThemeMode.light, ThemeMode.dark]) {
      for (final (index, screen) in screens.indexed) {
        final name = '$device-${index + 1}-$screen-${theme == ThemeMode.light ? '밝게' : '어둡게'}';
        if (!name.contains(only)) continue;
        // A phone on its side has no way to the work.
        if (device == '가로폰' && (screen.startsWith('패널') || screen == '펼침')) continue;
        testWidgets(name, (t) async {
          final hub = _Hub()..many = screen == '패널-많음';
          if (screen == '비서일하는중') {
            hub.contract['rooms'].firstWhere((r) => r['id'] == 'chat').addAll({'typing': true, 'status': '장보기 알림 준비 중'});
          }
          await runZoned(() => _capture(t, hub, platform, size, theme, screen, name), zoneValues: {AttachmentReader: sampleFile});
        }, variant: TargetPlatformVariant.only(platform));
      }
    }
  }
}

Future<void> _capture(WidgetTester t, _Hub hub, TargetPlatform platform, Size size, ThemeMode theme, String screen, String name) async {
  final phone = platform == TargetPlatform.android || platform == TargetPlatform.iOS;
  if (phone) t.view.padding = t.view.viewPadding = const FakeViewPadding(top: 28, bottom: 16);
  Future<void> load([int times = 6]) async {
    for (var i = 0; i < times; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 120));
    }
  }

  debugDisableShadows = false;
  final s = await pumpApp(t, size, theme: theme, hub: hub);
  s.assistant.value = sampleAssistant(alerts: true);
  await s.boards.syncSpaces();
  await s.work.syncSessions();
  await load();
  Future<void> tap(Finder f) async {
    await t.tap(f.hitTestable().first);
    await load();
  }

  if (screen.startsWith('패널') || screen == '펼침') {
    if (find.byKey(const ValueKey('tasks-panel-body')).evaluate().isEmpty) {
      final badge = find.byKey(const ValueKey('tasks-badge'));
      await tap(badge.evaluate().isEmpty ? find.byKey(const ValueKey('tasks-button')) : badge);
    }
    if (screen == '펼침') await tap(find.byKey(const ValueKey('tasks-row-s2')));
  }
  if (const {'사이드바', '허브상태', '사용량'}.contains(screen)) {
    final settings = find.byKey(const ValueKey('sidebar-settings'));
    if (settings.hitTestable().evaluate().isEmpty) await tap(find.byTooltip('메뉴'));
    if (screen != '사이드바') await tap(find.byKey(ValueKey(screen == '허브상태' ? 'sidebar-hub' : 'sidebar-usage')));
  }
  if (screen == '상세') {
    s.selectTab(AppTab.tasks);
    s.work.selectSession('s1');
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
  s.container.invalidate(serverUpdateProvider);
  await t.pump(const Duration(seconds: 3));
  debugDisableShadows = true;
}
