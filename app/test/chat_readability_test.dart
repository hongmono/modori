import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/chat/presentation/message.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

const _answer = '''## 오늘 할 일

배포 전에 **세 가지**만 확인하면 돼요.

1. `flutter test`가 모두 통과하는지
2. 릴리스 노트에 *바뀐 점*이 들어갔는지
3. 태그를 올린 뒤 승인 요청 보내기

### 참고

- 지난 버전: https://github.com/hongmono/modori/releases/tag/v0.2.17
- 설치 안내는 [여기](https://github.com/hongmono/modori/blob/main/docs/install.md)에 있어요.''';

void main() {
  for (final dark in [false, true]) {
    testWidgets('a long answer and two replies in a row read in parts (${dark ? 'dark' : 'light'})', (t) async {
      final hub = ChatHub()..fillChat(3);
      final rows = hub.contract['pages']['chat']['messages'] as List;
      // Newest first: the owner asks, then two replies in a row.
      rows[2].addAll({'author': 'owner', 'text': '배포 전에 뭐 확인해?'});
      rows[1]['text'] = _answer;
      rows[0]['text'] = '하나 더: 맥 앱은 `MAC_BUILD`도 올려야 해요.';
      await pumpApp(t, const Size(390, 844), hub: hub, theme: dark ? ThemeMode.dark : ThemeMode.light);
      expect(find.byType(MessageTile), findsNWidgets(3));
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/chat-readability-${dark ? 'dark' : 'light'}.png'));
    });
  }
}
