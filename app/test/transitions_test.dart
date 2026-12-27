import 'dart:async';

import 'package:animations/animations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/notice.dart';
import 'package:modori/core/ui/skeleton.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/tasks/presentation/reply_field.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/chat.dart';
import 'package:modori/features/chat/presentation/composer_files.dart';
import 'package:modori/features/library/presentation/library.dart';
import 'package:modori/features/settings/presentation/settings.dart';
import 'package:image_picker/image_picker.dart';

import 'conversations_test.dart' show ChatHub, MotionHub, messageTile;
import 'support/fake_hub.dart';

const phone = Size(410, 920), fold = Size(880, 900), window = Size(1100, 800);
const ms = Duration(milliseconds: 1);

/// Rooms load only when the test says so.
class _GatedHub extends ChatHub {
  Completer<void>? gate;
  @override
  Future<MessagePage> messages(String room, {int? before}) async {
    await gate?.future;
    return super.messages(room, before: before);
  }
}

class _OfflineHub extends ChatHub {
  bool offline = false;
  @override
  Future<RoomDirectory> directory() async => offline ? throw const HubUnreachable('offline') : super.directory();
}

class _LibraryHub extends ChatHub implements LibraryApi {
  Completer<List<Json>> answer = Completer();
  Completer<String> body = Completer();
  @override
  Future<List<Json>> schedules() => answer.future;
  @override
  Future<List<Json>> memories(String query) => answer.future;
  @override
  Future<String> memory(String file) => body.future;
}

void _reduceMotion(WidgetTester t) {
  t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

final leaving = find.byKey(const ValueKey('leaving-place'));
final draft = find.byKey(const ValueKey('draft'));
double opacityOf(WidgetTester t, Finder f) =>
    t.widget<FadeTransition>(find.ancestor(of: f, matching: find.byType(FadeTransition)).first).opacity.value;
double placeOpacity(WidgetTester t) => t.widget<FadeTransition>(find.byKey(const ValueKey('current-place'))).opacity.value;
double listOpacity(WidgetTester t) =>
    t.widget<FadeTransition>(find.descendant(of: find.byType(FadeWhenReady), matching: find.byType(FadeTransition)).first).opacity.value;

Future<void> backGesture(WidgetTester t, String method, [double? progress]) => t.binding.defaultBinaryMessenger.handlePlatformMessage(
  'flutter/backgesture',
  const StandardMethodCodec().encodeMethodCall(
    MethodCall(method, progress == null ? null : {'touchOffset': [5.0, 300.0], 'progress': progress, 'swipeEdge': 0}),
  ),
  (_) {},
);

void main() {
  for (final (size, platform) in [(phone, TargetPlatform.android), (fold, TargetPlatform.android), (window, TargetPlatform.macOS)]) {
    testWidgets('channels cross over 150 ms at $size', (t) async {
      final s = await pumpApp(t, size, hub: ChatHub()..fillChat(4));
      expect(leaving, findsNothing);
      s.chat.openRoom('design');
      await t.pump();
      await t.pump(ms * 60);
      expect(leaving, findsOneWidget);
      expect(placeOpacity(t), inExclusiveRange(0, 1));
      expect(draft, findsOneWidget, reason: 'what leaves is a picture, never a second live conversation');
      await t.pump(ms * 100);
      await t.pump();
      expect(leaving, findsNothing);
      expect(placeOpacity(t), 1);
      await t.pumpAndSettle();
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('a list of posts and a post share an axis for 320 ms, back reverses it', (t) async {
    final s = await pumpApp(t, phone, hub: ChatHub()..fillChat(4));
    s.chat.openRoom('recipe');
    await t.pumpAndSettle();
    Offset moved() {
      final slide = find.descendant(of: find.byKey(const ValueKey('current-place')), matching: find.byType(SharedAxisTransition)).first;
      final box = t.renderObject<RenderBox>(find.byWidget(t.widget<SharedAxisTransition>(slide).child!));
      return box.localToGlobal(Offset.zero);
    }

    s.chat.openRoom('pasta');
    await t.pump();
    await t.pump(ms * 130);
    expect(leaving, findsOneWidget);
    expect(moved().dx, inExclusiveRange(0, 30));
    await t.pump(ms * 100);
    expect(leaving, findsOneWidget, reason: 'longer than the 150 ms of a channel');
    await t.pump(ms * 100);
    await t.pump();
    expect(leaving, findsNothing);
    expect(moved().dx, 0);
    await t.pumpAndSettle();

    s.chat.backToParent();
    await t.pump();
    await t.pump(ms * 130);
    expect(moved().dx, inExclusiveRange(-30, 0));
    await t.pumpAndSettle();
    expect(leaving, findsNothing);
  });

  testWidgets('folding and unfolding never replays a change of channel', (t) async {
    final s = await pumpApp(t, phone, hub: ChatHub()..fillChat(4));
    for (final room in ['design', 'pasta']) {
      s.chat.openRoom(room);
      await t.pumpAndSettle();
      for (final size in [fold, phone]) {
        setSize(t, size);
        await t.pump();
        for (var i = 0; i < 4; i++) {
          expect(leaving, findsNothing);
          expect(placeOpacity(t), 1);
          expect(listOpacity(t), 1);
          await t.pump(ms * 30);
        }
        await t.pumpAndSettle();
      }
    }
  });

  testWidgets('a conversation appears once, when it has loaded', (t) async {
    final hub = _GatedHub()..fillChat(4);
    final s = await pumpApp(t, phone, hub: hub);
    hub.gate = Completer();
    s.chat.openRoom('design');
    await t.pump();
    await t.pump(ms * 400);
    expect(s.chat.loadingRoom, isTrue);
    expect(listOpacity(t), 0);
    hub.gate!.complete();
    await t.pump();
    await t.pump();
    await t.pump(ms * 50);
    expect(listOpacity(t), inExclusiveRange(0, 1));
    await t.pump(ms * 100);
    expect(listOpacity(t), 1);
    await s.chat.syncChat(force: true);
    await t.pump();
    await t.pump(ms * 30);
    expect(listOpacity(t), 1, reason: 'a refresh does not replay it');
    await t.pumpAndSettle();
  });

  testWidgets('reduced motion changes channels, rows and notices in one frame', (t) async {
    _reduceMotion(t);
    final s = await pumpApp(t, phone, hub: ChatHub()..fillChat(4));
    final top = t.getTopLeft(find.byType(Composer));
    s.chat.replyTo(s.chat.messages.first);
    await t.pump();
    expect(t.getTopLeft(find.byTooltip('답장 취소')).dy, lessThan(top.dy));
    expect(opacityOf(t, find.byTooltip('답장 취소')), 1);
    s.chat.replyTo(null);
    await t.pump();
    expect(find.byTooltip('답장 취소'), findsNothing);
    showNotice(t.element(find.byType(Composer)), '바로 보여요');
    await t.pump();
    expect(opacityOf(t, find.text('바로 보여요')), 1);
    await t.pump(const Duration(seconds: 4));
    await t.pump();
    expect(find.text('바로 보여요'), findsNothing);
    s.chat.openRoom('design');
    await t.pump();
    expect(leaving, findsNothing);
    expect(placeOpacity(t), 1);
    await t.pumpAndSettle();
  });

  for (final (size, platform) in [(phone, TargetPlatform.android), (fold, TargetPlatform.android), (window, TargetPlatform.macOS)]) {
    testWidgets('a quote and files open and close without a jump at $size', (t) async {
      final s = await pumpApp(t, size, hub: ChatHub()..fillChat(40));
      final newest = messageTile('m40');
      double at(Finder f) => t.getTopLeft(f).dy;

      /// Steps through a change and returns where [f] was in every frame.
      Future<List<double>> follow(Finder f, VoidCallback change) async {
        final path = [at(f)];
        change();
        await t.pump();
        for (var i = 0; i < 24; i++) {
          path.add(at(f));
          await t.pump(ms * 16);
        }
        await t.pumpAndSettle();
        return path..add(at(f));
      }

      void smooth(List<double> path, {required bool up}) {
        expect((path.last - path.first).abs(), greaterThan(30));
        for (var i = 1; i < path.length; i++) {
          final step = path[i] - path[i - 1];
          expect(up ? step : -step, lessThanOrEqualTo(.01), reason: '$path');
          expect(step.abs(), lessThan(16), reason: 'jumped in $path');
        }
      }

      final file = LocalAttachment(XFile('/cache/문서.pdf'));
      smooth(await follow(newest, () => s.chat.replyTo(s.chat.messages.first)), up: true);
      smooth(await follow(newest, () => s.chat.attach([file])), up: true);
      smooth(await follow(newest, () => s.chat.removeAttachment(0)), up: false);
      smooth(await follow(newest, () => s.chat.replyTo(null)), up: false);

      // Reading further back, the lines stay where they are.
      final position = t.widget<ListView>(find.byKey(const PageStorageKey('chat'))).controller!.position;
      position.jumpTo(600);
      await t.pumpAndSettle();
      final read = find.byWidgetPredicate((w) => w.runtimeType.toString() == 'MessageTile').at(4);
      for (final change in [
        () => s.chat.replyTo(s.chat.messages[12]),
        () => s.chat.attach([file]),
        () => s.chat.removeAttachment(0),
        () => s.chat.replyTo(null),
      ]) {
        final element = t.element(read);
        final box = element.renderObject! as RenderBox;
        final before = box.localToGlobal(Offset.zero).dy;
        change();
        for (var i = 0; i < 24; i++) {
          await t.pump(ms * 16);
          expect(box.localToGlobal(Offset.zero).dy, closeTo(before, .01));
        }
        await t.pumpAndSettle();
      }
      expect(position.pixels, closeTo(600, .01));
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('the row takes 260 ms, what is in it 150 ms', (t) async {
    Future<void> show(bool open) => t.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(alignment: Alignment.topLeft, child: Unfold(child: open ? const SizedBox(width: 90, height: 100, child: Text('줄')) : null)),
      ),
    );
    double height() => t.getSize(find.byType(Unfold)).height;
    await show(false);
    expect(height(), 0);
    await show(true);
    await t.pump(ms * 105);
    expect(height(), greaterThan(10));
    expect(opacityOf(t, find.text('줄')), 0);
    await t.pump(ms * 80);
    expect(opacityOf(t, find.text('줄')), closeTo(.5, .05));
    await t.pump(ms * 80);
    expect(height(), 100);
    await show(false);
    await t.pump(ms * 151);
    expect(opacityOf(t, find.text('줄')), 0);
    expect(height(), greaterThan(10));
    await t.pump(ms * 110);
    await t.pump();
    expect(height(), 0);
    expect(find.text('줄'), findsNothing);
  });

  testWidgets('sending clears the quote and the files in the frame the flight starts', (t) async {
    final s = await pumpApp(t, phone, hub: MotionHub()..fillChat(6));
    s.chat.replyTo(s.chat.messages.first);
    s.chat.attach([LocalAttachment(XFile('/cache/문서.pdf'))]);
    await t.enterText(draft, '확인했어요');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('send')));
    await t.pump();
    expect(find.byTooltip('답장 취소'), findsNothing);
    expect(find.byType(InputChip), findsNothing);
    await t.pumpAndSettle();
  });

  testWidgets('the line about the connection opens and closes in place', (t) async {
    final hub = _OfflineHub()..fillChat(30);
    final s = await pumpApp(t, phone, hub: hub);
    final rows = find.byType(Unfold);
    final closed = t.getSize(rows.first).height;
    hub.offline = true;
    await s.chat.syncChat(force: true);
    await t.pump();
    await t.pump(ms * 130);
    final line = find.textContaining('허브 연결 안 됨');
    expect(line, findsOneWidget);
    final half = t.getSize(rows.first).height;
    await t.pumpAndSettle();
    final open = t.getSize(rows.first).height;
    expect(closed, 0);
    expect(half, inExclusiveRange(0, open));
    hub.offline = false;
    await s.chat.syncChat(force: true);
    await t.pump();
    await t.pump(ms * 130);
    expect(t.getSize(rows.first).height, inExclusiveRange(0, open));
    expect(line, findsOneWidget, reason: 'it keeps its words while it closes');
    await t.pumpAndSettle();
    expect(line, findsNothing);
  });

  group('loading', () {
    Future<_LibraryHub> open(WidgetTester t) async {
      final hub = _LibraryHub()..fillChat(2);
      await pumpApp(t, phone, hub: hub);
      Navigator.of(t.element(find.byType(Composer)))
          .push<void>(MaterialPageRoute(builder: (_) => LibraryScreen(api: hub, memories: true)))
          .ignore();
      await t.pump();
      return hub;
    }

    final spinner = find.byType(CircularProgressIndicator);
    final item = [
      {'file': 'a.md', 'title': '첫 기억', 'snippet': '내용'},
    ];

    testWidgets('a quick answer never shows a spinner', (t) async {
      final hub = await open(t);
      await t.pump(ms * 299);
      expect(spinner, findsNothing);
      hub.answer.complete(item);
      await t.pump();
      await t.pump(ms * 120);
      expect(spinner, findsNothing);
      expect(opacityOf(t, find.byType(ListTile).last), inExclusiveRange(0, 1));
      await t.pump(ms * 150);
      expect(opacityOf(t, find.byType(ListTile).last), 1);
      await t.pumpAndSettle();
    });

    testWidgets('a page without grey places of its own does after 300 ms', (t) async {
      final hub = await open(t);
      hub.answer.complete(item);
      await t.pumpAndSettle();
      await t.tap(find.text('첫 기억'));
      await t.pump();
      await t.pump(ms * 299);
      expect(spinner, findsNothing);
      await t.pump(ms * 20);
      await t.pump();
      expect(spinner, findsOneWidget);
      hub.body.complete('본문');
      await t.pumpAndSettle();
      expect(spinner, findsNothing);
      expect(find.text('본문'), findsOneWidget);
    });

    testWidgets('grey places cross to the error and to nothing found', (t) async {
      final hub = await open(t);
      final places = find.byType(Skeleton);
      await t.pump(ms * 16);
      expect(places, findsOneWidget);
      await t.pump(ms * 320);
      expect(places, findsOneWidget);
      hub.answer.completeError('no');
      await t.pump();
      await t.pump(ms * 100);
      final retry = find.text('불러오지 못했어요. 다시 시도');
      expect(places, findsOneWidget);
      expect(retry, findsOneWidget);
      await t.pumpAndSettle();
      expect(places, findsNothing);
      hub.answer = Completer()..complete([]);
      await t.tap(retry);
      await t.pump();
      await t.pump(ms * 100);
      expect(retry, findsOneWidget);
      expect(find.text('일치하는 기억이 없어요.'), findsOneWidget);
      await t.pumpAndSettle();
      expect(retry, findsNothing);
    });
  });

  group('notices', () {
    for (final (size, platform) in [(phone, TargetPlatform.android), (fold, TargetPlatform.android), (window, TargetPlatform.macOS)]) {
      testWidgets('float above the composer, also with a quote and the keyboard, at $size', (t) async {
        final s = await pumpApp(t, size, hub: ChatHub()..fillChat(4));
        final text = find.text('파일을 저장했어요.');
        final capsule = find.byKey(const ValueKey('notice'));
        showNotice(t.element(find.byType(Composer)), '파일을 저장했어요.');
        await t.pump();
        await t.pump();
        await t.pump(ms * 60);
        expect(opacityOf(t, text), inExclusiveRange(0, 1));
        final early = t.getRect(text).top;
        await t.pump(ms * 200);
        expect(opacityOf(t, text), 1);
        expect(early - t.getRect(text).top, inExclusiveRange(0, 8));
        void above() {
          final box = t.getRect(capsule), composer = t.getRect(find.byType(Composer));
          expect(box.bottom, lessThan(composer.top));
          expect(box.center.dx, closeTo(composer.center.dx, 1));
          expect(box.width, lessThanOrEqualTo(480));
        }

        above();
        s.chat.replyTo(s.chat.messages.first);
        for (var i = 0; i < 20; i++) {
          await t.pump(ms * 16);
          above();
        }
        expect(t.getRect(capsule).bottom, lessThan(t.getRect(find.byTooltip('답장 취소')).top));
        t.view.viewInsets = const FakeViewPadding(bottom: 300);
        addTearDown(t.view.resetViewInsets);
        await t.pump();
        await t.pump(ms * 16);
        above();
        // 4 seconds after it arrived it only fades, for 150 ms.
        await t.pump(const Duration(seconds: 4));
        final still = t.getRect(text).top;
        await t.pump(ms * 75);
        expect(opacityOf(t, text), closeTo(.5, .05));
        expect(t.getRect(text).top, still);
        await t.pump(ms * 80);
        await t.pump();
        expect(text, findsNothing);
        await t.pumpAndSettle();
      }, variant: TargetPlatformVariant.only(platform));

      testWidgets('are not hidden behind a sheet at $size', (t) async {
        await pumpApp(t, size, hub: ChatHub()..fillChat(4));
        showSettings(t.element(find.byType(Composer)));
        await t.pumpAndSettle();
        showNotice(t.element(find.byType(SettingsSheet)), '저장하지 못했어요.');
        await t.pumpAndSettle();
        final text = find.text('저장하지 못했어요.');
        expect(text.hitTestable(), findsOneWidget);
        expect(t.getRect(text).bottom, lessThan(size.height));
        await t.pump(const Duration(seconds: 5));
        await t.pumpAndSettle();
      }, variant: TargetPlatformVariant.only(platform));
    }

    testWidgets('wait for each other and keep above the field of the task list', (t) async {
      final s = await pumpApp(t, phone, hub: ChatHub()..fillChat(4));
      s.selectTab(AppTab.tasks);
      await t.pumpAndSettle();
      final context = t.element(find.byType(ReplyField));
      showNotice(context, '첫 번째');
      showNotice(context, '두 번째');
      await t.pump(ms * 300);
      await t.pump(ms * 300);
      expect(find.text('두 번째'), findsNothing);
      expect(t.getRect(find.text('첫 번째')).bottom, lessThan(t.getRect(find.byType(ReplyField)).top));
      await t.pump(const Duration(seconds: 4));
      await t.pump(ms * 160);
      await t.pump();
      await t.pump(ms * 10);
      expect(find.text('첫 번째'), findsNothing);
      expect(find.text('두 번째'), findsOneWidget);
      await t.pump(const Duration(seconds: 5));
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
    });
  });

  group('pages, sheets and dialogs', () {
    Future<BuildContext> home(WidgetTester t) async {
      setSize(t, phone);
      await t.pumpWidget(MaterialApp(theme: buildTheme(Brightness.light), home: const Scaffold(body: Text('처음'))));
      return t.element(find.text('처음'));
    }

    testWidgets('a page moves 320 ms along the axis and follows the back preview', (t) async {
      final nav = Navigator.of(await home(t));
      nav.push<void>(MaterialPageRoute(builder: (_) => const Scaffold(body: Text('다음')))).ignore();
      await t.pump();
      await t.pump(ms * 160);
      expect(t.getTopLeft(find.text('다음')).dx, inExclusiveRange(0, 30));
      await t.pump(ms * 161);
      expect(t.hasRunningAnimations, isFalse);
      expect(t.getTopLeft(find.text('다음')).dx, 0);

      await backGesture(t, 'startBackGesture', 0);
      await t.pump();
      await backGesture(t, 'updateBackGestureProgress', .5);
      await t.pump();
      final held = t.getRect(find.byType(Scaffold).last);
      expect(held.left, greaterThan(0), reason: 'the page shrinks under the finger');
      expect(find.text('처음'), findsOneWidget, reason: 'the page below shows');
      await backGesture(t, 'cancelBackGesture');
      await t.pumpAndSettle();
      expect(t.getTopLeft(find.text('다음')).dx, 0);

      await backGesture(t, 'startBackGesture', 0);
      await backGesture(t, 'updateBackGestureProgress', .6);
      await t.pump();
      await backGesture(t, 'commitBackGesture');
      await t.pumpAndSettle();
      expect(find.text('다음'), findsNothing);
      expect(find.text('처음'), findsOneWidget);
    });

    testWidgets('a page on the Mac uses the same axis', (t) async {
      final nav = Navigator.of(await home(t));
      nav.push<void>(MaterialPageRoute(builder: (_) => const Scaffold(body: Text('다음')))).ignore();
      await t.pump();
      await t.pump(ms * 160);
      expect(t.getTopLeft(find.text('다음')).dx, inExclusiveRange(0, 30));
      await t.pump(ms * 161);
      expect(t.hasRunningAnimations, isFalse);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('a dialog grows in for 260 ms and fades out for 150 ms', (t) async {
      final context = await home(t);
      openDialog<void>(context: context, builder: (_) => const Dialog(child: SizedBox(width: 200, height: 200, child: Text('창')))).ignore();
      await t.pump();
      await t.pump(ms * 100);
      final early = t.getSize(find.byType(Dialog));
      expect(opacityOf(t, find.byType(Dialog)), inExclusiveRange(0, 1));
      double scale() => t.widget<Transform>(find.ancestor(of: find.byType(Dialog), matching: find.byType(Transform)).first).transform.storage[0];
      expect(scale(), inExclusiveRange(.97, 1));
      expect(early, t.getSize(find.byType(Dialog)));
      await t.pump(ms * 161);
      expect(t.hasRunningAnimations, isFalse);
      Navigator.pop(t.element(find.text('창')));
      await t.pump();
      await t.pump(ms * 75);
      expect(scale(), 1);
      expect(opacityOf(t, find.byType(Dialog)), closeTo(.5, .05));
      await t.pump(ms * 76);
      await t.pump();
      expect(find.text('창'), findsNothing);
    });

    testWidgets('a sheet rises for 320 ms and leaves for 260 ms', (t) async {
      final context = await home(t);
      showModalBottomSheet<void>(
        context: context,
        sheetAnimationStyle: Motion.sheet(context),
        builder: (_) => const SizedBox(height: 300, child: Text('시트')),
      ).ignore();
      await t.pump();
      await t.pump(ms * 300);
      expect(t.hasRunningAnimations, isTrue);
      await t.pump(ms * 21);
      expect(t.hasRunningAnimations, isFalse);
      Navigator.pop(t.element(find.text('시트')));
      await t.pump();
      await t.pump(ms * 240);
      expect(find.text('시트'), findsOneWidget);
      await t.pump(ms * 21);
      await t.pump();
      expect(find.text('시트'), findsNothing);
    });

    testWidgets('tabs cross over 150 ms', (t) async {
      final s = await pumpApp(t, phone, hub: ChatHub()..fillChat(4));
      s.selectTab(AppTab.tasks);
      await t.pump();
      await t.pump(ms * 140);
      expect(draft, findsOneWidget);
      await t.pump(ms * 11);
      await t.pump();
      expect(draft, findsNothing);
      await t.pumpAndSettle();
    });
  });

  testWidgets('the button to the newest message starts at nine tenths', (t) async {
    await pumpApp(t, phone, hub: ChatHub()..fillChat(40));
    final scale = find.ancestor(of: find.byKey(const ValueKey('to-bottom')), matching: find.byType(AnimatedScale));
    expect(t.widget<AnimatedScale>(scale).scale, .9);
    t.widget<ListView>(find.byKey(const PageStorageKey('chat'))).controller!.jumpTo(600);
    await t.pumpAndSettle();
    expect(t.widget<AnimatedScale>(scale).scale, 1);
  });
}
