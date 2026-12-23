import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/character/character_session.dart';
import 'package:modori/features/chat/presentation/character.dart';
import 'package:modori/features/chat/presentation/desktop_pet.dart';
import 'package:modori/features/chat/presentation/pet_frames.dart';
import 'package:modori/features/navigation/presentation/shell.dart';
import 'package:modori/features/settings/presentation/settings.dart';

import 'character_studio_test.dart' show StudioHub;
import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

class _Artist implements PetArtist {
  _Artist(this.animation);
  final Uint8List? animation;
  bool disposed = false;
  @override
  Map<String, double> get rounds => {'idle': 2.8};
  @override
  Future<ByteData?> draw(CharacterMood mood, double seconds, int side, {PetPart? part}) async =>
      ByteData((part?.width ?? side) * (part?.height ?? side) * 4);
  @override
  void dispose() => disposed = true;
}

void main() {
  const channel = MethodChannel('modori/pet');
  final mac = TargetPlatformVariant.only(TargetPlatform.macOS);
  final artists = <_Artist>[];
  final calls = <MethodCall>[];
  var shows = true;

  setUp(() {
    artists.clear();
    calls.clear();
    shows = true;
    final open = PetController.openArtist;
    PetController.openArtist = (animation) async {
      final artist = _Artist(animation);
      artists.add(artist);
      return artist;
    };
    addTearDown(() => PetController.openArtist = open);
  });

  Future<AppState> pump(WidgetTester t, {Size size = const Size(1280, 860), ChatHub? hub, bool native = true}) async {
    if (native) {
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'supported' => true,
          'show' => shows,
          _ => null,
        };
      });
      addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    }
    final app = await pumpApp(t, size, hub: hub ?? (ChatHub()..fillChat(2)));
    if (native) await app.pet.start();
    await t.pumpAndSettle();
    return app;
  }

  Future<Object?> native(WidgetTester t, String method, [Object? arguments]) async {
    Object? reply;
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall(method, arguments)),
      (data) => reply = data == null ? null : channel.codec.decodeEnvelope(data),
    );
    await t.pumpAndSettle();
    return reply;
  }

  List<Object?> said() => [
    for (final c in calls)
      if (c.method == 'say') (c.arguments as Map)['text'],
  ];
  Object? mood() => (calls.lastWhere((c) => c.method == 'mood').arguments as Map)['mood'];

  /// Faces that take part in the app. An empty box keeps no place either.
  Iterable<Size> faces(WidgetTester t) => find.byType(Character).evaluate().map((e) => e.size!).where((size) => size != Size.zero);

  testWidgets('the character stays in the app until it is asked out, and comes back', (t) async {
    final app = await pump(t);
    expect(calls.map((c) => c.method), ['supported']);
    expect(faces(t), isNotEmpty);

    await app.pet.setOut(true);
    await t.pumpAndSettle();
    expect(calls.where((c) => c.method == 'show'), hasLength(1));
    expect(app.prefs.getBool('desktopPet'), isTrue);
    expect(faces(t), isEmpty);
    expect(find.byType(CharacterHeader), findsNothing);
    expect(find.text(app.assistant.value.name), findsWidgets, reason: 'the name takes the place of the face');
    expect(t.takeException(), isNull);

    await native(t, 'home');
    expect(calls.last.method, 'hide');
    expect(app.prefs.getBool('desktopPet'), isFalse);
    expect(artists.single.disposed, isTrue);
    expect(find.byType(CharacterHeader), findsOneWidget);
  }, variant: mac);

  for (final size in const [Size(1500, 860), Size(1100, 700), Size(640, 480)]) {
    testWidgets('no hole is left at $size', (t) async {
      final hub = ChatHub()..fillChat(2);
      final room = hub.contract['rooms'].firstWhere((r) => r['id'] == 'chat')..addAll({'typing': true, 'status': '정리 중'});
      final app = await pump(t, size: size, hub: hub);
      expect(room['status'], '정리 중');
      final pill = find.byKey(const ValueKey('progress-pill'));
      final now = find.byKey(const ValueKey('assistant-now'));
      final (left, top) = (t.getTopLeft(pill).dx, now.evaluate().isEmpty ? null : t.getTopLeft(now).dy);
      await app.pet.setOut(true);
      await t.pumpAndSettle();
      expect(faces(t), isEmpty);
      expect(t.getTopLeft(pill).dx, closeTo(left - 36, .01), reason: 'the capsule moves to where the face began');
      if (top != null) expect(t.getTopLeft(now).dy, lessThan(top - 100), reason: 'the panel starts at its top');
      expect(t.takeException(), isNull);
    }, variant: mac);
  }

  testWidgets('a window that does not open leaves the character in the app', (t) async {
    shows = false;
    final app = await pump(t);
    await app.pet.setOut(true);
    await t.pumpAndSettle();
    expect(app.container.read(petProvider), (supported: true, out: false, failed: true, size: 100));
    expect(faces(t), isNotEmpty);
    expect(artists.single.disposed, isTrue);
  }, variant: mac);

  testWidgets('a character that cannot be drawn leaves it in the app too', (t) async {
    PetController.openArtist = (_) async => throw const FormatException();
    final app = await pump(t);
    await app.pet.setOut(true);
    await t.pumpAndSettle();
    expect(app.container.read(petOutProvider), isFalse);
    expect(calls.where((c) => c.method == 'show'), isEmpty);
    expect(faces(t), isNotEmpty);
  }, variant: mac);

  testWidgets('a quick on, off and on ends outside', (t) async {
    final app = await pump(t);
    app.pet.setOut(true);
    app.pet.setOut(false);
    await app.pet.setOut(true);
    await t.pumpAndSettle();
    expect(app.container.read(petOutProvider), isTrue);
    expect(calls.lastWhere((c) => c.method == 'show' || c.method == 'hide').method, 'show');
  }, variant: mac);

  testWidgets('it comes out again after a restart', (t) async {
    final app = await pump(t, native: false);
    app.prefs.setBool('desktopPet', true);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async => call.method == 'hide' ? null : true);
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await app.pet.start();
    await t.pumpAndSettle();
    expect(app.container.read(petOutProvider), isTrue);
  }, variant: mac);

  testWidgets('the conversation shows on it: thinking, the answer, and where a press leads', (t) async {
    final hub = ChatHub()..fillChat(2);
    final rooms = hub.contract['rooms'] as List;
    final room = rooms.firstWhere((r) => r['id'] == 'chat')..['lastReply'] = 2;
    final app = await pump(t, hub: hub);
    await app.pet.setOut(true);
    await t.pumpAndSettle();
    expect(said(), isEmpty, reason: 'what was there before is not news');

    room.addAll({'typing': true, 'status': '읽었어요'});
    app.chat.directory = await hub.directory();
    await t.pump();
    expect(mood(), 'thinking');

    room.addAll({'typing': false, 'lastReply': 3});
    app.chat.directory = await hub.directory();
    await t.pump();
    expect(said(), isEmpty, reason: 'the words follow');
    final before = app.chat.messages;
    final answer = before.first.copyWith(seq: 3, id: 'reply', author: 'engine', text: '**다** 했어요.\n\n- [문서](https://example.com)');
    app.chat.messages = [answer, ...before];
    await t.pump();
    expect(said(), ['다 했어요. 문서']);
    expect(mood(), 'answering');
    app.chat.messages = [answer.copyWith(text: '다 했어요. 정말로요.'), ...before];
    await t.pump();
    expect(said(), hasLength(1), reason: 'an edit is not another answer');
    await t.pump(const Duration(seconds: 3));
    expect(mood(), 'idle');

    app.chat.openRoom('walk');
    await t.pumpAndSettle();
    await native(t, 'open', true);
    expect(app.chat.roomId, 'chat');

    app.settings.state = app.settings.state.change(preview: false);
    app.chat.messages = [answer.copyWith(seq: 4, id: 'next', text: '비밀'), ...app.chat.messages];
    await t.pump(const Duration(seconds: 3));
    expect(said().last, '답이 왔어요');
  }, variant: mac);

  testWidgets('it wears the chosen character and follows a change', (t) async {
    final app = await pump(t);
    final portrait = Uint8List.sublistView(await rootBundle.load('assets/character/idle.png'));
    app.character.active.value = CharacterRig.forTest('11111111-2222-3333-4444-555555555555', portrait);
    await app.pet.setOut(true);
    await t.pumpAndSettle();
    expect(artists.single.animation, isNotNull);
    app.character.active.value = null;
    await t.pumpAndSettle();
    expect(artists, hasLength(2));
    expect(artists.first.disposed, isTrue);
    expect(artists.last.animation, isNull);
    expect(calls.last.method, 'look');
    expect(calls.last.arguments, {
      'rounds': {'idle': 2.8},
    });
    final ask = ByteData(32)..setFloat64(0, .1, Endian.little);
    for (final (i, number) in [16, 2, 4, 10, 8].indexed) {
      ask.setInt32(8 + 4 * i, number, Endian.little);
    }
    ask.buffer.asUint8List().setAll(28, 'idle'.codeUnits);
    ByteData? frame;
    await t.binding.defaultBinaryMessenger.handlePlatformMessage('modori/pet/frame', ask, (data) => frame = data);
    expect(frame!.lengthInBytes, 10 * 8 * 4, reason: 'only the part that was asked for');
  }, variant: mac);

  testWidgets('it stands still with the motion setting or reduced motion', (t) async {
    final app = await pump(t);
    await app.pet.setOut(true);
    await t.pumpAndSettle();
    bool still() => (calls.lastWhere((c) => c.method == 'mood').arguments as Map)['still'] as bool;
    expect(still(), isFalse);
    app.settings.setCharacterMotion(false);
    await t.pump();
    expect(still(), isTrue);
    app.settings.setCharacterMotion(true);
    await t.pump();
    expect(still(), isFalse);
    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await t.pump();
    expect(still(), isTrue);
  }, variant: mac);

  testWidgets('settings: the switch, and the one preview that stays', (t) async {
    final app = await pump(t, hub: StudioHub()..fillChat(1));
    showSettings(t.element(find.byType(AppShell)));
    await t.pumpAndSettle();
    final row = find.textContaining('꺼내기');
    final list = find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable)).first;
    await t.scrollUntilVisible(row, 200, scrollable: list);
    await t.ensureVisible(row);
    await t.pumpAndSettle();
    final toggle = find.descendant(
      of: find.ancestor(of: row, matching: find.byType(Row)).first,
      matching: find.byType(Switch),
    );
    expect(t.widget<Switch>(toggle).value, isFalse);
    await t.tap(toggle);
    await t.pumpAndSettle();
    expect(t.widget<Switch>(toggle).value, isTrue);
    expect(app.container.read(petOutProvider), isTrue);
    expect(faces(t), isEmpty);
    await t.scrollUntilVisible(find.text('비서 프로필'), -200, scrollable: list);
    await t.ensureVisible(find.text('비서 프로필'));
    await t.pumpAndSettle();
    await t.tap(find.text('비서 프로필'));
    await t.pumpAndSettle();
    expect(faces(t), hasLength(1), reason: 'only the look to choose');
  }, variant: mac);

  testWidgets('settings: the size changes at once and stays after a restart', (t) async {
    final app = await pump(t, hub: StudioHub()..fillChat(1));
    await app.pet.setOut(true);
    expect((calls.singleWhere((c) => c.method == 'show').arguments as Map)['size'], 1);
    expect((calls.singleWhere((c) => c.method == 'show').arguments as Map)['rounds'], {'idle': 2.8});
    showSettings(t.element(find.byType(AppShell)));
    await t.pumpAndSettle();
    final row = find.textContaining(RegExp(r'^바탕화면 .* 크기$'));
    await t.scrollUntilVisible(
      row,
      200,
      scrollable: find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable)).first,
    );
    await t.ensureVisible(row);
    await t.pumpAndSettle();
    await t.tap(row);
    await t.pumpAndSettle();
    await t.tap(find.text('150%').last);
    await t.pumpAndSettle();
    expect(calls.last.method, 'size');
    expect(calls.last.arguments, {'size': 1.5});
    expect(app.container.read(petProvider), (supported: true, out: true, failed: false, size: 150));
    expect(app.prefs.getInt('desktopPetSize'), 150);

    // The next time it comes out.
    await app.pet.setOut(false);
    app.container.invalidate(petProvider);
    await app.pet.start();
    await app.pet.setOut(true);
    expect((calls.lastWhere((c) => c.method == 'show').arguments as Map)['size'], 1.5);
    app.prefs.setInt('desktopPetSize', 9000);
    app.container.invalidate(petProvider);
    expect(app.container.read(petProvider).size, 100, reason: 'only the sizes that can be chosen');
  }, variant: mac);

  testWidgets('without the native window there is no switch', (t) async {
    final app = await pump(t, native: false);
    expect(app.container.read(petProvider).supported, isFalse);
    showSettings(t.element(find.byType(AppShell)));
    await t.pumpAndSettle();
    expect(find.textContaining('꺼내기'), findsNothing);
  }, variant: const TargetPlatformVariant({TargetPlatform.macOS, TargetPlatform.windows, TargetPlatform.android}));

  test('an answer becomes one short line', () {
    expect(petLine('## 결과\n\n본문이에요.\n\n```dart\nfinal a = 1;\n```\n| a |\n|---|\n| b |'), '결과 본문이에요.');
    expect(petLine('```\ncode\n```'), '답이 왔어요');
    final long = petLine('가나다라 ' * 40);
    expect(long.characters.length, lessThanOrEqualTo(61));
    expect(long, endsWith('…'));
  });
}
