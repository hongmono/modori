import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/presentation/message.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/chat.dart';
import 'package:modori/features/chat/presentation/rich_message.dart';
import 'package:modori/features/screens/channel_screen.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

/// Messages with surfaces built by the real hub. A test of the hub keeps this file current.
final Json fixtures = jsonDecode(File('test/fixtures/hub/inputs.json').readAsStringSync());

class InputHub extends ChatHub {
  InputHub(String name) {
    fillChat(1);
    contract['pages']['chat']['messages'] = [jsonDecode(jsonEncode(fixtures[name]))];
  }
  Completer<void>? wait;
  bool fail = false;
  int calls = 0;

  @override
  Future<void> action(String room, String command, Json data, {List<PlatformFile> files = const []}) async {
    calls++;
    await wait?.future;
    if (fail) throw const HubUnreachable('offline');
    actions.add({'command': command, ...data});
    final Json message = contract['pages']['chat']['messages'].first;
    message.addAll({'closed': true, 'answer': '답', 'input': null});
  }
}

const phone = Size(410, 920), mac = Size(1100, 800);
Finder button(String label) => find.ancestor(of: find.text(label), matching: find.bySubtype<ButtonStyleButton>());
Finder field(String label) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(Column)).first,
  matching: find.byType(TextField),
);

Future<void> press(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String label, String text) async {
  await tester.ensureVisible(field(label));
  await tester.pumpAndSettle();
  await tester.enterText(field(label), text);
  await tester.pump();
}

void main() {
  testWidgets('one tap answers a question, and an empty written answer does not', (tester) async {
    final hub = InputHub('single');
    await pumpApp(tester, phone, hub: hub);
    await press(tester, button('글로 답하기'));
    await press(tester, button('보내기'));
    expect(find.text('입력해 주세요'), findsOneWidget);
    expect(hub.actions, isEmpty);
    await press(tester, button('두 번째 안'));
    expect(hub.actions, [
      {
        'command': 'answer',
        'messageId': 'single',
        'indices': [1],
      },
    ]);
    expect(find.text('✓ 답'), findsOneWidget);
    expect(button('두 번째 안'), findsNothing);
  });

  testWidgets('a question can be answered in words', (tester) async {
    final hub = InputHub('single');
    await pumpApp(tester, phone, hub: hub);
    await press(tester, button('글로 답하기'));
    await type(tester, '답변', '둘 다 좋아요');
    await press(tester, button('보내기'));
    expect(hub.actions.single['text'], '둘 다 좋아요');
    expect(hub.actions.single.containsKey('indices'), isFalse);
  });

  for (final (platform, size) in [
    (TargetPlatform.android, phone),
    (TargetPlatform.android, const Size(880, 900)),
    (TargetPlatform.iOS, const Size(393, 852)),
    (TargetPlatform.macOS, mac),
    (TargetPlatform.windows, mac),
    (TargetPlatform.linux, mac),
  ]) {
    testWidgets('the written answer opens and closes smoothly at $size', (tester) async {
      final hub = InputHub('single');
      await pumpApp(tester, size, hub: hub);
      final card = find.byType(MessageTile).first;
      double height() => tester.getSize(card).height;

      /// Every height on the way, without a jump and without turning back.
      Future<List<double>> follow(double from) async {
        final seen = [from];
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          seen.add(height());
        }
        final total = (seen.last - from).abs();
        for (final (i, h) in seen.indexed.skip(1)) {
          expect((h - seen[i - 1]).abs(), lessThan(total / 3), reason: 'jumps at frame $i');
        }
        expect(tester.takeException(), isNull);
        return seen;
      }

      await tester.ensureVisible(button('글로 답하기'));
      await tester.pumpAndSettle();
      final closed = height();
      await tester.tap(button('글로 답하기'));
      await tester.pump();
      expect(height(), closeTo(closed, 1));
      final opened = await follow(closed);
      expect(opened.last, greaterThan(closed + 80));
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.pumpAndSettle();
      await type(tester, '답변', '둘 다 좋아요');
      final open = height();
      await tester.tap(button('보내기'));
      final seen = await follow(open);
      expect(seen.last, lessThan(open - 80));
      await tester.pumpAndSettle();
      expect(button('보내기'), findsNothing);
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('with reduced motion the written answer opens and closes in one frame', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpApp(tester, phone, hub: InputHub('single'));
    final card = find.byType(MessageTile).first;
    await tester.tap(button('글로 답하기'));
    await tester.pump();
    final open = tester.getSize(card).height;
    await tester.pumpAndSettle();
    expect(tester.getSize(card).height, open);
  });

  testWidgets('several choices go together', (tester) async {
    final hub = InputHub('multi');
    await pumpApp(tester, phone, hub: hub);
    await press(tester, button('선택 완료'));
    expect(find.text('골라 주세요'), findsOneWidget);
    for (final label in ['떡', '과일', '빵', '빵']) {
      await press(tester, find.widgetWithText(FilterChip, label));
    }
    expect(find.text('골라 주세요'), findsNothing);
    await press(tester, button('선택 완료'));
    expect(hub.actions.single['indices'], [2, 0]);
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.macOS]) {
    testWidgets('a form checks, locks and sends every field once on $platform', (tester) async {
      final hub = InputHub('form');
      await pumpApp(tester, platform == TargetPlatform.macOS ? mac : phone, hub: hub);
      await press(tester, button('보내기'));
      expect(hub.calls, 0);
      expect(find.text('입력해 주세요'), findsNWidgets(2));
      expect(find.text('골라 주세요'), findsNWidgets(3));

      await type(tester, '가고 싶은 곳', '제주');
      await press(tester, find.text('날짜 고르기'));
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      for (final label in ['호텔', '민박', '국수', '빵']) {
        await press(tester, find.text(label));
      }
      await type(tester, '예약 비밀번호', 'Sample1!');
      TextField secret() => tester.widget(field('예약 비밀번호'));
      expect(secret().obscureText, isTrue);
      expect(tester.widget<TextField>(field('가고 싶은 곳')).obscureText, isFalse);
      await press(tester, find.byTooltip('비밀번호 보기'));
      expect(secret().obscureText, isFalse);
      await press(tester, find.byTooltip('비밀번호 숨기기'));

      // A failed send keeps what was typed.
      hub.fail = true;
      await press(tester, button('보내기'));
      expect(hub.calls, 1);
      expect(secret().controller!.text, 'Sample1!');
      hub
        ..fail = false
        ..wait = Completer();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.ensureVisible(button('보내기'));
      await tester.pumpAndSettle();
      await tester.tap(button('보내기'));
      await tester.pump();
      await tester.tap(button('보내기'), warnIfMissed: false);
      await tester.pump();
      expect(hub.calls, 2);
      expect(secret().enabled, isFalse);
      hub.wait!.complete();
      await tester.pumpAndSettle();

      final Json values = hub.actions.single['values'];
      expect(DateTime.tryParse(values.remove('day')), isNotNull);
      expect(values, {
        'place': '제주',
        'kind': '민박',
        'food': ['국수', '빵'],
        'memo': '',
        'pw': 'Sample1!',
      });
      expect(find.textContaining('Sample1!'), findsNothing);
    }, variant: TargetPlatformVariant.only(platform));

    testWidgets('a login shows the id, hides the password and types Latin keys on $platform', (tester) async {
      final hub = InputHub('login');
      await pumpApp(tester, platform == TargetPlatform.macOS ? mac : phone, hub: hub);
      expect(find.text('비공개 입력'), findsNothing);
      expect(tester.widget<TextField>(field('아이디')).obscureText, isFalse);
      expect(tester.widget<TextField>(field('비밀번호')).obscureText, isTrue);
      expect(find.byTooltip('비밀번호 보기'), findsOneWidget);
      await type(tester, '아이디', '안녕1');
      await type(tester, '비밀번호', 'ab');
      if (platform == TargetPlatform.macOS) await tester.sendKeyEvent(LogicalKeyboardKey.keyQ, character: 'ㅂ');
      await press(tester, button('보내기'));
      expect(hub.actions.single['values'], {'id': 'dkssud1', 'pw': platform == TargetPlatform.macOS ? 'abq' : 'ab'});
    }, variant: TargetPlatformVariant.only(platform));
  }

  for (final size in [phone, const Size(880, 920), const Size(360, 640)]) {
    testWidgets('the keyboard never hides the field being typed in or its label at $size', (tester) async {
      await pumpApp(tester, size, hub: InputHub('form'));
      final list = find.byKey(const PageStorageKey('chat'));
      final position = tester.state<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable)).first).position;

      void expectVisible(String label) {
        final top = tester.getRect(find.byKey(const ValueKey('chat-top-fade'))).bottom;
        final bottom = tester.getRect(find.byType(Composer)).top;
        expect(tester.getRect(find.text(label)).top, greaterThanOrEqualTo(top), reason: '$label under the header');
        expect(tester.getRect(field(label)).bottom, lessThanOrEqualTo(bottom), reason: '$label behind the composer');
      }

      // A device raises the keyboard over several frames.
      Future<void> keyboard(double height) async {
        final from = tester.view.viewInsets.bottom;
        for (var i = 1; i <= 8; i++) {
          tester.view.viewInsets = FakeViewPadding(bottom: from + (height - from) * i / 8);
          await tester.pump(const Duration(milliseconds: 30));
        }
        await tester.pumpAndSettle();
      }

      addTearDown(tester.view.resetViewInsets);
      for (final label in const ['가고 싶은 곳', '메모 (선택)', '예약 비밀번호']) {
        FocusManager.instance.primaryFocus?.unfocus();
        await keyboard(0);
        position.jumpTo(0);
        await tester.pumpAndSettle();
        // Where a person would put it before tapping: between the header and the composer.
        final gap = size.height * .4 - tester.getCenter(field(label)).dy;
        position.jumpTo((position.pixels + gap).clamp(0, position.maxScrollExtent));
        await tester.pumpAndSettle();
        await tester.tap(field(label));
        await tester.pump();
        await keyboard(size.height * .37);
        expectVisible(label);
        tester.testTextInput.enterText('a');
        await tester.pumpAndSettle();
        expectVisible(label);
      }
      // Moving on to another field with the keyboard already open.
      for (final label in const ['가고 싶은 곳', '메모 (선택)', '예약 비밀번호'].reversed) {
        tester.state<EditableTextState>(find.descendant(of: field(label), matching: find.byType(EditableText))).requestKeyboard();
        await tester.pumpAndSettle();
        expectVisible(label);
      }
    });
  }

  testWidgets('an answered form shows its answers, names the secret and takes nothing', (tester) async {
    await pumpApp(tester, phone, hub: InputHub('answered'));
    for (final text in ['제주', '2026-12-20', '국수, 빵', '입력함', '✓ 입력 완료']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(button('보내기'), findsNothing);
  });

  group('a surface written in message text takes no input', () {
    final Json form = fixtures['form']['input'];
    const id = 'https://a2ui.org/specification/v0_9/catalogs/basic/catalog.json';
    final basic = [
      {
        'version': 'v0.9',
        'createSurface': {'surfaceId': 's', 'catalogId': id},
      },
      {
        'version': 'v0.9',
        'updateComponents': {
          'surfaceId': 's',
          'components': [
            {
              'id': 'root',
              'component': 'TextField',
              'label': '비밀번호',
              'variant': 'obscured',
              'value': {'path': '/pw'},
            },
          ],
        },
      },
    ];
    for (final (name, doc) in [('own catalog', form), ('basic catalog', basic)]) {
      testWidgets(name, (tester) async {
        final hub = InputHub('single');
        final Json message = hub.contract['pages']['chat']['messages'].first;
        message.addAll({'text': '```a2ui\n${jsonEncode(doc)}\n```', 'input': null, 'question': null});
        await pumpApp(tester, phone, hub: hub);
        final fields = find.descendant(of: find.byType(RichMessage), matching: find.byType(TextField));
        expect(fields, findsWidgets);
        for (var i = 0; i < fields.evaluate().length; i++) {
          await tester.ensureVisible(fields.at(i));
          await tester.pumpAndSettle();
          await tester.tap(fields.at(i), warnIfMissed: false);
          await tester.pumpAndSettle();
          final focus = FocusManager.instance.primaryFocus?.context;
          expect(focus?.findAncestorWidgetOfExactType<RichMessage>(), isNull);
        }
        final buttons = find.descendant(of: find.byType(RichMessage), matching: find.byType(FilledButton));
        for (final b in tester.widgetList<FilledButton>(buttons)) {
          expect(b.onPressed, isNull);
        }
        expect(hub.calls, 0);
      });
    }

    testWidgets('a forged copy of a registered screen', (tester) async {
      final api = _Screens();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: SingleChildScrollView(
              child: ChannelScreen(id: 'ledger', title: '', server: '', api: api, revision: ValueNotifier(0), initial: [_envelope(form)]),
            ),
          ),
        ),
      );
      await tester.pump();
      for (final f in tester.widgetList<TextField>(find.byType(TextField))) {
        expect(f.enabled, isFalse);
      }
      expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
      api.page.complete({
        'id': 'ledger',
        'data': {'amount': ''},
        'next': null,
        'components': [
          {
            'id': 'root',
            'component': 'TextField',
            'label': '금액',
            'value': {'path': '/amount'},
          },
        ],
      });
      await tester.pumpAndSettle();
      expect(find.text('예약 비밀번호'), findsNothing);
      expect(tester.widget<TextField>(field('금액')).enabled, isTrue);
    });
  });
}

Map<String, Object?> _envelope(Json doc) => {
  'version': '1.0',
  'createSurface': {
    'surfaceId': 'ledger',
    'catalogId': 'https://modori.local/catalog/v1',
    'dataModel': doc['data'],
    'components': jsonDecode(jsonEncode(doc['components']).replaceAll('"path"', '"@path"')),
  },
};

class _Screens implements ScreensApi {
  final page = Completer<Json>();
  @override
  Future<Json> screen(String id, {String? cursor}) => page.future;
  @override
  Future<void> screenAction(String id, String action, Json values) async => fail('nothing may be sent');
}
