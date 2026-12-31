import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:file_picker/file_picker.dart';
import 'package:modori/features/chat/domain/attachment_names.dart';
part 'conversations.freezed.dart';
part 'conversations.g.dart';

typedef Json = Map<String, dynamic>;
Object? _status(Map json, String key) => json['typing'] == true ? json[key] ?? '메시지 확인 중' : null;
bool _forum(String? kind) => kind == 'forum';
bool _delivered(Object? at) => at != null;
Object _readChannels(Map json, String key) {
  if (json[key] is List) return json[key];
  // Older hubs only return rooms. Keep posts grouped during a server rollback.
  final rooms = List<Json>.from(json['rooms']);
  final forums = rooms.map((r) => r['forum']).whereType<String>().toSet();
  final roots = {
    for (final r in rooms)
      if (r['forum'] == null) r['id'] as String: r['title'] as String,
  };
  return [
    for (final id in {...roots.keys, ...forums}) {'id': id, 'title': roots[id] ?? id, 'kind': forums.contains(id) ? 'forum' : 'chat'},
  ];
}

@JsonEnum(fieldRename: FieldRename.snake)
enum ThreadState { working, needsInput, done, stopped }

@Freezed(toJson: false)
abstract class Room with _$Room {
  const Room._();
  const factory Room({
    required String id,
    required String title,
    required String? forum,
    required String? version,
    required List<String> tags,
    @Default(false) bool readOnly,

    /// Whether there is a place to write. Buttons in messages work without it.
    @Default(true) bool input,
    @Default(0) int activity,
    @JsonKey(readValue: _status) required String? status,
    @Default(0) int lastReply,
    required int? readSeq,
    @Default(0) int unreadCount,

    /// The one piece of work that [status] is about.
    String? thread,

    /// Set on the thread of handed-over work, see [RoomDirectory.threads].
    @JsonKey(unknownEnumValue: ThreadState.done) ThreadState? state,
    String? ai,
    DateTime? startedAt,
    DateTime? updatedAt,

    /// Put away by the owner or by itself. Null on a hub that cannot do it.
    bool? archived,
  }) = _Room;
  factory Room.fromJson(Map<String, dynamic> json) => _$RoomFromJson(json);
  bool get typing => status != null;
}

@Freezed(toJson: false)
abstract class Channel with _$Channel {
  const factory Channel(String id, String title, {@JsonKey(name: 'kind', fromJson: _forum) required bool isForum}) = _Channel;
  factory Channel.fromJson(Map<String, dynamic> json) => _$ChannelFromJson(json);
}

/// A picture is either one of the provided icons ([name]) or an uploaded [file].
typedef ChannelIcon = ({String? name, String? file, String? type});
typedef ChannelLook = ({String? title, ChannelIcon? icon});

ChannelIcon? parseIcon(Object? json) => switch (json) {
  {'name': final String name} => (name: name, file: null, type: null),
  {'file': final String file, 'type': final String type} => (name: null, file: file, type: type),
  _ => null,
};
/// One of the owner's own icons: uploaded in the app or brought by an extension.
typedef OwnIcon = ({ChannelIcon icon, List<({String id, String title})> usedBy});

List<OwnIcon> readIcons(Object? rows) => [
  if (rows is List)
    for (final row in rows)
      if (parseIcon(row) case final icon? when icon.file != null)
        (
          icon: icon,
          usedBy: [
            for (final c in row['usedBy'] as List? ?? const []) (id: c['id'] as String, title: c['title'] as String),
          ],
        ),
];
Map<String, ChannelLook>? _readLooks(Object? json) => json is! Map
    ? null
    : {
        for (final e in json.entries)
          if (e.value case final Map look)
            e.key as String: (title: look['title'] is String ? look['title'] as String : null, icon: parseIcon(look['icon'])),
      };

@Freezed(toJson: false)
abstract class RoomDirectory with _$RoomDirectory {
  /// [threads] are the conversations with work that was handed over. They are no channels.
  /// [looks] holds the sidebar's own names and pictures. Null on a hub that cannot save them.
  const factory RoomDirectory(
    List<Room> rooms,
    @JsonKey(readValue: _readChannels) List<Channel> channels, {
    @JsonKey(fromJson: _readLooks) Map<String, ChannelLook>? looks,
    @Default([]) List<Room> threads,
  }) = _RoomDirectory;
  factory RoomDirectory.fromJson(Map<String, dynamic> json) => _$RoomDirectoryFromJson(json);
}

@Freezed(toJson: false)
abstract class ChatMessage with _$ChatMessage {
  const ChatMessage._();
  const factory ChatMessage({
    required int seq,
    required String id,
    @JsonKey(name: 'channelId') required String room,
    required String text,
    required String author,
    @JsonKey(name: 'timestamp') required DateTime at,
    @JsonKey(name: 'deliveredAt', fromJson: _delivered) required bool delivered,
    @Default(false) bool edited,
    @Default(false) bool closed,
    required Json? question,
    required Json? login,

    /// The A2UI surface the hub built for this message. It is the only one in a
    /// conversation that takes input. Null on older hubs.
    required Json? input,
    required String? answer,
    required String? replyTo,
    required String? replyPreview,
    @Default([]) List<String> ownerReactions,
    required List<String> reactions,
    @JsonKey(name: 'attachments') required List<Json> files,
    @Default([]) List<Json> blocks,
    @Default([]) List<Json> htmlCards,

    /// Set on what was said in a voice call, and on the lines that begin and end one.
    @JsonKey(name: 'call') CallMark? spoken,

    /// What the assistant gave the work to do. Only in a thread.
    @Default(false) bool order,

    /// What the work did, one line each. Only in a thread.
    @Default([]) List<String> steps,

    /// The work this message is about, with `id` and `title`.
    @Default([]) List<Json> works,
  }) = _ChatMessage;
  factory ChatMessage.fromJson(Map<String, dynamic> json) => _$ChatMessageFromJson(json);
  bool get mine => author == 'owner' && !order;
  String get preview => text.isNotEmpty ? text : fileLabels(files).firstOrNull ?? '첨부 파일';
}

enum CallKind { turn, start, end }

@Freezed(toJson: false)
abstract class CallMark with _$CallMark {
  const factory CallMark({
    required String id,
    @JsonKey(unknownEnumValue: CallKind.turn) required CallKind kind,

    /// How long the call was. Only on its end.
    int? seconds,

    /// The owner spoke on before the answer was over.
    @Default(false) bool interrupted,
  }) = _CallMark;
  factory CallMark.fromJson(Map<String, dynamic> json) => _$CallMarkFromJson(json);
}

typedef MessagePage = ({List<ChatMessage> messages, int? more});

abstract interface class Conversations {
  Future<RoomDirectory> directory();
  Future<MessagePage> messages(String room, {int? before});
  Future<void> action(String room, String command, Json data, {List<PlatformFile> files = const []});
}

/// Reuse a rendered room only for a matching directory revision.
abstract interface class RecentRooms {
  MessagePage? cachedMessages(String room, String version);
  Future<MessagePage> latestMessages(String room, String version);
}

abstract interface class OwnerReads {
  Future<void> markRead(String room, int seq);
}
