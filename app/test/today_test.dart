import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide within;
import 'package:modori/core/assistant.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/chat/domain/commands.dart';
import 'package:modori/features/settings/domain/settings.dart';
import 'package:modori/features/navigation/presentation/shell.dart';
import 'package:modori/features/settings/presentation/hub_status.dart';
import 'package:modori/features/settings/presentation/quota_panel.dart';
import 'package:modori/features/settings/presentation/server_update.dart';

import 'handoffs_test.dart' show HandoffHub, badge, button, panel, sheet, within;
import 'support/fake_hub.dart';

DateTime at(int minutes) => fixedNow.add(Duration(minutes: minutes));

class _DayHub extends HandoffHub implements TodayApi, MachineApi, QuotaApi, CommandApi, ServerUpdates {
  Today day = Today(
    events: [
      TodayEvent(title: '지금 회의', at: at(-20), place: '3층'),
      TodayEvent(title: '저녁 약속', at: at(6 * 60)),
      TodayEvent(title: '내일 병원', at: at(26 * 60)),
      TodayEvent(title: '넷째 일정', at: at(50 * 60)),
    ],
    notices: [for (var i = 1; i <= 6; i++) MissedNotice(title: '알림 $i', source: '메일', at: at(-i * 60), text: i == 1 ? '답장이 필요해요' : null)],
  );
  HubMachine? computer = HubMachine(
    name: 'mini.local',
    os: 'macOS 27',
    chip: 'Apple M6',
    cores: 12,
    cpu: 42,
    memory: (used: 31 << 30, total: 32 << 30),
    disk: (used: 250000000000, total: 500000000000),
    startedAt: fixedNow.subtract(const Duration(days: 3, hours: 4)),
  );
  bool away = false;
  int reads = 0;

  @override
  Future<Today> today() async => away ? throw const HubUnreachable('offline') : day;
  @override
  Future<HubMachine?> machine() async {
    reads++;
    return away ? throw const HubUnreachable('offline') : computer;
  }

  @override
  Future<Usage> usage() async => Usage.fromJson({
    'stale': false,
    'five': {'pct': 0},
    'week': {'pct': 0},
    'providers': [
      {'id': 'claude', 'at': fixedNow.toIso8601String(), 'five': {'remaining': null}, 'week': {'remaining': 62}},
    ],
  });
  @override
  Future<List<ChatCommand>> commands() async => const [];
  @override
  Future<EngineStatus> engine() async => const EngineStatus(provider: 'claude', model: 'claude-opus-5-6');
  @override
  Future<Map<String, dynamic>?> serverUpdate({String? version}) async => {'managed': true, 'version': '0.2.22', 'latest': '0.2.23', 'phase': 'idle'};
}

/// The hub's version is read again every hour for as long as the app runs.
Future<void> close(WidgetTester t, AppState app) async {
  await t.pumpWidget(const SizedBox());
  app.container.invalidate(serverUpdateProvider);
  await t.pump();
}

const _sizes = [
  (TargetPlatform.android, Size(390, 844)),
  (TargetPlatform.iOS, Size(390, 844)),
  (TargetPlatform.android, Size(880, 920)),
  (TargetPlatform.android, Size(920, 410)),
  (TargetPlatform.macOS, Size(1280, 800)),
  (TargetPlatform.macOS, Size(700, 600)),
];

void main() {
  final events = find.byKey(const ValueKey('today-events'));
  final notices = find.byKey(const ValueKey('today-notices'));

  for (final (platform, size) in _sizes) {
    final only = TargetPlatformVariant.only(platform);

    // A phone on its side has no way to the work, as before.
    testWidgets('the panel tells what is ahead and what was missed at $size', (t) async {
      final hub = _DayHub()
        ..fillChat(4)
        ..status('메일 읽는 중');
      final app = await pumpApp(t, size, hub: hub);
      if (events.evaluate().isEmpty) {
        await t.tap(badge.evaluate().isEmpty ? button : badge);
        await t.pumpAndSettle();
      }
      final face = find.byKey(const ValueKey('profile-panel'));
      final where = [sheet, panel, face].firstWhere((f) => f.evaluate().isNotEmpty);
      expect(within(where, '메일 읽는 중'), findsOneWidget);
      Future<void> show(Finder f) => t.scrollUntilVisible(f, 60, scrollable: find.descendant(of: where, matching: find.byType(Scrollable)).last);
      await show(find.text('내일 병원'));
      expect(within(where, '지금 · 3층'), findsOneWidget);
      expect(within(where, '오늘 오후 6:00'), findsOneWidget);
      expect(within(where, '내일 오후 2:00'), findsOneWidget);
      expect(find.text('넷째 일정'), findsNothing);
      await show(find.text('알림 5'));
      expect(within(where, '답장이 필요해요'), findsOneWidget);
      expect(find.text('알림 6'), findsNothing);

      // The last answer stays while the hub is away. An empty one takes both parts away.
      hub.away = true;
      await t.pump(const Duration(minutes: 1));
      await t.pumpAndSettle();
      expect(notices, findsOneWidget);
      hub
        ..away = false
        ..day = const Today();
      await t.pump(const Duration(minutes: 1));
      await t.pumpAndSettle();
      expect(events, findsNothing);
      expect(notices, findsNothing);
      expect(app.chat.roomId, 'chat');
      expect(t.takeException(), isNull);
    }, variant: only, skip: size.height < 480);

    testWidgets('the sidebar opens the hub status and the usage at $size', (t) async {
      final hub = _DayHub()..fillChat(4);
      final app = await pumpApp(t, size, hub: hub);
      app.assistant.value = Assistant.fromHub('https://hub.test', {'assistantId': 'luna', 'name': '루나', 'address': '', 'tone': ''}, [
        <String, dynamic>{'id': 'usage', 'name': 'AI 사용량', 'enabled': true, 'surfaces': <Object>[]},
      ], buttons: const [{'id': 'hub'}, {'id': 'usage'}]);
      await t.pumpAndSettle();
      Future<void> open(String id) async {
        final target = find.byKey(ValueKey('sidebar-$id'));
        if (target.hitTestable().evaluate().isEmpty) {
          await t.tap(find.byTooltip('메뉴').hitTestable());
          await t.pumpAndSettle();
        }
        await t.tap(target);
        await t.pumpAndSettle();
      }

      await open('hub');
      expect(find.text('Opus 5.6'), findsWidgets);
      expect(find.text('새 버전 0.2.23 사용 가능'), findsWidgets);
      for (final text in ['mini', '42%', '31 / 32GB', '250 / 500GB', '알 수 없음', '3일 4시간']) {
        expect(find.text(text, skipOffstage: false), findsOneWidget, reason: text);
      }
      final before = hub.reads;
      hub.away = true;
      await t.pump(const Duration(seconds: 5));
      await t.pump();
      expect(hub.reads, before + 1);
      expect(find.textContaining('마지막으로 읽은 값', skipOffstage: false), findsOneWidget);
      hub.away = false;
      await t.tap(find.byKey(const ValueKey('status-close')));
      await t.pumpAndSettle();
      final closed = hub.reads;
      await t.pump(const Duration(seconds: 11));
      expect(hub.reads, closed, reason: 'nothing is read once it is closed');

      await open('usage');
      expect(find.byType(QuotaPanel), findsOneWidget);
      expect(find.text('62%'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('status-close')));
      await t.pumpAndSettle();
      expect(find.byType(QuotaPanel), findsNothing);
      expect(t.takeException(), isNull);
      await close(t, app);
    }, variant: only);
  }

  testWidgets('a hub that knows neither shows no empty places', (t) async {
    final hub = _DayHub()
      ..fillChat(4)
      ..day = const Today()
      ..computer = null;
    final app = await pumpApp(t, const Size(1280, 800), hub: hub);
    expect(events, findsNothing);
    showHubStatus(t.element(find.byType(AppShell)));
    await t.pumpAndSettle();
    expect(find.textContaining('허브를 업데이트하면'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('status-close')));
    await t.pumpAndSettle();
    await close(t, app);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
