import 'dart:io';

import 'settings.dart';

abstract interface class QuotaApi {
  Future<Usage> usage();
}

abstract interface class UpdatesApi {
  /// Null when nothing has been published yet.
  Future<AppRelease?> latestRelease();

  /// Writes the latest platform archive to [to], reporting bytes received and the expected total.
  Future<void> downloadRelease(File to, void Function(int received, int? total) onProgress);
}
