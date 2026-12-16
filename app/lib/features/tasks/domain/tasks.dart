import 'package:freezed_annotation/freezed_annotation.dart';

part 'tasks.freezed.dart';
part 'tasks.g.dart';

enum TaskState { active, later, done }

@JsonEnum(fieldRename: FieldRename.snake)
enum CheckStatus { pass, fail, unverified, notRun }

@JsonEnum(fieldRename: FieldRename.snake)
enum SummaryState { pass, fail, notRun, none }

@JsonEnum(fieldRename: FieldRename.snake)
enum SessionState { working, done, needsInput }

bool _manual(String? kind) => kind == 'manual';
bool _needsInput(String? type) => type == 'needs_input';
Object _wholeTask(Map json, String key) => json;
Object? _link(Map json, String key) => WorkSession.officialLink(json[key], json['id'])?.toString();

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
  const factory SessionRequest({required String text, required SessionState state}) = _SessionRequest;
  factory SessionRequest.fromJson(Map<String, dynamic> json) => _$SessionRequestFromJson(json);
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
    required SessionState state,
    required DateTime startedAt,
    required DateTime updatedAt,
    @JsonKey(readValue: _link) required Uri? link,
  }) = _WorkSession;
  factory WorkSession.fromJson(Map<String, dynamic> json) => _$WorkSessionFromJson(json);
  static Uri? officialLink(String? raw, String id) {
    final url = raw == null ? null : Uri.tryParse(raw);
    if (url == null ||
        url.scheme != 'https' ||
        url.host != 'app.t3.codes' ||
        url.hasPort ||
        url.userInfo.isNotEmpty ||
        url.hasQuery ||
        url.hasFragment) {
      return null;
    }
    final path = url.pathSegments;
    return path.length == 3 && path.first == 'threads' && path.last == id ? url : null;
  }
}
