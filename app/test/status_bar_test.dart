import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/presentation/chat.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/widgets.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/tasks/presentation/tasks.dart';

import 'conversations_test.dart' show ChatHub, messageTile, scrollToFirst;
import 'support/fake_hub.dart';

void main() {
  const status = 40.0;

  void checkHeader(WidgetTester tester) {
    final chat = find.byType(ChatScreen);
    expect(find.descendant(of: chat, matching: find.text('모도리-대화')), findsNothing);
    final face = tester.getRect(find.byKey(const ValueKey('character-header')));
    expect(face.top, 0);
    // Nothing is pressed in the top right corner.
    final corner = tester.getRect(chat).topRight + const Offset(-34, status + 32);
    for (final button in find.descendant(of: chat, matching: find.byType(FloatCircle)).evaluate()) {
      final box = button.renderObject! as RenderBox;
      expect((box.localToGlobal(Offset.zero) & box.size).contains(corner), isFalse);
    }
  }

  testWidgets('unfolded: panes run up under the status bar, controls stay below it', (tester) async {
    tester.view.padding = const FakeViewPadding(top: status);
    addTearDown(tester.view.resetPadding);
    final state = await pumpApp(tester, const Size(880, 900), hub: ChatHub());
    expect(tester.getTopLeft(find.byKey(const ValueKey('sidebar'))).dy, 0, reason: 'sidebar colour fills the strip');
    expect(tester.getTopLeft(find.byTooltip('메뉴')).dy, greaterThan(status));
    checkHeader(tester);

    state.selectTab(AppTab.tasks);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(const ValueKey('scope-today'))).dy, greaterThan(status));
  });

  testWidgets('folded: messages scroll under the controls with clearance for the first bubble', (tester) async {
    tester.view.padding = const FakeViewPadding(top: status);
    addTearDown(tester.view.resetPadding);
    final state = await pumpApp(tester, const Size(410, 920), hub: ChatHub());
    final list = find.byKey(const PageStorageKey('chat'));
    expect(tester.getTopLeft(list).dy, 0);
    expect(tester.getTopLeft(find.byTooltip('메뉴').first).dy, greaterThan(status));
    checkHeader(tester);

    state.selectTab(AppTab.tasks);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byTooltip('메뉴').first).dy, greaterThan(status), reason: 'other tabs start below the status bar');
  });

  testWidgets('room names remain in navigation only, including alerts and forum threads', (tester) async {
    final state = await pumpApp(tester, const Size(410, 920), hub: ChatHub());
    await tester.tap(find.byTooltip('메뉴'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(Drawer), matching: find.text('대화')), findsOneWidget);
    await tester.tap(find.text('영어-공부'));
    await tester.pumpAndSettle();
    expect(find.text('영어-공부'), findsNothing);
    expect(find.byTooltip('메뉴'), findsOneWidget);
    state.chat.openRoom('alerts');
    await tester.pumpAndSettle();
    expect(find.text('모도리-알림'), findsNothing);
    expect(find.byTooltip('메뉴'), findsOneWidget);
    state.chat.openRoom('walk');
    await tester.pumpAndSettle();
    expect(find.textContaining('겨울 산책 영상'), findsNothing);
    expect(find.byTooltip('글 목록으로'), findsOneWidget);
  });

  testWidgets('chat fades from the theme background to transparent across fold and rotation', (tester) async {
    tester.view.padding = const FakeViewPadding(top: status);
    addTearDown(tester.view.resetPadding);
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      await pumpApp(tester, const Size(410, 920), theme: mode, hub: ChatHub()..fillChat(32));
      for (final size in const [Size(410, 920), Size(920, 410), Size(880, 900), Size(900, 880)]) {
        setSize(tester, size);
        await tester.pumpAndSettle();
        tester.widget<ListView>(find.byKey(const PageStorageKey('chat'))).controller!.jumpTo(0);
        await tester.pumpAndSettle();
        checkHeader(tester);
        expect(find.byType(BackdropFilter), findsNothing);
        final fade = find.byKey(const ValueKey('chat-top-fade'));
        final rect = tester.getRect(fade);
        expect(rect.top, 0);
        final header = status + (size.height < 480 ? 76 : 104);
        // The fade covers the top of the header only, so more of the conversation shows.
        expect(rect.bottom, closeTo(header * .78, 0.01));
        final box = tester.widget<DecoratedBox>(find.descendant(of: fade, matching: find.byType(DecoratedBox))).decoration as BoxDecoration;
        final gradient = box.gradient! as LinearGradient;
        final background = tester.element(fade).palette.background;
        final controls = status + 48;
        final list = find.byKey(const PageStorageKey('chat'));
        expect(tester.getTopLeft(list).dy, rect.top);
        expect((tester.widget<ListView>(list).padding! as EdgeInsets).top, header);
        expect(gradient.begin, Alignment.topCenter);
        expect(gradient.end, Alignment.bottomCenter);
        // Strongest at the edge, but messages stay faintly visible behind the status bar.
        expect(gradient.colors.first.a, inInclusiveRange(.7, .9));
        expect(gradient.colors.first.withValues(alpha: 1), background);
        expect(gradient.colors.last, background.withValues(alpha: 0));
        await scrollToFirst(tester);
        expect(tester.getTopLeft(messageTile('m1')).dy, greaterThanOrEqualTo(controls));
      }
    }
  });

  testWidgets('the conversation runs on behind the navigation, dimmed and never covered, and rests above the composer', (tester) async {
    const navigation = 48.0;
    tester.view.padding = const FakeViewPadding(top: status, bottom: navigation);
    addTearDown(tester.view.resetPadding);
    final state = await pumpApp(tester, const Size(410, 920), hub: ChatHub()..fillChat(32));
    final list = find.byKey(const PageStorageKey('chat'));
    final fade = find.byKey(const ValueKey('chat-bottom-fade'));
    final composer = tester.getRect(find.byType(Composer));
    expect(tester.getBottomLeft(list).dy, 920);
    expect(tester.getBottomLeft(fade).dy, 920);
    expect(composer.bottom, lessThanOrEqualTo(920 - navigation));
    // At rest nothing dims the newest message.
    expect(tester.getBottomLeft(messageTile('m32')).dy, lessThanOrEqualTo(tester.getTopLeft(fade).dy + .1));
    final box = tester.widget<DecoratedBox>(find.descendant(of: fade, matching: find.byType(DecoratedBox))).decoration as BoxDecoration;
    final gradient = box.gradient! as LinearGradient;
    expect(gradient.begin, Alignment.bottomCenter);
    expect(gradient.colors.first.a, inInclusiveRange(.7, .9));
    expect(gradient.colors.last.a, 0);
    tester.widget<ListView>(list).controller!.jumpTo(110);
    await tester.pumpAndSettle();
    expect(tester.getRect(messageTile('m32')).top, inInclusiveRange(composer.bottom - 30, 920));

    // The other panes still end above the navigation.
    state.selectTab(AppTab.tasks);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.byType(TaskWorkspace)).dy, 920 - navigation);
  });

  testWidgets('Mac keeps the first message below the toolbar in both themes', (tester) async {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      await pumpApp(tester, const Size(1280, 800), theme: mode, hub: ChatHub()..fillChat(32));
      await scrollToFirst(tester);
      final top = tester.getTopLeft(messageTile('m1')).dy;
      expect(top, greaterThanOrEqualTo(tester.getBottomLeft(find.byKey(const ValueKey('chat-top-fade'))).dy));
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('status bar icons read on the theme: dark icons on light, light icons on dark', (tester) async {
    for (final (mode, icons) in [(ThemeMode.light, Brightness.dark), (ThemeMode.dark, Brightness.light)]) {
      await pumpApp(tester, const Size(880, 900), theme: mode);
      final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(find.byType(AnnotatedRegion<SystemUiOverlayStyle>).first);
      expect(region.value.statusBarIconBrightness, icons);
      expect(region.value.statusBarColor, Colors.transparent);
    }
  });
}
