import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:modori/features/chat/presentation/composer_files.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/features/settings/data/updater.dart';
import 'package:modori/features/chat/presentation/mac_rooms.dart';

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
      expect(find.byKey(const ValueKey('tabbar')), findsNothing);
      expect(find.byKey(const ValueKey('rail')), findsNothing);
      expect(state.chat.draft, '내용');
      expect(tester.takeException(), isNull);
    }
    void checkGroup(Matcher expected) {
      expect(find.byKey(const ValueKey('channel-chat')), findsOneWidget);
      expect(find.byType(Scrollbar), findsNothing);
      for (final label in ['채팅', '작업', '승인']) {
        expect(find.descendant(of: find.byKey(const ValueKey('mac-channel-tabs')), matching: find.text(label)), expected);
      }
    }

    checkGroup(findsOneWidget);
    await tester.tap(find.text('작업'));
    await tester.pumpAndSettle();
    expect(find.text('오늘'), findsOneWidget);
    checkGroup(findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tab-approvals')));
    await tester.pumpAndSettle();
    expect(find.text('승인 대기 없음'), findsOneWidget);
    checkGroup(findsOneWidget);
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
    checkGroup(findsNothing);
    state.goHome();
    await tester.pumpAndSettle();
    checkGroup(findsOneWidget);
  }, variant: mac);

  testWidgets('Mac fits tasks to the pane and keeps navigation reachable at minimum size', (tester) async {
    final state = await pumpApp(tester, const Size(900, 700), hub: ChatHub()..fillChat(2));
    await tester.tap(find.byKey(const ValueKey('tab-tasks')));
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
    await tester.tap(find.byKey(const ValueKey('tab-approvals')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('기록'));
    await tester.pumpAndSettle();
    expect(find.text('승인 기록 없음'), findsOneWidget);
    await tester.tap(find.byTooltip('알림'));
    await tester.pumpAndSettle();
    expect(state.chat.roomId, 'alerts');
    await tester.tap(find.byTooltip('대화로'));
    await tester.pumpAndSettle();
    expect(state.chat.roomId, 'chat');
    expect(tester.takeException(), isNull);
  }, variant: mac);

  testWidgets('Mac settings and quick switcher keep the conversation draft intact', (tester) async {
    final state = await pumpApp(tester, const Size(900, 660), hub: ChatHub()..fillChat(2));
    await tester.enterText(draft, '보관할 내용');
    await tester.tap(find.text('설정'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(370, 420);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('settings-search')), '화면 모드');
    await tester.pumpAndSettle();
    expect(find.text('허브 서버 주소'), findsNothing);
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
    final toggle = find.byKey(const ValueKey('mac-open-sidebar'));
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('modori/window'), (call) async {
      calls.add(call.method);
      return null;
    });
    await tester.tapAt(const Offset(410, 25), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(calls, ['drag']);
    expect(tester.getCenter(find.byKey(const ValueKey('sidebar-menu'))).dy, 25);
    native(tester, 'desktop', 'toggleSidebar');
    await tester.pumpAndSettle();
    expect(state.prefs.getBool('sidebarOpen'), isFalse);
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
