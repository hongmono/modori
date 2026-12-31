import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/network/attachments.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/ui/extension_icon.dart';
import 'package:modori/core/ui/icon_picture.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/theme.dart';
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

  /// Null on a hub without the list.
  List<Json>? own;
  final dropped = <(String, List<String>)>[];

  @override
  Future<List<dynamic>?> icons() async => own;

  @override
  Future<void> deleteIcon(String id, List<String> usedBy) async {
    final row = own!.firstWhere((row) => row['file'] == '/v1/files/$id');
    if ((row['usedBy'] as List).any((c) => !usedBy.contains(c['id']))) throw const HubUnreachable('허브 오류 409');
    dropped.add((id, usedBy));
    own!.remove(row);
    looks.removeWhere((_, look) => look['icon']?['file'] == row['file']);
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

/// Holds back its first list of icons.
class _SlowList extends LookHub {
  Completer<List<dynamic>?>? held = Completer();
  @override
  Future<List<dynamic>?> icons() => held?.future ?? super.icons();
}

class _SpaceHub extends LookHub implements SpaceApi {
  _SpaceHub({super.supported});
  final Json row = {
    'id': 'trip',
    'title': '여행',
    'revision': 4,
    'contentVersion': 0,
    'attached': false,
    'screen': {'schemaVersion': 1, 'widgets': <Json>[]},
  };
  @override
  Future<List<Space>> spaces() async => [Space.fromJson(row)];
  @override
  Future<Space> space(String id) async => Space.fromJson(row);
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
      for (final key in ['channel-english', 'space-trip']) {
        await menu(t, find.byKey(ValueKey(key)));
        expect(find.text('꾸미기'), supported ? findsOneWidget : findsNothing);
        expect(find.text('이름 변경'), supported ? findsNothing : findsOneWidget);
        expect(find.text('삭제'), findsNothing);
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

  /// A ring in one colour, or with a second colour inside.
  Future<Uint8List> ring(Color color, [Color? inside]) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    if (inside != null) canvas.drawCircle(const Offset(32, 32), 12, Paint()..color = inside);
    canvas.drawCircle(
      const Offset(32, 32),
      24,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );
    final image = await recorder.endRecording().toImage(64, 64);
    return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  }

  Json owned(String id, [List<String> usedBy = const []]) => {
    'file': '/v1/files/$id',
    'type': 'png',
    'usedBy': [
      for (final c in usedBy) {'id': c, 'title': c},
    ],
  };
  Finder ownIcon(String id) => find.byKey(ValueKey('look-/v1/files/$id'));

  testWidgets('own icons are chosen below the provided ones and deleted after a question', (t) async {
    final hub = LookHub()..own = [owned('mail', ['english', 'recipe']), owned('spare')];
    hub.looks['english'] = {
      'icon': {'file': '/v1/files/mail', 'type': 'png'},
    };
    final picture = (await t.runAsync(() => ring(const Color(0xFF86837B))))!;
    await served(() async {
      await pumpApp(t, const Size(410, 920), hub: hub);
      await sidebar(t);
      await menu(t, row('english'));
      await tap(t, find.text('꾸미기'));
      expect(find.text('내 아이콘'), findsOneWidget);
      expect(t.getTopLeft(ownIcon('mail')).dy, greaterThan(t.getBottomLeft(find.byKey(const ValueKey('look-wand'))).dy));
      expect(t.getSize(ownIcon('mail')), t.getSize(find.byKey(const ValueKey('look-wand'))));

      // The provided ones have no such menu.
      await menu(t, find.byKey(const ValueKey('look-wand')));
      expect(find.text('지우기'), findsNothing);

      await menu(t, ownIcon('spare'));
      expect(find.textContaining('쓰는 채널이 없어요'), findsOneWidget);
      await tap(t, find.text('취소').last);
      expect(hub.dropped, isEmpty);

      // Somebody chose it in the meantime. The owner hears of the new channel first.
      hub.own!.first['usedBy'] = owned('', ['english', 'recipe', 'sky'])['usedBy'];
      await menu(t, ownIcon('mail'));
      expect(find.textContaining('‘english’, ‘recipe’에서 쓰고 있어요'), findsOneWidget);
      await tap(t, find.text('지우기'));
      expect(hub.dropped, isEmpty);
      expect(find.text('내용이 바뀌었어요. 다시 시도해 주세요.'), findsOneWidget);
      await menu(t, ownIcon('mail'));
      expect(find.textContaining('‘sky’에서 쓰고 있어요'), findsOneWidget);
      await tap(t, find.text('지우기'));
      expect(hub.dropped.single.$2, ['english', 'recipe', 'sky']);
      expect(ownIcon('mail'), findsNothing);

      // The editor is back at the default and has nothing left to save.
      await tap(t, find.text('저장'));
      expect(hub.saved, isEmpty);
      expect(inRow('english', find.byType(IconPicture)), findsNothing);
      expect(inRow('english', find.byType(Icon)), findsOneWidget);

      await menu(t, row('english'));
      await tap(t, find.text('꾸미기'));
      await tap(t, ownIcon('spare'));
      await tap(t, find.text('저장'));
      expect(hub.saved.single.$2, {
        'icon': {'file': '/v1/files/spare', 'type': 'png'},
      });
      expect(inRow('english', find.byType(IconPicture)), findsOneWidget);
    }, {'mail': picture, 'spare': picture});
  }, variant: both);

  testWidgets('a hub without the list shows the provided icons only', (t) async {
    await pumpApp(t, const Size(410, 920), hub: LookHub());
    await sidebar(t);
    await menu(t, row('english'));
    await tap(t, find.text('꾸미기'));
    expect(find.text('내 아이콘'), findsNothing);
    expect(find.byKey(const ValueKey('look-upload')), findsOneWidget);
  }, variant: both);

  testWidgets('a drawing in one colour takes the colour of the text in light and dark', (t) async {
    final (line, art) = (await t.runAsync(
      () async => (await ring(const Color(0xFF86837B)), await ring(const Color(0xFF86837B), const Color(0xFFD03020))),
    ))!;
    await served(() async {
      for (final theme in [ThemeMode.light, ThemeMode.dark]) {
        final hub = LookHub();
        for (final id in ['sea', 'sky']) {
          hub.looks[id] = {
            'icon': {'file': '/v1/files/${id == 'sea' ? 'line' : 'art'}', 'type': 'png'},
          };
        }
        await pumpApp(t, const Size(1280, 800), hub: hub, theme: theme);
        await load(t);
        Image shown(String id) => t.widget(inRow(id, find.byType(Image)));
        expect(shown('sea').color, t.element(row('sea')).palette.text);
        expect(shown('sky').color, isNull, reason: 'it has colours of its own');
        await t.pumpWidget(const SizedBox());
      }
    }, {'line': line, 'art': art});
  }, variant: mac);

  testWidgets('a picture that is replaced while it is measured still shows', (t) async {
    final (first, second) = (await t.runAsync(() async => (await ring(const Color(0xFF112233)), await ring(const Color(0xFF445566)))))!;
    Widget shown(Uint8List bytes) => MaterialApp(home: IconPicture(MemoryImage(bytes), size: 32, color: Colors.red));
    await t.pumpWidget(shown(first));
    // Decoded, and its colours are still being read.
    await t.runAsync(() => precacheImage(iconImage(MemoryImage(first)), t.element(find.byType(IconPicture))));
    await t.pumpWidget(shown(second));
    await load(t);
    expect(t.widget<Opacity>(find.byType(Opacity)).opacity, 1);
    expect(t.widget<Image>(find.byType(Image)).color, Colors.red);
  });

  testWidgets('a slow list from before a deletion does not bring the icon back', (t) async {
    final hub = _SlowList()..own = [owned('mail')];
    final app = await pumpApp(t, const Size(1280, 800), hub: hub);
    final slow = app.chat.loadIcons();
    final late = hub.held!;
    hub.held = null;
    await app.chat.deleteIcon((icon: (name: null, file: '/v1/files/mail', type: 'png'), usedBy: const []));
    late.complete([owned('mail')]);
    await slow;
    expect(app.chat.ownIcons, isEmpty);
  }, variant: mac);

  testWidgets('a picture is downloaded once and kept on this device', (t) async {
    final dir = Directory.systemTemp.createTempSync('icons-');
    KeptIcons.folder = Directory('${dir.path}/icons');
    addTearDown(() {
      KeptIcons.folder = null;
      dir.deleteSync(recursive: true);
    });
    var requests = 0;
    final url = Uri.parse('http://hub.test/v1/files/line');
    await t.runAsync(
      () => withAttachments(
        () async {
          expect(await KeptIcons.read(url), [1, 2]);
          expect(await KeptIcons.read(url), [1, 2]);
          expect(requests, 1);
          await KeptIcons.only({'line'});
          expect(KeptIcons.folder!.listSync(), hasLength(1));
          await KeptIcons.only({});
          expect(KeptIcons.folder!.listSync(), isEmpty);
          await KeptIcons.read(url);
          expect(requests, 2);
          // An address cannot lead out of the folder.
          await KeptIcons.read(Uri.parse('http://hub.test/v1/files/a.b'));
          expect(KeptIcons.folder!.listSync(), hasLength(1));
        },
        () => MockClient((_) async {
          requests++;
          return http.Response.bytes([1, 2], 200);
        }),
      ),
    );
  });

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

  testWidgets('unread counts stay on rows with and without a picture', (t) async {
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
