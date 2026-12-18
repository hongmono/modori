import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:modori/features/chat/presentation/files.dart';
import 'package:modori/features/chat/presentation/message.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';

import 'support/attachments.dart';
import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

Json photo(int i) => {'id': 'photo$i', 'filename': '캡처$i.png', 'size': 32768, 'contentType': 'image/png'};
final video = {'id': 'film', 'filename': '영상.mp4', 'size': 12345, 'contentType': 'video/mp4'};

Future<void> setup(WidgetTester tester, {Size size = const Size(410, 920), List<Json>? files}) async {
  final hub = ChatHub()..fillChat(1);
  final row = hub.contract['pages']['chat']['messages'].first;
  row['attachments'] = files ?? [for (int i = 1; i <= 6; i++) photo(i)];
  await pumpApp(tester, size, hub: hub);
}

Future<void> open(WidgetTester tester) async {
  await tester.tap(find.byType(ImageAlbum));
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('album-pages')), findsOneWidget);
  await tester.tap(find.byKey(const ValueKey('album-photo-0')));
  await tester.pumpAndSettle();
}

class _Picker extends FilePickerPlatform {
  String? name;
  final bytes = <int>[];

  @override
  Future<Uri?> saveFileFromStream({
    required String fileName,
    required Stream<Uint8List> data,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    name = fileName;
    await data.forEach(bytes.addAll);
    return Uri.file(fileName);
  }
}

void main() {
  final inline = find.byKey(const ValueKey('album-pages'));
  void fillsMessage(WidgetTester tester) {
    final message = tester.getRect(find.byType(MessageTile).first);
    final frame = tester.getRect(inline);
    expect(frame.left, closeTo(message.left, .01));
    expect(frame.right, closeTo(message.right, .01));
  }

  testWidgets('inline album fills the current chat pane and keeps its page while folding', (tester) async {
    await setup(tester);
    await tester.tap(find.byType(ImageAlbum));
    await tester.pumpAndSettle();
    fillsMessage(tester);
    await tester.drag(inline, const Offset(190, 0));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.drag(inline, const Offset(-320, 0));
    await tester.pumpAndSettle();
    await tester.drag(inline, const Offset(310, 0));
    await tester.pumpAndSettle();
    expect(find.text('1/6'), findsOneWidget);
    expect(find.byType(Drawer), findsNothing);
    await tester.drag(inline, const Offset(-320, 0));
    await tester.pumpAndSettle();
    for (final size in const [Size(880, 920), Size(920, 410), Size(360, 800)]) {
      setSize(tester, size);
      await tester.pumpAndSettle();
      fillsMessage(tester);
      expect(find.text('2/6'), findsOneWidget);
      expect(tester.getSize(inline).height, lessThanOrEqualTo(size.height * .48 + .01));
    }
    await tester.tap(find.byKey(const ValueKey('album-photo-1')));
    await tester.pumpAndSettle();
    expect(find.text('2 / 6'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('2/6'), findsOneWidget);
    await tester.tap(find.text('2/6'));
    await tester.pumpAndSettle();
    expect(inline, findsNothing);
    await tester.tap(find.byType(ImageAlbum));
    await tester.pumpAndSettle();
    expect(find.text('1/6'), findsOneWidget);
  });

  testWidgets('Mac album fits between panes and supports both arrow buttons and mouse drags', (tester) async {
    await setup(tester, size: const Size(1400, 900));
    await tester.tap(find.byType(ImageAlbum), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    fillsMessage(tester);
    await tester.tap(find.byTooltip('묶음 다음 사진'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.text('2/6'), findsOneWidget);
    await tester.drag(inline, const Offset(530, 0), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.text('1/6'), findsOneWidget);
    setSize(tester, const Size(930, 720));
    await tester.pumpAndSettle();
    fillsMessage(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('decoded aspect ratio sets the height and tall photos stop at the cap', (tester) async {
    setSize(tester, const Size(400, 800));
    await tester.pumpWidget(MaterialApp(theme: buildTheme(Brightness.light), home: const Scaffold()));
    final images = <ImageProvider>[];
    final context = tester.element(find.byType(Scaffold));
    await tester.runAsync(() async {
      for (final (width, height) in [(80, 40), (40, 100)]) {
        final image = await createTestImage(width: width, height: height);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        final provider = MemoryImage(bytes!.buffer.asUint8List());
        images.add(provider);
        if (context.mounted) await precacheImage(provider, context);
      }
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: Center(child: ImageAlbum(const [{}, {}], '', localPhotos: images)),
        ),
      ),
    );
    await tester.tap(find.byType(ImageAlbum));
    await tester.pumpAndSettle();
    expect(tester.getSize(inline), const Size(400, 200));
    await tester.drag(inline, const Offset(-340, 0));
    await tester.pumpAndSettle();
    expect(tester.getSize(inline), const Size(400, 384));
  });

  testWidgets('save and Android share stream the selected original, not the cover or a hub URL', (tester) async {
    await setup(tester);
    await open(tester);
    final page = find.byType(PageView).last;
    await tester.drag(page, const Offset(-320, 0));
    await tester.pumpAndSettle();
    final picker = _Picker();
    final old = FilePickerPlatform.instance;
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = old);
    final dir = Directory.systemTemp.createTempSync('modori-gallery-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/share.png');
    const channel = MethodChannel('modori/alerts');
    final messenger = tester.binding.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    MethodCall? shared;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'newShare') return file.path;
      shared = call;
      return null;
    });
    final urls = <String>[];
    final original = [0x89, 80, 78, 71, 13, 10, 26, 10];
    for (final tooltip in ['저장', '공유']) {
      final button = tester.widget<IconButton>(find.byWidgetPredicate((w) => w is IconButton && w.tooltip == tooltip));
      await tester.runAsync(() async {
        await withAttachments(
          () async => await Function.apply(button.onPressed!, []),
          () => MockClient((req) async {
            urls.add(req.url.path);
            return http.Response.bytes(original, 200);
          }),
        );
      });
      await tester.pumpAndSettle();
    }
    expect(urls, ['/v1/files/photo2', '/v1/files/photo2']);
    expect(picker.name, '캡처2.png');
    expect(picker.bytes, original);
    expect(shared?.method, 'shareImage');
    expect(shared?.arguments, {'name': '캡처2.png', 'type': 'image/png', 'path': file.path});
    expect(file.readAsBytesSync(), original);
  });

  testWidgets('reduced motion opens, pages and closes immediately', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await setup(tester, size: const Size(880, 920));
    await tester.tap(find.byType(ImageAlbum));
    await tester.pump();
    expect(inline, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('album-photo-0')));
    await tester.pump();
    expect(find.text('1 / 6'), findsOneWidget);
    await tester.tap(find.byTooltip('다음 사진'));
    await tester.pump();
    expect(find.text('2 / 6'), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('album-pages')), findsOneWidget);
  });

  testWidgets('six photos share a single stack, only three bounded thumbnails are built, mixed files stay separate', (tester) async {
    await setup(tester, files: [photo(1), video, for (int i = 2; i <= 6; i++) photo(i)]);
    final album = find.byType(ImageAlbum);
    expect(album, findsOneWidget);
    expect(find.descendant(of: album, matching: find.text('6')), findsOneWidget);
    expect(find.text('image1.png'), findsNothing);
    expect(find.byType(Attachment), findsOneWidget);
    expect(find.text('video1.mp4'), findsOneWidget);
    final thumbnails = tester.widgetList<Image>(find.descendant(of: album, matching: find.byType(Image)));
    expect(thumbnails.length, 3);
    for (final thumbnail in thumbnails) {
      final provider = thumbnail.image as ResizeImage;
      expect(provider.policy, ResizeImagePolicy.fit);
      expect(provider.width, lessThanOrEqualTo(900));
      expect(provider.height, lessThanOrEqualTo(900));
    }
    await tester.tap(album);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('album-pages')), findsOneWidget);
    expect(find.text('접기'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('album-photo-0')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(find.byType(PageView), findsNWidgets(2));
    await tester.pumpAndSettle();
    expect(find.text('1 / 6'), findsOneWidget);
    expect(find.text('image1.png'), findsOneWidget);
    expect(find.byTooltip('다음 사진'), findsNothing);
    expect(find.byIcon(Icons.ios_share), findsOneWidget);
    expect(find.byIcon(Icons.download_outlined), findsWidgets);
    await tester.drag(find.byType(PageView).last, const Offset(-315, 2));
    await tester.pumpAndSettle();
    expect(find.text('2 / 6'), findsOneWidget);
    expect(find.text('image2.png'), findsOneWidget);
    await tester.drag(find.byType(PageView).last, const Offset(1, 220));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('album-pages')), findsOneWidget);
    expect(album, findsOneWidget);
    await tester.tap(find.text('1/6'));
    await tester.pumpAndSettle();
    expect(inline, findsNothing);
    expect(find.text('6'), findsOneWidget);
  });

  testWidgets('one image with a video retains the original attachment dialog', (tester) async {
    await setup(tester, files: [video, photo(1)]);
    expect(find.byType(ImageAlbum), findsNothing);
    expect(find.byType(Attachment), findsNWidgets(2));
    await tester.tap(find.text('image1.png'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
  });

  testWidgets('wide arrows respect boundaries and rotation retains the current page', (tester) async {
    await setup(tester, size: const Size(880, 920), files: [photo(1), photo(2)..remove('filename')]);
    await open(tester);
    final next = find.byTooltip('다음 사진');
    final previous = find.byTooltip('이전 사진');
    await tester.tap(previous);
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.text('image1.png'), findsNothing);
    setSize(tester, const Size(1200, 690));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.tap(previous);
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    setSize(tester, const Size(410, 920));
    await tester.pumpAndSettle();
    expect(next, findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('album-pages')), findsOneWidget);
  });

  testWidgets('double tap zooms around the tap, pan stays in the image, pinch also zooms', (tester) async {
    await setup(tester, size: const Size(920, 410));
    await open(tester);
    final page = find.byType(PageView).last;
    final center = tester.getCenter(page);
    double scale() => tester.widget<InteractiveViewer>(find.byType(InteractiveViewer)).transformationController!.value.getMaxScaleOnAxis();
    Future<void> doubleTap() async {
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 70));
      await tester.tapAt(center);
      await tester.pumpAndSettle();
    }

    await doubleTap();
    expect(scale(), closeTo(3, .01));
    await tester.drag(page, const Offset(-530, 0));
    await tester.pumpAndSettle();
    await tester.drag(page, const Offset(0, 170));
    await tester.pumpAndSettle();
    expect(find.text('1 / 6'), findsOneWidget);
    await doubleTap();
    expect(scale(), closeTo(1, .01));
    final a = await tester.startGesture(center - const Offset(30, 0));
    final b = await tester.startGesture(center + const Offset(30, 0));
    for (var i = 0; i < 10; i++) {
      await a.moveBy(const Offset(-8, 0));
      await b.moveBy(const Offset(8, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(scale(), greaterThan(1.2));
    expect(find.text('1 / 6'), findsOneWidget);
  });
}
