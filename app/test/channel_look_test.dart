import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/ui/extension_icon.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/character.dart';
import 'package:modori/features/chat/presentation/composer_files.dart';
import 'package:modori/features/navigation/presentation/channel_glyph.dart';
import 'package:modori/features/navigation/presentation/channel_look.dart';
import 'package:modori/features/spaces/domain/spaces.dart';

import 'conversations_test.dart' show ReadHub;
import 'support/attachments.dart';
import 'support/fake_hub.dart';

class LookHub extends ReadHub implements LooksApi, NavigationApi {
  LookHub({bool supported = true}) {
    fillChat(2);
    if (supported) contract['looks'] = <String, dynamic>{};
  }
  Json get looks => contract['looks'];
  final saved = <(String, Json)>[];
  final uploads = <Uint8List>[];
  String? refuseUpload, refuseSave;

  void unread(String id, int count) =>
      contract['rooms'].firstWhere((r) => r['id'] == id).addAll({'readSeq': 0, 'lastReply': count, 'unreadCount': count});

  @override
  Future<Map<String, dynamic>> uploadIcon(String name, String? path, Uint8List? bytes) async {
    if (refuseUpload case final reason?) throw HubUnreachable(reason);
    uploads.add(bytes!);
    return {'file': '/v1/files/new-picture', 'type': 'gif'};
  }

  @override
  Future<void> saveLook(String id, Json change) async {
    if (refuseSave case final reason?) throw HubUnreachable(reason);
    saved.add((id, change));
    final look = looks.putIfAbsent(id, () => <String, dynamic>{}) as Json;
    if (change.containsKey('icon')) look['icon'] = change['icon'];
    if (!change.containsKey('title')) return;
    if (id == 'chat') {
      look['title'] = change['title'];
    } else {
      contract['channels'].firstWhere((c) => c['id'] == id)['title'] = change['title'] ?? '원래 이름';
    }
  }

  @override
  Future<void> saveNavigation(Json change) async {}
}

class _SpaceHub extends LookHub implements SpaceApi {
  _SpaceHub({super.supported});
  final Json row = {
    'id': 'trip',
    'title': '여행',
    'revision': 4,
    'contentVersion': 0,
    'attached': false,
    'visible': true,
    'placement': 'pinned',
    'screen': {'schemaVersion': 1, 'widgets': <Json>[]},
  };
  @override
  Future<List<Space>> spaces() async => [Space.fromJson(row)];
  @override
  Future<Space> space(String id) async => Space.fromJson(row);
  @override
  Future<void> archiveSpace(String id, int revision) async {}
  @override
  Future<Space> updateSpace(String id, String command, Json data) async => space(id);
}

class _Picker extends FilePickerPlatform {
  _Picker(this.path);
  String path;
  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => [LocalAttachment(XFile(path))];
}

Uint8List fixture(String name) => File('test/fixtures/pictures/$name').readAsBytesSync();

void main() {
  final mac = TargetPlatformVariant.only(TargetPlatform.macOS);
  final both = TargetPlatformVariant(const {TargetPlatform.android, TargetPlatform.macOS});
  Finder row(String id) => find.byKey(ValueKey('channel-$id'));
  Finder inRow(String id, Finder f) => find.descendant(of: row(id), matching: f);
  final editor = find.byType(ChannelLookEditor);
  final name = find.byKey(const ValueKey('look-name'));

  Future<void> sidebar(WidgetTester t) async {
    if (find.byKey(const ValueKey('sidebar')).evaluate().isNotEmpty) return;
    if (isMac) {
      t.binding.defaultBinaryMessenger.handlePlatformMessage(
        'modori/desktop',
        const StandardMethodCodec().encodeMethodCall(const MethodCall('toggleSidebar')),
        (_) {},
      );
    } else {
      await t.tap(find.byTooltip('메뉴').first);
    }
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> menu(WidgetTester t, Finder f) async {
    if (isMac) {
      await t.tap(f, buttons: kSecondaryButton);
    } else {
      await t.longPress(f);
    }
    await t.pumpAndSettle();
  }

  /// Image decoding finishes outside the fake clock.
  Future<void> load(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 20));
    }
  }

  Future<T> served<T>(Future<T> Function() run, Map<String, List<int>> files) => withAttachments(
    run,
    () => MockClient(
      (r) async => switch (files[r.url.pathSegments.last]) {
        null => http.Response('', 404),
        final bytes => http.Response.bytes(bytes, 200),
      },
    ),
  );

  testWidgets('the main row is called 대화 without a face and starts at the channel heading', (t) async {
    for (final size in [const Size(344, 796), const Size(880, 900), const Size(1280, 800)]) {
      final app = await pumpApp(t, size, hub: LookHub());
      await sidebar(t);
      final title = inRow('chat', find.text('대화'));
      expect(title, findsOneWidget);
      expect(inRow('chat', find.byType(Character)), findsNothing);
      expect(inRow('chat', find.byType(Icon)), findsNothing);
      expect(t.getTopLeft(title).dx, moreOrLessEquals(t.getTopLeft(find.text('채널')).dx, epsilon: .01));
      expect(app.assistant.value.name, '모도리', reason: 'the assistant keeps its own name');
      await t.pumpWidget(const SizedBox());
    }
  }, variant: both);

  testWidgets('every kind of picture uses one slot and leaves names aligned', (t) async {
    final hub = LookHub();
    hub.looks.addAll({
      'chat': {
        'icon': {'name': 'home'},
        'title': '우리 집',
      },
      'recipe': {
        'icon': {'name': 'cooking'},
      },
      'videos': {
        'icon': {'name': 'icon_from_a_newer_app'},
      },
      'english': {
        'icon': {'file': '/v1/files/move', 'type': 'gif'},
      },
      'sky': {
        'icon': {'file': '/v1/files/missing', 'type': 'png'},
      },
      'sea': {
        'icon': {'file': '/v1/files/broken', 'type': 'webp'},
      },
    });
    await served(
      () async {
        await pumpApp(t, const Size(410, 920), hub: hub);
        await sidebar(t);
        await load(t);
        final ids = ['chat', 'recipe', 'videos', 'english', 'sky', 'sea'];
        final slots = {for (final id in ids) t.getRect(inRow(id, find.byType(ChannelGlyph)))}
            .map((r) => (r.left, r.width, r.height))
            .toSet();
        expect(slots, hasLength(1));
        final texts = {for (final id in ids) t.getTopLeft(inRow(id, find.byType(Text)).last).dx};
        expect(texts, hasLength(1));
        expect(inRow('chat', find.text('우리 집')), findsOneWidget);
        expect(inRow('recipe', find.byIcon(Symbols.cooking)), findsOneWidget);
        expect(inRow('videos', find.byIcon(Symbols.movie)), findsOneWidget, reason: 'unknown names keep the default');
        expect(inRow('english', find.byType(Image)), findsOneWidget);
        expect(inRow('sky', find.byType(ExtensionPicture)), findsOneWidget, reason: 'missing file');
        expect(inRow('sea', find.byType(ExtensionPicture)), findsOneWidget, reason: 'broken file');
      },
      {
        'move': fixture('move.gif'),
        'broken': [1, 2, 3],
      },
    );
    expect(t.takeException(), isNull);
  }, variant: both);

  testWidgets('a name and icon are saved together, and emptying both restores the defaults', (t) async {
    final hub = LookHub();
    final app = await pumpApp(t, const Size(410, 920), hub: hub);
    await sidebar(t);
    for (final (id, before) in [('chat', '대화'), ('english', '영어-공부')]) {
      await menu(t, row(id));
      await tap(t, find.text('꾸미기'));
      expect(t.widget<TextField>(name).controller!.text, before);
      for (final (_, label) in channelIcons.values) {
        expect(find.bySemanticsLabel(label), findsOneWidget);
      }
      await t.enterText(name, '  공부방 ');
      await tap(t, find.byKey(const ValueKey('look-book')));
      await tap(t, find.text('저장'));
      expect(editor, findsNothing);
      expect(hub.saved.last.$1, id);
      expect(hub.saved.last.$2, {
        'title': '공부방',
        'icon': {'name': 'book'},
      });
      expect(inRow(id, find.text('공부방')), findsOneWidget);
      expect(inRow(id, find.byIcon(Symbols.menu_book)), findsOneWidget);

      await menu(t, row(id));
      await tap(t, find.text('꾸미기'));
      await t.enterText(name, '');
      await tap(t, find.text('그림 없애기'));
      await tap(t, find.text('저장'));
      expect(hub.saved.last.$2, {'title': null, 'icon': null});
      expect(inRow(id, find.byIcon(Symbols.menu_book)), findsNothing);
      expect(inRow(id, find.text(id == 'chat' ? '대화' : '원래 이름')), findsOneWidget);
    }
    expect(app.assistant.value.name, '모도리');
    final count = hub.saved.length;
    await menu(t, row('chat'));
    await tap(t, find.text('꾸미기'));
    await tap(t, find.text('저장'));
    expect(hub.saved, hasLength(count), reason: 'nothing changed');
  }, variant: both);

  testWidgets('one menu item covers the name and picture, and an older hub keeps the rename', (t) async {
    for (final supported in [true, false]) {
      await t.pumpWidget(const SizedBox());
      await pumpApp(t, const Size(410, 920), hub: _SpaceHub(supported: supported));
      await sidebar(t);
      for (final (key, space) in [('channel-english', false), ('space-trip', true)]) {
        await menu(t, find.byKey(ValueKey(key)));
        expect(find.text('꾸미기'), supported ? findsOneWidget : findsNothing);
        expect(find.text('이름 변경'), supported ? findsNothing : findsOneWidget);
        expect(find.text('삭제'), space ? findsOneWidget : findsNothing);
        Navigator.pop(t.element(find.text(supported ? '꾸미기' : '이름 변경')));
        await t.pumpAndSettle();
      }
    }
  }, variant: both);

  testWidgets('a hub without looks keeps the previous menus and still shows the default row', (t) async {
    final hub = LookHub(supported: false);
    final app = await pumpApp(t, const Size(410, 920), hub: hub);
    await sidebar(t);
    expect(inRow('chat', find.text('대화')), findsOneWidget);
    await menu(t, row('english'));
    expect(find.text('이름 변경'), findsOneWidget);
    expect(find.text('꾸미기'), findsNothing);
    Navigator.pop(t.element(find.text('이름 변경')));
    await t.pumpAndSettle();
    await menu(t, row('chat'));
    expect(find.text('꾸미기'), findsNothing);
    expect(await app.chat.saveLook('chat', {'title': '수다'}), '허브를 업데이트해 주세요.');
    expect(hub.saved, isEmpty);
  }, variant: both);

  testWidgets('an uploaded picture is checked here, kept through a failed save and previewed', (t) async {
    final hub = LookHub();
    final old = FilePickerPlatform.instance;
    final picker = _Picker('test/fixtures/hub/spaces.json');
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = old);
    await served(() async {
      await pumpApp(t, const Size(1280, 800), hub: hub);
      await menu(t, row('english'));
      await tap(t, find.text('꾸미기'));
      final upload = find.byKey(const ValueKey('look-upload'));
      await t.tap(upload);
      await load(t);
      expect(find.textContaining('이 파일은 열 수 없어요'), findsOneWidget);
      expect(hub.uploads, isEmpty);

      picker.path = 'test/fixtures/pictures/move.gif';
      await t.tap(upload);
      await load(t);
      await t
          .pumpAndSettle(const Duration(milliseconds: 10), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 1))
          .catchError((_) => 0);
      expect(find.textContaining('이 파일은 열 수 없어요'), findsNothing);
      expect(find.text('move.gif'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('look-preview')), matching: find.byType(Image)), findsOneWidget);

      Future<void> save() async {
        await t.tap(find.text('저장'));
        await load(t);
        await t.pump(const Duration(seconds: 1));
      }

      hub.refuseUpload = '그림이 너무 커요. 더 작거나 짧은 파일을 골라 주세요.';
      await save();
      expect(find.text(hub.refuseUpload!), findsOneWidget);
      hub
        ..refuseUpload = null
        ..refuseSave = '연결할 수 없어요.';
      await save();
      expect(find.text('연결할 수 없어요.'), findsOneWidget);
      hub.refuseSave = null;
      await save();
      expect(editor, findsNothing);
      expect(hub.uploads.single, fixture('move.gif'), reason: 'retrying the save reuses the upload');
      expect(hub.saved.single.$2, {
        'icon': {'file': '/v1/files/new-picture', 'type': 'gif'},
      });
      expect(inRow('english', find.byType(Image)), findsOneWidget);
    }, {'new-picture': fixture('move.gif')});
  }, variant: mac);

  testWidgets('pictures are prepared by content, not by file name', (t) async {
    await t.runAsync(() async {
      final gif = await preparePicture('사진.png', fixture('move.gif'));
      expect(gif.bytes, fixture('move.gif'));
      expect((await preparePicture('a', fixture('move.webp'))).bytes, fixture('move.webp'));
      final photo = await preparePicture('a.jpg', fixture('photo.jpg'));
      expect(photo.type, 'png');
      final shown = await decodeImageFromList(photo.bytes);
      expect((shown.width, shown.height), (384, 256), reason: 'the short side fills the slot');
      final big = Uint8List(11 << 20)..setAll(0, fixture('move.gif'));
      await expectLater(preparePicture('big.gif', big), throwsA(isA<PictureRejected>()));
      for (final bytes in [Uint8List(0), fixture('photo.jpg').sublist(0, 40), Uint8List(5 << 20)..setAll(0, 'RIVE'.codeUnits)]) {
        await expectLater(preparePicture('x', bytes), throwsA(isA<PictureRejected>()));
      }
    });
  });

  testWidgets('unread counts and pins stay on rows with and without a picture', (t) async {
    final hub = _SpaceHub()
      ..unread('chat', 3)
      ..unread('english', 5);
    hub.looks.addAll({
      'english': {
        'icon': {'name': 'star'},
      },
      'trip': {
        'icon': {'name': 'plane'},
      },
    });
    final app = await pumpApp(t, const Size(1280, 800), hub: hub);
    app.chat.openRoom('recipe');
    await t.pumpAndSettle();
    hub
      ..unread('chat', 3)
      ..unread('english', 5);
    await app.chat.syncChat();
    await t.pumpAndSettle();
    expect(app.chat.channelUnreadCount('chat'), 3);
    expect(inRow('chat', find.text('3')), findsOneWidget);
    expect(inRow('english', find.text('5')), findsOneWidget);
    final trip = find.byKey(const ValueKey('space-trip'));
    expect(find.descendant(of: trip, matching: find.byIcon(Symbols.flight)), findsOneWidget);
    expect(find.descendant(of: trip, matching: find.byIcon(Symbols.push_pin)), findsOneWidget);
    await menu(t, trip);
    await tap(t, find.text('꾸미기'));
    await t.enterText(name, '제주');
    await tap(t, find.text('저장'));
    expect(hub.saved.last.$1, 'trip');
    expect(hub.saved.last.$2, {'title': '제주', 'revision': 4});
  }, variant: mac);

  testWidgets('moving pictures rest when nobody can see them', (t) async {
    final hub = LookHub();
    hub.looks['sea'] = {
      'icon': {'file': '/v1/files/move', 'type': 'gif'},
    };
    await served(() async {
      final app = await pumpApp(t, const Size(1280, 800), hub: hub);
      await load(t);
      bool moving() => TickerMode.valuesOf(t.element(inRow('sea', find.byType(Image)))).enabled;
      expect(moving(), isTrue);
      app.setActive(false);
      await t.pump();
      expect(moving(), isFalse);
      app.setActive(true);
      await t.pump();
      expect(moving(), isTrue);
      CharacterRuntime.powerSaving.value = true;
      await t.pump();
      expect(moving(), isFalse);
      CharacterRuntime.powerSaving.value = false;
      t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await t.pump();
      expect(moving(), isFalse);
      expect(t.widget<RawImage>(inRow('sea', find.byType(RawImage))).image, isNotNull, reason: 'a still frame remains');
      t.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await t.pump();
      expect(moving(), isTrue);
      t.view.physicalSize = const Size(1280, 240);
      await t.pump();
      await t.pump();
      final list = find.descendant(of: find.byKey(const ValueKey('sidebar')), matching: find.byType(ListView)).first;
      final position = t.state<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable)).first).position;
      expect(t.getRect(inRow('sea', find.byType(Image))).top, greaterThan(t.getRect(list).bottom));
      expect(moving(), isFalse, reason: 'below the fold');
      position.jumpTo(position.maxScrollExtent);
      await t.pump();
      await t.pump();
      expect(moving(), isTrue);
    }, {'move': fixture('move.gif')});
  }, variant: mac);

  testWidgets('the editor stays usable with large text, a keyboard and small windows', (t) async {
    final phone = !isMac;
    for (final size
        in phone ? [const Size(320, 640), const Size(410, 920), const Size(920, 410)] : [const Size(370, 420), const Size(1280, 800)]) {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await pumpApp(t, size, hub: LookHub());
      // The tab bar behind the editor has its own limits at this text size.
      t.takeException();
      final context = t.element(find.byType(Scaffold).first);
      editChannelLook(context, 'english').ignore();
      await t.pumpAndSettle();
      if (phone) {
        t.view.viewInsets = FakeViewPadding(bottom: size.height * .4);
        await t.pumpAndSettle();
      }
      expect(t.takeException(), isNull, reason: '$size');
      expect(find.text('저장').hitTestable(), findsOneWidget, reason: '$size');
      expect(find.text('취소').hitTestable(), findsOneWidget, reason: '$size');
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('look-upload')),
        60,
        scrollable: find.descendant(of: editor, matching: find.byType(Scrollable)).first,
      );
      expect(t.takeException(), isNull);
      t.view.resetViewInsets();
      await t.pumpWidget(const SizedBox());
      app.dispose();
    }
  }, variant: both);
}
