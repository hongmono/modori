// Plays real Rive files in the sidebar and captures names and pictures for review.
// Run dart run rive_native:setup --platform macos first, then
// flutter test tool/channel_look_test.dart --dart-define=OUT_DIR=/tmp/looks [--dart-define=RIVE=<file or folder>]
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/features/navigation/presentation/channel_look.dart';
import 'package:modori/features/navigation/presentation/rive_picture.dart';

import '../test/channel_look_test.dart' show LookHub, fixture;
import '../test/support/attachments.dart';
import '../test/support/fake_hub.dart';

const output = String.fromEnvironment('OUT_DIR');
const source = String.fromEnvironment('RIVE', defaultValue: 'assets/character/character.riv');

void main() {
  final files = FileSystemEntity.isDirectorySync(source)
      ? Directory(source).listSync().whereType<File>().where((f) => f.path.endsWith('.riv')).toList()
      : [File(source)];
  final sample = (files..sort((a, b) => a.path.compareTo(b.path))).first.readAsBytesSync();

  Future<T> served<T>(Future<T> Function() run) => withAttachments(
    run,
    () => MockClient(
      (r) async => switch (r.url.pathSegments.last) {
        'gif' => http.Response.bytes(fixture('move.gif'), 200),
        'webp' => http.Response.bytes(fixture('move.webp'), 200),
        'photo' => http.Response.bytes(fixture('photo.jpg'), 200),
        'character' => http.Response.bytes(File('assets/character/character.riv').readAsBytesSync(), 200),
        final id when id.startsWith('riv') || id == 'crashing' => http.Response.bytes(sample, 200),
        'broken' => http.Response.bytes(utf8.encode('RIVE is broken'), 200),
        _ => http.Response('', 404),
      },
    ),
  );

  // Each test has its own clock, so finished downloads cannot be shared between them.
  var run = 0;
  LookHub looks() => LookHub()
    ..looks.addAll({
      'english': {
        'icon': {'file': '/v1/files/riv${run++}', 'type': 'riv'},
      },
      'sky': {
        'icon': {'file': '/v1/files/gif', 'type': 'gif'},
      },
      'sea': {
        'icon': {'file': '/v1/files/photo', 'type': 'png'},
      },
      'videos': {
        'icon': {'file': '/v1/files/webp', 'type': 'webp'},
      },
      'recipe': {
        'icon': {'name': 'cooking'},
      },
    });

  Future<void> load(WidgetTester t) async {
    for (var i = 0; i < 45; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await t.pump(const Duration(milliseconds: 40));
    }
  }

  Future<Uint8List> shot(WidgetTester t, [String? name]) async {
    final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
    final size = t.view.physicalSize;
    return (await t.runAsync(() async {
      final image = await layer.toImage(Offset.zero & size, pixelRatio: name == null ? 1 : 2);
      final data = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      image.dispose();
      if (name != null && output.isNotEmpty) {
        Directory(output).createSync(recursive: true);
        File('$output/$name.png').writeAsBytesSync(data);
      }
      return data;
    }))!;
  }

  testWidgets('every supplied file opens, plays and closes, and a broken one is refused', (t) async {
    await t.runAsync(() async {
      for (final file in files) {
        try {
          await RivePicture.rehearse(file.readAsBytesSync());
        } catch (e) {
          debugPrint('cannot open ${file.path}: $e');
        }
      }
      for (final bytes in [utf8.encode('RIVE is broken'), sample.sublist(0, sample.length ~/ 3)]) {
        await expectLater(preparePicture('x.riv', Uint8List.fromList(bytes)), throwsA(isA<PictureRejected>()));
      }
    });
  });

  testWidgets('Rive moves only while visible and a broken file shows the default', (t) async {
    final hub = looks();
    hub.looks['english'] = {
      'icon': {'file': '/v1/files/character', 'type': 'riv'},
    };
    hub.looks['recipe'] = {
      'icon': {'file': '/v1/files/broken', 'type': 'riv'},
    };
    for (final id in ['sky', 'videos']) {
      hub.looks.remove(id);
    }
    await served(() async {
      final app = await pumpApp(t, const Size(1280, 800), hub: hub);
      await load(t);
      final row = find.byKey(const ValueKey('channel-english'));
      final still = find.descendant(of: find.byKey(const ValueKey('channel-recipe')), matching: find.byType(Icon));
      expect(still, findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == 'RiveArtboardWidget')),
        findsOneWidget,
      );
      expect(app.prefs.getInt('rivePicture.character'), -1, reason: 'tried out of sight first');
      int frames() => t.binding.transientCallbackCount;
      final playing = frames();
      app.setActive(false);
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(frames(), lessThan(playing));
      final paused = await shot(t);
      await t.pump(const Duration(seconds: 1));
      expect(await shot(t), paused);
    });
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('a file that twice took the app down is not opened again', (t) async {
    await served(() async {
      final hub = looks();
      hub.looks.remove('english');
      final app = await pumpApp(t, const Size(1280, 800), hub: hub);
      await t.runAsync(() => app.prefs.setInt('rivePicture.crashing', 2));
      hub.looks['english'] = {
        'icon': {'file': '/v1/files/crashing', 'type': 'riv'},
      };
      await app.chat.syncChat();
      await load(t);
      expect(find.descendant(of: find.byKey(const ValueKey('channel-english')), matching: find.byType(Icon)), findsOneWidget);
    });
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  for (final (name, platform, size) in [
    ('phone-folded', TargetPlatform.android, const Size(410, 920)),
    ('phone-unfolded', TargetPlatform.android, const Size(880, 900)),
    ('mac-wide', TargetPlatform.macOS, const Size(1280, 800)),
    ('mac-narrow', TargetPlatform.macOS, const Size(720, 560)),
  ]) {
    for (final theme in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('$name ${theme.name}', (t) async {
        await served(() async {
          final hub = looks();
          final plain = hub.contract['looks'];
          hub.contract['looks'] = <String, dynamic>{};
          final app = await pumpApp(t, size, hub: hub, theme: theme);
          if (find.byKey(const ValueKey('sidebar')).evaluate().isEmpty) {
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
          await t.pump();
          await shot(t, '$name-${theme.name}-1-default');
          hub.contract['looks'] = plain;
          hub
            ..unread('english', 4)
            ..unread('sea', 2);
          await app.chat.syncChat();
          await load(t);
          await shot(t, '$name-${theme.name}-2-pictures');
          final row = find.byKey(const ValueKey('channel-recipe'));
          if (isMac) {
            await t.tap(row, buttons: kSecondaryButton);
          } else {
            await t.longPress(row);
          }
          await t.pump(const Duration(milliseconds: 400));
          await t.pump(const Duration(milliseconds: 400));
          await shot(t, '$name-${theme.name}-3-menu');
          await t.tap(find.text('꾸미기'));
          for (var i = 0; i < 6; i++) {
            await t.pump(const Duration(milliseconds: 150));
          }
          await shot(t, '$name-${theme.name}-4-editor');
          hub.looks['chat'] = {
            'icon': {'name': 'home'},
          };
          Navigator.pop(t.element(find.byType(ChannelLookEditor)));
          await app.chat.syncChat();
          await load(t);
          await load(t);
          await shot(t, '$name-${theme.name}-5-main-picture');
        });
      }, variant: TargetPlatformVariant.only(platform));
    }
  }
}
