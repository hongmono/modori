// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_AssistantRequest _$AssistantRequestFromJson(Map<String, dynamic> json) =>
    _AssistantRequest(
      id: json['id'] as String,
      at: DateTime.parse(json['at'] as String),
      source: json['source'] as String,
      title: json['title'] as String,
      text: json['text'] as String,
      thread: json['thread'] as String?,
      state: $enumDecode(_$RequestStateEnumMap, json['state']),
      answer: json['answer'] as String?,
      answeredAt: json['answeredAt'] == null
          ? null
          : DateTime.parse(json['answeredAt'] as String),
    );

const _$RequestStateEnumMap = {
  RequestState.queued: 'queued',
  RequestState.answered: 'answered',
  RequestState.untracked: 'untracked',
};
