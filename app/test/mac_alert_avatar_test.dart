import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/features/character/character_session.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

class _CharacterEventHub extends ChatHub implements CharacterApi, ScreenEvents {
  final _changes = StreamController<ScreenChange>.broadcast();
  int characterRequests = 0;

  @override
  Stream<ScreenChange> screenChanges() => _changes.stream;

  void emit(ScreenChange change) => _changes.add(change);

  @override
  Future<Map<String, dynamic>?> character([Map<String, dynamic>? change]) async {
    characterRequests++;
    return {'current': null, 'work': null, 'busy': false, 'enabled': true, 'failed': false};
  }

  Future<void> dispose() => _changes.close();
}

void main() {
  testWidgets('macOS alert avatar tracks character replacement, reset, and background spaces event', (t) async {
    if (!Platform.isMacOS) return;

    const alerts = MethodChannel('modori/alerts');
    final avatarCalls = <Map<Object?, Object?>>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(alerts, (call) async {
      if (call.method == 'avatar') {
        avatarCalls.add(Map<Object?, Object?>.from(call.arguments as Map));
      } else if (call.method == 'configure') {
        return true;
      }
      return null;
    });
    addTearDown(() {
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(alerts, null);
      alerts.setMethodCallHandler(null);
    });

    final hub = _CharacterEventHub()..fillChat(1);
    addTearDown(hub.dispose);
    final app = await pumpApp(t, const Size(1200, 810), hub: hub);
    await t.runAsync(app.initNotifications);
    await t.pump();

    expect(avatarCalls, isNotEmpty);
    expect(avatarCalls.last['id'], isNull);
    expect(avatarCalls.last['bytes'], isNull);

    final customBytes = File('assets/character/idle.png').readAsBytesSync();
    final rig = CharacterRig.forTest('11111111-2222-3333-4444-555555555555', customBytes);
    app.character.replace(rig);
    await t.pump();

    expect(avatarCalls.last['id'], '11111111-2222-3333-4444-555555555555');
    expect(avatarCalls.last['bytes'], customBytes);

    app.character.replace(null);
    await t.pump();

    expect(avatarCalls.last['id'], isNull);
    expect(avatarCalls.last['bytes'], isNull);

    // Background spaces change still triggers a single character refresh on macOS without polling.
    final beforeRequests = hub.characterRequests;
    app.setActive(false);
    hub.emit(ScreenChange.spaces);
    await t.pump();
    expect(hub.characterRequests, greaterThan(beforeRequests));
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
