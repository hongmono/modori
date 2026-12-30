// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'conversations.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_Room _$RoomFromJson(Map<String, dynamic> json) => _Room(
  id: json['id'] as String,
  title: json['title'] as String,
  forum: json['forum'] as String?,
  version: json['version'] as String?,
  tags: (json['tags'] as List<dynamic>).map((e) => e as String).toList(),
  readOnly: json['readOnly'] as bool? ?? false,
  input: json['input'] as bool? ?? true,
  activity: (json['activity'] as num?)?.toInt() ?? 0,
  status: _status(json, 'status') as String?,
  lastReply: (json['lastReply'] as num?)?.toInt() ?? 0,
  readSeq: (json['readSeq'] as num?)?.toInt(),
  unreadCount: (json['unreadCount'] as num?)?.toInt() ?? 0,
  thread: json['thread'] as String?,
  state: $enumDecodeNullable(
    _$ThreadStateEnumMap,
    json['state'],
    unknownValue: ThreadState.done,
  ),
  ai: json['ai'] as String?,
  startedAt: json['startedAt'] == null
      ? null
      : DateTime.parse(json['startedAt'] as String),
  updatedAt: json['updatedAt'] == null
      ? null
      : DateTime.parse(json['updatedAt'] as String),
  archived: json['archived'] as bool?,
);

const _$ThreadStateEnumMap = {
  ThreadState.working: 'working',
  ThreadState.needsInput: 'needs_input',
  ThreadState.done: 'done',
  ThreadState.stopped: 'stopped',
};

_Channel _$ChannelFromJson(Map<String, dynamic> json) => _Channel(
  json['id'] as String,
  json['title'] as String,
  isForum: _forum(json['kind'] as String?),
);

_RoomDirectory _$RoomDirectoryFromJson(Map<String, dynamic> json) =>
    _RoomDirectory(
      (json['rooms'] as List<dynamic>)
          .map((e) => Room.fromJson(e as Map<String, dynamic>))
          .toList(),
      (_readChannels(json, 'channels') as List<dynamic>)
          .map((e) => Channel.fromJson(e as Map<String, dynamic>))
          .toList(),
      looks: _readLooks(json['looks']),
      threads:
          (json['threads'] as List<dynamic>?)
              ?.map((e) => Room.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
    );

_ChatMessage _$ChatMessageFromJson(Map<String, dynamic> json) => _ChatMessage(
  seq: (json['seq'] as num).toInt(),
  id: json['id'] as String,
  room: json['channelId'] as String,
  text: json['text'] as String,
  author: json['author'] as String,
  at: DateTime.parse(json['timestamp'] as String),
  delivered: _delivered(json['deliveredAt']),
  edited: json['edited'] as bool? ?? false,
  closed: json['closed'] as bool? ?? false,
  question: json['question'] as Map<String, dynamic>?,
  login: json['login'] as Map<String, dynamic>?,
  input: json['input'] as Map<String, dynamic>?,
  answer: json['answer'] as String?,
  replyTo: json['replyTo'] as String?,
  replyPreview: json['replyPreview'] as String?,
  ownerReactions:
      (json['ownerReactions'] as List<dynamic>?)
          ?.map((e) => e as String)
          .toList() ??
      const [],
  reactions: (json['reactions'] as List<dynamic>)
      .map((e) => e as String)
      .toList(),
  files: (json['attachments'] as List<dynamic>)
      .map((e) => e as Map<String, dynamic>)
      .toList(),
  blocks:
      (json['blocks'] as List<dynamic>?)
          ?.map((e) => e as Map<String, dynamic>)
          .toList() ??
      const [],
  htmlCards:
      (json['htmlCards'] as List<dynamic>?)
          ?.map((e) => e as Map<String, dynamic>)
          .toList() ??
      const [],
  spoken: json['call'] == null
      ? null
      : CallMark.fromJson(json['call'] as Map<String, dynamic>),
  order: json['order'] as bool? ?? false,
  steps:
      (json['steps'] as List<dynamic>?)?.map((e) => e as String).toList() ??
      const [],
  works:
      (json['works'] as List<dynamic>?)
          ?.map((e) => e as Map<String, dynamic>)
          .toList() ??
      const [],
);

_CallMark _$CallMarkFromJson(Map<String, dynamic> json) => _CallMark(
  id: json['id'] as String,
  kind: $enumDecode(
    _$CallKindEnumMap,
    json['kind'],
    unknownValue: CallKind.turn,
  ),
  seconds: (json['seconds'] as num?)?.toInt(),
  interrupted: json['interrupted'] as bool? ?? false,
);

const _$CallKindEnumMap = {
  CallKind.turn: 'turn',
  CallKind.start: 'start',
  CallKind.end: 'end',
};
