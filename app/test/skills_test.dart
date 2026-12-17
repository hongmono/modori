import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/chat/domain/commands.dart';
import 'package:modori/features/chat/presentation/composer_files.dart';
import 'package:modori/features/chat/presentation/skill_tags.dart';

import 'commands_test.dart' show CommandsHub, model;
import 'conversations_test.dart' show messageTile;
import 'support/fake_hub.dart';

const _skill = '스킬';
const commands = [
  ChatCommand('모델', model, 'Opus 5.5', '모델 바꾸기'),
  ChatCommand('세션', '/compact', '대화 압축', '요약'),
  ChatCommand(_skill, '/copyedit', 'copyedit', 'frontend 글도 다듬기', insert: 'copyedit 스킬 써서 '),
  ChatCommand(_skill, '/my-frontend', 'my-frontend', '연습용', insert: 'my-frontend 스킬 써서 '),
  ChatCommand(_skill, '/frontend', 'frontend', '화면 만들기', insert: 'frontend 스킬 써서 '),
  ChatCommand(_skill, '/그리기', '그리기', '수채화로 만들기', insert: '그리기 스킬 써서 '),
  ChatCommand('ledger', '/ledger', 'ledger', '가계부', insert: '/ledger '),
  ChatCommand('문구', '/translate', '번역', '영어로', insert: '다음 글을 영어로 옮겨 줘: '),
];

class _Hub extends CommandsHub {
  _Hub() {
    fillChat(6);
    pending = Future.value(commands);
  }
}

final field = find.byKey(const ValueKey('draft'));
final popup = find.byKey(const ValueKey('command-popup'));
final tags = find.ancestor(of: field, matching: find.byType(SkillTags));
// The Mac caret is a rounded shape too.
PaintPattern tagged(WidgetTester t) => paints..rrect(color: t.widget<SkillTags>(tags).color);
TextEditingController controller(WidgetTester t) => t.widget<TextField>(field).controller!;

/// Types [text] with the caret at the `|` in it.
Future<void> type(WidgetTester t, String text, {TextRange composing = TextRange.empty}) async {
  final caret = text.indexOf('|');
  await t.showKeyboard(field);
  t.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text.replaceFirst('|', ''),
      selection: TextSelection.collapsed(offset: caret < 0 ? text.length : caret),
      composing: composing,
    ),
  );
  await t.pumpAndSettle();
}

List<String> rows(WidgetTester t) => [
  for (final row in t.widgetList<Text>(find.descendant(of: popup, matching: find.byType(Text))))
    if (row.style?.fontSize == 14) row.data!,
];

void main() {
  test('only a slash that begins a word is a command', () {
    SlashWord? at(String marked) => slashWord(marked.replaceFirst('|', ''), marked.indexOf('|'));
    for (final (text, query) in [('/|', ''), ('/fr|', 'fr'), ('써서 /fr|', 'fr'), ('한 줄\n/fr|', 'fr'), ('a\n\nb /FR|\nc', 'fr'), ('/fr|ont 뒤', 'fr'), ('￼/fr|', 'fr')]) {
      expect(at(text)?.query, query, reason: text);
      expect(at(text)?.spaced, isFalse, reason: text);
    }
    for (final text in ['https://|', 'https://a.kr/b|', '앞 /a/b|', '앞 /a|/b', '1/2|', 'and/or|', '앞 |/fr', '/fr\n뒤|', '', '앞 /fr |', '앞\n/|/']) {
      expect(at(text.contains('|') ? text : '$text|'), isNull, reason: text);
    }
    expect(at('/fr|')!.alone, isTrue);
    expect(at('/fr| 뒤')!.alone, isFalse);
    expect(at('앞 /fr|')!.alone, isFalse);
  });

  test('only the word is replaced, with one space behind it', () {
    final frontend = commands[4], phrase = commands.last;
    String put(String marked, ChatCommand c) {
      final caret = marked.indexOf('|'), text = marked.replaceFirst('|', '');
      final (result, at) = enterCommand(text, slashWord(text, caret)!, c);
      return result.replaceRange(at, at, '|');
    }

    expect(put('/fr|', frontend), '/frontend |');
    expect(put('첫 줄\n이걸 /fr| 고쳐\n끝', frontend), '첫 줄\n이걸 /frontend |고쳐\n끝');
    expect(put('이걸 /fr|\n끝', frontend), '이걸 /frontend |\n끝');
    expect(put('이걸 /|고쳐 줘', frontend), '이걸 /frontend |고쳐 줘', reason: 'the word behind a new slash is not lost');
    expect(put('이걸 /fro|ntend 고쳐', frontend), '이걸 /frontend |고쳐');
    expect(put('제목 /tr|', phrase), '제목 다음 글을 영어로 옮겨 줘: |');
  });

  test('a skill is told from any other text to enter', () {
    expect([for (final c in commands) if (c.skill) c.command], ['/copyedit', '/my-frontend', '/frontend', '/그리기', '/ledger']);
  });

  test('a tag is exactly one name', () {
    const names = {'/frontend', '/그리기'};
    String marked(String text) => [for (final (a, b) in skillNames(text, names)) text.substring(a, b)].join(',');
    expect(marked('/frontend 로 /그리기\n/frontend'), '/frontend,/그리기,/frontend');
    for (final text in ['/frontends', '/front', 'a/frontend', '/frontend/a', 'https://a.kr/frontend', '/모름', '/Frontend']) {
      expect(marked(text), isEmpty, reason: text);
    }
  });

  for (final (size, platform) in [
    (const Size(390, 844), TargetPlatform.android),
    (const Size(880, 920), TargetPlatform.android),
    (const Size(1280, 800), TargetPlatform.macOS),
  ]) {
    group('$size', () {
      final variant = TargetPlatformVariant.only(platform);

      testWidgets('opens at the caret, and closes when the caret leaves the word', (t) async {
        final hub = _Hub();
        await pumpApp(t, size, hub: hub);
        await type(t, '이 화면을 /fr| 고쳐 줘');
        expect(popup, findsOneWidget);
        expect(rows(t), ['frontend', 'my-frontend', 'copyedit'], reason: 'starts with it, contains it, only described so');
        controller(t).selection = const TextSelection.collapsed(offset: 2);
        await t.pumpAndSettle();
        expect(popup, findsNothing);
        for (final text in ['https://', '/a/b', '1/2', 'and/or', '가격은 /없는것']) {
          await type(t, text);
          expect(popup, findsNothing, reason: text);
        }
        await type(t, '첫 줄\n/');
        expect(popup, findsOneWidget);
        await type(t, '첫 줄\n/ ');
        expect(popup, findsNothing);
      }, variant: variant);

      testWidgets('keeps the text, the quote and the files, several times over', (t) async {
        final hub = _Hub();
        final s = await pumpApp(t, size, hub: hub);
        await type(t, '첫 줄\n이걸  보고');
        controller(t).selection = const TextSelection.collapsed(offset: 4);
        s.chat.replyTo(s.chat.messages.first);
        s.chat.attach([LocalAttachment(XFile('/cache/문서.pdf'))]);
        await t.pumpAndSettle();
        final linked = controller(t).text;
        expect(linked, contains(fileMarker));
        await type(t, linked.replaceFirst('이걸 ', '이걸 /fr|'));
        await t.tap(find.text('frontend'));
        // Before any frame.
        expect(controller(t).text, linked.replaceFirst('이걸 ', '이걸 /frontend'));
        await t.pumpAndSettle();
        expect(controller(t).selection.extentOffset, '첫 줄\n이걸 /frontend '.length);
        expect(s.chat.draft, '첫 줄\n이걸 /frontend 보고');
        expect(s.chat.quote, isNotNull);
        expect(s.chat.attachments, hasLength(1));
        final now = controller(t).text;
        await type(t, now.replaceFirst('보고', '/그|보고'));
        await t.tap(find.text('그리기').last);
        await t.pumpAndSettle();
        expect(s.chat.draft, '첫 줄\n이걸 /frontend /그리기 보고');
        expect(hub.actions, isEmpty);
      }, variant: variant);

      testWidgets('the tag is painted behind the name, in the composer and in a bubble', (t) async {
        final hub = _Hub();
        (hub.contract['pages']['chat']['messages'] as List).first.addAll({'author': 'owner', 'text': '/frontend 로 고쳐 줘'});
        final s = await pumpApp(t, size, hub: hub);
        expect(hub.reads, 1, reason: 'a message that may name a skill needs the list');
        final bubble = find.descendant(of: messageTile('m6'), matching: find.byType(SkillTags));
        expect(t.renderObject(bubble), paints..rrect(color: t.widget<SkillTags>(bubble).color));
        expect(t.renderObject(tags), isNot(tagged(t)));
        await type(t, '/frontend 로');
        expect(t.renderObject(tags), tagged(t));
        expect(s.chat.draft, '/frontend 로');
        await type(t, '/frontends 로');
        expect(t.renderObject(tags), isNot(tagged(t)));
        expect(hub.reads, lessThanOrEqualTo(2));
      }, variant: variant);
    });
  }

  testWidgets('what is sent at once is offered only for a whole draft', (t) async {
    final hub = _Hub();
    final s = await pumpApp(t, const Size(390, 844), hub: hub);
    await type(t, '/');
    expect(rows(t), contains('Opus 5.5'));
    await type(t, '/compact');
    expect(rows(t), ['대화 압축']);
    await type(t, '이 글 /compact');
    expect(popup, findsNothing);
    await type(t, '이 글 /');
    expect(rows(t), isNot(contains('대화 압축')));
    expect(rows(t), contains('번역'));
    s.chat.attach([LocalAttachment(XFile('/cache/문서.pdf'))]);
    await t.pumpAndSettle();
    await type(t, '/|$fileMarker');
    expect(rows(t), isNot(contains('대화 압축')));
    expect(rows(t), contains('번역'));
    expect(hub.actions, isEmpty);
    expect(s.chat.draft, '/');
  });

  testWidgets('a search asks the hub once, also when the hub has no answer', (t) async {
    final hub = _Hub();
    await pumpApp(t, const Size(390, 844), hub: hub);
    for (final text in ['앞 /', '앞 /f', '앞 /fr', '앞 /fro', '앞 /frx', '앞 /frxy', '앞 /frxyz']) {
      await type(t, text);
    }
    expect(hub.reads, 1);
    expect(popup, findsNothing);
  });

  testWidgets('without the list the text still reads as it is', (t) async {
    final hub = _Hub();
    (hub.contract['pages']['chat']['messages'] as List).first.addAll({'author': 'owner', 'text': '/frontend 로 고쳐 줘'});
    hub.pending = Future.error('offline')..ignore();
    await pumpApp(t, const Size(390, 844), hub: hub);
    expect(find.text('/frontend 로 고쳐 줘'), findsOneWidget);
    for (final text in ['앞 /', '앞 /f', '앞 /fr']) {
      await type(t, text);
      expect(popup, findsNothing);
    }
    expect(hub.reads, lessThanOrEqualTo(2));
    expect(controller(t).text, '앞 /fr');
  });

  testWidgets('the five latest skills come first and gone ones are left out', (t) async {
    final hub = _Hub()..pending = Future.value([for (var i = 0; i < 8; i++) ChatCommand(_skill, '/s$i', 's$i', '설명', insert: 's$i 스킬 써서 ')]);
    final s = await pumpApp(t, const Size(390, 844), hub: hub);
    await type(t, '/');
    expect(find.text('최근'), findsNothing);
    for (var i = 0; i < 7; i++) {
      await type(t, '/s$i');
      await t.tap(find.text('s$i'));
      await t.pumpAndSettle();
    }
    await type(t, '앞 /');
    expect(find.text('최근'), findsOneWidget);
    expect(rows(t).take(6), ['s6', 's5', 's4', 's3', 's2', 's0']);
    expect(rows(t).toSet(), hasLength(rows(t).length), reason: 'none is listed twice');
    expect(s.prefs.getString('recentSkills'), contains('/s6'));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    hub.pending = Future.value([for (var i = 0; i < 6; i++) ChatCommand(_skill, '/s$i', 's$i', '설명', insert: 's$i 스킬 써서 ')]);
    await type(t, '뒤 /');
    expect(rows(t), ['s5', 's4', 's3', 's2', 's1', 's0']);
    await type(t, '뒤 /s');
    expect(find.text('최근'), findsNothing);
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.macOS]) {
    testWidgets('letters that are still being composed are neither broken nor doubled', (t) async {
      final s = await pumpApp(t, const Size(880, 900), hub: _Hub());
      await type(t, '이 그림 /ㄱ', composing: const TextRange(start: 6, end: 7));
      await type(t, '이 그림 /그', composing: const TextRange(start: 6, end: 7));
      expect(rows(t), ['그리기'], reason: 'composed text searches too');
      await t.tap(find.text('그리기').last);
      expect(controller(t).value.composing, TextRange.empty);
      // A phone keyboard may still commit what it was composing.
      if (platform == TargetPlatform.android) {
        t.testTextInput.updateEditingValue(
          const TextEditingValue(text: '이 그림 /그리기 그', selection: TextSelection.collapsed(offset: 11)),
        );
      }
      await t.pumpAndSettle();
      expect(s.chat.draft, '이 그림 /그리기 ');
      await type(t, '이 그림 /그리기 처', composing: const TextRange(start: 10, end: 11));
      await type(t, '이 그림 /그리기 처럼', composing: const TextRange(start: 11, end: 12));
      expect(s.chat.draft, '이 그림 /그리기 처럼');
      expect(controller(t).value.composing, const TextRange(start: 11, end: 12));
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('one step back behind a tag takes all of it, elsewhere one letter', (t) async {
    final s = await pumpApp(t, const Size(390, 844), hub: _Hub());
    await type(t, '/');
    Future<String> back(String marked, {int letters = 1}) async {
      await type(t, marked);
      final text = marked.replaceFirst('|', ''), caret = marked.indexOf('|');
      t.testTextInput.updateEditingValue(
        TextEditingValue(
          text: text.replaceRange(caret - letters, caret, ''),
          selection: TextSelection.collapsed(offset: caret - letters),
        ),
      );
      await t.pumpAndSettle();
      final value = controller(t).value;
      expect(s.chat.draft, value.text);
      return value.text.replaceRange(value.selection.extentOffset, value.selection.extentOffset, '|');
    }

    expect(await back('앞 /frontend| 뒤'), '앞 | 뒤');
    expect(await back('앞 /frontend| 뒤', letters: 8), '앞 | 뒤', reason: 'a whole word deleted at once');
    expect(await back('앞 /frontend |뒤'), '앞 /frontend|뒤');
    expect(await back('앞 /fronte|nd 뒤'), '앞 /front|nd 뒤');
    expect(await back('앞 /모르는것| 뒤'), '앞 /모르는| 뒤');
  });

  testWidgets('a tag follows long, large and scrolled text', (t) async {
    await pumpApp(t, const Size(390, 844), hub: _Hub()).then((s) => s.settings.setFont(130));
    await type(t, '${'긴 줄을 여러 번 씁니다. ' * 20}/frontend');
    expect(t.renderObject(tags), tagged(t));
    expect(t.takeException(), isNull);
  });

  group('the list', () {
    double top(WidgetTester t) => t.getTopLeft(popup).dy;
    double shown(WidgetTester t) => t.widget<FadeTransition>(find.ancestor(of: popup, matching: find.byType(FadeTransition)).first).opacity.value;
    const ms = Duration(milliseconds: 1);
    void enter(WidgetTester t, String text) =>
        t.testTextInput.updateEditingValue(TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length)));

    Future<AppState> ready(WidgetTester t, _Hub hub) async {
      final s = await pumpApp(t, const Size(390, 844), hub: hub);
      await type(t, '앞');
      return s;
    }

    testWidgets('rises for 260 ms, falls for 150 ms and turns round where it is', (t) async {
      await ready(t, _Hub());
      enter(t, '앞 /');
      await t.pump();
      await t.pump(ms * 100);
      final early = t.getBottomLeft(popup).dy;
      expect(shown(t), inExclusiveRange(0, 1));
      await t.pump(ms * 200);
      expect(shown(t), 1);
      expect(early - t.getBottomLeft(popup).dy, inExclusiveRange(0, 12), reason: 'it comes from the composer');

      enter(t, '앞 ');
      await t.pump();
      await t.pump(ms * 50);
      final half = shown(t);
      expect(half, inExclusiveRange(0, 1));
      enter(t, '앞 /');
      await t.pump();
      expect(shown(t), closeTo(half, .12));
      await t.pump(ms * 40);
      expect(shown(t), greaterThan(half));
      await t.pump(ms * 260);
      expect(shown(t), 1);
      enter(t, '앞 ');
      await t.pump();
      await t.pump(ms * 140);
      expect(popup, findsOneWidget);
      await t.pump(ms * 20);
      await t.pump();
      expect(popup, findsNothing);
    });

    testWidgets('takes no tap and no key while it leaves', (t) async {
      final hub = _Hub();
      final s = await ready(t, hub);
      enter(t, '앞 /fr');
      await t.pumpAndSettle();
      final row = t.getCenter(find.text('frontend'));
      enter(t, '앞 /fr ');
      await t.pump();
      await t.pump(ms * 40);
      expect(popup, findsOneWidget);
      await t.tapAt(row);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      expect(s.chat.draft, '앞 /fr ');
    });

    testWidgets('the text is there before the list is gone', (t) async {
      final s = await ready(t, _Hub());
      enter(t, '앞 /fr');
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(s.chat.draft, '앞 /frontend ');
      await t.pump();
      await t.pump(ms * 40);
      expect(popup, findsOneWidget);
      await t.pumpAndSettle();
      expect(popup, findsNothing);
    });

    testWidgets('its height follows the number of rows without a jump', (t) async {
      final answer = Completer<List<ChatCommand>>();
      await ready(t, _Hub()..pending = answer.future);
      enter(t, '앞 /');
      await t.pumpAndSettle();
      expect(find.text('명령 불러오는 중…'), findsOneWidget);
      final small = top(t);
      answer.complete(commands);
      await t.pump();
      await t.pump();
      await t.pump(ms * 30);
      final growing = top(t);
      expect(growing, lessThan(small));
      await t.pumpAndSettle();
      final full = top(t);
      expect(growing, greaterThan(full));
      // Letters faster than the motion: the rows are right in every frame.
      for (final text in ['앞 /f', '앞 /fr', '앞 /fro']) {
        enter(t, text);
        await t.pump();
        expect(rows(t).first, 'frontend');
        expect(shown(t), 1);
        await t.pump(ms * 30);
      }
      expect(top(t), inExclusiveRange(full, small));
      await t.pump(ms * 150);
      final last = top(t);
      await t.pumpAndSettle();
      expect(top(t), last);
    });

    testWidgets('appears and goes in one frame with reduced motion', (t) async {
      t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await ready(t, _Hub());
      enter(t, '앞 /');
      await t.pump();
      expect(shown(t), 1);
      enter(t, '앞 ');
      await t.pump();
      expect(popup, findsNothing);
    });

    testWidgets('the one from the model chip moves the same way', (t) async {
      await ready(t, _Hub());
      await t.tap(find.byKey(const ValueKey('engine-chip')));
      await t.pump();
      await t.pump(ms * 60);
      expect(shown(t), inExclusiveRange(0, 1));
      await t.pumpAndSettle();
      expect(rows(t), ['Opus 5.5']);
      await t.tap(find.byKey(const ValueKey('engine-chip')));
      await t.pump();
      await t.pump(ms * 60);
      expect(shown(t), inExclusiveRange(0, 1));
      await t.pumpAndSettle();
      expect(popup, findsNothing);
    });
  });
}
