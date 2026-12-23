import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/core/network/attachments.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/rich_message.dart';
import 'package:modori/features/chat/presentation/speech.dart';
import 'package:modori/features/chat/presentation/spoken.dart';

import 'conversations_test.dart' show ChatHub, messageTile;
import 'support/attachments.dart';
import 'support/fake_hub.dart';

List<String> spoken(String text, {List<Json> blocks = const []}) => spokenSentences(
  ChatMessage.fromJson({...(ChatHub()..fillChat(1)).contract['pages']['chat']['messages'][0] as Json, 'text': text, 'blocks': blocks}),
);

class _Sound implements Playback {
  final played = <String>[];
  Completer<void> _done = Completer();
  bool broken = false;
  void end() => _done.complete();
  @override
  Future<void> play(File file) {
    if (broken) throw StateError('playback');
    played.add(file.readAsStringSync());
    return (_done = Completer()).future;
  }

  @override
  Future<void> stop() async {
    if (!_done.isCompleted) _done.complete();
  }
}

class _TalkingHub extends ChatHub implements OwnerManagement {
  @override
  Future<Assistant> assistant() async =>
      Assistant.fromHub('https://hub.test', {'assistantId': 'luna', 'name': '루나', 'address': '', 'tone': ''}, const [], speech: true);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('what is read', () {
    test('sentences without marks, code, tables and addresses', () {
      expect(
        spoken('''
# 오늘 **정리**

회의는 *두 번*이에요. `main`에 합쳤어요!
자세한 건 [여기](https://example.test/a)를 보세요: https://example.test/b/c

- [x] 우유 사기
- 메일 & 전화

```dart
print('읽지 않음');
```

| 이름 | 값 |
|---|---|
| 표 | 1 |

> 인용한 말
'''),
        ['오늘 정리', '회의는 두 번이에요.', 'main에 합쳤어요!', '자세한 건 여기를 보세요:', '우유 사기', '메일 & 전화', '인용한 말'],
      );
    });

    test('nothing in a message of code, an address, a table or signs', () {
      for (final text in [
        '```\na = 1\n```',
        'https://example.test/a',
        '| a | b |\n|---|---|\n| 1 | 2 |',
        '👍 …',
        '',
        '```html\n<p>카드</p>\n```',
      ]) {
        expect(spoken(text), isEmpty, reason: text);
      }
    });

    test('native blocks give their words but not their tables', () {
      expect(
        spoken(
          '대신 보이는 글',
          blocks: [
            {'type': 'heading', 'text': '날씨'},
            {'type': 'text', 'text': '**맑아요.** 바람도 없어요.'},
            {
              'type': 'table',
              'columns': ['a'],
              'rows': [],
            },
            {'type': 'key_value', 'key': '기온', 'value': 21},
          ],
        ),
        ['날씨', '맑아요.', '바람도 없어요.', '기온, 21'],
      );
    });

    test('a long sentence comes in parts with every word', () {
      final long = List.filled(60, '긴 문장이고').join(' ');
      final parts = spoken(long);
      expect(parts.length, greaterThan(2));
      expect(parts.every((p) => p.length <= 120), isTrue);
      expect(parts.join(' '), long);
    });
  });

  group('reading', () {
    late List<_Sound> sounds;
    late Speech speech;
    late int status;
    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      sounds = [];
      status = 200;
      speech = Speech(player: () => (sounds..add(_Sound())).last);
    });
    Future<T> served<T>(Future<T> Function() run) => withAttachments(
      run,
      () => MockClient((request) async => http.Response.bytes(request.url.queryParameters['text']!.codeUnits, status)),
    );
    Future<void> heard(int sound, int sentences) async {
      while (sounds[sound].played.length < sentences) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    List<Uri> uris(List<String> texts) => [for (final t in texts) speechUri('https://hub.test', t)];

    test(
      'plays the sentences in order and ends',
      () => served(() async {
        final reading = speech.read('a', uris(['one', 'two']));
        await heard(0, 1);
        expect([speech.message, ...sounds.single.played], ['a', 'one']);
        sounds.single.end();
        await heard(0, 2);
        expect(sounds.single.played, ['one', 'two']);
        sounds.single.end();
        expect(await reading, isNull);
        expect(speech.message, isNull);
      }),
    );

    test(
      'another message ends the first, and stop ends all',
      () => served(() async {
        final first = speech.read('a', uris(['one', 'two']));
        await heard(0, 1);
        final second = speech.read('b', uris(['three', 'four']));
        expect(await first, isNull);
        await heard(1, 1);
        expect([speech.message, ...sounds[0].played, ...sounds[1].played], ['b', 'one', 'three']);
        speech.stop();
        expect(await second, isNull);
        expect([speech.message, ...sounds[1].played], [null, 'three']);
      }),
    );

    test(
      'leaves no files, even when it is stopped while a sentence is on its way',
      () => served(() async {
        List<String> folders() => [
          for (final e in Directory.systemTemp.listSync())
            if (e.path.contains('/speech-')) e.path,
        ];
        final before = folders();
        for (var i = 0; i < 20; i++) {
          final reading = speech.read('a', uris(['one', 'two']));
          await heard(i, 1);
          speech.stop();
          await reading;
        }
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(folders().toSet().difference(before.toSet()), isEmpty);
      }),
    );

    test(
      'says whether the hub or the device failed',
      () => served(() async {
        status = 422;
        expect(await speech.read('a', uris(['one'])), contains('만들지 못했어요'));
        status = 200;
        final reading = speech.read('a', uris(['one', 'two']));
        sounds.last.broken = true;
        expect(await reading, contains('재생하지 못했어요'));
        expect(speech.message, isNull);
      }),
    );
  });

  for (final (name, hub) in [('an older hub', ChatHub()), ('a hub that speaks', _TalkingHub())]) {
    testWidgets('the menu of $name', (tester) async {
      Future<void> menu(String id) async {
        await tester.longPress(find.descendant(of: messageTile(id), matching: find.byType(RichMessage)));
        await tester.pumpAndSettle();
        expect(find.text('공유'), findsOneWidget);
      }

      Future<void> close() async {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }

      hub.fillChat(2);
      hub.contract['pages']['chat']['messages'][0]['text'] = '```\ncode\n```';
      final app = await pumpApp(tester, const Size(410, 920), hub: hub);
      if (hub is _TalkingHub) await app.refreshChannels();
      await tester.pumpAndSettle();
      await menu('m2');
      expect(find.text('듣기'), findsNothing);
      await close();
      await menu('m1');
      if (hub is! _TalkingHub) return expect(find.text('듣기'), findsNothing);
      expect(find.text('듣기'), findsOneWidget);
      await close();
      speech.message = 'm1';
      await menu('m1');
      expect(find.text('듣기'), findsNothing);
      await tester.tap(find.text('멈추기'));
      await tester.pumpAndSettle();
      expect(speech.message, isNull);
    });
  }
}
