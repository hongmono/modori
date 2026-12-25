import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:modori/features/screens/catalog.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/presentation/rich_message.dart';
import 'package:modori/features/screens/channel_screen.dart';

class Ledger implements ScreensApi {
  final Map<String, dynamic> doc = jsonDecode(File('../hub/examples/ledger.json').readAsStringSync());
  final actions = <String>[];
  @override
  Future<Map<String, dynamic>> screen(String id, {String? cursor}) async {
    final rows = doc['data']['rows'] as List;
    final i = int.parse(cursor ?? '0');
    return {
      ...doc,
      'data': {'rows': rows.skip(i).take(2).toList(), 'amount': ''},
      'next': i + 2 < rows.length ? '${i + 2}' : null,
    };
  }

  @override
  Future<void> screenAction(String id, String action, Map<String, dynamic> values) async {
    actions.add('$id $action ${values['amount']}');
    doc['data']['rows'].insert(0, ['기록', int.parse(values['amount'])]);
  }
}

void main() {
  for (final size in [const Size(340, 720), const Size(840, 900), const Size(1200, 720)]) {
    testWidgets('ledger channel, page, draft, action, push $size', (t) async {
      await t.binding.setSurfaceSize(size);
      addTearDown(() => t.binding.setSurfaceSize(null));
      final api = Ledger(), revision = ValueNotifier(0);
      await t.pumpWidget(
        ProviderScope(child: MaterialApp(
          theme: buildTheme(size.width == 340 ? Brightness.dark : Brightness.light),
          home: Scaffold(
            body: ChannelScreen(id: 'ledger', title: '가계부', server: '', api: api, revision: revision, onMenu: () {}),
          ),
        )),
      );
      await t.pumpAndSettle();
      expect(find.text('점심'), findsOneWidget);
      await t.enterText(find.byType(TextField), '8500');
      await t.tap(find.text('더 보기'));
      await t.pumpAndSettle();
      expect(find.text('간식'), findsOneWidget);
      expect(find.text('8500'), findsOneWidget);
      await t.tap(find.text('기록'));
      await t.pumpAndSettle();
      expect(api.actions, ['ledger add 8500']);
      expect(find.text('8500'), findsOneWidget);
      api.doc['data']['rows'][0] = ['외부 변경', 8500];
      revision.value++;
      await t.pump(const Duration(milliseconds: 300));
      await t.pumpAndSettle();
      expect(find.text('외부 변경'), findsOneWidget);
    });
  }
  testWidgets('same JSON in replies without an active extension is inert', (t) async {
    final doc = Ledger().doc;
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(body: RichMessage('\x60\x60\x60a2ui\n${jsonEncode(doc)}\n\x60\x60\x60', style: const TextStyle())),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('이번 달'), findsOneWidget);
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
  });
  testWidgets('catalog shares native charts and renders bound list, groups, fields, tabs and image fallback', (t) async {
    await t.binding.setSurfaceSize(const Size(320, 720));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final parts = [
      {'id': 'title', 'component': 'Heading', 'text': '일일 지출'},
      {
        'id': 'row',
        'component': 'Row',
        'children': ['tag', 'badge'],
      },
      {
        'id': 'list',
        'component': 'List',
        'children': {'componentId': 'item', 'path': '/items'},
      },
      {
        'id': 'tabs',
        'component': 'Tabs',
        'labels': ['오늘', '어제'],
        'children': ['group', 'empty'],
      },
      {
        'id': 'choice',
        'component': 'Select',
        'label': '분류',
        'options': ['식품', '기타'],
        'value': {'@path': '/choice'},
      },
      {
        'id': 'date',
        'component': 'Date',
        'label': '날짜',
        'value': {'@path': '/date'},
      },
      {
        'id': 'toggle',
        'component': 'Toggle',
        'label': '정산',
        'value': {'@path': '/settled'},
      },
      {'id': 'progress', 'component': 'Progress', 'label': '진행', 'value': 50},
      {
        'id': 'checklist',
        'component': 'Checklist',
        'items': [
          {'text': '계산', 'done': true},
        ],
      },
      {'id': 'pair', 'component': 'KeyValue', 'key': '기록 수', 'value': 2},
      {'id': 'divider', 'component': 'Divider'},
      for (final chart in ['BarChart', 'LineChart', 'PieChart'])
        {
          'id': chart,
          'component': chart,
          'labels': ['간식', '식사'],
          'values': [1, 3],
          'unit': '건',
        },
      {
        'id': 'diagram',
        'component': 'Diagram',
        'nodes': [
          {'id': 'a', 'label': '받기'},
          {'id': 'b', 'label': '정리'},
        ],
        'edges': [
          {'from': 'a', 'to': 'b'},
        ],
      },
      {'id': 'photo', 'component': 'Image', 'file': 'https://blocked.invalid', 'alt': '사진 없음'},
      {'id': 'gallery', 'component': 'Gallery', 'files': [], 'alt': '앨범 없음'},
    ];
    final doc = surfaceMessage({
      'id': 'ledger',
      'data': {
        'items': [
          {'title': '첫 행'},
          {'title': '다음 행'},
        ],
        'choice': '기타',
        'date': '2026-12-14',
        'settled': false,
      },
      'components': [
        {
          'id': 'root',
          'component': 'Card',
          'children': [for (final p in parts) p['id']],
        },
        ...parts,
        {
          'id': 'item',
          'component': 'Text',
          'text': {'@path': 'title'},
        },
        {'id': 'tag', 'component': 'Tag', 'label': '가계부'},
        {'id': 'badge', 'component': 'Badge', 'label': '공유됨'},
        {
          'id': 'group',
          'component': 'ButtonGroup',
          'children': ['add'],
        },
        {
          'id': 'add',
          'component': 'Button',
          'label': '등록',
          'action': {
            'event': {
              'name': 'add',
              'context': {
                'flag': {'@path': '/settled'},
              },
            },
          },
        },
        {'id': 'empty', 'component': 'Empty', 'text': '표시할 기록 없음'},
      ],
    });
    bool? settled;
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: SingleChildScrollView(
            child: ModoriSurface(
              [doc],
              send: (_, v) async {
                settled = v['flag'];
              },
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    for (final s in ['공유됨', '다음 행', '계산', '사진 없음', '앨범 없음', '기록 수', '받기', '정리']) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    await t.tap(find.text('정산'));
    await t.pumpAndSettle();
    await t.tap(find.text('등록'));
    await t.pumpAndSettle();
    expect(settled, true);
    await t.tap(find.text('어제'));
    await t.pumpAndSettle();
    expect(find.text('표시할 기록 없음'), findsOneWidget);
  });
}
