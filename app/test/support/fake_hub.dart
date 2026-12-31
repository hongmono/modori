import 'package:modori/features/settings/presentation/settings.dart' show SettingsSheet;
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:modori/core/generated/api.dart' show Store;
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/main.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/settings/data/updater.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/core/runtime.dart';
import 'package:modori/core/ui/extension_icon.dart';
import 'package:modori/core/ui/icon_picture.dart';

// Serves what a real hub answers. scripts/app-fixtures.py compares these files with the hub.
class FixtureHub implements HubRepository, ScreenEvents {
  final events=StreamController<ScreenChange>.broadcast(sync:true);
  @override
  Stream<ScreenChange> screenChanges()=>events.stream;

  Map<String, dynamic> _read(String name) =>
      jsonDecode(File('test/fixtures/hub/$name.json').readAsStringSync()) as Map<String, dynamic>;

  @override
  Future<Dashboard> dashboard() async => Dashboard.fromJson(_read('dashboard'));

  @override
  Future<List<Task>> tasks() async => [for (final t in _read('tasks')['tasks'] as List) Task.fromJson(t as Map<String, dynamic>)];

  @override
  Future<TaskDetail> task(String id) async => TaskDetail.fromJson(_read('task-${id.replaceAll(RegExp(r'[^\w-]'), '_')}'));

  @override
  Future<List<AssistantRequest>> requests() async =>
      [for (final r in _read('requests')['requests'] as List) AssistantRequest.fromJson(r as Map<String, dynamic>)];

  @override
  Future<bool> health() async => true;

  final sent = <String>[];
  bool failSend = false;

  @override
  Future<AssistantRequest> sendRequest(String text) async {
    if (failSend) throw const HubUnreachable('허브에 연결할 수 없어요.');
    sent.add(text);
    return AssistantRequest(
        id: 'req_app_sent${sent.length}', at: fixedNow, source: 'app', title: text, text: '[앱 요청] …\n---\n$text', thread: null, state: RequestState.queued, answer: null, answeredAt: null);
  }

  AppRelease? release;
  List<int> apk = const [];

  @override
  Future<AppRelease?> latestRelease() async => release;

  @override
  Future<void> downloadRelease(AppRelease release, File to, void Function(int received, int? total) onProgress) async {
    await to.writeAsBytes(apk);
    onProgress(apk.length, apk.length);
  }
}

class FakeInstaller implements AppInstaller {
  FakeInstaller(this.code, this.dir);
  final int code;
  final String dir;
  final installed = <String>[];

  @override
  Future<String> versionLabel()async=>'테스트 ($code)';
 @override
  Future<int> versionCode() async => code;

  @override
  Future<String> cacheDir() async => dir;

  @override
  Future<bool> install(String path) async {
    installed.add(path);
    return true;
  }
}

// A full set of extensions, with pictures embedded the way the hub sends them.
final exampleExtensions = [
  for (final Map<String, dynamic> e in jsonDecode(File('test/fixtures/hub/extensions.json').readAsStringSync()))
    {
      'id': e['id'],
      'name': e['name'],
      'channels': e['channels'] ?? [],
      'spaces': e['spaces'] ?? [],
      'speaker': e['speaker'],
      'icon': '${e['icon']}'.endsWith('.png')
          ? 'data:image/png;base64,${base64Encode(File('test/fixtures/icons/${e['icon']}').readAsBytesSync())}'
          : e['icon'],
    },
];
ImageProvider partnerImage(String id) => iconImage(MemoryImage(extensionPicture(exampleExtensions.firstWhere((e) => e['id'] == id)['icon'])!));

final fixedNow = DateTime.utc(2026, 12, 11, 3);

Future<AppState> makeState({ThemeMode theme = ThemeMode.light, String draft = '', DateTime? now, DateTime Function()? clock, FixtureHub? hub, AppInstaller? installer}) async {
  final seed = jsonEncode({'serverUrl': 'http://hub.test:17861', 'themeMode': theme.name, 'draft': draft});
  final state = AppState(prefs: await PreferencesStore.load(await Store.open(path: ':memory:', legacy: seed)), connect: (_) => hub ?? FixtureHub(), now: clock ?? () => now ?? fixedNow, installer: installer);
  await state.refresh();
  final base = Assistant.installation;
  if (identical(state.assistant.value, base)) {
    state.assistant.value = Assistant(
      id: base.id, name: base.name, address: '사용자님', tone: base.tone, receiptIcon: base.receiptIcon,
      avatar: base.avatar, color: base.color, registry: exampleExtensions);
  }
  if (state.chat.conversations == null) {
    state.chat.directory = RoomDirectory.fromJson((hub ?? FixtureHub())._read('conversations'));
  }
  return state;
}

Future<AppState> pumpApp(WidgetTester tester, Size size, {ThemeMode theme = ThemeMode.light, String draft = '', DateTime? now, DateTime Function()? clock, FixtureHub? hub, AppInstaller? installer}) async {
  setSize(tester, size);
  final state = await tester.runAsync(() => makeState(theme: theme, draft: draft, now: now, clock: clock, hub: hub, installer: installer));
  await tester.pumpWidget(ModoriApp(state: state!));
  // The native player is optional in widget tests. Wait for its bundled still
  // so the first golden in a suite cannot capture an empty profile.
  await tester.runAsync(() => precacheImage(const AssetImage('assets/character/idle.png'), tester.element(find.byType(MaterialApp))));
  await tester.pumpAndSettle();
  return state;
}

void setSize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Brings a row of the open settings into view, where it has one.
Future<void> showRow(WidgetTester tester, Finder row) async {
  final list = find.descendant(of: find.byType(SettingsSheet), matching: find.byType(Scrollable)).first;
  await tester.scrollUntilVisible(row, 120, scrollable: list);
  await tester.pumpAndSettle();
}

/// The end of the settings, to see that something is not there.
Future<void> endOfSettings(WidgetTester tester) async {
  await tester.drag(find.descendant(of: find.byType(SettingsSheet), matching: find.byType(ListView)), const Offset(0, -3000));
  await tester.pumpAndSettle();
}
