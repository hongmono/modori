import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/presentation/files.dart';
import 'package:modori/features/chat/presentation/html_card.dart';
import 'package:modori/features/chat/presentation/native_blocks.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

ChatHub native(List<dynamic> blocks) {
  final hub = ChatHub()..fillChat(1);
  final message = hub.contract['pages']['chat']['messages'].first;
  message['text'] = '옛 버전의 요약';
  message['blocks'] = blocks;
  final controls = blocks.where((b) => b['type'] == 'buttons');
  if (controls.isNotEmpty) message['question'] = controls.single;
  return hub;
}

void main() {
  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('sample native summary at phone width ${theme.name}', (tester) async {
      final hub = native(jsonDecode(File('../hub/examples/blocks.json').readAsStringSync()));
      await pumpApp(tester, const Size(410, 1450), hub: hub, theme: theme);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/blocks-${theme.name}.png'));
    });
  }
  for (final size in const [Size(360, 820), Size(820, 360), Size(880, 900), Size(1080, 730)]) {
    for (final theme in [ThemeMode.dark, ThemeMode.light]) {
      testWidgets('native components and answer in $size $theme', (tester) async {
        final blocks = jsonDecode(File('../hub/examples/blocks.json').readAsStringSync()) as List;
        blocks.insert(1, {'type': 'image', 'file': 0, 'alt': '미리보기'});
        blocks.insert(2, {'type': 'new_card', 'fallback': '지원 예정'});
        blocks.firstWhere((b) => b['type'] == 'line_chart')['values'] = [-10, 0, 25];
        final hub = native(blocks);
        hub.contract['pages']['chat']['messages'].first['attachments'] = [
          {'id': 'photo', 'filename': 'test.jpg', 'size': 25, 'contentType': 'image/jpeg'},
        ];
        await pumpApp(tester, size, theme: theme, hub: hub);
        expect(find.byType(NativeBlocks), findsOneWidget);
        expect(find.byType(Attachment), findsOneWidget);
        expect(find.byType(AttachmentBundle), findsNothing);
        expect(find.byType(HtmlCard), findsNothing);
        expect(find.byType(AndroidView), findsNothing);
        expect(find.text('옛 버전의 요약'), findsNothing);
        expect(find.text('지원 예정'), findsOneWidget);
        expect(find.text('이번 주 작업'), findsOneWidget);
        expect(find.text('75%'), findsOneWidget);
        expect(find.text('-10%'), findsOneWidget);
        expect(find.byType(Table), findsOneWidget);
        expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        final button = find.widgetWithText(OutlinedButton, '검토할게');
        expect(button, findsOneWidget);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(hub.actions.single['indices'], [0]);
        expect(find.text('✓ 검토할게'), findsOneWidget);
        expect(find.widgetWithText(OutlinedButton, '검토할게'), findsNothing);
      });
    }
  }

  testWidgets('tables wrap, sort by numeric value in both directions and do not mutate the source', (tester) async {
    const long = '여러 줄로 표시할 만큼 긴 셀입니다. 오른쪽 내용도 모두 읽을 수 있습니다.';
    final rows = [
      ['열', 10],
      ['둘', 2],
      [long, 15],
    ];
    final hub = native([
      {
        'type': 'table',
        'columns': ['제목', '수치'],
        'rows': rows,
        'align': ['left', 'right'],
      },
    ]);
    await pumpApp(tester, const Size(360, 810), hub: hub);
    expect(tester.getSize(find.text(long)).height, greaterThan(40));
    expect(tester.widget<Text>(find.text('10')).textAlign, TextAlign.right);
    for (final first in ['둘', long]) {
      await tester.tap(find.text('수치'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text(first)).dy, lessThan(tester.getTopLeft(find.text('열')).dy));
    }
    expect(rows.first[0], '열');
  });

  testWidgets('many document previews create no views then replace a single viewer', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final active = <int>{};
    int peak = 0;
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (call) async {
      if (call.method == 'create') {
        final id = call.arguments['id'] as int;
        active.add(id);
        if (active.length > peak) peak = active.length;
        final c = MethodChannel('modori/html/$id');
        messenger.setMockMethodCallHandler(c, (call) async => null);
        addTearDown(() => messenger.setMockMethodCallHandler(c, null));
        return id + 1;
      }
      if (call.method == 'dispose') active.remove(call.arguments['id']);
      if (call.method == 'resize') return {'width': call.arguments['width'], 'height': call.arguments['height']};
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform_views, null));
    final hub = ChatHub()..fillChat(20);
    for (final m in hub.contract['pages']['chat']['messages']) {
      m['text'] = '<!doctype html><h1>카드 ${m['seq']}</h1>';
      m['htmlCards'] = [
        {'title': '보고 ${m['seq']}', 'summary': '미리보기'},
      ];
    }
    await pumpApp(tester, const Size(410, 920), hub: hub);
    expect(find.byType(HtmlCard), findsWidgets);
    expect(active, isEmpty);
    final cards = find.descendant(of: find.byType(HtmlCard), matching: find.byType(InkWell));
    final first = tester.widget<InkWell>(cards.at(0)).onTap!;
    final second = tester.widget<InkWell>(cards.at(1)).onTap!;
    first();
    await tester.pumpAndSettle();
    expect(active, hasLength(1));
    second();
    await tester.pumpAndSettle();
    expect(peak, 1);
    expect(active, hasLength(1));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(active, isEmpty);
  });
}
