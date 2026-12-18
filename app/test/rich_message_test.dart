import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/presentation/blocks.dart';
import 'package:modori/features/chat/presentation/rich_message.dart';
import 'package:modori/core/ui/theme.dart';

import 'support/fake_hub.dart';

const _surface = '{"version":"v0.9","createSurface":{"surfaceId":"s","catalogId":"https://a2ui.org/specification/v0_9/catalogs/basic/catalog.json"}}\n'
    '{"version":"v0.9","updateComponents":{"surfaceId":"s","components":[{"id":"root","component":"Column","children":["t","b"]},'
    '{"id":"t","component":"Text","text":"카드 제목"},{"id":"bt","component":"Text","text":"누르기"},'
    '{"id":"b","component":"Button","child":"bt","action":{"event":{"name":"go"}}}]}}';

Future<void> pumpMessage(WidgetTester tester, String text) async {
  await tester.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.light),
    home: Scaffold(body: SingleChildScrollView(child: RichMessage(text, style: const TextStyle(fontSize: 16)))),
  ));
  await tester.pumpAndSettle();
}

void main() {
  group('parseBlocks', () {
    test('plain text is one markdown block', () {
      final b = parseBlocks('안녕\n다음 줄');
      expect(b, hasLength(1));
      expect((b.single as MarkdownBlock).text, '안녕\n다음 줄');
    });

    test('splits fenced html and a2ui out of markdown, in order', () {
      final b = parseBlocks('앞\n\n```html\n<b>굵게</b>\n```\n가운데\n```a2ui\n$_surface\n```\n뒤');
      expect(b.map((x) => x.runtimeType), [MarkdownBlock, HtmlBlock, MarkdownBlock, A2uiBlock, MarkdownBlock]);
      expect((b[1] as HtmlBlock).html, '<b>굵게</b>');
      expect((b[3] as A2uiBlock).messages, hasLength(2));
    });

    test('a2ui also accepts a JSON array', () {
      final arr = jsonEncode(const LineSplitter().convert(_surface).map(jsonDecode).toList());
      expect(parseBlocks('```a2ui\n$arr\n```').single, isA<A2uiBlock>());
    });

    test('malformed a2ui falls back to a json code block instead of throwing', () {
      final b = parseBlocks('```a2ui\n{not json\n```');
      expect((b.single as MarkdownBlock).text, startsWith('```json'));
      expect(parseBlocks('```a2ui\n{"hello":1}\n```').single, isA<MarkdownBlock>());
    });

    test('a whole html document is one html block', () {
      expect(parseBlocks('<!DOCTYPE html><html><body>hi</body></html>').single, isA<HtmlBlock>());
    });

    test('other fenced code stays markdown', () {
      expect(parseBlocks('```sh\nls\n```').single, isA<MarkdownBlock>());
    });
  });

  testWidgets('renders markdown with soft line breaks, tables and code', (tester) async {
    await pumpMessage(tester, '**굵게** 첫 줄\n둘째 줄\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n```sh\nbun test\n```');
    expect(find.textContaining('첫 줄', findRichText: true), findsOneWidget);
    expect(find.textContaining('둘째 줄', findRichText: true), findsOneWidget);
    expect(find.byType(Table), findsOneWidget);
    expect(find.textContaining('bun test', findRichText: true), findsOneWidget);
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.macOS]) {
    testWidgets('each code block copies its own exact contents on $platform', (tester) async {
      // Narrower than the command, so the code has something to scroll.
      setSize(tester, Size(platform == TargetPlatform.android ? 340 : 600, 650));
      final writes = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') writes.add(call.arguments['text']);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      const install = 'curl -fsSL https://github.com/hongmono/modori/releases/latest/download/install.sh | sh';
      const multi = '\n  if (a < b && c > 0) {  \n\tprint("한글");\n\n  }  \n';
      await pumpMessage(tester, '설치 `inline`\n\n```sh\n$install\n```\n\n~~~dart\n$multi\n~~~');
      final buttons = find.text('복사');
      expect(buttons, findsNWidgets(2));
      final command = find.text(install);
      final button = tester.getRect(buttons.first);
      final start = tester.getTopLeft(command);
      expect(start.dy, greaterThan(button.bottom));
      await tester.dragFrom(start + const Offset(120, 8), const Offset(-90, 0));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(command).dx, lessThan(start.dx));
      expect(tester.getRect(buttons.first), button);
      await tester.tap(buttons.first);
      await tester.pump();
      expect(writes, [install]);
      expect(find.text('복사 완료'), findsOneWidget);
      await tester.tap(buttons);
      await tester.pump();
      expect(writes, [install, multi]);
      expect(find.text('복사 완료'), findsNWidgets(2));
      await tester.pump(const Duration(seconds: 2));
      expect(buttons, findsNWidgets(2));
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('indentation starts a code block even at the beginning of a message', (tester) async {
    await pumpMessage(tester, '    echo first  \n      echo second  ');
    expect(find.text('복사'), findsOneWidget);
    expect(find.text('echo first  \n  echo second  '), findsOneWidget);
  });

  testWidgets('HTML fallback summary is inert and never loads remote images', (tester) async {
    await pumpMessage(tester, '```html\n<p>회원증 <b>1월 1일</b></p><img src="https://example.com/x.png" alt="회원증">\n```');
    expect(find.textContaining('1월 1일', findRichText: true), findsOneWidget);
    expect(find.byType(AndroidView), findsNothing);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('html css background images are dropped, not fetched', (tester) async {
    await pumpMessage(tester, '```html\n<div style="background-image: url(https://example.com/bg.png); padding: 8px">배경</div>\n```');
    expect(find.textContaining('배경', findRichText: true), findsOneWidget);
    bool hasImage(Widget w) => switch (w) {
          DecoratedBox(:final BoxDecoration decoration) => decoration.image != null,
          Container(:final BoxDecoration decoration) => decoration.image != null,
          _ => false,
        };
    expect(find.byWidgetPredicate(hasImage), findsNothing);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('an a2ui v1.0 surface renders too', (tester) async {
    const v1 = '{"version":"1.0","createSurface":{"surfaceId":"n","catalogId":"https://a2ui.org/specification/v1_0/catalogs/basic/catalog.json"}}\n'
        '{"version":"1.0","updateComponents":{"surfaceId":"n","components":[{"id":"root","component":"Text","text":"새 버전"}]}}';
    await pumpMessage(tester, '```a2ui\n$v1\n```');
    expect(find.text('새 버전'), findsOneWidget);
  });

  testWidgets('an a2ui surface survives rebuilds of the message', (tester) async {
    late StateSetter rebuild;
    var tick = 0;
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: StatefulBuilder(builder: (context, setState) {
          rebuild = setState;
          return SingleChildScrollView(child: RichMessage('```a2ui\n$_surface\n```', style: TextStyle(fontSize: 16 + tick * 0.0)));
        }),
      ),
    ));
    await tester.pumpAndSettle();
    final before = tester.element(find.text('카드 제목'));
    rebuild(() => tick++);
    await tester.pumpAndSettle();
    expect(identical(tester.element(find.text('카드 제목')), before), isTrue);
  });

  testWidgets('renders an a2ui surface whose buttons are inert', (tester) async {
    await pumpMessage(tester, '위에 글\n\n```a2ui\n$_surface\n```');
    expect(find.text('카드 제목'), findsOneWidget);
    await tester.tap(find.text('누르기'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a2ui media components become text, never network images', (tester) async {
    const img = '{"version":"v0.9","createSurface":{"surfaceId":"m","catalogId":"https://a2ui.org/specification/v0_9/catalogs/basic/catalog.json"}}\n'
        '{"version":"v0.9","updateComponents":{"surfaceId":"m","components":[{"id":"root","component":"Image","url":"https://example.com/a.png","description":"표지"}]}}';
    await pumpMessage(tester, '```a2ui\n$img\n```');
    expect(find.text('[표지]'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('an a2ui block with no surface says so instead of drawing nothing', (tester) async {
    await pumpMessage(tester, '```a2ui\n{"version":"v0.9","createSurface":{"surfaceId":"x","catalogId":"nope"}}\n```');
    expect(find.textContaining(RegExp('화면에 그릴 내용이 없어요|화면을 읽지 못했어요'), findRichText: true), findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets('every fixture answer in a phone-width bubble (${dark ? 'dark' : 'light'})', (tester) async {
      final answers = [
        for (final r in (jsonDecode(File('test/fixtures/hub/requests.json').readAsStringSync())['requests'] as List).reversed)
          if (r['answer'] != null) r['answer'] as String,
      ];
      setSize(tester, const Size(410, 1500));
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(dark ? Brightness.dark : Brightness.light),
        home: Builder(builder: (context) {
          final p = context.palette;
          return Scaffold(
            backgroundColor: p.background,
            body: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 64, 16), children: [
              for (final a in answers)
                Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: RichMessage(a, style: TextStyle(fontFamily: fontFamily, fontSize: 17, height: 25 / 17, color: p.text)),
                ),
            ]),
          );
        }),
      ));
      await tester.pumpAndSettle();
      expect(answers, hasLength(6));
      expect(find.byType(Table), findsOneWidget);
      expect(find.textContaining('2030년 1월 1일', findRichText: true), findsOneWidget);
      expect(find.text('아침 브리핑 미리보기'), findsNWidgets(2));
      final p = dark ? Palette.dark : Palette.light;
      Finder filled(Finder f) => find.ancestor(
          of: f, matching: find.byWidgetPredicate((w) => w is Container && w.decoration is BoxDecoration && (w.decoration! as BoxDecoration).color != null));
      expect(filled(find.textContaining('형식을 바꿨어요', findRichText: true)), findsNothing, reason: 'text lies flat on the page');
      final card = tester.widget<Material>(find.ancestor(of: find.text('아침 브리핑 미리보기').first, matching: find.byType(Material)).first);
      expect(card.color, p.card, reason: 'an A2UI surface is a card');
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/rich-answers-${dark ? 'dark' : 'light'}.png'));
    });
  }
}
