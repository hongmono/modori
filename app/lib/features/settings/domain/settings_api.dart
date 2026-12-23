import 'dart:io';

import 'settings.dart';

abstract interface class QuotaApi {
  Future<Usage> usage();
}

/// The computer the hub runs on. What it does not tell is null.
class HubMachine {
  const HubMachine({
    this.name,
    this.os,
    this.chip,
    required this.cores,
    required this.cpu,
    required this.memory,
    this.disk,
    this.temperature,
    this.startedAt,
  });
  final String? name, os, chip;
  final int cores;

  /// Percent of all cores together.
  final double cpu;

  /// Bytes.
  final ({int used, int total}) memory;
  final ({int used, int total})? disk;

  /// Of the processor, in °C.
  final double? temperature;
  final DateTime? startedAt;

  factory HubMachine.fromJson(Map<String, dynamic> json) {
    ({int used, int total}) space(Map<String, dynamic> v) => (used: v['used'], total: v['total']);
    final cpu = json['cpu'] as Map<String, dynamic>;
    return HubMachine(
      name: json['name'],
      os: json['os'],
      chip: cpu['name'],
      cores: cpu['cores'],
      cpu: (cpu['percent'] as num).toDouble(),
      memory: space(json['memory']),
      disk: json['disk'] == null ? null : space(json['disk']),
      temperature: (json['temperature'] as num?)?.toDouble(),
      startedAt: json['startedAt'] == null ? null : DateTime.parse(json['startedAt']),
    );
  }
}

abstract interface class MachineApi {
  /// Null from a hub that does not tell it yet.
  Future<HubMachine?> machine();
}

abstract interface class UpdatesApi {
  /// Null when nothing has been published yet.
  Future<AppRelease?> latestRelease();

  /// Writes the platform archive of [release] to [to], reporting bytes received and the expected total.
  Future<void> downloadRelease(AppRelease release, File to, void Function(int received, int? total) onProgress);
}

/// An AI program on the hub's computer. [signedIn] is null when it cannot be told.
/// `memory` is null on a hub whose assistant has no memory with any AI.
typedef EngineChoice = ({String id, String name, bool installed, bool? signedIn, bool? memory});
typedef EngineChoices = ({String? current, List<EngineChoice> engines});

abstract interface class EnginesApi {
  /// Null when the hub does not let the app choose.
  Future<EngineChoices?> engines();
  Future<void> chooseEngine(String id);
}

/// [values] holds what was chosen for this device, there or anywhere else.
typedef SettingsAnswer = ({int revision, Map<String, dynamic> values});

abstract interface class SettingsApi {
  Future<SettingsAnswer> settings(Map<String, dynamic> change);
}
