import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/navigation/presentation/channel_links.dart';
import 'package:modori/features/navigation/presentation/channels_screen.dart';
import 'package:modori/features/settings/presentation/settings.dart';
import 'package:modori/features/spaces/domain/spaces.dart';

import 'channel_look_test.dart' show LookHub;
import 'support/fake_hub.dart';

/// Keeps order, switches and deletions the way the hub does.
class ChannelsHub extends LookHub implements OwnerManagement, SpaceApi {
  ChannelsHub({this.deletes = true});

  /// An earlier hub knows neither deletion nor one order for every channel.
  final bool deletes;
  List<String> order = ['tasks', 'alerts', 'recipe', 'english', 'trip', 'pair', 'watchers', 'usage', 'library', 'spaces'];
  final off = <String>{}, deleted = <String>{};
  final changes = <(String, Object)>[];
  bool refuse = false;

  static const surfaces = <String, List<(String, String, String)>>{
    'tasks': [('tasks', 'tasks', '작업')],
    'alerts': [('alerts', 'alerts', '알림')],
    'recipe': [('forum', 'recipe', '레시피')],
    'english': [('chat', 'english', '영어-공부')],
    'trip': [('space', 'trip', '여행')],
    'pair': [('chat', 'sky', '하늘'), ('chat', 'sea', '바다')],
    'watchers': [('watchers', 'watchers', '감시')],
    'usage': [],
    'library': [],
    'spaces': [],
  };

  @override
  Future<Assistant> assistant() async => Assistant.fromHub(
    'https://example.test',
    {'assistantId': 'a', 'name': '모도리', 'address': '사용자님', 'tone': ''},
    [
      for (final id in order)
        {
          'id': id,
          'name': '$id 이름',
          'enabled': !off.contains(id) && !deleted.contains(id),
          if (deleted.contains(id)) 'deleted': true,
          'features': [if (id == 'tasks') 'tasks'],
          'surfaces': [
            for (final (kind, id, title) in surfaces[id]!) {'kind': kind, 'id': id, 'title': kind == 'tasks' && !deletes ? '작업 보드' : title},
          ],
        },
    ],
    deletes: deletes,
  );

  void _check() {
    if (refuse) throw const HubUnreachable('offline');
  }

  @override
  Future<void> setExtension(String id, bool enabled) async {
    _check();
    changes.add((id, enabled));
    enabled ? off.remove(id) : off.add(id);
  }

  @override
  Future<void> deleteExtension(String id, bool deleted) async {
    _check();
    changes.add((id, deleted ? 'delete' : 'restore'));
    deleted ? this.deleted.add(id) : this.deleted.remove(id);
  }

  @override
  Future<void> orderExtensions(List<String> ids) async {
    _check();
    changes.add(('order', ids));
    final next = ids.iterator;
    order = [for (final id in order) ids.contains(id) ? (next..moveNext()).current : id];
  }

  @override
  Future<List<Space>> spaces() async => [await space('trip')];

  /// Hidden and scheduled on an earlier version of the app.
  @override
  Future<Space> space(String id) async => Space.fromJson({
    'id': 'trip',
    'title': '여행',
    'revision': 4,
    'contentVersion': 0,
    'attached': false,
    'visible': false,
    'placement': 'hidden',
    'schedule': {
      'days': [1],
      'from': '09:00',
      'to': '10:00',
    },
    'screen': {'schemaVersion': 1, 'widgets': <Json>[]},
  });
  @override
  Future<Space> updateSpace(String id, String command, Json data) => space(id);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const phone = Size(410, 920), desktop = Size(1280, 800);
  final both = TargetPlatformVariant(const {TargetPlatform.android, TargetPlatform.macOS});
  const rows = ['channel-tasks', 'channel-alerts', 'channel-recipe', 'channel-english', 'space-trip', 'channel-sky', 'channel-sea'];
  Finder row(String key) => find.byKey(ValueKey(key));

  Future<AppState> open(WidgetTester t, ChannelsHub hub) async {
    final s = await pumpApp(t, isMac ? desktop : phone, hub: hub);
    await s.refreshChannels();
    await s.boards.syncSpaces();
    await t.pumpAndSettle();
    return s;
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> drawer(WidgetTester t) async {
    if (!isMac && find.byKey(const ValueKey('sidebar')).evaluate().isEmpty) await tap(t, find.byTooltip('메뉴').first);
  }

  Future<void> menu(WidgetTester t, Finder f) async {
    isMac ? await t.tap(f, buttons: kSecondaryButton) : await t.longPress(f);
    await t.pumpAndSettle();
  }

  Future<void> list(WidgetTester t) async {
    await drawer(t);
    await tap(t, find.byTooltip('채널 관리'));
  }

  testWidgets('tasks and alerts are channels like any other, and an old placement hides nothing', (t) async {
    final s = await open(t, ChannelsHub());
    await drawer(t);
    final tops = [for (final key in rows) t.getTopLeft(row(key)).dy];
    expect(tops, [...tops]..sort());
    expect(tops.first, greaterThan(t.getTopLeft(find.text('채널')).dy));
    expect(channelLinks(s).map((l) => l.id), ['tasks', 'alerts', 'recipe', 'english', 'trip', 'sky', 'sea']);
  }, variant: both);

  testWidgets('every channel has the same four actions', (t) async {
    await open(t, ChannelsHub());
    await drawer(t);
    for (final key in rows) {
      await menu(t, row(key));
      for (final action in ['꾸미기', '순서 바꾸기', '끄기', '삭제']) {
        expect(find.text(action), findsOneWidget, reason: '$key $action');
      }
      for (final gone in ['배치 및 예약', '맨 위에 고정', '숨김', '이름 변경']) {
        expect(find.text(gone), findsNothing);
      }
      final danger = t.element(find.text('삭제')).palette.danger;
      expect(t.widget<Icon>(find.byIcon(Symbols.delete)).color ?? IconTheme.of(t.element(find.byIcon(Symbols.delete))).color, danger);
      isMac ? await t.sendKeyEvent(LogicalKeyboardKey.escape) : Navigator.pop(t.element(find.text('삭제')));
      await t.pumpAndSettle();
    }
  }, variant: both);

  testWidgets('deleting asks first, leaves the open channel, and the list brings it back', (t) async {
    final hub = ChannelsHub();
    final s = await open(t, hub);
    s.chat.openRoom('english');
    await t.pumpAndSettle();
    await drawer(t);
    await menu(t, row('channel-english'));
    await tap(t, find.text('삭제'));
    expect(find.text('‘영어-공부’ 채널을 삭제할까요?'), findsOneWidget);
    expect(find.textContaining('대화는 남아 있어요.'), findsOneWidget);
    await tap(t, find.text('취소'));
    expect(hub.changes, isEmpty);
    expect(s.chat.roomId, 'english');
    await menu(t, row('channel-english'));
    await tap(t, find.text('삭제'));
    await tap(t, find.widgetWithText(FilledButton, '삭제'));
    expect(hub.changes, [('english', 'delete')]);
    expect(s.chat.roomId, 'chat');
    expect(s.chat.rooms.any((r) => r.id == 'english'), isTrue);
    expect(row('channel-english'), findsNothing);

    await list(t);
    final screen = find.byType(ChannelsScreen);
    expect(find.descendant(of: screen, matching: find.text('영어-공부')), findsNothing);
    await tap(t, find.text('삭제한 채널'));
    expect(find.text('되돌리면 채널 목록에 다시 나와요.'), findsOneWidget);
    await tap(t, find.text('되돌리기'));
    expect(hub.changes.last, ('english', 'restore'));
    expect(find.text('삭제한 채널이 없어요.'), findsOneWidget);
    isMac ? await tap(t, find.text('완료').last) : await tap(t, find.byTooltip('뒤로'));
    expect(find.descendant(of: screen, matching: find.text('영어-공부')), findsOneWidget);
    expect(find.text('삭제한 채널'), findsNothing, reason: 'nothing is deleted');
  }, variant: both);

  testWidgets('the dialog says what happens to running tasks and to channels that go together', (t) async {
    await open(t, ChannelsHub());
    await drawer(t);
    for (final (key, text) in [('channel-tasks', '진행 중인 작업은 멈추지 않아요.'), ('channel-sky', '채널 2개가 함께 목록에서 사라져요.')]) {
      await menu(t, row(key));
      await tap(t, find.text('삭제'));
      expect(find.textContaining(text), findsOneWidget);
      await tap(t, find.text('취소'));
    }
  }, variant: both);

  testWidgets('an earlier hub offers no deletion and keeps its two rows on top', (t) async {
    final hub = ChannelsHub(deletes: false)..order = ['recipe', 'english', 'alerts', 'trip', 'pair', 'tasks', 'watchers', 'usage', 'library', 'spaces'];
    final s = await open(t, hub);
    expect(channelLinks(s).map((l) => l.id), ['tasks', 'alerts', 'recipe', 'english', 'trip', 'sky', 'sea']);
    await drawer(t);
    for (final key in rows) {
      await menu(t, row(key));
      expect(find.text('끄기'), findsOneWidget);
      expect(find.text('삭제'), findsNothing);
      isMac ? await t.sendKeyEvent(LogicalKeyboardKey.escape) : Navigator.pop(t.element(find.text('끄기')));
      await t.pumpAndSettle();
    }
    expect(find.text('작업'), findsOneWidget, reason: 'the longer name of an earlier hub is not shown');
    await list(t);
    expect(find.text('삭제한 채널'), findsNothing);
  }, variant: both);

  testWidgets('the list turns channels off and on, and says when that failed', (t) async {
    final hub = ChannelsHub()..off.add('recipe');
    final s = await open(t, hub);
    await list(t);
    Finder toggle(String id) => find.descendant(of: row('entry-$id'), matching: find.byType(Switch));
    expect(find.text('감시'), findsNothing);
    expect(find.text('모도리 ↔ 하늘, 모도리 ↔ 바다'), findsOneWidget);
    expect(find.text('AI 사용량'), findsNothing);
    expect(t.widget<Switch>(toggle('recipe')).value, isFalse);
    await tap(t, toggle('recipe'));
    expect(channelLinks(s).map((l) => l.id), contains('recipe'));
    await tap(t, toggle('alerts'));
    expect(s.assistant.value.alerts, isFalse);
    hub.refuse = true;
    await tap(t, toggle('tasks'));
    expect(s.assistant.value.tasks, isTrue);
    expect(t.widget<Switch>(toggle('tasks')).value, isTrue);
    expect(find.text('변경 내용을 확인하지 못했어요. 다시 시도해 주세요.'), findsOneWidget);
    expect(hub.changes, [('recipe', true), ('alerts', false)]);
  }, variant: both);

  testWidgets('the list moves tasks below another channel', (t) async {
    final hub = ChannelsHub();
    final s = await open(t, hub);
    await list(t);
    final from = t.getCenter(find.descendant(of: row('entry-tasks'), matching: find.byIcon(Symbols.drag_indicator)));
    final to = t.getCenter(row('entry-recipe')) + const Offset(0, 6);
    final gesture = await t.startGesture(from, kind: isMac ? PointerDeviceKind.mouse : PointerDeviceKind.touch);
    for (var i = 1; i <= 8; i++) {
      await gesture.moveTo(Offset(from.dx, from.dy + (to.dy - from.dy) * i / 8));
      await t.pump(const Duration(milliseconds: 32));
    }
    await t.pump(const Duration(milliseconds: 300));
    await gesture.up();
    await t.pumpAndSettle();
    expect(channelLinks(s).map((l) => l.id).take(4), ['alerts', 'recipe', 'tasks', 'english']);
    expect(t.takeException(), isNull);
  }, variant: both);

  testWidgets('arranging puts a handle on every sidebar row until it is done', (t) async {
    final s = await open(t, ChannelsHub());
    await drawer(t);
    final handles = find.descendant(of: find.byKey(const ValueKey('sidebar')), matching: find.byIcon(Symbols.drag_indicator));
    expect(handles, findsNothing);
    await menu(t, row('channel-alerts'));
    await tap(t, find.text('순서 바꾸기'));
    expect(handles, findsNWidgets(rows.length));
    await t.tap(row('channel-english'), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(s.chat.roomId, 'chat', reason: 'a tap while arranging opens nothing');
    await tap(t, find.descendant(of: find.byKey(const ValueKey('sidebar')), matching: find.text('완료')));
    expect(handles, findsNothing);
    expect(find.byTooltip('채널 관리'), findsOneWidget);
  }, variant: both);

  testWidgets('a new channel is requested from the list', (t) async {
    final hub = ChannelsHub();
    final s = await open(t, hub);
    await list(t);
    await tap(t, isMac ? find.text('만들기') : find.byTooltip('채널 만들기'));
    await t.enterText(find.byType(TextField).last, '다음 여행');
    await t.pump();
    await tap(t, find.text('모도리에게 보내기'));
    expect(hub.actions.last, {'room': 'chat', 'command': 'send', 'text': '채널 만들어줘. 다음 여행'});
    expect(s.chat.roomId, 'chat');
    expect(find.byType(ChannelsScreen), findsNothing);
  }, variant: both);

  testWidgets('settings keep the switches that belong to no channel, and no second way to the list', (t) async {
    final hub = ChannelsHub();
    final s = await open(t, hub);
    showSettings(t.element(find.byType(Scaffold).first)).ignore();
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('settings-search')), '채널');
    await t.pumpAndSettle();
    expect(find.text('채널 관리'), findsNothing);
    await t.enterText(find.byKey(const ValueKey('settings-search')), '켜기');
    await t.pumpAndSettle();
    expect(find.text('자동으로 하는 일과 기억'), findsOneWidget);
    expect(find.byType(Switch), findsNWidgets(2));
    await tap(t, find.byType(Switch).first);
    expect(hub.changes, [('usage', false)]);
    expect(s.assistant.value.supports('usage'), isFalse);
    expect(t.widget<Switch>(find.byType(Switch).first).value, isFalse);
  }, variant: both);

  testWidgets('a tapped notification does not open a channel that is off or deleted', (t) async {
    const channel = MethodChannel('modori/alerts');
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => call.method == 'configure' ? true : null);
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      channel.setMethodCallHandler(null);
    });
    final hub = ChannelsHub()
      ..off.add('recipe')
      ..deleted.add('english');
    final s = await open(t, hub);
    await t.runAsync(s.initNotifications);
    for (final (room, opened) in [('sky', 'sky'), ('english', 'chat'), ('sky', 'sky'), ('pasta', 'chat')]) {
      await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(MethodCall('openRoom', room)), (_) {});
      await t.pumpAndSettle();
      expect(s.chat.roomId, opened, reason: room);
    }
  });

  testWidgets('nothing tints the top of a page that scrolls', (t) async {
    final bar = buildTheme(Brightness.light).appBarTheme;
    expect((bar.surfaceTintColor, bar.scrolledUnderElevation), (Colors.transparent, 0));
    await open(t, ChannelsHub());
    await list(t);
    final screen = find.byType(ChannelsScreen);
    expect(find.descendant(of: screen, matching: find.byType(AppBar)), findsNothing);
    expect(t.widget<Scaffold>(find.descendant(of: screen, matching: find.byType(Scaffold))).backgroundColor, t.element(screen).palette.sidebar);
  });
}
