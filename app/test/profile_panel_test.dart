import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/chat/presentation/bubble_flight.dart' show messageGap, replyGap;
import 'package:modori/features/chat/presentation/character.dart';
import 'package:modori/features/chat/presentation/chat.dart' show Composer;
import 'package:modori/features/chat/presentation/message.dart';
import 'package:modori/features/chat/presentation/rich_message.dart';
import 'package:modori/features/chat/presentation/progress.dart';
import 'package:modori/features/settings/presentation/profile.dart';
import 'package:modori/features/tasks/domain/tasks.dart';
import 'package:modori/features/tasks/presentation/tasks_panel.dart';

import 'conversations_test.dart' show ChatHub;
import 'kanban_test.dart' show sample;
import 'profile_screen_test.dart' show PersonalHub;
import 'support/fake_hub.dart';

class _WorkHub extends ChatHub implements SessionApi {
  int reads = 0;
  @override
  Future<List<Task>> tasks() async => [];
  @override
  Future<SessionSnapshot> sessions() async {
    reads++;
    return (
      rows: [
        for (var i = 1; i <= 6; i++) sample('run$i', SessionState.working, minutes: i * 10),
        sample('ask', SessionState.needsInput),
      ],
      disconnected: <String>{},
      archivedIds: <String>{},
    );
  }

  void work(String? status) => contract['rooms'].firstWhere((r) => r['id'] == 'chat').addAll({'typing': status != null, 'status': status});
}

void main() {
  final header = find.byType(CharacterHeader);
  final panel = find.byKey(const ValueKey('profile-panel'));
  final toggle = find.byKey(const ValueKey('profile-panel-toggle'));
  final inChat = find.descendant(of: find.byType(ListView), matching: find.byKey(const ValueKey('progress-pill')));
  final mac = TargetPlatformVariant.only(TargetPlatform.macOS);
  final tasksPanel = find.byKey(const ValueKey('tasks-panel'));
  final tasksButton = find.byKey(const ValueKey('tasks-button'));

  for (final size in [const Size(390, 844), const Size(880, 920)]) {
    testWidgets('face follows the reader without moving the text at $size', (t) async {
      final app = await pumpApp(t, size, hub: ChatHub()..fillChat(40));
      expect(t.getSize(header).width, 76);
      expect(t.getRect(header).center.dx, greaterThan(size.width / 2 - 1));
      final list = find.byKey(const PageStorageKey('chat'));
      final position = t.state<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable)).first).position;
      final gesture = await t.startGesture(t.getCenter(list));
      await gesture.moveBy(const Offset(0, 30));
      await t.pump();
      var last = 76.0;
      for (var i = 0; i < 12; i++) {
        final tile = find.byWidgetPredicate((w) => w is MessageTile && w.message.id == 'm36');
        final before = t.getTopLeft(tile).dy, offset = position.pixels;
        await gesture.moveBy(const Offset(0, 12));
        await t.pump();
        expect(t.getTopLeft(tile).dy - before, closeTo(position.pixels - offset, .01));
        final now = t.getSize(header).width;
        expect(now, lessThanOrEqualTo(last));
        expect(last - now, lessThan(8));
        last = now;
      }
      expect(last, 34);
      await gesture.up();
      await t.pumpAndSettle();
      app.chat.openRoom('walk');
      await t.pumpAndSettle();
      expect(header, findsNothing);
      app.goHome();
      await t.pumpAndSettle();
      await t.drag(list, const Offset(0, -900));
      await t.pumpAndSettle();
      expect(t.getSize(header).width, 76);
    });
  }

  testWidgets('two replies in a row stand further apart than a reply after the owner', (t) async {
    final hub = ChatHub()..fillChat(4);
    final rows = hub.contract['pages']['chat']['messages'] as List;
    // Newest first: m1 and m2 are replies in a row, then the owner's m3 and a reply m4.
    rows[1]['author'] = 'owner';
    await pumpApp(t, const Size(390, 844), hub: hub);
    Finder tile(String id) => find.byWidgetPredicate((w) => w is MessageTile && w.message.id == id);
    // From the end of a reply's text to the next message.
    double gap(String from, String to) => t.getTopLeft(tile(to)).dy - t.getBottomLeft(find.descendant(of: tile(from), matching: find.byType(RichMessage))).dy;
    expect(gap('m1', 'm2'), closeTo(replyGap, .5));
    expect(gap('m2', 'm3'), closeTo(messageGap, .5));
  });

  testWidgets('a conversation barely longer than the window keeps its large face and its end', (t) async {
    await pumpApp(t, const Size(390, 844), hub: ChatHub()..fillChat(13));
    final list = find.byKey(const PageStorageKey('chat'));
    final position = t.state<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable)).first).position;
    expect(position.maxScrollExtent, inExclusiveRange(0, 148));
    position.jumpTo(position.maxScrollExtent);
    final end = position.pixels;
    await t.pumpAndSettle();
    expect(position.pixels, end);
    expect(t.getSize(header).width, 76);
    expect(
      t.getTopLeft(find.byWidgetPredicate((w) => w is MessageTile && w.message.id == 'm1')).dy,
      greaterThan(t.getBottomLeft(header).dy),
    );
  });

  testWidgets('keyboard and short windows start small', (t) async {
    await pumpApp(t, const Size(390, 844), hub: ChatHub()..fillChat(20));
    t.view.viewInsets = const FakeViewPadding(bottom: 320);
    await t.pumpAndSettle();
    expect(t.getSize(header).width, 34);
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    expect(t.getSize(header).width, 76);
    setSize(t, const Size(920, 410));
    await t.pumpAndSettle();
    expect(t.getSize(header).width, 34);
  });

  for (final (platform, size) in [
    (TargetPlatform.android, const Size(390, 844)),
    (TargetPlatform.macOS, const Size(900, 760)),
    (TargetPlatform.macOS, const Size(1400, 800)),
  ]) {
    testWidgets('the face reads as the assistant and opens the profile at $size', (t) async {
      final semantics = t.ensureSemantics();
      final hub = PersonalHub()..fillChat(3);
      final app = await pumpApp(t, size, hub: hub);
      app.assistant.value = await hub.assistant();
      await t.pumpAndSettle();
      final face = find.byKey(const ValueKey('assistant-face'));
      expect(
        t.getSemantics(face),
        matchesSemantics(label: '루나', isButton: true, hasTapAction: true, hasFocusAction: true, isFocusable: true, onTapHint: '프로필 편집'),
      );
      await t.tap(face);
      await t.pumpAndSettle();
      expect(find.byType(ProfileEditor), findsOneWidget);
      semantics.dispose();
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('the Mac panel leaves current work above the composer, pushes the chat and remembers its choice', (t) async {
    final hub = _WorkHub()
      ..fillChat(30)
      ..work('앱 화면 확인 중');
    final app = await pumpApp(t, const Size(1280, 800), hub: hub);
    expect(panel, findsOneWidget);
    expect(t.getSize(header).width, 132);
    expect(t.getRect(header).center.dx, closeTo(t.getRect(panel).center.dx, .5));
    expect(find.descendant(of: panel, matching: find.byType(ProgressCapsule)), findsNothing);
    // Said above the composer and, among the rest, below the face.
    expect(find.text('앱 화면 확인 중'), findsNWidgets(2));
    expect(find.descendant(of: panel, matching: find.byKey(const ValueKey('assistant-now'))), findsOneWidget);
    final pill = t.getRect(find.byKey(const ValueKey('progress-pill')));
    final composer = t.getRect(find.byType(Composer));
    expect(composer.top - pill.bottom, inInclusiveRange(0, 16));
    expect(pill.left, inInclusiveRange(composer.left, composer.left + 60));
    expect(inChat, findsNothing);
    // Full width conversation beside the panel.
    expect(t.getSize(find.byKey(const ValueKey('mac-workspace'))).width, greaterThanOrEqualTo(760));
    // The handed-over work stands below the face, clear of it.
    final work = find.descendant(of: panel, matching: find.byType(TaskPanelRow));
    // With more than a few running the rest waits behind a button, so the day stays in sight.
    expect(work, findsNWidgets(4));
    await t.tap(find.text('3개 더 보기'));
    await t.pumpAndSettle();
    expect(work, findsNWidgets(7));
    expect(t.getRect(work.first).top, greaterThan(t.getRect(header).bottom));
    expect(tasksPanel, findsNothing);
    expect(tasksButton, findsOneWidget);

    hub.work(null);
    app.chat.directory = await hub.directory();
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('progress-pill')), findsNothing);
    hub.work('앱 화면 확인 중');
    app.chat.directory = await hub.directory();
    await t.pumpAndSettle();

    // One face throughout, with no jump in either direction or on reversal.
    final tile = find.byType(MessageTile).first;
    Future<void> follow() async {
      var rect = t.getRect(header);
      var width = t.getSize(tile).width;
      for (var i = 0; i < 40; i++) {
        await t.pump(const Duration(milliseconds: 16));
        expect(header, findsOneWidget);
        final next = t.getRect(header);
        expect((next.center - rect.center).distance, lessThan(90));
        expect(t.getSize(tile).width, closeTo(width, .01), reason: 'the text must not reflow');
        width = t.getSize(tile).width;
        rect = next;
      }
    }

    await t.tap(toggle);
    await t.pump();
    await follow();
    await t.pumpAndSettle();
    expect(panel, findsNothing);
    expect(app.prefs.getBool('profilePanel'), isFalse);
    expect(t.getSize(header).width, 76);
    expect(t.getRect(header).center.dx, closeTo(t.getRect(find.byKey(const ValueKey('mac-workspace'))).center.dx, .5));
    expect(inChat, findsNothing);
    expect(find.byKey(const ValueKey('progress-pill')), findsOneWidget);

    await t.tap(toggle);
    await t.pump();
    await t.pump(const Duration(milliseconds: 16));
    await t.pump(const Duration(milliseconds: 32));
    await t.tap(toggle);
    await t.pump();
    await follow();
    await t.pumpAndSettle();
    expect(panel, findsNothing);

    // The shortcut shares the preference.
    await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyB);
    await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await t.pumpAndSettle();
    expect(panel, findsOneWidget);
    expect(app.settings.sidebarOpen, isTrue);

    // There is one panel: the work's button and the panel's own do the same.
    await t.tap(tasksButton);
    await t.pumpAndSettle();
    expect(panel, findsNothing);
    expect(tasksPanel, findsNothing);
    expect(app.prefs.getBool('profilePanel'), isFalse);
    await t.tap(tasksButton);
    await t.pumpAndSettle();
    expect(panel, findsOneWidget);

    // Without the room for the face the work has the panel, and it stays open as the window grows.
    setSize(t, const Size(1200, 800));
    await t.pumpAndSettle();
    expect(panel, findsNothing);
    expect(tasksPanel, findsNothing);
    await t.tap(tasksButton);
    await t.pumpAndSettle();
    expect(tasksPanel, findsOneWidget);
    setSize(t, const Size(1280, 800));
    await t.pumpAndSettle();
    expect(panel, findsOneWidget);
    expect(tasksPanel, findsNothing);

    await t.tap(find.descendant(of: panel, matching: find.text('테스트 ask')));
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: panel, matching: find.text('자세히')));
    await t.pumpAndSettle();
    expect(app.tab, AppTab.tasks);
    expect(app.workState.selectedTaskId, 'ask');
    expect(tasksPanel, findsNothing);
    expect(toggle, findsNothing);
  }, variant: mac);

  testWidgets('narrow windows and other rooms', (t) async {
    final hub = _WorkHub()
      ..fillChat(30)
      ..work('앱 화면 확인 중');
    hub.contract['rooms'].firstWhere((r) => r['id'] == 'walk').addAll({'typing': true, 'status': '영상 고르는 중'});
    final app = await pumpApp(t, const Size(1400, 800), hub: hub);
    setSize(t, const Size(600, 700));
    await t.pumpAndSettle();
    expect(panel, findsNothing);
    expect(toggle, findsNothing);
    expect(app.settings.profilePanel, isTrue);
    expect(t.getSize(header).width, 76);
    // The work's button stays and opens a sheet where no panel has room.
    expect(tasksButton, findsOneWidget);
    await t.tap(tasksButton);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('tasks-sheet')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('tasks-close')));
    await t.pumpAndSettle();
    setSize(t, const Size(1400, 800));
    await t.pumpAndSettle();
    expect(panel, findsOneWidget);
    app.chat.openRoom('english');
    await t.pumpAndSettle();
    expect(panel, findsOneWidget);
    expect(header, findsOneWidget);
  }, variant: mac);

  testWidgets('a reply beside the panel grows out of the capsule and older messages settle upwards', (t) async {
    final hub = _WorkHub()
      ..fillChat(3)
      ..work('앱 화면 확인 중');
    final app = await pumpApp(t, const Size(1280, 800), hub: hub);
    final old = find.byWidgetPredicate((w) => w is MessageTile && w.message.id == 'm3');
    final tile = find.byWidgetPredicate((w) => w is MessageTile && w.message.id == 'reply');
    final rows = hub.contract['pages']['chat']['messages'] as List;
    rows.insert(0, {...rows.first as Map<String, dynamic>, 'seq': 99, 'id': 'reply', 'author': 'engine', 'text': '확인했어요'});
    hub
      ..work(null)
      ..contract['rooms'].firstWhere((r) => r['id'] == 'chat')['version'] = 'answered';
    await app.chat.syncChat();
    final start = t.getTopLeft(old).dy;
    await t.pump(const Duration(milliseconds: 16));
    // The capsule's row closes as the reply takes its place, as in a narrow window.
    var y = t.getTopLeft(old).dy;
    expect(y - start, inInclusiveRange(0, 8));
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 16));
      final next = t.getTopLeft(old).dy;
      // Older messages make room in one direction, without a jump.
      expect(next, lessThanOrEqualTo(y + .01));
      expect(y - next, lessThan(16));
      y = next;
    }
    await t.pumpAndSettle();
    expect(tile, findsOneWidget);
    expect(t.getTopLeft(old).dy, lessThan(start));
    expect(find.byKey(const ValueKey('progress-pill')), findsNothing);
  }, variant: mac);

  testWidgets('only the header face may move', (t) async {
    final hub = _WorkHub()
      ..fillChat(3)
      ..work('앱 화면 확인 중');
    for (final size in [const Size(900, 800), const Size(1280, 800)]) {
      await pumpApp(t, size, hub: hub);
      final moving = find.byWidgetPredicate((w) => w is Character && !w.still);
      expect(moving, findsOneWidget);
      expect(find.descendant(of: header, matching: moving), findsOneWidget);
      expect(find.byType(ProgressCapsule), findsWidgets);
    }
  }, variant: mac);

  testWidgets('a window cut low puts the panel away and brings it back', (t) async {
    await pumpApp(t, const Size(1280, 800), hub: _WorkHub()..fillChat(3));
    expect(panel, findsOneWidget);
    t.view.physicalSize = const Size(1280, 200);
    // A frame at a time: an overflow on the way out fails the test.
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 40));
    }
    await t.pumpAndSettle();
    expect(panel, findsNothing);
    t.view.physicalSize = const Size(1280, 800);
    await t.pumpAndSettle();
    expect(panel, findsOneWidget);
  }, variant: mac);

  testWidgets('the phone drawer adds no second moving face', (t) async {
    await pumpApp(t, const Size(390, 844), hub: ChatHub()..fillChat(3));
    await t.tap(find.byTooltip('메뉴'));
    await t.pumpAndSettle();
    expect(find.descendant(of: find.byType(Drawer), matching: find.byType(Character)), findsWidgets);
    expect(find.byWidgetPredicate((w) => w is Character && !w.still), findsOneWidget);
  });
}
