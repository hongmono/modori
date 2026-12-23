import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/haptics.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/features/settings/domain/settings_api.dart';
import 'package:modori/features/settings/presentation/app_settings.dart';
import 'package:modori/features/settings/presentation/settings.dart';

import 'support/fake_hub.dart';

/// A hub that keeps settings, as `prefs.rs` does.
class _Hub extends FixtureHub implements SettingsApi {
  int revision = 1;
  final chosen = <String, dynamic>{};
  final asked = <Map<String, dynamic>>[];
  bool down = false;
  Completer<void>? wait;

  @override
  Future<SettingsAnswer> settings(Map<String, dynamic> change) async {
    asked.add(change);
    await wait?.future;
    if (down) throw const FormatException();
    final set = change['set'] as Map<String, dynamic>;
    if (set.isNotEmpty) {
      chosen.addAll(set);
      revision++;
    }
    return (revision: revision, values: {...chosen});
  }
}

extension on AppState {
  SettingsSync get sync => container.read(settingsSyncProvider);
  AppSetting setting(String id) => appSettings(this).firstWhere((s) => s.id == id);
}

void main() {
  tearDown(() {
    Motion.pace = 1;
    Haptics.strength = 0;
    Haptics.off = const {};
  });

  testWidgets('a value chosen anywhere reaches this device and stays', (t) async {
    final hub = _Hub();
    final app = await pumpApp(t, const Size(390, 844), hub: hub);
    app.settings.setFont(110);
    await app.sync.check(1);
    final list = {for (final s in hub.asked.single['list']) s['id']: s};
    expect(list['fontPercent'], containsPair('own', true));
    expect(list['fontPercent'], containsPair('each', true));
    expect(list['motionSpeed'].containsKey('own'), isFalse);
    for (final s in list.values) {
      expect([for (final o in s['options']) o['value']], contains(s['value']));
    }

    // Nothing new, nothing asked.
    await app.sync.check(1);
    expect(hub.asked, hasLength(1));

    hub.chosen.addAll({'motionSpeed': 'off', 'haptics': false, 'themeMode': 'dark', 'fontPercent': 999});
    await app.sync.check(hub.revision = 2);
    expect(Motion.pace, 0);
    expect(Haptics.off, Touch.values.toSet());
    expect(app.settings.themeMode, ThemeMode.dark);
    expect(app.settings.fontPercent, 110, reason: 'a value this app does not know');
    expect(app.prefs.getString('motionSpeed'), 'off');
    await t.pumpAndSettle();
  });

  testWidgets('a choice without the hub is sent when it is back', (t) async {
    final hub = _Hub()..down = true;
    final app = await pumpApp(t, const Size(390, 844), hub: hub);
    await app.sync.choose(app.setting('motionSpeed'), 'fast');
    expect(Motion.pace, .6);
    expect(hub.asked, isEmpty, reason: 'this hub has not said that it keeps settings');
    await app.sync.check(1);
    hub.down = false;
    await app.sync.check(1);
    expect(hub.asked.last['set'], {'motionSpeed': 'fast'});
    await app.sync.check(hub.revision);
    expect(hub.asked, hasLength(2));
  });

  testWidgets('a choice made while the hub answers is not lost', (t) async {
    final hub = _Hub()..chosen['motionSpeed'] = 'slow';
    final app = await pumpApp(t, const Size(390, 844), hub: hub);
    hub.wait = Completer();
    final first = app.sync.check(1);
    await app.sync.choose(app.setting('motionSpeed'), 'fast');
    hub.wait!.complete();
    await first;
    expect(app.settings.value('motionSpeed'), 'fast');
    expect(hub.chosen['motionSpeed'], 'fast');
  });

  testWidgets('vibration follows its switches and its strength', (t) async {
    final flutter = <Object?>[], native = <Object?>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') flutter.add(call.arguments);
      return null;
    });
    messenger.setMockMethodCallHandler(const MethodChannel('modori/haptics'), (call) async {
      native.add(call.arguments);
      return null;
    });
    final app = await pumpApp(t, const Size(390, 844));
    void tap() => Haptics.play(Touch.tap, Impact.light);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    tap();
    app.settings.keep('hapticStrength', 'strong');
    tap();
    expect(flutter, ['HapticFeedbackType.lightImpact', 'HapticFeedbackType.mediumImpact']);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    tap();
    await t.pump();
    expect(native, [
      {'strong': true},
    ]);
    app.settings.keep('hapticTap', false);
    tap();
    Haptics.play(Touch.hold, Impact.heavy);
    await t.pump();
    expect(native, hasLength(2));
    app.settings.keep('haptics', false);
    Haptics.play(Touch.hold, Impact.heavy);
    await t.pump();
    expect(native, hasLength(2));
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    messenger.setMockMethodCallHandler(const MethodChannel('modori/haptics'), null);
  });

  testWidgets('the settings show the list, with the rare ones folded', (t) async {
    final app = await pumpApp(t, const Size(390, 1800));
    showSettings(t.element(find.byType(Scaffold).first));
    await t.pumpAndSettle();
    expect(find.text('진동 세기'), findsOneWidget);
    expect(find.text('길게 누를 때'), findsNothing);
    await t.tap(find.byKey(const ValueKey('more-진동')));
    await t.pumpAndSettle();
    expect(find.text('길게 누를 때'), findsOneWidget);
    await t.tap(find.descendant(of: find.byKey(const ValueKey('setting-hapticHold')), matching: find.byType(Switch)));
    await t.pumpAndSettle();
    expect(app.settings.value('hapticHold'), false);
    await t.tap(find.descendant(of: find.byKey(const ValueKey('setting-haptics')), matching: find.byType(Switch)));
    await t.pumpAndSettle();
    expect(find.text('진동 세기'), findsNothing);
    await t.enterText(find.byKey(const ValueKey('settings-search')), '애니메이션');
    await t.pumpAndSettle();
    expect(find.text('화면이 바뀌는 속도'), findsOneWidget);
    expect(find.text('보내기 애니메이션'), findsOneWidget);
    expect(find.text('글자 크기'), findsNothing);
  });
}
