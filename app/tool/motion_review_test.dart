// Renders every frame of the app's larger movements with sample data, to look at them one by one or as a film.
// No hub is contacted. Not part of `flutter test`. Run:
// flutter test tool/motion_review_test.dart --dart-define=OUT_DIR=<output> [--dart-define=ONLY=<part of a name>]
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:modori/core/network/attachments.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/dialog.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/notice.dart';
import 'package:modori/features/chat/domain/commands.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/chat.dart';
import 'package:modori/features/chat/presentation/composer_files.dart';
import 'package:modori/features/plans/presentation/plans.dart';

import '../test/commands_test.dart' show sampleCommands;
import '../test/support/fake_hub.dart';
import 'style_review_test.dart' show SampleHub, devices, only, output, sampleAssistant, sampleFile;

class _Hub extends SampleHub implements PlansApi {
  bool unreachable = false;
  Completer<Plans> answer = Completer();

  _Hub() {
    final page = contract['pages']['chat'] as Map;
    contract['pages']['notes'] = jsonDecode(jsonEncode({
      ...page,
      'messages': [
        for (final (i, text) in ['이번 달에 읽은 책은 세 권이에요.', '두 번째 책의 메모를 정리했어요.\n\n- 천천히 읽기\n- 한 장에 한 줄 남기기'].indexed)
          {...(page['messages'] as List).last as Map, 'id': 'n${2 - i}', 'seq': 2 - i, 'channelId': 'notes', 'author': 'engine', 'text': text},
      ],
    }));
  }

  static ChatCommand _skill(String name, String about) => ChatCommand('스킬', '/$name', name, about, insert: '$name 스킬 써서 ');
  @override
  Future<List<ChatCommand>> commands() async => [
    ...sampleCommands.take(3),
    _skill('frontend', '화면을 만들고 다듬기'),
    _skill('copyedit', 'frontend 화면의 글까지 고치기'),
    _skill('my-frontend', '연습용 화면 만들기'),
    _skill('그리기', '수채화로 만들기'),
    _skill('요약', '긴 글을 짧게 줄이기'),
  ];

  @override
  Future<RoomDirectory> directory() async => unreachable ? throw const HubUnreachable('허브에 연결할 수 없어요.') : super.directory();
  @override
  Future<Plans> plans() => answer.future;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Film {
  Film(this.t, this.size, this.name);
  final WidgetTester t;
  final Size size;
  final String name;
  var _n = 0;

  Future<void> load([int times = 6]) async {
    for (var i = 0; i < times; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 120));
    }
  }

  Future<void> frame() async {
    final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
    await t.runAsync(() async {
      final image = await layer.toImage(Offset.zero & size, pixelRatio: size.width > 1000 ? 1 : 1.5);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory('$output/$name')..createSync(recursive: true);
      File('${dir.path}/${'${_n++}'.padLeft(3, '0')}.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  /// One picture each 20 ms: the first is what was there before [change].
  Future<void> roll(FutureOr<void> Function() change, {int ms = 360}) async {
    await frame();
    await change();
    await t.pump();
    for (var at = 0; at <= ms; at += 20) {
      await frame();
      await t.pump(const Duration(milliseconds: 20));
    }
    await load(4);
  }
}

final _draft = find.byKey(const ValueKey('draft'));

/// Types [marked] with the caret at its `|`.
Future<void> _type(WidgetTester t, String marked) async {
  await t.showKeyboard(_draft);
  t.testTextInput.updateEditingValue(
    TextEditingValue(text: marked.replaceFirst('|', ''), selection: TextSelection.collapsed(offset: marked.indexOf('|'))),
  );
}

void main() {
  final scenes = <String, Future<void> Function(Film, AppState, _Hub)>{
    '1-채널': (f, s, hub) => f.roll(() => s.chat.openRoom('notes')),
    '1-목록과글': (f, s, hub) async {
      s.chat.openRoom('recipe');
      await f.load();
      await f.roll(() => s.chat.openRoom('pasta'));
      await f.roll(() => s.chat.backToParent());
    },
    '2-인용과첨부': (f, s, hub) async {
      await f.roll(() => s.chat.replyTo(s.chat.messages.first));
      await f.roll(() => s.chat.attach([LocalAttachment(XFile('/cache/장보기 목록.pdf'))]));
      await f.roll(() => s.chat.removeAttachment(0));
      await f.roll(() => s.chat.replyTo(null));
    },
    '2-연결안됨': (f, s, hub) async {
      hub.unreachable = true;
      await f.roll(() => s.chat.syncChat(force: true));
      hub.unreachable = false;
      await f.roll(() => s.chat.syncChat(force: true));
    },
    '3-약속': (f, s, hub) async {
      Navigator.of(f.t.element(find.byType(Composer)))
          .push<void>(MaterialPageRoute(builder: (_) => const PlansScreen()))
          .ignore();
      await f.load();
      await f.roll(() => hub.answer.complete(Plans({
        'open': [
          for (final (i, title) in ['장보기', '여행 준비물 챙기기', '운동하기'].indexed)
            {'id': 'c$i', 'title': title, 'kind': 'todo', 'state': 'open', 'before': [], 'remind': []},
        ],
        'past': [],
      })));
    },
    '4-알림말': (f, s, hub) async {
      final at = f.t.element(find.byType(Composer));
      await f.roll(() => showNotice(at, '파일을 저장했어요.'));
      await f.t.pump(const Duration(milliseconds: 3240));
      await f.roll(() {}, ms: 280);
    },
    '4-시트위알림말': (f, s, hub) async {
      final at = f.t.element(find.byType(Composer));
      if (isMac) {
        openDialog<void>(
          context: at,
          builder: (c) => const ModoriDialog(title: Text('이름 바꾸기'), actions: [], content: SizedBox(height: 260)),
        ).ignore();
      } else {
        showModalBottomSheet<void>(
          context: at,
          sheetAnimationStyle: Motion.sheet(at),
          builder: (_) => const SizedBox(height: 320, child: Center(child: Text('시트'))),
        ).ignore();
      }
      await f.load();
      await f.roll(() => showNotice(at, '주소를 복사했어요.'));
    },
    '5-스킬목록': (f, s, hub) async {
      const before = '첫 화면을 ', after = '고쳐 줘.\n글자는 그대로 두고';
      await _type(f.t, '$before|$after');
      await f.load();
      await f.roll(() => _type(f.t, '$before/|$after'));
      await f.roll(() => _type(f.t, '$before/fro|$after'));
      await f.roll(() => f.t.sendKeyEvent(LogicalKeyboardKey.enter));
      await _type(f.t, '$before/frontend $after /|');
      await f.load();
      await f.roll(() => _type(f.t, '$before/frontend $after /그리기 |'));
    },
    '5-보낸태그': (f, s, hub) async {
      hub.say([
        (true, '첫 화면을 /frontend 로 고쳐 줘.\n그림은 /그리기 처럼, /모르는이름 과 /a/b 는 그대로', null, null),
        (false, '고쳤어요. 확인해 주세요.', null, null),
      ]);
      await s.chat.syncChat(force: true);
      await f.load();
      await _type(f.t, '/요약 해서 다시 보내 줘|');
      await f.load();
      await f.roll(() => f.t.tap(find.byKey(const ValueKey('send'))), ms: 600);
    },
    '5-모델칩': (f, s, hub) async {
      await f.roll(() => f.t.tap(find.byKey(const ValueKey('engine-chip'))));
      await f.roll(() => f.t.tap(find.byKey(const ValueKey('engine-chip'))));
    },
  };
  for (final MapEntry(key: device, value: (size, platform)) in devices.entries) {
    for (final MapEntry(key: scene, value: play) in scenes.entries) {
      for (final theme in [ThemeMode.light, ThemeMode.dark]) {
        final name = '$scene-$device-${theme == ThemeMode.light ? '라이트' : '다크'}';
        if (!name.contains(only)) continue;
        testWidgets(name, (t) async {
          await runZoned(() async {
            if (platform == TargetPlatform.android) {
              t.view.padding = t.view.viewPadding = const FakeViewPadding(top: 28, bottom: 16);
            }
            debugDisableShadows = false;
            final hub = _Hub();
            final s = await pumpApp(t, size, theme: theme, hub: hub);
            s.assistant.value = sampleAssistant(alerts: true);
            await s.boards.syncSpaces();
            final film = Film(t, size, name);
            await film.load();
            await play(film, s, hub);
            await t.pumpWidget(const SizedBox());
            await t.pump(const Duration(seconds: 5));
            debugDisableShadows = true;
          }, zoneValues: {AttachmentReader: sampleFile});
        }, variant: TargetPlatformVariant.only(platform));
      }
    }
  }
}
