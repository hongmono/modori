import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/core/ui/task_attention.dart';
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
    expect(find.byType(TaskAttention), findsWidgets);
    expect(find.byKey(const ValueKey('channel-tasks')), findsNothing);
    expect(app.assistant.value.alerts, isFalse);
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

  test('macOS full-window routes, overlays and bottom sheets go through shared traffic-light-safe chrome', () {
    const allowedGeneralDialogs = {
      'lib/features/chat/presentation/attachment_motion.dart',
      'lib/features/chat/presentation/image_album.dart',
    };
    const allowedPageRouteBuilders = {
      'lib/features/chat/presentation/html_card.dart',
      'lib/features/chat/presentation/message_menu.dart',
    };
    final violations = <String>[];
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart') || file.path.contains('/generated/')) continue;
      final path = file.path.replaceAll('\\', '/');
      final source = file.readAsStringSync();
      if (source.contains('showGeneralDialog') && !allowedGeneralDialogs.contains(path)) {
        violations.add('$path uses showGeneralDialog directly; route through showAttachment/MacWindowPage/MacOverlayHeader');
      }
      if (path == 'lib/features/chat/presentation/image_album.dart' && !source.contains('MacOverlayHeader')) {
        violations.add('$path must use MacOverlayHeader to clear macOS traffic lights');
      }
      if (source.contains('PageRouteBuilder') && !allowedPageRouteBuilders.contains(path)) {
        violations.add('$path uses PageRouteBuilder directly; wrap in MacWindowPage or guard macOS traffic lights');
      }
      if (path == 'lib/features/chat/presentation/html_card.dart' && !source.contains('MacWindowPage')) {
        violations.add('$path must wrap its pushed page in MacWindowPage');
      }
      if (path == 'lib/features/chat/presentation/message_menu.dart' && !source.contains('MacWindow.topInset')) {
        violations.add('$path must clear MacWindow.topInset on macOS');
      }
      if (source.contains('showModalBottomSheet') && !source.contains('isMac') && !source.contains('TargetPlatform.macOS')) {
        violations.add('$path calls showModalBottomSheet without guarding macOS (use macSheet on Mac)');
      }
      if (RegExp(r'\binsetPadding\s*:').hasMatch(source) && !source.contains('MacWindow.dialogInset')) {
        violations.add('$path sets custom dialog insetPadding without MacWindow.dialogInset');
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  testWidgets('a hub that still registers approvals shows no approval screen', (tester) async {
    final app = await pumpApp(tester, const Size(410, 920));
    app.assistant.value = Assistant.fromHub(
      'https://example.test',
      {'name': '별', 'assistantId': 'star', 'address': '사용자', 'tone': '', 'avatar': 'https://third-party.test/v1/files/profile'},
      [
        {'id': 'approvals', 'features': ['approvals', 'requests'], 'surfaces': <dynamic>[]},
      ],
    );
    await tester.pumpAndSettle();
    expect(app.assistant.value.image, isNull);
    expect(app.assistant.value.tasks, isFalse);
    await tester.tap(find.byTooltip('메뉴'));
    await tester.pumpAndSettle();
    expect(find.text('승인'), findsNothing);
    expect(find.byKey(const ValueKey('channel-tasks')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
