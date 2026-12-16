import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:modori/features/chat/presentation/bubble_flight.dart';
import 'package:modori/features/chat/presentation/files.dart';
import 'package:modori/features/chat/presentation/composer_files.dart';

import 'support/attachments.dart';
import 'conversations_test.dart' show ChatHub, SlowSend;
import 'support/fake_hub.dart';

void main() {
  test('the send curve starts gently, moves monotonically and never overshoots', () {
    const a = Rect.fromLTWH(5, 800, 124, 34), b = Rect.fromLTWH(220, 610, 136, 46);
    final frames = [for (int i = 0; i <= 100; i++) sendBounds(a, b, sendProgress(i / 100))];
    expect(frames.first, a);
    expect(frames.last, b);
    final straight = Rect.lerp(a, b, .5)!;
    final arc = sendBounds(a, b, .5);
    expect(straight.top - arc.top, inInclusiveRange(10, 18));
    expect(arc.left, lessThan(straight.left));
    expect(arc.size, straight.size);
    expect(sendProgress(100 / sendDuration.inMilliseconds), inInclusiveRange(.1, .2));
    expect(sendProgress(.5), greaterThan(.6));
    expect(sendProgress(.75), greaterThan(.9));
    for (var i = 1; i < frames.length; i++) {
      expect(frames[i].top, lessThanOrEqualTo(frames[i - 1].top));
      expect(frames[i].left, greaterThanOrEqualTo(frames[i - 1].left));
    }
  });

  testWidgets('slow upload starts immediately, settles on a single temporary message and restores on failure', (tester) async {
    final hub = SlowSend()..fillChat(2);
    final state = await pumpApp(tester, const Size(410, 920), hub: hub);
    final haptics = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.enterText(find.byKey(const ValueKey('draft')), '지금 전송');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('send')));
    await tester.pump();
    expect(haptics, ['HapticFeedbackType.lightImpact']);
    expect(find.byType(FlightLayer), findsOneWidget);
    expect(state.chat.draft, isEmpty);
    await tester.pump(sendDuration + const Duration(milliseconds: 16));
    await tester.pump();
    expect(find.byType(FlightLayer), findsNothing);
    expect(find.text('지금 전송'), findsOneWidget);
    expect(state.chat.messages, hasLength(2));
    hub.gate.completeError(Exception('offline'));
    await tester.pumpAndSettle();
    expect(state.chat.draft, '지금 전송');
    expect(haptics, hasLength(1));
  });

  for (final size in const [Size(410, 920), Size(880, 900), Size(920, 410)]) {
    testWidgets('owner album and bordered document chips share one block above the text in $size', (tester) async {
      final hub = ChatHub()..fillChat(1);
      final row = hub.contract['pages']['chat']['messages'].first;
      row['author'] = 'owner';
      row['attachments'] = [
        for (final (id, name, mime) in [
          ('a', '안내.pdf', 'application/pdf'),
          ('b', '하나.png', 'image/png'),
          ('c', '둘.png', 'image/png'),
          ('d', '작업 화면.mp4', 'video/mp4'),
        ])
          {'id': id, 'filename': name, 'size': 12035, 'contentType': mime},
      ];
      await pumpApp(tester, size, hub: hub, theme: ThemeMode.dark);
      final bundle = find.byType(AttachmentBundle);
      expect(bundle, findsOneWidget);
      expect(find.descendant(of: bundle, matching: find.byType(ImageAlbum)), findsOneWidget);
      expect(find.descendant(of: bundle, matching: find.byType(Attachment)), findsNWidgets(2));
      expect(tester.getBottomLeft(bundle).dy, lessThan(tester.getTopLeft(find.text('대화 1')).dy));
      for (final name in ['안내.pdf', '작업 화면.mp4']) {
        final shape =
            tester.widget<Material>(find.ancestor(of: find.text(name), matching: find.byType(Material)).first).shape! as RoundedRectangleBorder;
        expect(shape.side.color.a, greaterThan(.2));
      }
      expect(find.byIcon(Icons.download_outlined), findsNothing);
      if (size.width == 410) {
        await tester.tap(find.byType(ImageAlbum));
        await tester.pumpAndSettle();
        expect(find.text('1/2'), findsOneWidget);
        await tester.drag(find.byKey(const ValueKey('album-pages')), const Offset(-310, 0));
        await tester.pumpAndSettle();
        expect(find.text('2/2'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('album-photo-1')));
        await tester.pumpAndSettle();
        expect(find.text('2 / 2'), findsOneWidget);
        expect(find.byIcon(Icons.download_outlined), findsNothing);
        expect(find.byIcon(Icons.ios_share), findsOneWidget);
      }
    });
  }

  testWidgets('owner document streams to temporary preview and opens with a read grant', (tester) async {
    final hub = ChatHub()..fillChat(1);
    final row = hub.contract['pages']['chat']['messages'].first;
    row['author'] = 'owner';
    row['text'] = '';
    row['attachments'] = [
      {'id': 'pdf', 'filename': '문서.pdf', 'size': 4, 'contentType': 'application/pdf'},
    ];
    await pumpApp(tester, const Size(410, 920), hub: hub);
    final dir = Directory.systemTemp.createTempSync('modori-open-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/temp.pdf');
    final messenger = tester.binding.defaultBinaryMessenger;
    const alerts = MethodChannel('modori/alerts');
    messenger.setMockMethodCallHandler(alerts, (call) async => call.method == 'newShare' ? file.path : null);
    MethodCall? opened;
    messenger.setMockMethodCallHandler(composerChannel, (call) async {
      opened = call;
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(alerts, null);
      messenger.setMockMethodCallHandler(composerChannel, null);
    });
    final button = tester.widget<InkWell>(find.ancestor(of: find.text('문서.pdf'), matching: find.byType(InkWell)).first);
    await tester.runAsync(() async {
      await withAttachments(
        () async => await Function.apply(button.onTap!, []),
        () => MockClient((req) async {
          expect(req.url.path, '/v1/files/pdf');
          expect(req.followRedirects, isFalse);
          return http.Response.bytes([1, 2, 3, 4], 200);
        }),
      );
    });
    expect(opened?.method, 'open');
    expect(opened?.arguments['name'], '문서.pdf');
    expect(file.readAsBytesSync(), [1, 2, 3, 4]);
  });
}
