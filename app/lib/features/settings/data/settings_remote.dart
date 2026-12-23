import 'dart:convert';
import 'dart:io';

import 'package:modori/core/network/hub_client.dart';
import 'package:modori/features/settings/domain/settings.dart';
import 'package:modori/features/settings/domain/settings_api.dart';

mixin SettingsRemote implements QuotaApi, UpdatesApi, EnginesApi, MachineApi, SettingsApi {
  HubClient get client;

  @override
  Future<Usage> usage() async => Usage.fromJson(await client.fetch(Resource.usage));

  @override
  Future<SettingsAnswer> settings(Map<String, dynamic> change) async {
    final data = await client.decode(client.core.settings(change: jsonEncode(change)));
    return (revision: data['revision'] as int, values: data['values'] as Map<String, dynamic>);
  }

  @override
  Future<HubMachine?> machine() async {
    final data = await client.fetch(Resource.machine);
    return data == null ? null : HubMachine.fromJson(data);
  }

  @override
  Future<EngineChoices?> engines() async {
    final data = await client.fetch(Resource.engines);
    if (data == null || data['changeable'] != true) return null;
    return (
      current: data['current'] as String?,
      engines: [
        for (final e in data['engines'])
          (
            id: e['id'] as String,
            name: e['name'] as String,
            installed: e['installed'] == true,
            signedIn: e['signedIn'] as bool?,
            memory: e['memory'] as bool?,
          ),
      ],
    );
  }

  @override
  Future<void> chooseEngine(String id) => client.call(client.core.chooseEngine(id: id));

  @override
  Future<AppRelease?> latestRelease() async {
    final data = await client.fetch(Resource.latest);
    return data == null ? null : AppRelease.fromJson(data);
  }

  @override
  Future<void> downloadRelease(AppRelease release, File to, void Function(int received, int? total) onProgress) async {
    await for (final (received, total) in client.core.download(version: release.versionName, path: to.path)) {
      onProgress(received, total);
    }
  }
}
