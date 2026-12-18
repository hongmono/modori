import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/attachment_motion.dart';
import 'package:modori/features/chat/presentation/files.dart';
import 'package:modori/features/chat/presentation/html_card.dart';
import 'package:modori/features/chat/presentation/sharp_photo.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/attachments.dart';
import 'support/fake_hub.dart';

Json photo(int i) => {'id': 'photo$i', 'filename': '캡처$i.png', 'size': 32768, 'contentType': 'image/png'};

final inline = find.byKey(const ValueKey('album-pages'));
final messages = find.byWidgetPredicate((w) => w is ScrollView && w.reverse);

/// What is drawn, in the pixels of its file.
List<Size> drawn(WidgetTester tester, Finder within) => [
  for (final raw in tester.widgetList<RawImage>(find.descendant(of: within, matching: find.byType(RawImage))))
    if (raw.image case final image?) Size(image.width.toDouble(), image.height.toDouble()),
];

/// Decoding happens outside the test clock.
Future<void> load(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pumpAndSettle();
  }
}

void main() {
  late Uint8List png;
  var reads = 0;

  Future<void> paint(WidgetTester tester, int width, int height) async {
    png = (await tester.runAsync(() async {
      final image = await createTestImage(width: width, height: height, cache: false);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return bytes!.buffer.asUint8List();
    }))!;
    imageCache
      ..clear()
      ..clearLiveImages();
    addTearDown(() {
      imageCache
        ..clear()
        ..clearLiveImages();
    });
  }

  // The zone of the hub has to be around everything that may start a download.
  void photos(String name, Future<void> Function(WidgetTester tester) body, {TestVariant<Object?> variant = const DefaultTestVariant()}) =>
      testWidgets(name, (tester) async {
        reads = 0;
        await withAttachments(
          () => body(tester),
          () => MockClient((request) async {
            reads++;
            return http.Response.bytes(png, 200);
          }),
        );
      }, variant: variant);

  Future<ChatHub> chat(
    WidgetTester tester, {
    Size size = const Size(410, 920),
    double dpr = 1,
    int count = 1,
    int at = 1,
    List<Json>? files,
    String? text,
  }) async {
    final hub = ChatHub()..fillChat(count);
    final List rows = hub.contract['pages']['chat']['messages'];
    rows.firstWhere((m) => m['seq'] == at)['attachments'] = files ?? [for (var i = 1; i <= 3; i++) photo(i)];
    if (text != null) rows.first['text'] = text;
    await pumpApp(tester, size, hub: hub);
    if (dpr != 1) {
      tester.view.devicePixelRatio = dpr;
      tester.view.physicalSize = size * dpr;
      await tester.pumpAndSettle();
    }
    await load(tester);
    return hub;
  }

  Future<void> spread(WidgetTester tester) async {
    await tester.tap(find.byType(ImageAlbum));
    await tester.pumpAndSettle();
    expect(inline, findsOneWidget);
  }

  group('decoding', () {
    ({int width, int height}) at(int w, int h, double fw, double fh, BoxFit fit) => SharpImage.target(w, h, Size(fw, fh), fit);

    test('fills the frame in device pixels and never grows the file', () {
      expect(at(4000, 3000, 1200, 900, BoxFit.contain), (width: 1200, height: 900));
      expect(at(4000, 3000, 1200, 1200, BoxFit.contain), (width: 1200, height: 900));
      expect(at(4000, 3000, 1200, 1200, BoxFit.cover), (width: 1600, height: 1200));
      expect(at(600, 400, 1200, 900, BoxFit.cover), (width: 600, height: 400));
    });

    test('a tall screenshot keeps the width of the frame', () {
      expect(at(1179, 9000, 1179, 1300, BoxFit.cover).width, greaterThan(1000));
      expect(at(1179, 2556, 1080, 1300, BoxFit.cover).width, 1080);
    });

    test('memory and texture limits hold', () {
      for (final (w, h) in [(12000, 9000), (30000, 1000), (800, 40000)]) {
        final size = at(w, h, 40000, 40000, BoxFit.cover);
        expect(size.width * size.height, lessThanOrEqualTo(SharpImage.maxPixels + 9000));
        expect(size.width, lessThanOrEqualTo(SharpImage.maxSide));
        expect(size.height, lessThanOrEqualTo(SharpImage.maxSide));
      }
    });
  });

  photos('the opened photo has the pixels of the screen and the deck stays small', (tester) async {
    await paint(tester, 2400, 1600);
    await chat(tester, dpr: 3);
    expect(drawn(tester, find.byType(ImageAlbum)).map((s) => s.width).reduce((a, b) => a > b ? a : b), 584);
    await spread(tester);
    await load(tester);
    final frame = tester.getSize(inline);
    final sharp = drawn(tester, inline).single;
    expect(sharp.width, closeTo(frame.width * 3, 2));
    expect(sharp.width, greaterThan(1000));

    await tester.tap(find.text('1/3'));
    await tester.pumpAndSettle();
    await load(tester);
    expect(inline, findsNothing);
    // Nothing keeps the large one: not a listener, not the cache.
    expect(imageCache.liveImageCount, lessThanOrEqualTo(4));
    expect(imageCache.currentSizeBytes, lessThan(5 << 20));
  });

  photos('a small file is not decoded above its own size', (tester) async {
    await paint(tester, 300, 200);
    await chat(tester, dpr: 3);
    await spread(tester);
    await load(tester);
    expect(drawn(tester, inline).single, const Size(300, 200));
  });

  photos('the thumbnail stays until the sharp photo is ready', (tester) async {
    await paint(tester, 2400, 1600);
    await chat(tester, dpr: 3);
    await tester.tap(find.byType(ImageAlbum));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (inline.evaluate().isNotEmpty) expect(drawn(tester, inline), isNotEmpty);
    }
    expect(drawn(tester, inline).single.width, 584);
    var last = 0.0;
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 16));
      final now = drawn(tester, inline);
      expect(now, hasLength(1));
      expect(now.single.width, greaterThanOrEqualTo(last));
      last = now.single.width;
    }
    expect(last, greaterThan(1000));
  });

  photos('only the page in view is large', (tester) async {
    await paint(tester, 2400, 1600);
    await chat(tester, dpr: 3);
    await spread(tester);
    await load(tester);
    for (var i = 0; i < 2; i++) {
      await tester.drag(inline, const Offset(-320, 0));
      await tester.pumpAndSettle();
      await load(tester);
    }
    expect(find.text('3/3'), findsOneWidget);
    expect(drawn(tester, inline).where((s) => s.width > 600), hasLength(1));
    final keys = [for (final w in tester.widgetList<Image>(find.byType(Image))) w.image].whereType<SharpImage>();
    expect(keys, hasLength(1));
  });

  photos('full screen keeps the sharp photo on the way and reads more of it for a zoom', (tester) async {
    await paint(tester, 4000, 2600);
    await chat(tester, dpr: 2);
    await spread(tester);
    await load(tester);
    await tester.tap(find.byKey(const ValueKey('album-photo-0')));
    await tester.pump();
    await tester.pump(Motion.page ~/ 2);
    final fan = find.byType(EscapeCloses);
    expect(drawn(tester, fan).first.width, greaterThan(700));
    await tester.pumpAndSettle();
    await load(tester);
    expect(drawn(tester, fan).single.width, closeTo(820, 2));
    final before = reads;
    final center = tester.getCenter(find.byType(InteractiveViewer));
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 70));
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    await load(tester);
    expect(drawn(tester, fan).single.width, 4000);
    expect(reads, before + 1);
  });

  photos('a single photo opens as sharp as the screen', (tester) async {
    await paint(tester, 2400, 1600);
    await chat(tester, dpr: 3, files: [photo(1)]);
    await tester.tap(find.byType(Attachment));
    await tester.pumpAndSettle();
    await load(tester);
    final width = tester.getSize(find.byType(InteractiveViewer)).width;
    expect(drawn(tester, find.byType(InteractiveViewer)).single.width, closeTo(width * 3, 2));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsNothing);
    expect(find.byType(Attachment), findsOneWidget);
  });

  for (final size in const [Size(410, 920), Size(880, 920), Size(1400, 900)]) {
    photos('a press outside folds the album, and scrolling or dragging does not, $size', (tester) async {
      await paint(tester, 80, 60);
      await chat(tester, size: size, count: 30, at: 28);
      await spread(tester);
      final list = tester.getRect(messages);
      final outside = Offset(list.center.dx, tester.getRect(inline).top - 70);

      await tester.dragFrom(outside, const Offset(0, 60));
      await tester.pumpAndSettle();
      expect(inline, findsOneWidget);
      await tester.dragFrom(outside, const Offset(0, -60));
      await tester.pumpAndSettle();
      expect(inline, findsOneWidget);
      await tester.sendEventToBinding(PointerScrollEvent(position: outside, scrollDelta: const Offset(0, -30)));
      await tester.pumpAndSettle();
      expect(inline, findsOneWidget);

      await tester.tapAt(Offset(list.center.dx, tester.getRect(inline).top - 70));
      await tester.pumpAndSettle();
      expect(inline, findsNothing);
      expect(find.byType(ImageAlbum), findsOneWidget);
    }, variant: size.width == 1400 ? TargetPlatformVariant.only(TargetPlatform.macOS) : TargetPlatformVariant.only(TargetPlatform.android));
  }

  photos('a finger that stops a moving list does not fold it', (tester) async {
    await paint(tester, 80, 60);
    await chat(tester, count: 40, at: 38);
    await spread(tester);
    final at = Offset(200, tester.getRect(inline).top - 60);
    await tester.flingFrom(at, const Offset(0, 60), 500);
    await tester.pump(const Duration(milliseconds: 50));
    final position = tester.state<ScrollableState>(find.byType(Scrollable).hitTestable().first).position;
    expect(position.isScrollingNotifier.value || position.activity!.isScrolling, isTrue);
    await tester.tapAt(const Offset(200, 130));
    await tester.pumpAndSettle();
    expect(inline, findsOneWidget);
    await tester.tapAt(const Offset(200, 130));
    await tester.pumpAndSettle();
    expect(inline, findsNothing);
  });

  photos('what is pressed outside does its own work as well', (tester) async {
    await paint(tester, 80, 60);
    final s = await chat(tester, count: 2);
    expect(s.actions, isEmpty);
    await spread(tester);
    final draft = find.byKey(const ValueKey('draft'));
    await tester.tap(draft);
    await tester.pumpAndSettle();
    expect(inline, findsNothing);
    expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TextField>()?.key, const ValueKey('draft'));
  });

  testWidgets('a button outside is pressed once and folds the album', (tester) async {
    setSize(tester, const Size(400, 800));
    await paint(tester, 80, 60);
    var pressed = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: ListView(
            children: [
              ImageAlbum(const [{}, {}], '', localPhotos: [MemoryImage(png), MemoryImage(png)]),
              TextButton(onPressed: () => pressed++, child: const Text('열기')),
            ],
          ),
        ),
      ),
    );
    await spread(tester);
    // Holding is for a menu.
    await tester.longPressAt(const Offset(200, 700));
    await tester.pumpAndSettle();
    expect(inline, findsOneWidget);
    await tester.tapAt(const Offset(200, 700), buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(inline, findsOneWidget);
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    expect(pressed, 1);
    expect(inline, findsNothing);
  });

  photos('a photo still opens and the presses in there leave the album alone', (tester) async {
    await paint(tester, 80, 60);
    await chat(tester);
    await spread(tester);
    await tester.tap(find.byKey(const ValueKey('album-photo-0')));
    await tester.pumpAndSettle();
    expect(find.text('1 / 3'), findsOneWidget);
    await tester.tapAt(const Offset(200, 700));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('1 / 3'), findsNothing);
    expect(inline, findsOneWidget);
  });

  photos('a screen reader folds it without pressing beside it', (tester) async {
    final handle = tester.ensureSemantics();
    await paint(tester, 80, 60);
    await chat(tester);
    await spread(tester);
    final node = tester.getSemantics(find.bySemanticsLabel('사진 묶음 접기'));
    expect(node.value, '3장 중 1번째');
    tester.binding.performSemanticsAction(
      SemanticsActionEvent(type: SemanticsAction.tap, viewId: tester.view.viewId, nodeId: node.id),
    );
    await tester.pumpAndSettle();
    expect(inline, findsNothing);
    handle.dispose();
  });

  for (final reduced in [false, true]) {
    photos('the line being read stays where it is while the album folds, reduced motion=$reduced', (tester) async {
      if (reduced) {
        tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      }
      await paint(tester, 60, 100);
      await chat(tester, count: 30, at: 15);
      final list = messages;
      for (var i = 0; i < 60 && find.byType(ImageAlbum).hitTestable().evaluate().isEmpty; i++) {
        await tester.drag(list, const Offset(0, 160));
        await tester.pumpAndSettle();
      }
      await tester.drag(list, const Offset(0, 160));
      await tester.pumpAndSettle();
      for (final above in [true, false]) {
        await load(tester);
        await spread(tester);
        final bounds = tester.getRect(list);
        await tester.drag(find.text('1/3'), Offset(0, bounds.center.dy - tester.getCenter(inline).dy), warnIfMissed: false);
        await tester.pumpAndSettle();
        final album = tester.getRect(inline);
        // A message that is fully in view on that side.
        final line = find.textContaining(RegExp(r'^대화 \d+$')).evaluate().map((e) => find.byElementPredicate((x) => x == e)).firstWhere((f) {
          final r = tester.getRect(f);
          return above ? r.bottom < album.top - 8 && r.top > bounds.top + 10 : r.top > album.bottom + 40 && r.bottom < bounds.bottom - 10;
        });
        final place = tester.getTopLeft(line).dy;
        await tester.tapAt(tester.getCenter(line));
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(tester.getTopLeft(line).dy, closeTo(place, 1), reason: 'above=$above frame $i');
        }
        expect(inline, findsNothing);
      }
    });
  }

  testWidgets('escape closes one layer at a time, whatever is in it and wherever the focus went', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: buildTheme(Brightness.light), home: const Scaffold(body: Text('대화'))));
    final page = tester.element(find.text('대화'));
    for (final fullscreen in [true, false]) {
      showAttachment(page, const Center(child: Text('아래')), fullscreen: fullscreen);
      await tester.pumpAndSettle();
      showAttachment(tester.element(find.text('아래')), const Material(child: TextField()), fullscreen: fullscreen);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField));
      await tester.pump();
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('아래'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('아래'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('대화'), findsOneWidget);
    }
  });

  for (final (name, label, type) in [('영상.mp4', 'video1.mp4', 'video/mp4'), ('메모.txt', 'file1.txt', 'text/plain')]) {
    photos('escape closes $name', (tester) async {
      png = Uint8List.fromList('첫 줄'.codeUnits.map((c) => c & 127).toList());
      await chat(tester, files: [{'id': 'file', 'filename': name, 'size': 900, 'contentType': type}]);
      await tester.tap(find.text(label));
      await load(tester);
      expect(find.byType(EscapeCloses), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(EscapeCloses), findsNothing);
      expect(find.text(label), findsOneWidget);
    });
  }

  testWidgets('escape closes a document, also when its page has the keyboard', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final channels = <MethodChannel>[];
    Object? start;
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (call) async {
      if (call.method == 'create') {
        final channel = MethodChannel('modori/html/${call.arguments['id']}');
        channels.add(channel);
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'start') start = call.arguments;
          return null;
        });
        return channels.length;
      }
      if (call.method == 'resize') return {'width': call.arguments['width'], 'height': call.arguments['height']};
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
      for (final channel in channels) {
        messenger.setMockMethodCallHandler(channel, null);
      }
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: const Scaffold(body: HtmlCard(title: '보고서', summary: '월별 결과', source: '<h1>보고서</h1>')),
      ),
    );
    for (final inside in [false, true]) {
      await tester.tap(find.byType(HtmlCard));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(EscapeCloses), findsOneWidget);
      expect(start, {'escape': true});
      if (inside) {
        final channel = channels.last;
        await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(const MethodCall('escape')), (_) {});
      } else {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      }
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.byType(EscapeCloses), findsNothing);
      expect(find.byType(HtmlCard), findsOneWidget);
    }
  });
}
