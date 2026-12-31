import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/features/settings/presentation/server_update.dart';

import 'support/fake_hub.dart';
import 'task_scope_test.dart' show openSettings;

class UpgradeHub extends FixtureHub implements ServerUpdates {
  final posts = <String>[];
  String phase = 'idle';
  @override
  Future<Map<String, dynamic>?> serverUpdate({String? version}) async {
    if (version != null) {
      posts.add(version);
      phase = 'downloading';
    }
    if (phase == 'offline') throw StateError('offline');
    return {
      'version': phase == 'completed' ? '1.1.0' : '1.0.0',
      'managed': true,
      'phase': phase,
      if (phase == 'idle') 'latest': '1.1.0',
      if (phase != 'idle') 'target': '1.1.0',
    };
  }
}

/// A hub its owner replaces by hand, such as one with "updates": false.
class HandKeptHub extends FixtureHub implements ServerUpdates {
  @override
  Future<Map<String, dynamic>?> serverUpdate({String? version}) async => {'version': '1.0.0', 'managed': false, 'phase': 'idle'};
}

void main() {
  testWidgets('a hub kept by hand shows its version and no button', (tester) async {
    final app = await pumpApp(tester, const Size(360, 800), hub: HandKeptHub());
    expect(find.byType(ServerUpdateTile), findsNothing);
    await openSettings(tester);
    await showRow(tester, find.byType(ServerUpdateTile));
    final tile = find.byType(ServerUpdateTile);
    expect(find.descendant(of: tile, matching: find.text('허브 1.0.0')), findsOneWidget);
    expect(find.descendant(of: tile, matching: find.text('이 허브는 앱에서 업데이트할 수 없어요')), findsOneWidget);
    for (final button in [TextButton, IconButton]) {
      expect(find.descendant(of: tile, matching: find.byType(button)), findsNothing);
    }
    await tester.pumpWidget(const SizedBox());
    app.dispose();
  });
  test('older hubs never offer a server update', () {
    expect(ServerVersion.parse(null).notify, isFalse);
    expect(ServerVersion.parse({'managed': false, 'version': '1.0.0'}).available, isFalse);
    expect(ServerVersion.parse({'managed': true, 'phase': 'rolledBack'}).subtitle, contains('복구'));
  });
  for (final platform in [TargetPlatform.android, TargetPlatform.macOS]) {
    testWidgets('server restart needs confirmation and reconnects on $platform', (tester) async {
      final hub = UpgradeHub();
      final app = await pumpApp(tester, platform == TargetPlatform.android ? const Size(360, 800) : const Size(1150, 800), hub: hub);
      expect(find.text('허브 1.0.0'), findsOneWidget);
      final button = find.descendant(of: find.byType(ServerUpdateTile), matching: find.text('업데이트'));
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(hub.posts, isEmpty);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('업데이트 시작'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(hub.posts, ['1.1.0']);
      expect(find.text('1.1.0 다운로드 중'), findsOneWidget);
      for (final phase in ['verifying', 'draining', 'restarting', 'offline', 'completed']) {
        hub.phase = phase;
        // It asks less often while the hub waits for its work to end.
        await tester.pump(Duration(seconds: phase == 'restarting' ? 10 : 2));
        await tester.pump();
        if (phase == 'draining') {
          expect(find.text('하던 일이 끝나면 1.1.0 버전으로 업데이트할게요'), findsOneWidget);
          expect(find.byType(LinearProgressIndicator), findsNothing);
        }
        expect(app.container.read(serverUpdateProvider).phase, phase == 'offline' ? 'reconnecting' : phase);
      }
      await tester.pumpAndSettle();
      expect(find.byType(ServerUpdateTile), findsNothing);
      expect(app.container.read(serverUpdateProvider).current, '1.1.0');
      expect(hub.posts, hasLength(1));
      await tester.pumpWidget(const SizedBox());
      app.dispose();
    }, variant: TargetPlatformVariant.only(platform));
  }
}
