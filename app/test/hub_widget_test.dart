import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/data/widget_feed.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/hub_widget.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

/// A weather widget as the hub's feed sends it: values filled in, a state on each control.
Json weather({String temperature = '21°', bool lamp = false, String lampState = 'idle', Json? style}) => {
  'id': 'widget-weather',
  'title': '오늘 날씨',
  'root': 'root',
  'style': style,
  'art': [],
  'open': null,
  'stale': false,
  'components': [
    {
      'id': 'root',
      'component': 'Canvas',
      'children': ['place', 'temp', 'wide', 'lamp', 'refresh'],
    },
    {
      'id': 'place',
      'component': 'Heading',
      'text': '서울',
      'box': [0, 0, 60, 25],
    },
    {
      'id': 'temp',
      'component': 'Text',
      'text': temperature,
      'size': 34,
      'box': [0, 25, 60, 45],
    },
    {
      'id': 'wide',
      'component': 'Text',
      'text': '넓은 화면에서만',
      'when': {'minWidth': 400},
      'box': [0, 70, 60, 30],
    },
    {
      'id': 'lamp',
      'component': 'Toggle',
      'label': '거실',
      'icon': 'light',
      'value': lamp,
      'enabled': true,
      'on': 'living-on',
      'off': 'living-off',
      'state': lampState,
      'box': [60, 0, 40, 70],
    },
    {
      'id': 'refresh',
      'component': 'Button',
      'label': '새로 고침',
      'action': 'refresh',
      'state': 'idle',
      'box': [60, 70, 40, 30],
    },
  ],
};

class WidgetHub extends ChatHub implements WidgetsApi {
  Json current = weather();
  int reads = 0;
  final taps = <(String, String)>[];
  @override
  Future<Json> widgets() async {
    reads++;
    return {
      'at': '2026-12-11T03:00:00Z',
      'refreshing': false,
      'widgets': [current],
    };
  }

  @override
  Future<String> widgetArt(String id, String key) async => '<svg xmlns="http://www.w3.org/2000/svg"/>';
  @override
  Future<void> widgetAction(String id, String action) async {
    taps.add((id, action));
    current = weather(lampState: 'pending');
  }
}

WidgetHub widgetChat() {
  final hub = WidgetHub()..fillChat(1);
  final message = hub.contract['pages']['chat']['messages'].first;
  message['text'] = '오늘 날씨';
  message['blocks'] = [
    {'type': 'heading', 'text': '위젯을 만들었어요'},
    {'type': 'widget', 'id': 'widget-weather', 'title': '오늘 날씨'},
  ];
  return hub;
}

Future<void> view(WidgetTester tester, Json widget, {Size size = const Size(340, 170), Brightness brightness = Brightness.light, WidgetPress? onPress}) async {
  tester.view.physicalSize = const Size(600, 400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(brightness),
      home: Scaffold(
        body: Center(
          child: HubWidgetView(widget: widget, size: size, now: DateTime(2026, 12, 11, 9), onPress: onPress),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Delivers a change event the way the hub's stream does.
Future<void> changed(WidgetTester tester, WidgetHub hub) async {
  await tester.runAsync(() async {
    hub.events.add(ScreenChange.spaces);
    await Future<void>.delayed(Duration.zero);
  });
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a Canvas places each child in its box and leaves out parts for other sizes', (tester) async {
    final pressed = <String>[];
    await view(tester, weather(), onPress: (node, action) => pressed.add(action));
    final card = tester.getRect(find.byType(HubWidgetView));
    expect(card.size, const Size(340, 170));
    final temp = tester.getRect(find.text('21°'));
    expect(temp.left, moreOrLessEquals(card.left, epsilon: 1));
    expect(temp.top, greaterThanOrEqualTo(card.top + 170 * .25 - 1));
    expect(temp.bottom, lessThanOrEqualTo(card.top + 170 * .70 + 1));
    final lamp = tester.getRect(find.text('거실'));
    expect(lamp.left, greaterThanOrEqualTo(card.left + 340 * .6 - 1));
    expect(find.text('넓은 화면에서만'), findsNothing);
    expect(find.text('꺼짐'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('widget-control-lamp')));
    await tester.tap(find.text('새로 고침'));
    expect(pressed, ['living-on', 'refresh']);

    await view(tester, weather(), size: const Size(420, 170));
    expect(find.text('넓은 화면에서만'), findsOneWidget);
  });

  testWidgets('a pending control says so and does not send again', (tester) async {
    final pressed = <String>[];
    await view(tester, weather(lamp: true, lampState: 'pending'), onPress: (node, action) => pressed.add(action));
    expect(find.text('바꾸는 중'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('widget-control-lamp')));
    expect(pressed, isEmpty);
  });

  testWidgets('the card follows the theme, and light text over a photo keeps white words', (tester) async {
    Color card() => tester
        .widgetList<ColoredBox>(find.descendant(of: find.byType(HubWidgetView), matching: find.byType(ColoredBox)))
        .first
        .color;
    Color? ink(String text) => tester.widget<Text>(find.text(text)).style?.color;

    await view(tester, weather());
    expect(card(), WidgetLook.day.card);
    expect(ink('21°'), WidgetLook.day.text);

    await view(tester, weather(), brightness: Brightness.dark);
    expect(card(), WidgetLook.night.card);
    expect(ink('21°'), WidgetLook.night.text);

    await view(tester, weather(style: {'background': 0, 'text': 'light'}));
    expect(card().a, 0);
    expect(ink('21°'), Colors.white);
    expect(tester.widget<Text>(find.text('21°')).style?.shadows, isNotEmpty);
  });

  test('pictures get the theme colors and are drawn by the Rust renderer', () async {
    const svg =
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><rect width="10" height="10" fill="{{surface}}" stroke="{{accent}}"/>'
        '<text x="1" y="8" fill="{{text}}">가</text></svg>';
    expect(fillArtColors(svg, false), contains('fill="#FCFAF7"'));
    expect(fillArtColors(svg, true), allOf(contains('fill="#151515"'), contains('fill="#F0EFEC"'), isNot(contains('{{'))));
    final png = await drawWidgetArt(fillArtColors(svg, true), 40, 20, 2);
    expect(png.sublist(0, 8), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    // Width and height of the PNG header: 80x40 pixels.
    expect(ByteData.sublistView(png, 16, 24).getUint32(0), 80);
    expect(ByteData.sublistView(png, 16, 24).getUint32(4), 40);
    await expectLater(drawWidgetArt('<svg', 10, 10, 1), throwsA(anything));
  });

  testWidgets('a widget block in chat redraws on a change, sends taps and starts a reply to change it', (tester) async {
    final hub = widgetChat();
    final app = await pumpApp(tester, const Size(410, 900), hub: hub);
    expect(find.byType(HubWidgetBlock), findsOneWidget);
    expect(find.text('21°'), findsOneWidget);
    expect(find.text('서울'), findsOneWidget);

    hub.current = weather(temperature: '24°');
    await changed(tester, hub);
    expect(find.text('24°'), findsOneWidget);
    expect(find.text('21°'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('widget-control-lamp')));
    await tester.pump();
    expect(hub.taps, [('widget-weather', 'living-on')]);
    expect(find.text('바꾸는 중'), findsOneWidget);
    // The hub reports the finished command with the new value.
    hub.current = weather(lamp: true);
    await changed(tester, hub);
    expect(find.text('켜짐'), findsOneWidget);

    expect(app.chat.quote, isNull);
    await tester.tap(find.byKey(const ValueKey('widget-edit')));
    await tester.pumpAndSettle();
    expect(app.chat.quote?.id, 'm1');
    expect(find.descendant(of: find.byType(Row), matching: find.text('오늘 날씨')), findsWidgets);
    expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>(), isNotNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a deleted widget says so and keeps its title', (tester) async {
    final hub = widgetChat();
    hub.current = {...weather(), 'id': 'other'};
    await pumpApp(tester, const Size(410, 900), hub: hub);
    expect(find.text('오늘 날씨'), findsWidgets);
    expect(find.text('삭제된 위젯이에요'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
