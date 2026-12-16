// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'spaces.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_Space _$SpaceFromJson(Map<String, dynamic> json) => _Space(
  id: json['id'] as String,
  title: json['title'] as String,
  placement: json['placement'] as String,
  revision: (json['revision'] as num).toInt(),
  contentVersion: (json['contentVersion'] as num).toInt(),
  forum: json['forum'] as bool? ?? false,
  attached: json['attached'] as bool? ?? false,
  visible: json['visible'] as bool? ?? false,
  failed: json['refreshFailed'] as bool? ?? false,
  lastAttempt: _attempt((json['lastAttempt'] as num?)?.toInt()),
  htmlVersion: (_htmlVersion(json, 'htmlVersion') as num?)?.toInt(),
  schedule: json['schedule'] as Map<String, dynamic>?,
  screen: json['screen'] as Map<String, dynamic>?,
  data: json['data'] as Map<String, dynamic>?,
  posts:
      (json['posts'] as List<dynamic>?)
          ?.map((e) => e as Map<String, dynamic>)
          .toList() ??
      const [],
  page: json['page'] as Map<String, dynamic>?,
  selected: json['selected'] as Map<String, dynamic>?,
  summary: json['summary'] as Map<String, dynamic>?,
);
