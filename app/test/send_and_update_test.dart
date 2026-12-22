import 'package:modori/core/state/overview_controller.dart';
import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/settings/data/updater.dart';

import 'support/fake_hub.dart';

void main() {
  testWidgets("the chat holds only the owner's messages and Modori's answers", (tester) async {
    await pumpApp(tester, const Size(410, 920));
    expect(find.text('모도리-대화'), findsNothing);
    expect(find.text('아침 브리핑 미리 보여 줘'), findsOneWidget);
    expect(find.text('아침 브리핑 미리보기'), findsOneWidget, reason: "Modori's answer card");
    expect(find.text('모도리가 읽고 있어요'), findsOneWidget, reason: 'the newest message still waits');
    for (final other in ['이번 주 일정 정리해 줘', '새 컴퓨터 체크리스트', '시험 요청: 연결 확인용']) {
      expect(find.textContaining(other), findsNothing, reason: 'requests from other agents stay out of the chat');
    }
  });

  testWidgets("a waiting message gets Modori's answer on its own, without a refresh", (tester) async {
    final hub = _AnswersLater();
    final state = await pumpApp(tester, const Size(410, 920), hub: hub);
    expect(find.text('모도리가 읽고 있어요'), findsOneWidget);
    await tester.runAsync(() async {
      final delivered = Completer<void>();
      state.container.listen(overviewProvider,(_,_) {
        if (!delivered.isCompleted && state.requests!.any((r) => r.id == 'req_app_a0003' && r.state == RequestState.answered)) {
          delivered.complete();
        }
      });
      hub.answered = true;
      hub.events.add(ScreenChange.requests);
      await delivered.future.timeout(const Duration(seconds: 5));
    });
    await tester.pumpAndSettle();
    expect(find.text('7시에 맞춰 뒀어요.'), findsOneWidget);
    expect(find.text('모도리가 읽고 있어요'), findsNothing);
    state.dispose();
  });

  testWidgets('with no messages yet, the chat invites the first one', (tester) async {
    await pumpApp(tester, const Size(410, 920), hub: _NoAppMessages());
    expect(find.text('모도리에게 말을 걸어 보세요'), findsOneWidget);
  });

  testWidgets('typing lights the send button; sending queues the words, clears the field and shows the request', (tester) async {
    final hub = FixtureHub();
    final state = await pumpApp(tester, const Size(410, 920), hub: hub);
    await tester.tap(find.byKey(const ValueKey('send')));
    await tester.pump();
    expect(hub.sent, isEmpty, reason: 'an empty draft sends nothing');

    await tester.enterText(find.byKey(const ValueKey('draft')), '내일 아침 브리핑에 날씨 넣어 줘');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('send')));
    await tester.pumpAndSettle();
    expect(hub.sent, ['내일 아침 브리핑에 날씨 넣어 줘']);
    expect(state.chat.draft, '');
    expect(find.text('내일 아침 브리핑에 날씨 넣어 줘'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const ValueKey('draft'))).controller!.text, '');
  });

  testWidgets('a failed send keeps the words and says so', (tester) async {
    final hub = FixtureHub()..failSend = true;
    final state = await pumpApp(tester, const Size(410, 920), hub: hub);
    await tester.enterText(find.byKey(const ValueKey('draft')), '이거 꼭 보내 줘');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('send')));
    await tester.pumpAndSettle();
    expect(state.chat.draft, '이거 꼭 보내 줘');
    expect(tester.widget<TextField>(find.byKey(const ValueKey('draft'))).controller!.text, '이거 꼭 보내 줘');
    expect(find.textContaining('보내지 못했어요'), findsOneWidget);
  });

  testWidgets('scrolling up brings the round "맨 아래로" button; tapping it returns to the newest', (tester) async {
    await pumpApp(tester, const Size(410, 520));
    final button = find.byKey(const ValueKey('to-bottom'));
    double opacity() => tester.widget<AnimatedOpacity>(find.ancestor(of: button, matching: find.byType(AnimatedOpacity))).opacity;
    expect(opacity(), 0);

    await tester.drag(find.byKey(const PageStorageKey('chat')), const Offset(0, 600));
    await tester.pumpAndSettle();
    expect(opacity(), 1);

    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(opacity(), 0);
    expect(find.text('오늘 저녁 7시에 운동 알림 맞춰 줘'), findsOneWidget);
  });

  group('in-app update', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('modori-update-'));
    tearDown(() => dir.deleteSync(recursive: true));

    AppRelease release(List<int> bytes, {String? sha}) =>
        AppRelease(versionName: '0.1.9', versionCode: 9, sha256: sha ?? sha256.convert(bytes).toString(), size: bytes.length);

    testWidgets('a newer build shows the banner; 받기 checks the file, then 설치 opens Android\'s install screen', (tester) async {
      final bytes = List.generate(4096, (i) => i % 251);
      final hub = FixtureHub()
        ..release = release(bytes)
        ..apk = bytes;
      final installer = FakeInstaller(3, dir.path);
      final state = await pumpApp(tester, const Size(410, 920), hub: hub, installer: installer);
      await tester.runAsync(state.updates.checkUpdate);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('update-banner')), findsOneWidget);
      expect(find.text('새 버전 0.1.9'), findsOneWidget);

      await tester.runAsync(state.updates.downloadUpdate);
      await tester.pumpAndSettle();
      expect(state.updates.update, isA<UpdateReady>());
      expect(find.text('설치'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('update-action')));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(installer.installed, [(state.updates.update as UpdateReady).path]);
    });

    testWidgets('a file that does not match its SHA-256 is thrown away and never offered for install', (tester) async {
      final bytes = List.generate(100, (i) => i);
      final hub = FixtureHub()
        ..release = release(bytes, sha: '0' * 64)
        ..apk = bytes;
      final installer = FakeInstaller(3, dir.path);
      final state = await pumpApp(tester, const Size(410, 920), hub: hub, installer: installer);
      await tester.runAsync(() async {
        await state.updates.checkUpdate();
        await state.updates.downloadUpdate();
      });
      await tester.pumpAndSettle();
      expect(state.updates.update, isA<UpdateFailed>());
      expect(find.textContaining('받은 파일이 올린 파일과 달라요'), findsOneWidget);
      expect(dir.listSync(), isEmpty);
      expect(await tester.runAsync(state.updates.installUpdate), isFalse);
    });

    for (final platform in [TargetPlatform.android, TargetPlatform.macOS]) {
      final only = TargetPlatformVariant.only(platform);
      final old = List.generate(100, (i) => i), fresh = List.generate(120, (i) => i * 2 % 256);
      AppRelease made(List<int> bytes, int code) =>
          AppRelease(versionName: '0.1.$code', versionCode: code, sha256: sha256.convert(bytes).toString(), size: bytes.length);

      Future<(AppState, _ReleaseHub)> opened(WidgetTester tester) async {
        final hub = _ReleaseHub()..publish(made(old, 9), old);
        final state = await pumpApp(tester, const Size(410, 920), hub: hub, installer: FakeInstaller(3, dir.path));
        await tester.runAsync(state.updates.checkUpdate);
        await tester.pumpAndSettle();
        expect(find.text('새 버전 0.1.9'), findsOneWidget);
        return (state, hub);
      }

      Future<void> press(WidgetTester tester, AppState state) async {
        await tester.tap(find.byKey(const ValueKey('update-action')));
        // The file and its check run outside the test's clock, the rest inside it.
        for (var i = 0; i < 200 && state.updates.update is UpdateDownloading; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
          await tester.pump();
        }
        await tester.pumpAndSettle();
      }

      testWidgets('an app left open takes the release published since', (tester) async {
        final (state, hub) = await opened(tester);
        hub.publish(made(fresh, 10), fresh);
        await press(tester, state);
        expect((state.updates.update as UpdateReady).release.versionCode, 10);
        expect(find.text('새 버전 0.1.10 준비됨'), findsOneWidget);
        expect(hub.asked, ['0.1.10']);
      }, variant: only);

      testWidgets('without the newest info the known release is taken from its own address', (tester) async {
        final (state, hub) = await opened(tester);
        hub
          ..publish(made(fresh, 10), fresh)
          ..silent = true;
        await press(tester, state);
        final ready = state.updates.update as UpdateReady;
        expect(File(ready.path).readAsBytesSync(), old);
        expect(hub.asked, ['0.1.9']);
      }, variant: only);

      testWidgets('다시 받기 starts from the newest info after a failure', (tester) async {
        final (state, hub) = await opened(tester);
        // What arrives is not what the info says.
        hub.files['0.1.9'] = fresh;
        await press(tester, state);
        expect(find.textContaining('받은 파일이 올린 파일과 달라요'), findsOneWidget);
        expect(find.text('다시 받기'), findsOneWidget);
        expect(dir.listSync(), isEmpty);
        hub.publish(made(fresh, 10), fresh);
        await press(tester, state);
        expect((state.updates.update as UpdateReady).release.versionCode, 10);
        expect(hub.asked, ['0.1.9', '0.1.10']);
      }, variant: only);

      testWidgets('a release taken back leaves nothing to install', (tester) async {
        final (state, hub) = await opened(tester);
        hub.release = null;
        await press(tester, state);
        expect(state.updates.update, isA<UpToDate>());
        expect(find.byKey(const ValueKey('update-banner')), findsNothing);
        expect(hub.asked, isEmpty);
      }, variant: only);
    }

    testWidgets('the same or an older build stays quiet', (tester) async {
      final hub = FixtureHub()..release = release(const [1, 2, 3]);
      final state = await pumpApp(tester, const Size(410, 920), hub: hub, installer: FakeInstaller(9, dir.path));
      await tester.runAsync(state.updates.checkUpdate);
      await tester.pumpAndSettle();
      expect(state.updates.update, isA<UpToDate>());
      expect(find.byKey(const ValueKey('update-banner')), findsNothing);
    });
  });
}

/// Every release keeps its file, as on GitHub. [release] is the newest.
class _ReleaseHub extends FixtureHub {
  final files = <String, List<int>>{};
  final asked = <String>[];
  bool silent = false;

  void publish(AppRelease next, List<int> bytes) {
    release = next;
    files[next.versionName] = bytes;
  }

  @override
  Future<AppRelease?> latestRelease() async => silent ? throw const HubUnreachable('offline') : release;

  @override
  Future<void> downloadRelease(AppRelease release, File to, void Function(int received, int? total) onProgress) async {
    asked.add(release.versionName);
    await to.writeAsBytes(files[release.versionName]!);
  }
}

class _AnswersLater extends FixtureHub {
  bool answered = false;

  @override
  Future<List<AssistantRequest>> requests() async => [
        for (final r in await super.requests())
          if (answered && r.id == 'req_app_a0003')
            AssistantRequest(id: r.id, at: r.at, source: r.source, title: r.title, text: r.text, thread: null, state: RequestState.answered, answer: '7시에 맞춰 뒀어요.', answeredAt: r.at)
          else
            r,
      ];
}

class _NoAppMessages extends FixtureHub {
  @override
  Future<List<AssistantRequest>> requests() async => [for (final r in await super.requests()) if (r.source != 'app') r];
}
