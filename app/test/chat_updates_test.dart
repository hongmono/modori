import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:modori/features/chat/presentation/composer_files.dart';
import 'package:modori/features/chat/presentation/files.dart';
import 'package:modori/features/chat/presentation/html_card.dart';
import 'package:modori/features/chat/presentation/rich_message.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/core/ui/tap_feedback.dart';

import 'support/attachments.dart';
import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

void main() {
  test('read only a prefix for text and reject redirects, binary and oversize HTML', () async {
    final url = Uri.parse('https://hub.test/v1/files/snippet');
    Future<String> read(http.Response response, {bool excerpt = false}) => withAttachments(
      () => fileText(url, excerpt: excerpt),
      () => MockClient((request) async {
        expect(request.followRedirects, false);
        expect(request.headers['Range'], excerpt ? 'bytes=0-4095' : null);
        return response;
      }),
    );
    expect(await read(http.Response.bytes(utf8.encode('시작\n\n둘\r\n셋\n넷'), 206), excerpt: true), '시작\n둘\n셋');
    expect(await read(http.Response('x' * 8192, 200), excerpt: true), hasLength(4096));
    for (final response in [http.Response('', 302), http.Response('bin\u0000ary', 200), http.Response('x' * 1048577, 200)]) {
      await expectLater(read(response), throwsFormatException);
    }
  });

  testWidgets('engine files show a text excerpt, video poster and one photo above even a one-letter caption', (tester) async {
    final hub = ChatHub()..fillChat(1);
    final row = hub.contract['pages']['chat']['messages'].first;
    row['text'] = '끝';
    row['attachments'] = [
      {'id': 'txt', 'filename': '안내.txt', 'contentType': 'text/plain', 'size': 1212},
      {'id': 'video', 'filename': '영상.mp4', 'contentType': 'video/mp4', 'size': 8812},
      {'id': 'photo', 'filename': '사진.png', 'contentType': 'image/png', 'size': 23},
    ];
    final messenger = tester.binding.defaultBinaryMessenger;
    final image = File('test/fixtures/icons/sea.png').readAsBytesSync();
    var calls = 0;
    messenger.setMockMethodCallHandler(composerChannel, (call) async {
      expect(call.method, 'videoThumbnail');
      expect(call.arguments['url'], endsWith('/v1/files/video'));
      calls++;
      return image;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(composerChannel, null));
    await withAttachments(() async {
      await pumpApp(tester, const Size(410, 920), hub: hub);
    }, () => MockClient((request) async => http.Response.bytes(utf8.encode('하나\n둘\n셋\n넷'), 206)));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(find.text('하나\n둘\n셋'), findsOneWidget);
    expect(find.text('2 KB'), findsOneWidget);
    expect(calls, 1);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is Image && w.image is MemoryImage), findsOneWidget);
    expect(find.byType(AttachmentBundle), findsOneWidget);
    expect(find.byIcon(Icons.download_outlined), findsNothing);
    expect(tester.getBottomLeft(find.byType(AttachmentBundle)).dy, lessThan(tester.getTopLeft(find.byType(RichMessage)).dy));
  });

  testWidgets('HTML attachments open as isolated pages without an empty caption, with theme changes and no app commands', (tester) async {
    final hub = ChatHub()..fillChat(1);
    final row = hub.contract['pages']['chat']['messages'].first;
    row['text'] = ' \u200b ';
    row['attachments'] = [
      {'id': 'web', 'filename': '보고서.HTML', 'contentType': 'application/octet-stream', 'size': 88},
    ];
    final messenger = tester.binding.defaultBinaryMessenger;
    final channels = <MethodChannel>[], sent = <Json>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (call) async {
      if (call.method == 'create') {
        expect(call.arguments['viewType'], 'modori/html');
        final ch = MethodChannel('modori/html/${call.arguments['id']}');
        channels.add(ch);
        messenger.setMockMethodCallHandler(ch, (call) async {
          if (call.method == 'update') sent.add(jsonDecode(call.arguments));
          return null;
        });
        return channels.length;
      }
      if (call.method == 'resize') return {'width': call.arguments['width'], 'height': call.arguments['height']};
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
      for (final ch in channels) {
        messenger.setMockMethodCallHandler(ch, null);
      }
    });
    Future<void> emit(String method, [Json? data]) async {
      final ch = channels.last;
      await messenger.handlePlatformMessage(ch.name, ch.codec.encodeMethodCall(MethodCall(method, data == null ? null : jsonEncode(data))), (_) {});
      await tester.pumpAndSettle();
    }

    const source = '<h1>보고서</h1><script>1+1</script>';
    row['attachments'].first['htmlPreview'] = {'title': '보고서', 'summary': '월별 결과'};
    final state = await pumpApp(tester, const Size(410, 920), hub: hub);
    expect(find.byType(RichMessage), findsNothing);
    expect(find.byType(HtmlCard), findsOneWidget);
    expect(find.text('월별 결과'), findsOneWidget);
    expect(channels, isEmpty);
    expect(find.byType(AndroidView), findsNothing);
    await withAttachments(() async {
      await tester.tap(find.byType(HtmlCard));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
    }, () => MockClient((request) async => http.Response.bytes(utf8.encode(source), 200)));
    expect(channels, hasLength(1));
    await emit('ready');
    expect(sent.single.keys, unorderedEquals(['version', 'chat', 'theme', 'html']));
    expect(sent.single['html'], source);
    expect(sent.single['chat'], true);
    state.settings.setThemeMode(ThemeMode.dark);
    await tester.pumpAndSettle();
    expect(sent.last['theme']['mode'], 'dark');
    expect(sent.last.containsKey('html'), false);
    expect(find.byType(AndroidView), findsOneWidget);
    for (final size in const [Size(880, 900), Size(920, 410)]) {
      setSize(tester, size);
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(AndroidView)).width, size.width);
    }
    for (final op in ['data', 'send', 'link']) {
      await emit('request', {'version': 1, 'id': 1, 'op': op, 'url': 'file:///sample', 'name': 'action'});
    }
    expect(hub.actions, isEmpty);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.byType(HtmlCard), findsOneWidget);
    expect(find.byType(AndroidView), findsNothing);
  });

  testWidgets('drag-back keeps the IME attached, a swipe down and an outside tap release it', (tester) async {
    await pumpApp(tester, const Size(410, 920), hub: ChatHub()..fillChat(32));
    final draft = find.byKey(const ValueKey('draft'));
    await tester.tap(draft);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    final node = tester.widget<TextField>(draft).focusNode!;
    for (final back in [true, false]) {
      final drag = await tester.startGesture(const Offset(145, 250));
      await drag.moveBy(const Offset(0, 120));
      await tester.pump();
      if (back) await drag.moveBy(const Offset(0, -120));
      await drag.up();
      await tester.pumpAndSettle();
      expect(node.hasFocus, back);
    }
    await tester.tap(draft);
    await tester.pumpAndSettle();
    expect(node.hasFocus && tester.testTextInput.isVisible, true);
    await tester.tapAt(const Offset(24, 230));
    await tester.pumpAndSettle();
    expect(node.hasFocus, false);
  });

  testWidgets('common tap feedback covers controls and nested gestures once, omits disabled taps, holds and drags', (tester) async {
    final haptics = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(
      MaterialApp(
        home: TapFeedback(
          child: Scaffold(
            body: Column(
              children: [
                IconButton(onPressed: () {}, icon: const Icon(Icons.add)),
                OutlinedButton(onPressed: () {}, child: const Text('답변')),
                FilterChip(label: const Text('선택'), onSelected: (_) {}),
                ListTile(title: const Text('메뉴'), onTap: () {}),
                InkWell(
                  onTap: () {},
                  child: GestureDetector(onTap: () {}, child: const Text('중첩')),
                ),
                MetaData(
                  metaData: TapImpact.confirm,
                  child: FilledButton(onPressed: () {}, child: const Text('삭제')),
                ),
                const TextButton(onPressed: null, child: Text('꺼짐')),
              ],
            ),
          ),
        ),
      ),
    );
    for (final control in [find.byIcon(Icons.add), find.text('답변'), find.text('선택'), find.text('메뉴'), find.text('중첩'), find.text('삭제')]) {
      final count = haptics.length;
      await tester.tap(control);
      await tester.pumpAndSettle();
      expect(haptics, hasLength(count + 1), reason: control.toString());
    }
    await tester.tap(find.text('꺼짐'));
    expect(haptics, hasLength(6), reason: "disabled");
    await tester.drag(find.text('메뉴'), const Offset(0, 80));
    expect(haptics, hasLength(6), reason: "drag");
    await tester.longPress(find.text('메뉴'));
    await tester.pumpAndSettle();
    expect(haptics, [...List.filled(5, 'HapticFeedbackType.lightImpact'), 'HapticFeedbackType.mediumImpact']);
  });
}
