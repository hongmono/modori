// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'tasks.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_CheckSummary _$CheckSummaryFromJson(Map<String, dynamic> json) =>
    _CheckSummary(
      state: $enumDecode(_$SummaryStateEnumMap, json['state']),
      passed: (json['passed'] as num).toInt(),
      total: (json['total'] as num).toInt(),
    );

const _$SummaryStateEnumMap = {
  SummaryState.pass: 'pass',
  SummaryState.fail: 'fail',
  SummaryState.notRun: 'not_run',
  SummaryState.none: 'none',
};

_Task _$TaskFromJson(Map<String, dynamic> json) => _Task(
  id: json['id'] as String,
  title: json['title'] as String,
  state: $enumDecode(_$TaskStateEnumMap, json['state']),
  needsInput: json['needsInput'] as bool,
  link: json['link'] as String?,
  lastActivityAt: json['lastActivityAt'] == null
      ? null
      : DateTime.parse(json['lastActivityAt'] as String),
  check: CheckSummary.fromJson(json['check'] as Map<String, dynamic>),
);

const _$TaskStateEnumMap = {
  TaskState.active: 'active',
  TaskState.later: 'later',
  TaskState.done: 'done',
};

_DoneCheck _$DoneCheckFromJson(Map<String, dynamic> json) => _DoneCheck(
  what: json['what'] as String,
  manual: _manual(json['kind'] as String?),
  cmd: json['cmd'] as String?,
  status: $enumDecode(_$CheckStatusEnumMap, json['status']),
);

const _$CheckStatusEnumMap = {
  CheckStatus.pass: 'pass',
  CheckStatus.fail: 'fail',
  CheckStatus.unverified: 'unverified',
  CheckStatus.notRun: 'not_run',
};

_TaskActivity _$TaskActivityFromJson(Map<String, dynamic> json) =>
    _TaskActivity(
      at: DateTime.parse(json['at'] as String),
      needsInput: _needsInput(json['type'] as String?),
      outcome: json['outcome'] as String?,
    );

_TaskDetail _$TaskDetailFromJson(Map<String, dynamic> json) => _TaskDetail(
  task: Task.fromJson(_wholeTask(json, 'task') as Map<String, dynamic>),
  runIn: json['runIn'] as String?,
  checks: (json['checks'] as List<dynamic>)
      .map((e) => DoneCheck.fromJson(e as Map<String, dynamic>))
      .toList(),
  activity: (json['activity'] as List<dynamic>)
      .map((e) => TaskActivity.fromJson(e as Map<String, dynamic>))
      .toList(),
);

_SessionRequest _$SessionRequestFromJson(Map<String, dynamic> json) =>
    _SessionRequest(
      text: json['text'] as String,
      state: $enumDecode(
        _$SessionStateEnumMap,
        json['state'],
        unknownValue: SessionState.done,
      ),
    );

const _$SessionStateEnumMap = {
  SessionState.working: 'working',
  SessionState.needsInput: 'needs_input',
  SessionState.waiting: 'waiting',
  SessionState.stopped: 'stopped',
  SessionState.done: 'done',
};

_WorkOrigin _$WorkOriginFromJson(Map<String, dynamic> json) => _WorkOrigin(
  room: json['room'] as String,
  seq: (json['seq'] as num).toInt(),
  text: json['text'] as String? ?? '',
);

_WorkSession _$WorkSessionFromJson(Map<String, dynamic> json) => _WorkSession(
  id: json['id'] as String,
  title: json['title'] as String,
  progress: json['progress'] as String,
  sessionTitle: json['sessionTitle'] as String?,
  model: json['model'] as String?,
  pending: json['pending'] as bool? ?? false,
  requests:
      (json['requests'] as List<dynamic>?)
          ?.map((e) => SessionRequest.fromJson(e as Map<String, dynamic>))
          .toList() ??
      const [],
  steps:
      (json['steps'] as List<dynamic>?)?.map((e) => e as String).toList() ??
      const [],
  state: $enumDecode(
    _$SessionStateEnumMap,
    _state(json, 'state'),
    unknownValue: SessionState.working,
  ),
  source: json['source'] as String?,
  assignee: json['assignee'] as String?,
  assigneeName: json['assigneeName'] as String?,
  waitingOn: json['waitingOn'] as String?,
  progressAt: json['progressAt'] == null
      ? null
      : DateTime.parse(json['progressAt'] as String),
  stale: json['stale'] as bool? ?? false,
  own: json['own'] as bool? ?? false,
  thread: json['thread'] as bool? ?? false,
  origin: json['origin'] == null
      ? null
      : WorkOrigin.fromJson(json['origin'] as Map<String, dynamic>),
  startedAt: DateTime.parse(json['startedAt'] as String),
  turnStartedAt: json['turnStartedAt'] == null
      ? null
      : DateTime.parse(json['turnStartedAt'] as String),
  updatedAt: DateTime.parse(json['updatedAt'] as String),
  link: _link(json, 'link') == null
      ? null
      : Uri.parse(_link(json, 'link') as String),
);
