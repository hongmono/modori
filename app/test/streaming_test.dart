import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/dots.dart';
import 'package:modori/features/chat/presentation/bubble_flight.dart';
import 'package:modori/features/chat/presentation/rich_message.dart';

import 'conversations_test.dart' show MotionHub, messageTile;
import 'support/fake_hub.dart';

class StreamHub extends MotionHub implements WritingEvents {
  final drafts = StreamController<Map<String, dynamic>>.broadcast(sync: true);
  @override
  Stream<Map<String, dynamic>> get writing => drafts.stream;
  void write(String? text, {String room = 'chat', String? message}) => drafts.add({'room': room, 'text': text, 'message': message});
}

void main() {
  const phone = Size(390, 844);
  final dots = find.byType(Dots);
  final draft = find.byWidgetPredicate((w) => w is MarkdownText && w.streaming);
  String drafted(WidgetTester t) => t.widget<MarkdownText>(draft).text;

  Future<(StreamHub, AppState)> open(WidgetTester t, {int messages = 3}) async {
    final hub = StreamHub()..fillChat(messages);
    final app = await pumpApp(t, phone, hub: hub);
    addTearDown(app.dispose);
    return (hub, app);
  }

  /// Where the last message is on each of the next frames.
  Future<List<double>> frames(WidgetTester t, int count) async => [
    for (var i = 0; i < count; i++) await t.pump(const Duration(milliseconds: 16)).then((_) => t.getTopLeft(messageTile('m3')).dy),
  ];
  double jump(List<double> at) => [for (var i = 1; i < at.length; i++) (at[i] - at[i - 1]).abs()].reduce((a, b) => a > b ? a : b);

  // What the first frame starts, the second one ends.
  Future<void> settle(WidgetTester t) async {
    await t.pump();
    await t.pump(const Duration(seconds: 1));
  }

  testWidgets('a reply grows in its place and the message takes over without a movement', (t) async {
    final (hub, _) = await open(t);
    hub.write('');
    await settle(t);
    expect(dots, findsOneWidget);
    hub.write('오늘은 **치과');
    await settle(t);
    expect(dots, findsNothing);
    hub.write('오늘은 **치과**가 있어요.');
    await settle(t);
    expect(drafted(t), '오늘은 **치과**가 있어요.');
    (Offset, double) place(Finder f) => (t.getTopLeft(f), t.getSize(f).height);
    final at = place(draft);

    hub.append('오늘은 **치과**가 있어요.');
    hub.write(null, message: 'm4');
    await t.pump();
    // Until the message is read, what is there stays.
    expect(draft, findsOneWidget);
    hub.events.add(ScreenChange.chat);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump();
    expect(draft, findsNothing);
    final text = find.descendant(of: messageTile('m4'), matching: find.byType(MarkdownText));
    expect(place(text), at);
    await settle(t);
    expect(place(text), at);
  });

  testWidgets('the dots are in the capsule and the first words come out of it without a jump', (t) async {
    final (hub, _) = await open(t);
    final rest = t.getTopLeft(messageTile('m3')).dy;
    hub.write('');
    expect(jump([rest, ...await frames(t, 30)]), lessThan(8));
    final pill = find.byKey(const ValueKey('progress-pill'));
    expect(find.descendant(of: pill, matching: dots), findsOneWidget);
    expect(draft, findsNothing);
    final from = t.getRect(pill);

    final before = t.getTopLeft(messageTile('m3')).dy;
    hub.write('오늘은');
    await t.pump();
    final layer = t.widget<FlightLayer>(find.byType(FlightLayer));
    expect(layer.flight.from.shift(t.getTopLeft(find.byKey(layer.surface))), from);
    expect(jump([before, ...await frames(t, 30)]), lessThan(8));
    expect(find.byType(FlightLayer), findsNothing);
    expect(dots, findsNothing);
  });

  testWidgets('a short reply that is whole at once still finishes its entrance', (t) async {
    final (hub, _) = await open(t);
    hub.write('');
    await settle(t);
    final before = t.getTopLeft(messageTile('m3')).dy;
    hub.write('네.');
    final at = [before, ...await frames(t, 4)];
    hub.append('네.');
    hub.write(null, message: 'm4');
    hub.events.add(ScreenChange.chat);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    at.addAll(await frames(t, 40));
    expect(messageTile('m4'), findsOneWidget);
    expect(draft, findsNothing);
    expect(jump(at), lessThan(8));
  });

  testWidgets('while the foreman works its capsule stays and the reply moves in', (t) async {
    final (hub, app) = await open(t);
    hub.chat.addAll({'typing': true, 'status': '자료 찾는 중'});
    await app.chat.syncChat();
    await settle(t);
    hub.write('');
    await settle(t);
    expect(dots, findsOneWidget);
    expect(find.text('자료 찾는 중'), findsOneWidget);
    final before = t.getTopLeft(messageTile('m3')).dy;
    hub.write('찾고 있어요.');
    expect(jump([before, ...await frames(t, 30)]), lessThan(12));
    expect(dots, findsNothing);
    expect(find.text('자료 찾는 중'), findsOneWidget);
    expect(draft, findsOneWidget);
  });

  testWidgets('a reply that does not come leaves nothing', (t) async {
    final (hub, app) = await open(t);
    hub.write('');
    await settle(t);
    hub.write(null);
    await settle(t);
    expect(dots, findsNothing);
    // Its message is never read.
    hub.write('하나');
    // Straight to the controller, so that its timer runs on the clock of the test.
    app.chat.writing({'room': 'chat', 'text': null, 'message': 'gone'});
    await settle(t);
    expect(draft, findsOneWidget);
    await t.pump(const Duration(seconds: 8));
    await settle(t);
    expect(draft, findsNothing);
    // The connection was lost and is back.
    hub.write('둘');
    await settle(t);
    hub.drafts.add({});
    await settle(t);
    expect(draft, findsNothing);
  });

  testWidgets('another room and older messages stay as they are', (t) async {
    final (hub, _) = await open(t, messages: 40);
    hub.write('다른 곳', room: 'elsewhere');
    await settle(t);
    expect(draft, findsNothing);
    await t.drag(find.byKey(const PageStorageKey('chat')), const Offset(0, 900));
    await settle(t);
    final line = find.byType(MarkdownText).at(3);
    final read = (t.widget<MarkdownText>(line).text, t.getRect(line));
    hub.write('새 답');
    await settle(t);
    expect(draft, findsNothing);
    expect((t.widget<MarkdownText>(line).text, t.getRect(line)), read);
    hub.write(null);
    await settle(t);
  });

  testWidgets('a card is not shown as code while it is written', (t) async {
    final (hub, _) = await open(t);
    hub.write('이렇게 보내요.\n\n```a2ui\n{"createSurface"');
    await settle(t);
    expect(drafted(t), '이렇게 보내요.');
    hub.write(null);
    await settle(t);
  });
}
