import 'package:freezed_annotation/freezed_annotation.dart';

part 'settings.freezed.dart';
part 'settings.g.dart';

int? _round(num? raw) => raw?.round();
QuotaWindow _window(Map<String, dynamic>? raw) => QuotaWindow.fromJson(raw ?? const {});

@Freezed(toJson: false)
abstract class UsageWindow with _$UsageWindow {
  const factory UsageWindow({@JsonKey(fromJson: _round) required int? pct, required DateTime? resetsAt}) = _UsageWindow;
  factory UsageWindow.fromJson(Map<String, dynamic> json) => _$UsageWindowFromJson(json);
}

@Freezed(toJson: false)
abstract class QuotaWindow with _$QuotaWindow {
  const factory QuotaWindow({required int? remaining, @JsonKey(name: 'resetsAt') required DateTime? reset}) = _QuotaWindow;
  factory QuotaWindow.fromJson(Map<String, dynamic> json) => _$QuotaWindowFromJson(json);
}

@Freezed(toJson: false)
abstract class Credit with _$Credit {
  const factory Credit({required String kind, required String unit, required num amount, required DateTime? expiresAt}) = _Credit;
  factory Credit.fromJson(Map<String, dynamic> json) => _$CreditFromJson(json);
}

@Freezed(toJson: false)
abstract class ProviderQuota with _$ProviderQuota {
  const factory ProviderQuota({
    required String id,
    required DateTime? at,
    @JsonKey(fromJson: _window) required QuotaWindow five,
    @JsonKey(fromJson: _window) required QuotaWindow week,
    @Default([]) List<Credit> credits,
    @Default(false) bool stale,
  }) = _ProviderQuota;
  factory ProviderQuota.fromJson(Map<String, dynamic> json) => _$ProviderQuotaFromJson(json);
}

@Freezed(toJson: false)
abstract class Usage with _$Usage {
  const factory Usage({
    @Default([]) List<ProviderQuota> providers,
    required DateTime? at,
    required bool stale,
    required UsageWindow five,
    required UsageWindow week,
  }) = _Usage;
  factory Usage.fromJson(Map<String, dynamic> json) => _$UsageFromJson(json);
}

@Freezed(toJson: false)
abstract class AppRelease with _$AppRelease {
  const factory AppRelease({required String versionName, required int versionCode, required String sha256, required int size}) =
      _AppRelease;
  factory AppRelease.fromJson(Map<String, dynamic> json) => _$AppReleaseFromJson(json);
}
