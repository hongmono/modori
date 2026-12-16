import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/presentation/chat.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/theme.dart';

import 'conversations_test.dart' show ChatHub, messageTile, scrollToFirst;
import 'support/fake_hub.dart';

void main() {
  const status = 40.0;

  void checkHeader(WidgetTester tester) {
    final chat = find.byType(ChatScreen);
    expect(find.descendant(of: chat, matching: find.text('모도리-대화')), findsNothing);
    final alerts = tester.getRect(find.byTooltip('알림'));
    expect(alerts.top, greaterThan(status));
    expect(tester.getRect(find.byKey(const ValueKey('alerts-badge'))).right, tester.getRect(chat).right - 12);
  }

  testWidgets('unfolded: panes run up under the status bar, controls stay below it', (tester) async {
    tester.view.padding = const FakeViewPadding(top: status);
    addTearDown(tester.view.resetPadding);
    final state = await pumpApp(tester, const Size(880, 900), hub: ChatHub());
    expect(tester.getTopLeft(find.byKey(const ValueKey('sidebar'))).dy, 0, reason: 'sidebar colour fills the strip');
    expect(tester.getTopLeft(find.byKey(const ValueKey('sidebar-menu'))).dy, greaterThan(status));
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
    expect(find.descendant(of: find.byType(Drawer), matching: find.text('모도리')), findsOneWidget);
    await tester.tap(find.text('영어-공부'));
    await tester.pumpAndSettle();
    expect(find.text('영어-공부'), findsNothing);
    expect(find.byTooltip('메뉴'), findsOneWidget);
    state.chat.openRoom('alerts');
    await tester.pumpAndSettle();
    expect(find.text('모도리-알림'), findsNothing);
    expect(find.byTooltip('대화로'), findsOneWidget);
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
        checkHeader(tester);
        expect(find.byType(BackdropFilter), findsNothing);
        final fade = find.byKey(const ValueKey('chat-top-fade'));
        final rect = tester.getRect(fade);
        expect(rect.top, 0);
        expect(rect.bottom, status + (size.height < 480 ? 76 : 88));
        final box = tester.widget<DecoratedBox>(fade).decoration as BoxDecoration;
        final gradient = box.gradient! as LinearGradient;
        final background = tester.element(fade).palette.background;
        final controls = tester.getBottomLeft(find.byKey(const ValueKey('alerts-badge'))).dy;
        final list = find.byKey(const PageStorageKey('chat'));
        expect(tester.getTopLeft(list).dy, rect.top);
        expect((tester.widget<ListView>(list).padding! as EdgeInsets).top, rect.height);
        expect(gradient.begin, Alignment.topCenter);
        expect(gradient.end, Alignment.bottomCenter);
        expect(gradient.colors, [background, background.withValues(alpha: 0)]);
        expect(gradient.stops, isNull);
        await scrollToFirst(tester);
        expect(tester.getTopLeft(messageTile('m1')).dy, greaterThanOrEqualTo(controls));
      }
    }
  });

  testWidgets('Mac keeps the first message below the toolbar in both themes', (tester) async {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      await pumpApp(tester, const Size(1280, 800), theme: mode, hub: ChatHub()..fillChat(32));
      await scrollToFirst(tester);
      final top = tester.getTopLeft(messageTile('m1')).dy;
      expect(top, greaterThanOrEqualTo(tester.getBottomLeft(find.byTooltip('알림')).dy));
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
