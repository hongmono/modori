// Renders the handed-over work on a phone, an unfolded Fold and a Mac window, light and dark.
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
import 'package:modori/features/tasks/domain/tasks.dart';

import '../test/support/fake_hub.dart';
import 'style_review_test.dart' show SampleHub, sampleAssistant, sampleFile;

const output = String.fromEnvironment('OUT_DIR');
const only = String.fromEnvironment('ONLY');

const devices = {
  '폰': (Size(410, 920), TargetPlatform.android),
  '펼친폴드': (Size(880, 900), TargetPlatform.android),
  '맥': (Size(1280, 800), TargetPlatform.macOS),
};
const screens = ['접힘', '펼침', '펼침-많음', '펼침-키보드', '펼침-비서일하는중', '옆패널', '작업', '상세'];

class _Hub extends SampleHub {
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
        if (screen == '옆패널' && device == '폰' || screen == '펼침-키보드' && device == '맥') continue;
        testWidgets(name, (t) async {
          final hub = _Hub()..many = screen == '펼침-많음';
          if (screen == '펼침-비서일하는중') {
            hub.contract['rooms'].firstWhere((r) => r['id'] == 'chat').addAll({'typing': true, 'status': '장보기 알림 준비 중'});
          }
          await runZoned(() => _capture(t, hub, device, size, theme, screen, name), zoneValues: {AttachmentReader: sampleFile});
        }, variant: TargetPlatformVariant.only(platform));
      }
    }
  }
}

Future<void> _capture(WidgetTester t, _Hub hub, String device, Size size, ThemeMode theme, String screen, String name) async {
  final mac = device == '맥';
  if (!mac) t.view.padding = t.view.viewPadding = const FakeViewPadding(top: 28, bottom: 16);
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
  if (screen == '옆패널') {
    if (!mac) s.settings.toggleSidebar();
  } else if (mac && s.settings.profilePanel) {
    s.settings.toggleProfilePanel();
  }
  await load();
  if (screen == '펼침-키보드') {
    t.view.viewInsets = FakeViewPadding(bottom: size.height * .36);
    await load();
  }
  if (screen.startsWith('펼침')) await t.tap(find.byKey(const ValueKey('handoff-line')));
  if (screen == '작업' || screen == '상세') {
    s.selectTab(AppTab.tasks);
    if (screen == '상세') s.work.selectSession('s1');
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
