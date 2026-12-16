import 'dart:io';

import 'package:modori/core/network/hub_client.dart';
import 'package:modori/features/settings/domain/settings.dart';
import 'package:modori/features/settings/domain/settings_api.dart';

mixin SettingsRemote implements QuotaApi, UpdatesApi {
  HubClient get client;

  @override
  Future<Usage> usage() async => Usage.fromJson(await client.fetch(Resource.usage));

  @override
  Future<AppRelease?> latestRelease() async {
    final data = await client.fetch(Resource.latest);
    return data == null ? null : AppRelease.fromJson(data);
  }

  @override
  Future<void> downloadRelease(File to, void Function(int received, int? total) onProgress) async {
    await for (final (received, total) in client.core.download(path: to.path)) {
      onProgress(received, total);
    }
  }
}
