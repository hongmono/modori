import 'package:freezed_annotation/freezed_annotation.dart';

part 'tasks.freezed.dart';
part 'tasks.g.dart';

enum TaskState { active, later, done }

@JsonEnum(fieldRename: FieldRename.snake)
enum CheckStatus { pass, fail, unverified, notRun }

@JsonEnum(fieldRename: FieldRename.snake)
enum SummaryState { pass, fail, notRun, none }

@JsonEnum(fieldRename: FieldRename.snake)
enum SessionState { working, needsInput, waiting, stopped, done }

bool _manual(String? kind) => kind == 'manual';
bool _needsInput(String? type) => type == 'needs_input';
Object _wholeTask(Map json, String key) => json;
Object? _link(Map json, String key) => WorkSession.openable(json[key])?.toString();
// The hub gives `state` as earlier apps know it, and the exact one beside it.
Object? _state(Map json, String key) => json['status'] ?? json[key];

@Freezed(toJson: false)
abstract class CheckSummary with _$CheckSummary {
  const factory CheckSummary({required SummaryState state, required int passed, required int total}) = _CheckSummary;
  factory CheckSummary.fromJson(Map<String, dynamic> json) => _$CheckSummaryFromJson(json);
}

@Freezed(toJson: false)
abstract class Task with _$Task {
  const factory Task({
    required String id,
    required String title,
    required TaskState state,
    required bool needsInput,
    required String? link,
    required DateTime? lastActivityAt,
    required CheckSummary check,
  }) = _Task;
  factory Task.fromJson(Map<String, dynamic> json) => _$TaskFromJson(json);
}

@Freezed(toJson: false)
abstract class DoneCheck with _$DoneCheck {
  const factory DoneCheck({
    required String what,
    @JsonKey(name: 'kind', fromJson: _manual) required bool manual,
    required String? cmd,
    required CheckStatus status,
  }) = _DoneCheck;
  factory DoneCheck.fromJson(Map<String, dynamic> json) => _$DoneCheckFromJson(json);
}

@Freezed(toJson: false)
abstract class TaskActivity with _$TaskActivity {
  const factory TaskActivity({
    required DateTime at,
    @JsonKey(name: 'type', fromJson: _needsInput) required bool needsInput,
    required String? outcome,
  }) = _TaskActivity;
  factory TaskActivity.fromJson(Map<String, dynamic> json) => _$TaskActivityFromJson(json);
}

@Freezed(toJson: false)
abstract class TaskDetail with _$TaskDetail {
  const factory TaskDetail({
    @JsonKey(readValue: _wholeTask) required Task task,
    required String? runIn,
    required List<DoneCheck> checks,
    required List<TaskActivity> activity,
  }) = _TaskDetail;
  factory TaskDetail.fromJson(Map<String, dynamic> json) => _$TaskDetailFromJson(json);
}

@Freezed(toJson: false)
abstract class SessionRequest with _$SessionRequest {
  const factory SessionRequest({required String text, @JsonKey(unknownEnumValue: SessionState.done) required SessionState state}) = _SessionRequest;
  factory SessionRequest.fromJson(Map<String, dynamic> json) => _$SessionRequestFromJson(json);
}

/// The message that asked for the work.
@Freezed(toJson: false)
abstract class WorkOrigin with _$WorkOrigin {
  const factory WorkOrigin({required String room, required int seq, @Default('') String text}) = _WorkOrigin;
  factory WorkOrigin.fromJson(Map<String, dynamic> json) => _$WorkOriginFromJson(json);
}

@Freezed(toJson: false)
abstract class WorkSession with _$WorkSession {
  const WorkSession._();
  const factory WorkSession({
    required String id,
    required String title,
    required String progress,
    required String? sessionTitle,
    String? model,
    @Default(false) bool pending,
    @Default([]) List<SessionRequest> requests,
    @Default([]) List<String> steps,
    @JsonKey(readValue: _state, unknownEnumValue: SessionState.working) required SessionState state,

    /// Where the work is, in the words of whoever wrote the row. The app knows no tool.
    String? source,

    /// Who has the work, as a short id such as helper. Provisional.
    String? assignee,

    /// The name to show for [assignee], such as 도우미. Provisional.
    String? assigneeName,

    /// Who or what it waits for.
    String? waitingOn,

    /// When [progress] was last checked, and whether that is too long ago to believe.
    DateTime? progressAt,
    @Default(false) bool stale,

    /// The assistant does this itself.
    @Default(false) bool own,

    /// It has a conversation of its own, which the owner opens and puts away.
    @Default(false) bool thread,
    WorkOrigin? origin,
    required DateTime startedAt,

    /// When the current or last turn began. A session can take many turns, and
    /// its own start says nothing about the work going on now. Null when nobody knows.
    DateTime? turnStartedAt,
    required DateTime updatedAt,
    @JsonKey(readValue: _link) required Uri? link,
  }) = _WorkSession;
  factory WorkSession.fromJson(Map<String, dynamic> json) => _$WorkSessionFromJson(json);

  /// Only a web address can be opened from a row.
  static Uri? openable(String? raw) {
    final url = raw == null ? null : Uri.tryParse(raw);
    return url != null && url.scheme == 'https' && url.host.isNotEmpty && url.userInfo.isEmpty ? url : null;
  }
}

/// The chat message for what was written about [task], or for a new task. It is
/// plain text, so every hub and assistant takes it and the owner can read it.
String taskMessage(Task? task, String text) => task == null
    ? '[작업 추가] 새 작업으로 추가해 주세요.\n\n$text'
    : '[작업에 답하기] ${task.title.replaceAll(RegExp(r'\s+'), ' ').trim()}\n작업 id: ${task.id}\n\n$text';
