// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'models.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_ServiceHealth _$ServiceHealthFromJson(Map<String, dynamic> json) =>
    _ServiceHealth(
      id: json['id'] as String,
      name: json['name'] as String,
      ok: json['ok'] as bool,
      detail: json['detail'] as String,
    );

_Dashboard _$DashboardFromJson(Map<String, dynamic> json) => _Dashboard(
  generatedAt: DateTime.parse(json['generatedAt'] as String),
  needsInput: (json['needsInput'] as List<dynamic>)
      .map((e) => Task.fromJson(e as Map<String, dynamic>))
      .toList(),
  active: (json['active'] as List<dynamic>)
      .map((e) => Task.fromJson(e as Map<String, dynamic>))
      .toList(),
  counts: Map<String, int>.from(json['counts'] as Map),
  usage: Usage.fromJson(json['usage'] as Map<String, dynamic>),
  services: (json['services'] as List<dynamic>)
      .map((e) => ServiceHealth.fromJson(e as Map<String, dynamic>))
      .toList(),
);
