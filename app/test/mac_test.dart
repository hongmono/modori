import 'dart:math' as math;
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/dialog.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/features/chat/presentation/attachment_motion.dart';
import 'package:modori/features/chat/presentation/character.dart';
import 'package:modori/features/chat/presentation/composer_files.dart';
import 'package:modori/features/chat/presentation/files.dart';
import 'package:modori/features/chat/presentation/html_card.dart';
import 'package:modori/features/chat/presentation/message_menu.dart';
import 'package:modori/features/chat/presentation/rich_message.dart';
import 'package:modori/features/spaces/presentation/summary.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/features/navigation/presentation/reveal_drawer.dart';
import 'package:modori/features/settings/data/updater.dart';
import 'package:modori/features/chat/presentation/mac_rooms.dart';
import 'package:modori/features/settings/presentation/character_studio.dart';
import 'package:modori/features/settings/presentation/connect_hub.dart';
import 'package:modori/features/settings/presentation/settings.dart';

import 'support/mock_adapter.dart';
import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

void main() {
  final mac = TargetPlatformVariant.only(TargetPlatform.macOS);
  final draft = find.byKey(const ValueKey('draft'));

  Future<void> command(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
  }

  void native(WidgetTester tester, String channel, String method, [dynamic args]) {
    tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'modori/$channel',
      const StandardMethodCodec().encodeMethodCall(MethodCall(method, args)),
      (_) {},
    );
  }

  testWidgets('Mac rearranges panes, keeps a draft, and uses sidebar navigation at every width', (tester) async {
    final state = await pumpApp(tester, const Size(1280, 800), hub: ChatHub()..fillChat(2));
    expect(find.byType(MacRooms), findsNothing);
    expect(find.text('최근 대화'), findsNothing);
    expect(find.byTooltip('새 메시지  ⌘N'), findsNothing);
    await tester.enterText(draft, '내용');
    for (final width in [900.0, 590.0, 370.0, 1100.0, 1500.0]) {
      tester.view.physicalSize = Size(width, 660);
      await tester.pumpAndSettle();
      expect(find.byType(MacRooms), findsNothing);
      if (width >= 700) expect(find.byKey(const ValueKey('channel-english')), findsOneWidget);
      expect(state.chat.draft, '내용');
      expect(tester.takeException(), isNull);
    }
    expect(find.byKey(const ValueKey('channel-chat')), findsOneWidget);
    expect(find.byType(Scrollbar), findsNothing);
    expect(find.text('승인'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('channel-tasks')));
    await tester.pumpAndSettle();
    expect(find.text('오늘'), findsOneWidget);
    expect(find.text('작업'), findsNWidgets(2), reason: 'sidebar row and window title');
    native(tester, 'desktop', 'compose');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(draft).focusNode!.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(draft).focusNode!.hasFocus, isFalse);
    native(tester, 'desktop', 'rooms');
    await tester.pumpAndSettle();
    expect(find.byType(MacRooms), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '겨울');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(state.chat.roomId, 'walk');
    state.goHome();
    await tester.pumpAndSettle();
    expect(state.atHome, isTrue);
  }, variant: mac);

  testWidgets('Mac fits tasks to the pane and keeps navigation reachable at minimum size', (tester) async {
    final state = await pumpApp(tester, const Size(900, 700), hub: ChatHub()..fillChat(2));
    await tester.tap(find.byKey(const ValueKey('channel-tasks')));
    await tester.pumpAndSettle();
    final pages = find.byKey(const ValueKey('board-pages'));
    expect(pages, findsOneWidget);
    native(tester, 'desktop', 'toggleSidebar');
    await tester.pumpAndSettle();
    expect(pages, findsNothing);
    tester.view.physicalSize = const Size(370, 420);
    await tester.pumpAndSettle();
    expect(pages, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('lane-done')));
    await tester.pumpAndSettle();
    expect(tester.widget<PageView>(pages).controller!.page, 3);
    native(tester, 'desktop', 'toggleSidebar');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('channel-alerts')));
    await tester.pumpAndSettle();
    expect(state.chat.roomId, 'alerts');
    native(tester, 'desktop', 'toggleSidebar');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('channel-chat')));
    await tester.pumpAndSettle();
    expect(state.chat.roomId, 'chat');
    expect(tester.takeException(), isNull);
  }, variant: mac);

  testWidgets('Mac settings and quick switcher keep the conversation draft intact', (tester) async {
    final state = await pumpApp(tester, const Size(900, 660), hub: ChatHub()..fillChat(2));
    await tester.enterText(draft, '보관할 내용');
    await tester.tap(find.byKey(const ValueKey('sidebar-settings')));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(370, 420);
    await tester.pumpAndSettle();
    await showRow(tester, find.text('화면 모드'));
    await tester.tap(find.byKey(const ValueKey('settings-done')));
    await tester.pumpAndSettle();
    native(tester, 'desktop', 'rooms');
    await tester.pumpAndSettle();
    final search = find.descendant(of: find.byType(MacRooms), matching: find.byType(TextField));
    await tester.enterText(search, '일치하지 않는 이름');
    await tester.pumpAndSettle();
    expect(find.text('검색 결과가 없어요'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(MacRooms), findsNothing);
    expect(state.chat.draft, '보관할 내용');
    expect(tester.takeException(), isNull);
  }, variant: mac);

  testWidgets('Mac accepts file paste and drop, secondary click actions and command-return', (tester) async {
    final hub = ChatHub()..fillChat(2);
    final state = await pumpApp(tester, const Size(1200, 740), hub: hub);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      composerChannel,
      (call) async => [
        {'name': 'notes.pdf', 'path': '/tmp/notes.pdf'},
      ],
    );
    await tester.tap(find.text('대화 2', findRichText: true).first, kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(find.text('답장'), findsOneWidget);
    await tester.tap(find.text('답장'));
    await tester.pumpAndSettle();
    expect(state.chat.quote?.seq, 2);
    await tester.enterText(draft, '파일 확인');
    await command(tester, LogicalKeyboardKey.keyV);
    expect(state.chat.attachments.single.name, 'notes.pdf');
    native(tester, 'composer', 'drop', ['/tmp/other.pdf']);
    await tester.pumpAndSettle();
    expect(state.chat.attachments.length, 2);
    await command(tester, LogicalKeyboardKey.enter);
    expect(hub.actions, isEmpty);
    expect(state.chat.draft, '파일 확인\n');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(hub.actions.single['text'], '파일 확인');
    expect(state.chat.attachments, isEmpty);
  }, variant: mac);

  testWidgets('Mac title row keeps native controls clear, toggles from menu and reclaims fullscreen space', (tester) async {
    final state = await pumpApp(tester, const Size(1190, 760), hub: ChatHub()..fillChat(2));
    final toggle = find.byKey(const ValueKey('mac-sidebar-toggle'));
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('modori/window'), (call) async {
      calls.add(call.method);
      return null;
    });
    await tester.tapAt(const Offset(410, 25), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(calls, ['drag']);
    expect(toggle, findsOneWidget);
    expect(tester.getCenter(toggle).dy, 25);
    native(tester, 'desktop', 'toggleSidebar');
    await tester.pumpAndSettle();
    expect(state.prefs.getBool('sidebarOpen'), isFalse);
    expect(toggle, findsOneWidget);
    expect(tester.getCenter(toggle).dx, inInclusiveRange(96, 106));
    expect(tester.getCenter(toggle).dy, 25);
    native(tester, 'desktop', 'fullScreen', true);
    await tester.pumpAndSettle();
    expect(tester.getCenter(toggle).dx, lessThan(40));
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(state.prefs.getBool('sidebarOpen'), isTrue);
    expect(calls, ['drag']);
  }, variant: mac);

  testWidgets('Mac sidebar pushes smoothly with one gliding toggle, zero header overlap, reversal and reduce motion', (tester) async {
    final hub = ChatHub()..fillChat(3);
    final messages = hub.contract['pages']['chat']['messages'] as List;
    messages[0]['text'] =
        '사이드바가 열리고 닫히는 동안에도 이 긴 한국어 문장의 줄바꿈이 매 프레임마다 계속 바뀌지 않고 부드럽게 밀리는지 확인합니다. 두 번째 문장도 이어집니다.';
    await pumpApp(tester, const Size(1200, 760), hub: hub);

    final toggle = find.byKey(const ValueKey('mac-sidebar-toggle'));
    final surface = find.byKey(const ValueKey('drawer-surface'));
    final sidebar = find.byKey(const ValueKey('sidebar'));
    final face = find.byType(CharacterHeader);

    void verifyFrame({required bool fullScreen, required bool expectSidebar}) {
      expect(toggle, findsOneWidget);
      expect(find.byKey(const ValueKey('sidebar-menu')), findsNothing);
      final buttonRect = tester.getRect(toggle);
      final surfaceRect = tester.getRect(surface);
      final faceRect = tester.getRect(face);
      expect(buttonRect.center.dy, closeTo(25, 0.5));
      expect(buttonRect.left, greaterThanOrEqualTo(fullScreen ? 4 : 78));
      expect(faceRect.left, greaterThanOrEqualTo(buttonRect.right + 7));
      expect(faceRect.left, greaterThanOrEqualTo(surfaceRect.left + 15));
      if (expectSidebar) {
        final sidebarRect = tester.getRect(sidebar);
        // Sidebar slides with the pushed surface rather than staying pinned at x=0.
        expect(sidebarRect.right, lessThanOrEqualTo(surfaceRect.left + 0.5));
        expect(surfaceRect.left - sidebarRect.right, inInclusiveRange(-0.5, 5.5));
        // The toggle stays on the conversation's top left, never inside the sidebar.
        expect(buttonRect.left, greaterThanOrEqualTo(sidebarRect.right));
        expect(buttonRect.left, closeTo(math.max(fullScreen ? 0 : 81, surfaceRect.left + 4), 0.5));
      }
    }

    // 1. Wide docked window (1200x760): close -> open -> mid-flight reversal.
    verifyFrame(fullScreen: false, expectSidebar: true);
    final drawer = tester.state<RevealDrawerState>(find.byType(RevealDrawer).first);
    expect(drawer.progress, 1.0);

    // Close sequence: sample every 16ms and confirm smooth push + zero overlap.
    await tester.tap(toggle);
    await tester.pump();
    double prevProgress = drawer.progress;
    double prevButtonX = tester.getCenter(toggle).dx;
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      verifyFrame(fullScreen: false, expectSidebar: drawer.progress > 0);
      expect(drawer.progress, lessThanOrEqualTo(prevProgress + 0.001));
      expect(drawer.progress, greaterThanOrEqualTo(0.0));
      expect(tester.getCenter(toggle).dx, lessThanOrEqualTo(prevButtonX + 0.05));
      prevProgress = drawer.progress;
      prevButtonX = tester.getCenter(toggle).dx;
    }
    await tester.pumpAndSettle();
    expect(drawer.progress, 0.0);
    expect(sidebar, findsNothing);
    verifyFrame(fullScreen: false, expectSidebar: false);

    // Open sequence: sample every 16ms and confirm pushing sidebar + zero overlap.
    await tester.tap(toggle);
    await tester.pump();
    prevProgress = drawer.progress;
    prevButtonX = tester.getCenter(toggle).dx;
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      verifyFrame(fullScreen: false, expectSidebar: drawer.progress > 0);
      expect(drawer.progress, greaterThanOrEqualTo(prevProgress - 0.001));
      expect(drawer.progress, lessThanOrEqualTo(1.0));
      expect(tester.getCenter(toggle).dx, greaterThanOrEqualTo(prevButtonX - 0.05));
      prevProgress = drawer.progress;
      prevButtonX = tester.getCenter(toggle).dx;
    }
    await tester.pumpAndSettle();
    expect(drawer.progress, 1.0);
    verifyFrame(fullScreen: false, expectSidebar: true);

    // Mid-flight reversal (closing -> reverse back to open from current position & velocity).
    await tester.tap(toggle);
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      verifyFrame(fullScreen: false, expectSidebar: drawer.progress > 0);
    }
    final midProgress = drawer.progress;
    expect(midProgress, inExclusiveRange(0.15, 0.85));
    await tester.tap(toggle);
    await tester.pump();
    // Immediately after reversal, position is continuous (no snap back to 0 or 1).
    expect((drawer.progress - midProgress).abs(), lessThan(0.05));
    var minSeen = drawer.progress;
    for (var i = 0; i < 35; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      verifyFrame(fullScreen: false, expectSidebar: drawer.progress > 0);
      if (drawer.progress < minSeen) minSeen = drawer.progress;
      expect(drawer.progress, inInclusiveRange(0.0, 1.0));
    }
    expect(minSeen, greaterThan(0.0));
    await tester.pumpAndSettle();
    expect(drawer.progress, 1.0);

    // 2. Narrower docked window (840x700): no per-frame chat text reflow during motion.
    setSize(tester, const Size(840, 700));
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pump();
    final heights = <double>{};
    final widths = <double>{};
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      verifyFrame(fullScreen: false, expectSidebar: drawer.progress > 0);
      if (drawer.progress > 0.02 && drawer.progress < 0.98) {
        final rect = tester.getRect(find.byType(RichMessage).first);
        heights.add(double.parse(rect.height.toStringAsFixed(1)));
        widths.add(double.parse(rect.width.toStringAsFixed(1)));
      }
    }
    expect(heights.length, 1, reason: 'chat bubble height should stay stable during sidebar motion');
    expect(widths.length, 1, reason: 'chat bubble width should stay stable during sidebar motion');
    await tester.pumpAndSettle();

    // 3. Narrow modal Mac window (500x700): mid-close reversal works cleanly.
    setSize(tester, const Size(500, 700));
    await tester.pumpAndSettle();
    expect(drawer.progress, 0.0);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(drawer.progress, 1.0);
    expect(drawer.covering, isTrue);
    await tester.tap(toggle);
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(drawer.progress, inExclusiveRange(0.15, 0.9));
    // Reversing while closing modal drawer re-opens smoothly instead of staying closed.
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(drawer.progress, 1.0);
    expect(drawer.covering, isTrue);

    // 4. Reduce motion: switches immediately in a single frame.
    setSize(tester, const Size(1200, 760));
    await tester.pumpAndSettle();
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    final before = drawer.progress;
    await tester.tap(toggle);
    await tester.pump();
    expect(drawer.progress, before == 1.0 ? 0.0 : 1.0);
    verifyFrame(fullScreen: false, expectSidebar: drawer.progress > 0);
  }, variant: mac);

  testWidgets('Mac Return commits Korean once, Shift-Return inserts a line and Return sends it', (tester) async {
    final hub = ChatHub()..fillChat(2);
    await pumpApp(tester, const Size(900, 680), hub: hub);
    await tester.enterText(draft, '한');
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: '한글', selection: TextSelection.collapsed(offset: 2), composing: TextRange(start: 1, end: 2)),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    final input = tester.widget<TextField>(draft);
    expect(input.controller!.value.composing, TextRange.empty);
    expect(hub.actions, isEmpty);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(input.controller!.text, '한글\n');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(hub.actions.single['text'], '한글');
    expect(input.focusNode!.hasFocus, isTrue);
  }, variant: mac);

  testWidgets('the input method forgets the last syllable once the field is empty', (tester) async {
    final hub = ChatHub()..fillChat(2);
    await pumpApp(tester, const Size(900, 680), hub: hub);
    await tester.enterText(draft, '글하');
    final input = tester.widget<TextField>(draft);
    final messenger = tester.binding.defaultBinaryMessenger;
    final left = <String>[];
    messenger.setMockMethodCallHandler(composerChannel, (call) async {
      if (call.method == 'restartInput') left.add('${tester.testTextInput.editingState!['text']}');
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(composerChannel, null));
    await tester.pump();
    expect(left, isEmpty, reason: 'typing goes on undisturbed');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(hub.actions.single['text'], '글하');
    expect(left, [''], reason: 'told after the engine has the empty text');
    expect(input.controller!.text, isEmpty);
  }, variant: mac);

  testWidgets('Mac Cmd+L focuses composer preserving draft, cursor and selection, and handles other screens safely', (
    tester,
  ) async {
    final hub = ChatHub()..fillChat(2);
    hub.contract['channels'].add({'id': 'books', 'kind': 'forum', 'title': '독서 기록'});
    hub.contract['rooms'].add({
      'id': 'readonly-room',
      'title': '읽기 전용 방',
      'tags': <String>[],
      'readOnly': true,
      'version': 'v1',
      'activity': 1,
    });
    hub.contract['pages']['readonly-room'] = {'messages': [], 'more': null};
    final state = await pumpApp(tester, const Size(1200, 760), hub: hub);

    // 1. Main chat: preserves draft text, collapsed cursor position, and selection range.
    await tester.enterText(draft, '안녕하세요');
    await tester.pump();
    final field = tester.widget<TextField>(draft);
    field.controller!.selection = const TextSelection.collapsed(offset: 2);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(field.focusNode!.hasFocus, isFalse);

    await command(tester, LogicalKeyboardKey.keyL);
    expect(field.focusNode!.hasFocus, isTrue);
    expect(field.controller!.text, '안녕하세요');
    expect(field.controller!.selection, const TextSelection.collapsed(offset: 2));

    // Non-collapsed selection stays intact after unfocus + Cmd+L and while already focused.
    field.controller!.selection = const TextSelection(baseOffset: 1, extentOffset: 4);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(field.focusNode!.hasFocus, isFalse);

    native(tester, 'desktop', 'focusComposer');
    await tester.pumpAndSettle();
    expect(field.focusNode!.hasFocus, isTrue);
    expect(field.controller!.text, '안녕하세요');
    expect(field.controller!.selection, const TextSelection(baseOffset: 1, extentOffset: 4));

    await command(tester, LogicalKeyboardKey.keyL);
    expect(field.focusNode!.hasFocus, isTrue);
    expect(field.controller!.selection, const TextSelection(baseOffset: 1, extentOffset: 4));

    // 2. Korean IME active composition is not interrupted by Cmd+L.
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: '한글', selection: TextSelection.collapsed(offset: 2), composing: TextRange(start: 1, end: 2)),
    );
    await tester.pump();
    await command(tester, LogicalKeyboardKey.keyL);
    expect(field.controller!.value.composing, const TextRange(start: 1, end: 2));
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: '한글', selection: TextSelection.collapsed(offset: 2)),
    );
    await tester.pump();

    // 3. Writable non-home channel focuses its own composer without jumping back to main chat.
    state.chat.openRoom('walk', conversation: true);
    await tester.pumpAndSettle();
    await tester.enterText(draft, '산책 메모');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(draft).focusNode!.hasFocus, isFalse);

    await command(tester, LogicalKeyboardKey.keyL);
    expect(state.chat.roomId, 'walk');
    expect(tester.widget<TextField>(draft).focusNode!.hasFocus, isTrue);
    expect(tester.widget<TextField>(draft).controller!.text, '산책 메모');

    // 4. Screens without a composer (Tasks, Forum list) return to main chat and focus composer.
    state.selectTab(AppTab.tasks);
    await tester.pumpAndSettle();
    await command(tester, LogicalKeyboardKey.keyL);
    expect(state.tab, AppTab.chat);
    expect(state.chat.roomId, 'chat');
    expect(tester.widget<TextField>(draft).focusNode!.hasFocus, isTrue);

    state.selectTab(AppTab.tasks);
    await tester.pumpAndSettle();
    native(tester, 'desktop', 'focusComposer');
    await tester.pumpAndSettle();
    expect(state.tab, AppTab.chat);
    expect(state.chat.roomId, 'chat');
    expect(tester.widget<TextField>(draft).focusNode!.hasFocus, isTrue);

    state.chat.openRoom('books');
    await tester.pumpAndSettle();
    expect(state.chat.showingForum, isTrue);
    await command(tester, LogicalKeyboardKey.keyL);
    expect(state.chat.roomId, 'chat');
    expect(tester.widget<TextField>(draft).focusNode!.hasFocus, isTrue);

    // WebView handoff refocusComposer keeps selection/text intact and returns cleanly.
    native(tester, 'desktop', 'refocusComposer');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(draft).focusNode!.hasFocus, isTrue);

    // 5. Read-only rooms (explicit readOnly and alerts) ignore Cmd+L without error or navigation.
    state.chat.openRoom('readonly-room', conversation: true);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('draft')), findsNothing);
    await command(tester, LogicalKeyboardKey.keyL);
    expect(state.chat.roomId, 'readonly-room');
    expect(tester.takeException(), isNull);

    state.chat.openRoom('alerts');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('draft')), findsNothing);
    await command(tester, LogicalKeyboardKey.keyL);
    expect(state.chat.roomId, 'alerts');
    expect(tester.takeException(), isNull);

    // 6. Open dialogs (MacRooms, Settings modal) ignore Cmd+L completely.
    state.goHome();
    await tester.pumpAndSettle();
    native(tester, 'desktop', 'rooms');
    await tester.pumpAndSettle();
    expect(find.byType(MacRooms), findsOneWidget);
    await command(tester, LogicalKeyboardKey.keyL);
    expect(find.byType(MacRooms), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    native(tester, 'desktop', 'settings');
    await tester.pumpAndSettle();
    expect(find.byType(SettingsSheet), findsOneWidget);
    await command(tester, LogicalKeyboardKey.keyL);
    expect(find.byType(SettingsSheet), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: mac);

  testWidgets('Mac full-window routes clear traffic lights, drag beside them, collapse in fullscreen, and leave phone untouched', (
    tester,
  ) async {
    final hub = ChatHub()..fillChat(2);
    final state = await pumpApp(tester, const Size(1200, 760), hub: hub);
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('modori/window'), (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('modori/window'), null));

    final nav = Navigator.of(tester.element(find.byType(Scaffold).first));

    // 1. CharacterStudio pushed via MaterialPageRoute (e.g. from ProfileEditor).
    nav.push(MaterialPageRoute<void>(builder: (_) => const CharacterStudio()));
    await tester.pumpAndSettle();

    final titleBar = find.byKey(const ValueKey('mac-window-titlebar'));
    expect(titleBar, findsOneWidget);
    expect(tester.getRect(titleBar).height, 50);
    expect(tester.getRect(find.byType(BackButton)).top, greaterThanOrEqualTo(50));
    expect(tester.getRect(find.text('대화 캐릭터')).top, greaterThanOrEqualTo(50));

    // Narrow window keeps back button & title completely clear of traffic lights.
    setSize(tester, const Size(370, 660));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(BackButton)).top, greaterThanOrEqualTo(50));
    expect(tester.getRect(find.text('대화 캐릭터')).top, greaterThanOrEqualTo(50));

    // Empty area beside traffic lights starts window drag.
    calls.clear();
    await tester.tapAt(const Offset(180, 25), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(calls, ['drag']);

    // Entering macOS fullscreen collapses the titlebar strip cleanly without remounting state.
    final studioBefore = tester.state(find.byType(CharacterStudio));
    native(tester, 'desktop', 'fullScreen', true);
    await tester.pumpAndSettle();
    expect(titleBar, findsNothing);
    expect(tester.getRect(find.byType(BackButton)).top, lessThan(20));
    expect(identical(tester.state(find.byType(CharacterStudio)), studioBefore), isTrue);

    native(tester, 'desktop', 'fullScreen', false);
    await tester.pumpAndSettle();
    expect(titleBar, findsOneWidget);
    expect(tester.getRect(find.byType(BackButton)).top, greaterThanOrEqualTo(50));

    nav.pop();
    await tester.pumpAndSettle();

    // 2. Fullscreen attachment viewer (ImageAlbum path) clears traffic lights & drags window.
    setSize(tester, const Size(1100, 740));
    await tester.pumpAndSettle();
    showAttachment(
      tester.element(find.byType(Scaffold).first),
      const Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Row(children: [CloseButton(color: Colors.white), Text('1 / 2')]),
        ),
      ),
      fullscreen: true,
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(CloseButton)).top, greaterThanOrEqualTo(50));
    expect(tester.getRect(find.text('1 / 2')).top, greaterThanOrEqualTo(50));
    calls.clear();
    await tester.tapAt(const Offset(180, 25), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(calls, ['drag']);
    nav.pop();
    await tester.pumpAndSettle();

    // 3. HtmlCard fullscreen document viewer clears traffic lights & drags window.
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(
          body: Center(child: HtmlCard(title: '보고서.html', summary: '미리보기', source: '<h1>hi</h1>')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('보고서.html'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(CloseButton)).top, greaterThanOrEqualTo(50));
    expect(tester.getRect(find.text('보고서.html')).top, greaterThanOrEqualTo(50));
    calls.clear();
    await tester.tapAt(const Offset(180, 25), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(calls, ['drag']);
    nav.pop();
    await tester.pumpAndSettle();
    nav.pop();
    await tester.pumpAndSettle();

    // 4. ConnectHub (login/initial hub screen) clears traffic lights & collapses in fullscreen.
    state.setup.value = true;
    await tester.pumpAndSettle();
    expect(find.byType(ConnectHub), findsOneWidget);
    expect(titleBar, findsOneWidget);
    expect(tester.getRect(titleBar).height, 50);
    calls.clear();
    await tester.tapAt(const Offset(180, 25), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(calls, ['drag']);
    MacWindow.fullScreen.value = true;
    await tester.pumpAndSettle();
    expect(titleBar, findsNothing);
    MacWindow.fullScreen.value = false;
    state.setup.value = false;
    await tester.pumpAndSettle();
  }, variant: mac);

  testWidgets('Mac overlays, photo galleries, dialogs, shorts sheet and narrow drawer clear traffic lights across wide, narrow and fullscreen', (
    tester,
  ) async {
    final hub = ChatHub()..fillChat(2);
    final messages = hub.contract['pages']['chat']['messages'] as List;
    messages[0]['attachments'] = [
      {'id': 'img-1', 'filename': 'one.png', 'contentType': 'image/png', 'size': 1024},
      {'id': 'img-2', 'filename': 'two.png', 'contentType': 'image/png', 'size': 1024},
    ];
    final state = await pumpApp(tester, const Size(1200, 760), hub: hub);

    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('modori/window'), (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('modori/window'), null));

    void expectClear(Finder finder, String label) {
      final rect = tester.getRect(finder);
      expect(
        rect.overlaps(MacWindow.trafficLightsZone),
        isFalse,
        reason: '$label ($rect) must not overlap macOS traffic lights (${MacWindow.trafficLightsZone})',
      );
    }

    final nav = Navigator.of(tester.element(find.byType(Scaffold).first));

    // 1. ImageAlbum multi-photo fullscreen gallery (wide, narrow, fullscreen) + window drag.
    await tester.tap(find.byType(ImageAlbum).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('album-photo-0')));
    await tester.pumpAndSettle();
    for (final size in [const Size(1200, 760), const Size(370, 560)]) {
      setSize(tester, size);
      await tester.pumpAndSettle();
      expectClear(find.byType(CloseButton), 'ImageAlbum close at $size');
      expectClear(find.text('1 / 2'), 'ImageAlbum counter at $size');
      expectClear(find.byTooltip('저장'), 'ImageAlbum save at $size');
      expectClear(find.byTooltip('공유'), 'ImageAlbum share at $size');
      expect(tester.getRect(find.byType(CloseButton)).top, lessThan(20), reason: 'header stays compact without extra black band');
      calls.clear();
      await tester.tapAt(const Offset(180, 25), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(calls, ['drag'], reason: 'empty space beside traffic lights drags window at $size');
    }
    setSize(tester, const Size(1200, 760));
    MacWindow.fullScreen.value = true;
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(CloseButton)).left, lessThan(20), reason: 'fullscreen reclaims traffic light space');
    MacWindow.fullScreen.value = false;
    await tester.pumpAndSettle();
    nav.pop();
    await tester.pumpAndSettle();

    // 2. Composer draft fullscreen photo preview (wide, narrow, fullscreen).
    final tmpDir = Directory.systemTemp.createTempSync('modori-draft-test-');
    addTearDown(() => tmpDir.deleteSync(recursive: true));
    final png = File('${tmpDir.path}/sample-photo.png')
      ..writeAsBytesSync(
        base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='),
      );
    previewDraft(tester.element(find.byType(Scaffold).first), LocalAttachment(XFile(png.path), 'sample-photo.png'));
    await tester.pumpAndSettle();
    for (final size in [const Size(1200, 760), const Size(370, 560)]) {
      setSize(tester, size);
      await tester.pumpAndSettle();
      expectClear(find.text('sample-photo.png'), 'previewDraft filename at $size');
      expectClear(find.byType(CloseButton), 'previewDraft close at $size');
      expect(tester.getRect(find.byType(CloseButton)).top, lessThan(20));
    }
    MacWindow.fullScreen.value = true;
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('sample-photo.png')).left, lessThan(30));
    MacWindow.fullScreen.value = false;
    await tester.pumpAndSettle();
    nav.pop();
    await tester.pumpAndSettle();

    // 3. Tall floating attachment dialog (single chat photo / video / text / post photo) on narrow & wide windows.
    setSize(tester, const Size(370, 560));
    await tester.pumpAndSettle();
    showAttachment(
      tester.element(find.byType(Scaffold).first),
      const SizedBox(width: 600, height: 800, child: Align(alignment: Alignment.topLeft, child: Text('첨부 미리보기'))),
    );
    await tester.pumpAndSettle();
    expectClear(find.text('첨부 미리보기'), 'floating showAttachment at narrow window');
    expect(tester.getRect(find.text('첨부 미리보기')).top, greaterThanOrEqualTo(50));
    nav.pop();
    await tester.pumpAndSettle();

    // 4. Tall ModoriDialog form (spaces.dart / post_detail / settings dialogs) on narrow short window.
    setSize(tester, const Size(380, 440));
    await tester.pumpAndSettle();
    showDialog<void>(
      context: tester.element(find.byType(Scaffold).first),
      builder: (c) => ModoriDialog(
        title: const Text('메모 편집'),
        form: true,
        content: const SizedBox(height: 500, child: Text('긴 입력 내용')),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('닫기'))],
      ),
    );
    await tester.pumpAndSettle();
    final alertCard = find.descendant(of: find.byType(AlertDialog), matching: find.byType(Material)).first;
    expectClear(alertCard, 'tall ModoriDialog card at 380x440');
    expectClear(find.text('메모 편집'), 'tall ModoriDialog title at 380x440');
    expect(tester.getRect(alertCard).top, greaterThanOrEqualTo(50));
    nav.pop();
    await tester.pumpAndSettle();

    // 5. Long-press message menu near top-left clears traffic lights.
    setSize(tester, const Size(520, 560));
    await tester.pumpAndSettle();
    showMessageMenu(
      tester.element(find.byType(Scaffold).first),
      state.chat.messages.first,
      'test-hero',
      const Text('위쪽 메시지'),
      reply: true,
    );
    await tester.pumpAndSettle();
    expectClear(find.byKey(const ValueKey('react-❤️')), 'message_menu reaction bar');
    nav.pop();
    await tester.pumpAndSettle();

    // 6. PinnedSummary opens as macSheet clearing traffic lights on Mac.
    setSize(tester, const Size(420, 460));
    await tester.pumpAndSettle();
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(
          body: Center(
            child: PinnedSummary({'title': '이번 주 요약', 'groups': [{'title': '다음 일정', 'rows': []}]}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('다음 일정'));
    await tester.pumpAndSettle();
    final summaryCard = find.descendant(of: find.byType(Dialog), matching: find.byType(Material)).first;
    expectClear(summaryCard, 'PinnedSummary sheet card');
    expectClear(find.text('이번 주 요약'), 'PinnedSummary sheet title');
    expect(tester.getRect(summaryCard).top, greaterThanOrEqualTo(50));
    nav.pop();
    await tester.pumpAndSettle();
    nav.pop();
    await tester.pumpAndSettle();

    // 7. Narrow modal Mac drawer (370x560) clears traffic lights both closed and open.
    setSize(tester, const Size(370, 560));
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('mac-sidebar-toggle'));
    expectClear(toggle, 'narrow closed toggle');
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expectClear(toggle, 'narrow open toggle');
    expectClear(find.byKey(const ValueKey('channel-chat')), 'narrow open sidebar first item');
  }, variant: mac);

  testWidgets('Phone full-screen pushed routes keep normal top alignment without Mac titlebar band', (tester) async {
    await pumpApp(tester, const Size(410, 920), hub: ChatHub()..fillChat(2));
    final nav = Navigator.of(tester.element(find.byType(Scaffold).first));
    nav.push(MaterialPageRoute<void>(builder: (_) => const CharacterStudio()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mac-window-titlebar')), findsNothing);
    expect(tester.getRect(find.byType(BackButton)).top, lessThan(20));
  });

  test('Mac ignores old APK-only hubs and verifies the Mac ZIP', () async {
    final tmp = await Directory.systemTemp.createTemp();
    addTearDown(() => tmp.delete(recursive: true));
    var old = true;
    final client = await mockHub((request) async {
      if (request.url.path == '/v1/app/macos') return http.Response('zip', 200);
      expect(request.url.query, 'platform=macos');
      return http.Response(
        jsonEncode({
          if (!old) 'platform': 'macos',
          'versionCode': 2,
          'versionName': '1.0.0',
          'sha256': sha256.convert(utf8.encode('zip')).toString(),
          'size': 3,
        }),
        200,
      );
    });
    final repo = HttpHubRepository(client, mac: true);
    expect(await repo.latestRelease(), isNull);
    old = false;
    final zip = await fetchVerified(repo, (await repo.latestRelease())!, tmp.path, (_) {});
    expect(zip.path, endsWith('modori-2.zip'));
  });
}
