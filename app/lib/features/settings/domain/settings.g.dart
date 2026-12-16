// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'settings.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_UsageWindow _$UsageWindowFromJson(Map<String, dynamic> json) => _UsageWindow(
  pct: _round(json['pct'] as num?),
  resetsAt: json['resetsAt'] == null
      ? null
      : DateTime.parse(json['resetsAt'] as String),
);

_QuotaWindow _$QuotaWindowFromJson(Map<String, dynamic> json) => _QuotaWindow(
  remaining: (json['remaining'] as num?)?.toInt(),
  reset: json['resetsAt'] == null
      ? null
      : DateTime.parse(json['resetsAt'] as String),
);

_Credit _$CreditFromJson(Map<String, dynamic> json) => _Credit(
  kind: json['kind'] as String,
  unit: json['unit'] as String,
  amount: json['amount'] as num,
  expiresAt: json['expiresAt'] == null
      ? null
      : DateTime.parse(json['expiresAt'] as String),
);

_ProviderQuota _$ProviderQuotaFromJson(Map<String, dynamic> json) =>
    _ProviderQuota(
      id: json['id'] as String,
      at: json['at'] == null ? null : DateTime.parse(json['at'] as String),
      five: _window(json['five'] as Map<String, dynamic>?),
      week: _window(json['week'] as Map<String, dynamic>?),
      credits:
          (json['credits'] as List<dynamic>?)
              ?.map((e) => Credit.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
      stale: json['stale'] as bool? ?? false,
    );

_Usage _$UsageFromJson(Map<String, dynamic> json) => _Usage(
  providers:
      (json['providers'] as List<dynamic>?)
          ?.map((e) => ProviderQuota.fromJson(e as Map<String, dynamic>))
          .toList() ??
      const [],
  at: json['at'] == null ? null : DateTime.parse(json['at'] as String),
  stale: json['stale'] as bool,
  five: UsageWindow.fromJson(json['five'] as Map<String, dynamic>),
  week: UsageWindow.fromJson(json['week'] as Map<String, dynamic>),
);

_AppRelease _$AppReleaseFromJson(Map<String, dynamic> json) => _AppRelease(
  versionName: json['versionName'] as String,
  versionCode: (json['versionCode'] as num).toInt(),
  sha256: json['sha256'] as String,
  size: (json['size'] as num).toInt(),
);
