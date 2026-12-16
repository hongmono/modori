import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/core/state/app_state.dart';

import 'support/fake_hub.dart';

void main() {
  test('only the native engine owns HTTP, sockets, hashing and persistence', () {
    final forbidden = RegExp(
      r'package:(?:dio|http|web_socket_channel|crypto)/|\b(?:WebSocket|HttpClient|Socket|SecureSocket|NetworkImage)\b|Image\.network\s*\(',
    );
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart') || file.path.contains('/generated/')) continue;
      final source = file.readAsStringSync();
      expect(forbidden.hasMatch(source), isFalse, reason: file.path);
      if (file.path.contains('/presentation/')) {
        expect(source, isNot(contains('package:shared_preferences/')), reason: file.path);
        expect(source, isNot(contains('/v1/')), reason: file.path);
        expect(source, isNot(contains('VideoPlayerController.network')), reason: file.path);
      }
    }
  });

  testWidgets('an empty extension registry only shows the connected assistant', (tester) async {
    final app = await pumpApp(tester, const Size(410, 920));
    app.assistant.value = Assistant.fromHub('https://example.test', {
      'name': '달',
      'assistantId': 'luna',
      'address': '선생님',
      'tone': 'formal',
      'color': '#001122',
    }, []);
    await tester.pumpAndSettle();
    expect(find.text('달이 읽고 있어요'), findsOneWidget);
    expect(find.byKey(const ValueKey('tabbar')), findsNothing);
    expect(find.byKey(const ValueKey('alerts-badge')), findsNothing);
    expect(app.chat.channels.every((c) => c.id == 'chat'), isTrue);
    app.selectTab(AppTab.tasks);
    expect(app.tab, AppTab.chat);
    expect(app.assistant.value.color, const Color(0xff001122));
  });
  test('registered channels and spaces are scoped to the supplied registry', () {
    final a = Assistant.fromHub(
      'https://example.test',
      {'assistantId': 'one', 'name': '루나', 'address': '사용자', 'tone': 'casual'},
      [
        {
          'id': 'custom',
          'features': ['tasks'],
          'channels': [
            {'id': 'project'},
          ],
          'spaces': ['notes'],
        },
      ],
    );
    expect(a.tasks, isTrue);
    expect(a.library, isFalse);
    expect(a.hasChannel('project'), isTrue);
    expect(a.hasChannel('unregistered'), isFalse);
    expect(a.spaces, {'notes'});
  });

  testWidgets('approval-only deployments select the second visible tab', (tester) async {
    final app = await pumpApp(tester, const Size(410, 920));
    app.assistant.value = Assistant.fromHub(
      'https://example.test',
      {'name': '별', 'assistantId': 'star', 'address': '사용자', 'tone': '', 'avatar': 'https://third-party.test/v1/files/profile'},
      [
        {'id': 'approvals'},
      ],
    );
    await tester.pumpAndSettle();
    expect(app.assistant.value.image, isNull);
    expect(find.byKey(const ValueKey('tab-tasks')), findsNothing);
    app.selectTab(AppTab.approvals);
    await tester.pumpAndSettle();
    expect(app.tab, AppTab.approvals);
    expect(tester.takeException(), isNull);
  });
}
