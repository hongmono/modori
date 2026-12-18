import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/settings/presentation/home_widgets.dart';

void main() {
  testWidgets('lists widgets, places the chosen one, changes its background and explains an empty or offline list', (tester) async {
    tester.view.physicalSize = const Size(412, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final calls = <MethodCall>[];
    var chats = 0;
    Map<String, Object?> reply = {
      'online': true,
      'canPin': true,
      'widgets': [
        {'id': 'a', 'title': '오늘 일정', 'about': '', 'background': 100},
        {'id': 'b', 'title': '집 조명', 'about': '거실, 주방', 'background': 80},
      ],
    };
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(homeWidgets, (call) async {
      calls.add(call);
      return call.method == 'list' ? reply : false;
    });
    Future<void> open({double scale = 1}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          builder: (context, child) => MediaQuery.withClampedTextScaling(minScaleFactor: scale, maxScaleFactor: scale, child: child!),
          home: HomeWidgetsScreen(key: UniqueKey(), onChat: () => chats++),
        ),
      );
      await tester.pumpAndSettle();
    }

    Finder card(String id, String text) => find.descendant(of: find.byKey(ValueKey(id)), matching: find.text(text));
    await open();
    expect(card('a', '내용이 바뀌면 바로 갱신돼요'), findsOneWidget);
    expect(card('b', '거실, 주방'), findsOneWidget);
    await tester.tap(card('b', '홈 화면에 추가'));
    await tester.pumpAndSettle();
    expect((calls.last.method, calls.last.arguments), ('pin', 'b'));
    expect(find.textContaining('길게 눌러'), findsOneWidget);

    final before = calls.length;
    await tester.tap(card('b', '반투명'));
    await tester.pumpAndSettle();
    expect(calls.length, before, reason: 'the current choice sends nothing');
    await tester.tap(card('b', '투명'));
    await tester.pumpAndSettle();
    expect(calls[before].arguments, {'id': 'b', 'background': 'clear'});

    calls.clear();
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpAndSettle();
    expect(calls.single.method, 'list', reason: 'previews follow the theme');

    await open(scale: 2);
    expect(tester.takeException(), isNull);

    reply = {'online': true, 'canPin': true, 'widgets': []};
    await open();
    await tester.tap(find.text('채팅으로 가기'));
    expect(chats, 1);
    reply = {'online': false, 'canPin': true, 'widgets': []};
    await open();
    expect(find.textContaining('허브에 연결하지 못했어요'), findsOneWidget);
    expect(find.text('채팅으로 가기'), findsNothing);
  });
}
