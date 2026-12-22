import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show AnyhowException;
import 'package:flutter/services.dart';

import 'package:modori/core/generated/api.dart' show verifyRelease;
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/network/repository.dart';

/// Where the in-app update stands. Every step past [UpdateAvailable] needs the owner's tap.
sealed class UpdateState {
  const UpdateState();
}

class UpdateUnknown extends UpdateState {
  const UpdateUnknown();
}

class UpdateChecking extends UpdateState {
  const UpdateChecking();
}

class UpToDate extends UpdateState {
  const UpToDate();
}

class UpdateAvailable extends UpdateState {
  const UpdateAvailable(this.release);
  final AppRelease release;
}

class UpdateDownloading extends UpdateState {
  const UpdateDownloading(this.release, this.progress);
  final AppRelease release;
  final double progress;
}

/// Downloaded and the SHA-256 matched; waiting for installation confirmation.
class UpdateReady extends UpdateState {
  const UpdateReady(this.release, this.path);
  final AppRelease release;
  final String path;
}

class UpdateFailed extends UpdateState {
  const UpdateFailed(this.message, [this.release]);
  final String message;
  final AppRelease? release;
}

/// Platform-specific build number, cache and installation UI.
abstract class AppInstaller {
  Future<int> versionCode();
  Future<String> versionLabel();
  Future<String> cacheDir();

  /// Opens Android's install screen; false when Android first needs "install unknown apps" allowed.
  Future<bool> install(String path);
}

class ChannelInstaller implements AppInstaller {
  static const _ch = MethodChannel('modori/update');

  @override
  Future<String> versionLabel() async => (await _ch.invokeMethod<String>('versionLabel')) ?? '—';

  @override
  Future<int> versionCode() async => (await _ch.invokeMethod<int>('versionCode'))!;

  @override
  Future<String> cacheDir() async => (await _ch.invokeMethod<String>('cacheDir'))!;

  @override
  Future<bool> install(String path) async => await _ch.invokeMethod<String>('install', {'path': path}) == 'opened';
}

/// Downloads [release] into [dir] and returns the file only if its SHA-256 matches.
Future<File> fetchVerified(HubRepository hub, AppRelease release, String dir, void Function(double) onProgress) async {
  final ext = hub is HttpHubRepository && hub.mac ? 'zip' : 'apk';
  final file = File('$dir/modori-${release.versionCode}.$ext');
  await hub.downloadRelease(release, file, (got, total) => onProgress(got / (total ?? release.size).clamp(1, double.infinity)));
  try {
    await verifyRelease(path: file.path, expected: release.sha256);
  } on AnyhowException catch (e) {
    throw FormatException(e.message);
  }
  return file;
}
