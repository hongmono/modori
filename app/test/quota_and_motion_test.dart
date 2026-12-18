import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/presentation/bubble_flight.dart';
import 'package:modori/features/chat/presentation/files.dart';
import 'package:modori/features/chat/presentation/rich_message.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/features/chat/presentation/chat.dart';
import 'package:modori/features/settings/presentation/settings.dart';

import 'conversations_test.dart' show MotionHub, messageTile;
import 'support/fake_hub.dart';

final class _Picture extends PlatformFile {
  _Picture(this.name);
  @override
  final String name;
  @override
  Uri get uri => Uri.base.resolve('assets/images/assistant-avatar.png');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _QuotaHub extends MotionHub implements QuotaApi {
  bool offline = false, expired = false, agy = true;
  int staleMinutes = 0;
  @override
  Future<Usage> usage() async {
    if (offline) throw const HubUnreachable('offline');
    return Usage.fromJson({
      'stale': true,
      'five': {'pct': 45},
      'week': {'pct': 50},
      'providers': [
        {
          'id': 'codex',
          'credits': [
            {'kind': 'balance', 'amount': 12.5, 'unit': 'credits', 'expiresAt': '2026-12-12T00:00:00Z'},
          ],
          'at': fixedNow.toIso8601String(),
          'five': {'remaining': 0},
          'week': {'remaining': 53},
        },
        {
          'id': 'claude',
          'stale': staleMinutes > 0,
          'at': fixedNow.subtract(Duration(minutes: staleMinutes)).toIso8601String(),
          'five': {'remaining': null},
          'week': {'remaining': 33},
        },
        if (agy) {
          'id': 'agy',
          'at': fixedNow.toIso8601String(),
          'five': {'remaining': 98, 'resetsAt': expired ? '2026-12-11T02:00:00.000Z' : '2026-12-11T03:01:00.000Z'},
          'week': {'remaining': 99},
        },
      ],
    });
  }
}

void main() {
  testWidgets('settings show remaining, not spent, and preserve timestamps when unavailable', (tester) async {
    final hub = _QuotaHub()..fillChat(2);
    await pumpApp(tester, const Size(410, 920), hub: hub, now: fixedNow);
    showSettings(tester.element(find.byType(Composer)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('settings-search')), 'codex');
    await tester.pumpAndSettle();
    for (final size in const [Size(410, 920), Size(880, 900), Size(920, 410), Size(1200, 850)]) {
      setSize(tester, size);
      await tester.pumpAndSettle();
      for (final label in ['0%', '53%', '33%', '98%', '99%', '남은 크레딧 · 12.5 크레딧 · 12/12 09:00 만료', 'agy · Gemini']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('5시간'), findsNWidgets(2));
      expect(find.text('알 수 없음'), findsNothing);
      expect(find.text('45%'), findsNothing);
    }
    hub.expired = true;
    await tester.tap(find.byTooltip('사용량 새로고침'));
    await tester.pumpAndSettle();
    expect(find.text('98%'), findsNothing);
    expect(find.text('99%'), findsOneWidget);
    for (final age in [5, 45]) {
      hub.staleMinutes = age;
      await tester.tap(find.byTooltip('사용량 새로고침'));
      await tester.pumpAndSettle();
      expect(find.text('$age분 전 기준'), findsOneWidget);
      expect(find.text('33%'), findsOneWidget);
    }
    hub.offline = true;
    await tester.tap(find.byTooltip('사용량 새로고침'));
    await tester.pumpAndSettle();
    expect(find.text('알 수 없음'), findsNWidgets(4));
    expect(find.text('33%'), findsOneWidget);
    expect(find.text('45분 전 기준'), findsOneWidget);
    expect(find.textContaining('12.5 크레딧'), findsNothing);
    expect(find.text('12/11 11:15 갱신'), findsOneWidget);
    hub.offline = false;
    hub.staleMinutes = 0;
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(find.text('45분 전 기준'), findsNothing);
    expect(find.text('12/11 12:00 갱신'), findsNWidgets(3));
    await tester.tap(find.byKey(const ValueKey('settings-done')));
    await tester.pumpAndSettle();
  });
  testWidgets('settings leave out a service that the usage file does not name', (tester) async {
    final hub = _QuotaHub()
      ..agy = false
      ..fillChat(2);
    await pumpApp(tester, const Size(410, 920), hub: hub, now: fixedNow);
    showSettings(tester.element(find.byType(Composer)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('settings-search')), 'codex');
    await tester.pumpAndSettle();
    expect(find.text('Codex'), findsOneWidget);
    expect(find.text('agy · Gemini'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('settings-done')));
    await tester.pumpAndSettle();
  });
  for (final size in const [Size(410, 920), Size(880, 900), Size(920, 410), Size(1200, 850)]) {
    testWidgets('local previews transfer from composer into the photo stack at $size', (tester) async {
      final hub = MotionHub()..fillChat(4);
      final s = await pumpApp(tester, size, hub: hub);
      final files = [for (var i = 0; i < 4; i++) _Picture('photo$i.png')];
      await tester.runAsync(() => precacheImage(draftPhoto(files.first)!, tester.element(find.byType(Composer))));
      s.chat.attach(files);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('image2.png 빼기'));
      await tester.pumpAndSettle();
      expect(s.chat.attachments, hasLength(3));
      await tester.enterText(find.byKey(const ValueKey('draft')), '사진이에요');
      tester.view.viewInsets = FakeViewPadding(bottom: size.height > 500 ? 250 : 120);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      final rect = tester.getRect(find.byType(DraftPhoto).first);
      await tester.tap(find.byKey(const ValueKey('send')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 115));
      final layer = tester.widget<FlightLayer>(find.byType(FlightLayer));
      expect(layer.flight.photos, hasLength(3));
      expect(layer.flight.photos.first.from.shift(tester.getTopLeft(find.byKey(layer.surface))), rect);
      expect(find.byType(DraftPhoto), findsNothing);
      expect(find.byType(PhotoTransfer), findsOneWidget);
      expect(find.descendant(of: find.byType(ImageAlbum), matching: find.byKey(layer.flight.photoTarget)), findsOneWidget);
      expect(find.byKey(layer.flight.textTarget), findsOneWidget);
      expect(tester.getBottomLeft(find.byType(ImageAlbum)).dy, lessThan(tester.getTopLeft(find.byKey(layer.flight.textTarget)).dy));
      await tester.pumpAndSettle();
      expect(find.byType(PhotoTransfer), findsNothing);
      expect(find.byType(ImageAlbum), findsOneWidget);
      expect(find.text('사진이에요'), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const ValueKey('draft'))).focusNode!.hasFocus, isTrue);
    });
  }
  testWidgets('a single photo without text lands on the thumbnail and keeps its viewer', (tester) async {
    final hub = MotionHub()..fillChat(1);
    final state = await pumpApp(tester, const Size(410, 920), hub: hub);
    final file = _Picture('한장.png');
    await tester.runAsync(() => precacheImage(draftPhoto(file)!, tester.element(find.byType(Composer))));
    state.chat.attach([file]);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('send')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 140));
    final transfer = tester.widget<PhotoTransfer>(find.byType(PhotoTransfer));
    expect(transfer.photos, hasLength(1));
    expect(find.descendant(of: find.byType(Attachment), matching: find.byKey(transfer.target)), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(PhotoTransfer), findsNothing);
    await tester.tap(find.text('image1.png'));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
  });

  testWidgets('long press begins a shared hero flight with a single strong haptic', (tester) async {
    final hub = MotionHub()..fillChat(3);
    await pumpApp(tester, const Size(410, 920), hub: hub);
    final messenger = tester.binding.defaultBinaryMessenger;
    final haptics = <Object?>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final source = find.descendant(of: messageTile('m3'), matching: find.byType(Hero));
    final tag = tester.widget<Hero>(source).tag;
    await tester.longPress(find.descendant(of: source, matching: find.byType(RichMessage)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(haptics, ['HapticFeedbackType.heavyImpact']);
    expect(find.byWidgetPredicate((w) => w is Hero && w.tag == tag, skipOffstage: false), findsNWidgets(2));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(source, findsOneWidget);
    expect(find.text('공유'), findsNothing);
  });
}
