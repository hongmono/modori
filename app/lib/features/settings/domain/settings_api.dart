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

/// An AI program on the hub's computer. [signedIn] is null when it cannot be told.
typedef EngineChoice = ({String id, String name, bool installed, bool? signedIn});
typedef EngineChoices = ({String? current, List<EngineChoice> engines});

abstract interface class EnginesApi {
  /// Null when the hub does not let the app choose.
  Future<EngineChoices?> engines();
  Future<void> chooseEngine(String id);
}
