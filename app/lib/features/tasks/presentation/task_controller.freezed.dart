// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'task_controller.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$WorkState implements DiagnosticableTreeMixin {

 TaskScope get taskScope; String? get selectedTaskId; bool get showingSession; Set<String> get archivedIds; Set<String> get disconnected; String? get taskQuery; List<Task>? get tasks; List<WorkSession> get sessions; Map<String, TaskDetail> get details; String? get taskError; bool get sessionError; bool get loadingTasks; bool get loadingSessions;/// The hub has answered for handed-off work at least once since connecting.
 bool get sessionsRead;/// The phone's sheet of handed-over work is open.
 bool get handoffsOpen;/// The open detail was reached from the conversation, so going back leads there.
 bool get fromChat;
/// Create a copy of WorkState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$WorkStateCopyWith<WorkState> get copyWith => _$WorkStateCopyWithImpl<WorkState>(this as WorkState, _$identity);


@override
void debugFillProperties(DiagnosticPropertiesBuilder properties) {
  final _this = this as WorkState;
  properties
    ..add(DiagnosticsProperty('type', 'WorkState'))
    ..add(DiagnosticsProperty('taskScope', _this.taskScope))..add(DiagnosticsProperty('selectedTaskId', _this.selectedTaskId))..add(DiagnosticsProperty('showingSession', _this.showingSession))..add(DiagnosticsProperty('archivedIds', _this.archivedIds))..add(DiagnosticsProperty('disconnected', _this.disconnected))..add(DiagnosticsProperty('taskQuery', _this.taskQuery))..add(DiagnosticsProperty('tasks', _this.tasks))..add(DiagnosticsProperty('sessions', _this.sessions))..add(DiagnosticsProperty('details', _this.details))..add(DiagnosticsProperty('taskError', _this.taskError))..add(DiagnosticsProperty('sessionError', _this.sessionError))..add(DiagnosticsProperty('loadingTasks', _this.loadingTasks))..add(DiagnosticsProperty('loadingSessions', _this.loadingSessions))..add(DiagnosticsProperty('sessionsRead', _this.sessionsRead))..add(DiagnosticsProperty('handoffsOpen', _this.handoffsOpen))..add(DiagnosticsProperty('fromChat', _this.fromChat));
}

@override
bool operator ==(Object other) {
  final _this = this as WorkState;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is WorkState&&(identical(other.taskScope, _this.taskScope) || other.taskScope == _this.taskScope)&&(identical(other.selectedTaskId, _this.selectedTaskId) || other.selectedTaskId == _this.selectedTaskId)&&(identical(other.showingSession, _this.showingSession) || other.showingSession == _this.showingSession)&&const DeepCollectionEquality().equals(other.archivedIds, _this.archivedIds)&&const DeepCollectionEquality().equals(other.disconnected, _this.disconnected)&&(identical(other.taskQuery, _this.taskQuery) || other.taskQuery == _this.taskQuery)&&const DeepCollectionEquality().equals(other.tasks, _this.tasks)&&const DeepCollectionEquality().equals(other.sessions, _this.sessions)&&const DeepCollectionEquality().equals(other.details, _this.details)&&(identical(other.taskError, _this.taskError) || other.taskError == _this.taskError)&&(identical(other.sessionError, _this.sessionError) || other.sessionError == _this.sessionError)&&(identical(other.loadingTasks, _this.loadingTasks) || other.loadingTasks == _this.loadingTasks)&&(identical(other.loadingSessions, _this.loadingSessions) || other.loadingSessions == _this.loadingSessions)&&(identical(other.sessionsRead, _this.sessionsRead) || other.sessionsRead == _this.sessionsRead)&&(identical(other.handoffsOpen, _this.handoffsOpen) || other.handoffsOpen == _this.handoffsOpen)&&(identical(other.fromChat, _this.fromChat) || other.fromChat == _this.fromChat));
}


@override
int get hashCode {
  final _this = this as WorkState;
  return Object.hash(runtimeType,_this.taskScope,_this.selectedTaskId,_this.showingSession,const DeepCollectionEquality().hash(_this.archivedIds),const DeepCollectionEquality().hash(_this.disconnected),_this.taskQuery,const DeepCollectionEquality().hash(_this.tasks),const DeepCollectionEquality().hash(_this.sessions),const DeepCollectionEquality().hash(_this.details),_this.taskError,_this.sessionError,_this.loadingTasks,_this.loadingSessions,_this.sessionsRead,_this.handoffsOpen,_this.fromChat);
}

@override
String toString({ DiagnosticLevel minLevel = DiagnosticLevel.info }) {
  final _this = this as WorkState;
  return 'WorkState(taskScope: ${_this.taskScope}, selectedTaskId: ${_this.selectedTaskId}, showingSession: ${_this.showingSession}, archivedIds: ${_this.archivedIds}, disconnected: ${_this.disconnected}, taskQuery: ${_this.taskQuery}, tasks: ${_this.tasks}, sessions: ${_this.sessions}, details: ${_this.details}, taskError: ${_this.taskError}, sessionError: ${_this.sessionError}, loadingTasks: ${_this.loadingTasks}, loadingSessions: ${_this.loadingSessions}, sessionsRead: ${_this.sessionsRead}, handoffsOpen: ${_this.handoffsOpen}, fromChat: ${_this.fromChat})';
}


}

/// @nodoc
abstract mixin class $WorkStateCopyWith<$Res>  {
  factory $WorkStateCopyWith(WorkState value, $Res Function(WorkState) _then) = _$WorkStateCopyWithImpl;
@useResult
$Res call({
 TaskScope taskScope, String? selectedTaskId, bool showingSession, Set<String> archivedIds, Set<String> disconnected, String? taskQuery, List<Task>? tasks, List<WorkSession> sessions, Map<String, TaskDetail> details, String? taskError, bool sessionError, bool loadingTasks, bool loadingSessions, bool sessionsRead, bool handoffsOpen, bool fromChat
});




}
/// @nodoc
class _$WorkStateCopyWithImpl<$Res>
    implements $WorkStateCopyWith<$Res> {
  _$WorkStateCopyWithImpl(this._self, this._then);

  final WorkState _self;
  final $Res Function(WorkState) _then;

/// Create a copy of WorkState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? taskScope = null,Object? selectedTaskId = freezed,Object? showingSession = null,Object? archivedIds = null,Object? disconnected = null,Object? taskQuery = freezed,Object? tasks = freezed,Object? sessions = null,Object? details = null,Object? taskError = freezed,Object? sessionError = null,Object? loadingTasks = null,Object? loadingSessions = null,Object? sessionsRead = null,Object? handoffsOpen = null,Object? fromChat = null,}) {
  return _then(WorkState(
taskScope: null == taskScope ? _self.taskScope : taskScope // ignore: cast_nullable_to_non_nullable
as TaskScope,selectedTaskId: freezed == selectedTaskId ? _self.selectedTaskId : selectedTaskId // ignore: cast_nullable_to_non_nullable
as String?,showingSession: null == showingSession ? _self.showingSession : showingSession // ignore: cast_nullable_to_non_nullable
as bool,archivedIds: null == archivedIds ? _self.archivedIds : archivedIds // ignore: cast_nullable_to_non_nullable
as Set<String>,disconnected: null == disconnected ? _self.disconnected : disconnected // ignore: cast_nullable_to_non_nullable
as Set<String>,taskQuery: freezed == taskQuery ? _self.taskQuery : taskQuery // ignore: cast_nullable_to_non_nullable
as String?,tasks: freezed == tasks ? _self.tasks : tasks // ignore: cast_nullable_to_non_nullable
as List<Task>?,sessions: null == sessions ? _self.sessions : sessions // ignore: cast_nullable_to_non_nullable
as List<WorkSession>,details: null == details ? _self.details : details // ignore: cast_nullable_to_non_nullable
as Map<String, TaskDetail>,taskError: freezed == taskError ? _self.taskError : taskError // ignore: cast_nullable_to_non_nullable
as String?,sessionError: null == sessionError ? _self.sessionError : sessionError // ignore: cast_nullable_to_non_nullable
as bool,loadingTasks: null == loadingTasks ? _self.loadingTasks : loadingTasks // ignore: cast_nullable_to_non_nullable
as bool,loadingSessions: null == loadingSessions ? _self.loadingSessions : loadingSessions // ignore: cast_nullable_to_non_nullable
as bool,sessionsRead: null == sessionsRead ? _self.sessionsRead : sessionsRead // ignore: cast_nullable_to_non_nullable
as bool,handoffsOpen: null == handoffsOpen ? _self.handoffsOpen : handoffsOpen // ignore: cast_nullable_to_non_nullable
as bool,fromChat: null == fromChat ? _self.fromChat : fromChat // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [WorkState].
extension WorkStatePatterns on WorkState {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _WorkState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _WorkState() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _WorkState value)  $default,){
final _that = this;
switch (_that) {
case _WorkState():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _WorkState value)?  $default,){
final _that = this;
switch (_that) {
case _WorkState() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( TaskScope taskScope,  String? selectedTaskId,  bool showingSession,  Set<String> archivedIds,  Set<String> disconnected,  String? taskQuery,  List<Task>? tasks,  List<WorkSession> sessions,  Map<String, TaskDetail> details,  String? taskError,  bool sessionError,  bool loadingTasks,  bool loadingSessions,  bool sessionsRead,  bool handoffsOpen,  bool fromChat)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _WorkState() when $default != null:
return $default(_that.taskScope,_that.selectedTaskId,_that.showingSession,_that.archivedIds,_that.disconnected,_that.taskQuery,_that.tasks,_that.sessions,_that.details,_that.taskError,_that.sessionError,_that.loadingTasks,_that.loadingSessions,_that.sessionsRead,_that.handoffsOpen,_that.fromChat);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( TaskScope taskScope,  String? selectedTaskId,  bool showingSession,  Set<String> archivedIds,  Set<String> disconnected,  String? taskQuery,  List<Task>? tasks,  List<WorkSession> sessions,  Map<String, TaskDetail> details,  String? taskError,  bool sessionError,  bool loadingTasks,  bool loadingSessions,  bool sessionsRead,  bool handoffsOpen,  bool fromChat)  $default,) {final _that = this;
switch (_that) {
case _WorkState():
return $default(_that.taskScope,_that.selectedTaskId,_that.showingSession,_that.archivedIds,_that.disconnected,_that.taskQuery,_that.tasks,_that.sessions,_that.details,_that.taskError,_that.sessionError,_that.loadingTasks,_that.loadingSessions,_that.sessionsRead,_that.handoffsOpen,_that.fromChat);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( TaskScope taskScope,  String? selectedTaskId,  bool showingSession,  Set<String> archivedIds,  Set<String> disconnected,  String? taskQuery,  List<Task>? tasks,  List<WorkSession> sessions,  Map<String, TaskDetail> details,  String? taskError,  bool sessionError,  bool loadingTasks,  bool loadingSessions,  bool sessionsRead,  bool handoffsOpen,  bool fromChat)?  $default,) {final _that = this;
switch (_that) {
case _WorkState() when $default != null:
return $default(_that.taskScope,_that.selectedTaskId,_that.showingSession,_that.archivedIds,_that.disconnected,_that.taskQuery,_that.tasks,_that.sessions,_that.details,_that.taskError,_that.sessionError,_that.loadingTasks,_that.loadingSessions,_that.sessionsRead,_that.handoffsOpen,_that.fromChat);case _:
  return null;

}
}

}

/// @nodoc


class _WorkState extends WorkState with DiagnosticableTreeMixin {
  const _WorkState({this.taskScope = TaskScope.all, this.selectedTaskId, this.showingSession = false,  Set<String> archivedIds = const {},  Set<String> disconnected = const {}, this.taskQuery,  List<Task>? tasks,  List<WorkSession> sessions = const [],  Map<String, TaskDetail> details = const {}, this.taskError, this.sessionError = false, this.loadingTasks = false, this.loadingSessions = false, this.sessionsRead = false, this.handoffsOpen = false, this.fromChat = false}): _archivedIds = archivedIds,_disconnected = disconnected,_tasks = tasks,_sessions = sessions,_details = details,super._();
  

@override@JsonKey() final  TaskScope taskScope;
@override final  String? selectedTaskId;
@override@JsonKey() final  bool showingSession;
 final  Set<String> _archivedIds;
@override@JsonKey() Set<String> get archivedIds {
  if (_archivedIds is EqualUnmodifiableSetView) return _archivedIds;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableSetView(_archivedIds);
}

 final  Set<String> _disconnected;
@override@JsonKey() Set<String> get disconnected {
  if (_disconnected is EqualUnmodifiableSetView) return _disconnected;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableSetView(_disconnected);
}

@override final  String? taskQuery;
 final  List<Task>? _tasks;
@override List<Task>? get tasks {
  final value = _tasks;
  if (value == null) return null;
  if (_tasks is EqualUnmodifiableListView) return _tasks;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(value);
}

 final  List<WorkSession> _sessions;
@override@JsonKey() List<WorkSession> get sessions {
  if (_sessions is EqualUnmodifiableListView) return _sessions;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_sessions);
}

 final  Map<String, TaskDetail> _details;
@override@JsonKey() Map<String, TaskDetail> get details {
  if (_details is EqualUnmodifiableMapView) return _details;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_details);
}

@override final  String? taskError;
@override@JsonKey() final  bool sessionError;
@override@JsonKey() final  bool loadingTasks;
@override@JsonKey() final  bool loadingSessions;
/// The hub has answered for handed-off work at least once since connecting.
@override@JsonKey() final  bool sessionsRead;
/// The phone's sheet of handed-over work is open.
@override@JsonKey() final  bool handoffsOpen;
/// The open detail was reached from the conversation, so going back leads there.
@override@JsonKey() final  bool fromChat;

/// Create a copy of WorkState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$WorkStateCopyWith<_WorkState> get copyWith => __$WorkStateCopyWithImpl<_WorkState>(this, _$identity);


@override
void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    properties
    ..add(DiagnosticsProperty('type', 'WorkState'))
    ..add(DiagnosticsProperty('taskScope', taskScope))..add(DiagnosticsProperty('selectedTaskId', selectedTaskId))..add(DiagnosticsProperty('showingSession', showingSession))..add(DiagnosticsProperty('archivedIds', archivedIds))..add(DiagnosticsProperty('disconnected', disconnected))..add(DiagnosticsProperty('taskQuery', taskQuery))..add(DiagnosticsProperty('tasks', tasks))..add(DiagnosticsProperty('sessions', sessions))..add(DiagnosticsProperty('details', details))..add(DiagnosticsProperty('taskError', taskError))..add(DiagnosticsProperty('sessionError', sessionError))..add(DiagnosticsProperty('loadingTasks', loadingTasks))..add(DiagnosticsProperty('loadingSessions', loadingSessions))..add(DiagnosticsProperty('sessionsRead', sessionsRead))..add(DiagnosticsProperty('handoffsOpen', handoffsOpen))..add(DiagnosticsProperty('fromChat', fromChat));
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _WorkState&&(identical(other.taskScope, taskScope) || other.taskScope == taskScope)&&(identical(other.selectedTaskId, selectedTaskId) || other.selectedTaskId == selectedTaskId)&&(identical(other.showingSession, showingSession) || other.showingSession == showingSession)&&const DeepCollectionEquality().equals(other.archivedIds, _archivedIds)&&const DeepCollectionEquality().equals(other.disconnected, _disconnected)&&(identical(other.taskQuery, taskQuery) || other.taskQuery == taskQuery)&&const DeepCollectionEquality().equals(other.tasks, _tasks)&&const DeepCollectionEquality().equals(other.sessions, _sessions)&&const DeepCollectionEquality().equals(other.details, _details)&&(identical(other.taskError, taskError) || other.taskError == taskError)&&(identical(other.sessionError, sessionError) || other.sessionError == sessionError)&&(identical(other.loadingTasks, loadingTasks) || other.loadingTasks == loadingTasks)&&(identical(other.loadingSessions, loadingSessions) || other.loadingSessions == loadingSessions)&&(identical(other.sessionsRead, sessionsRead) || other.sessionsRead == sessionsRead)&&(identical(other.handoffsOpen, handoffsOpen) || other.handoffsOpen == handoffsOpen)&&(identical(other.fromChat, fromChat) || other.fromChat == fromChat));
}


@override
int get hashCode {
    return Object.hash(runtimeType,taskScope,selectedTaskId,showingSession,const DeepCollectionEquality().hash(_archivedIds),const DeepCollectionEquality().hash(_disconnected),taskQuery,const DeepCollectionEquality().hash(_tasks),const DeepCollectionEquality().hash(_sessions),const DeepCollectionEquality().hash(_details),taskError,sessionError,loadingTasks,loadingSessions,sessionsRead,handoffsOpen,fromChat);
}

@override
String toString({ DiagnosticLevel minLevel = DiagnosticLevel.info }) {
    return 'WorkState(taskScope: $taskScope, selectedTaskId: $selectedTaskId, showingSession: $showingSession, archivedIds: $archivedIds, disconnected: $disconnected, taskQuery: $taskQuery, tasks: $tasks, sessions: $sessions, details: $details, taskError: $taskError, sessionError: $sessionError, loadingTasks: $loadingTasks, loadingSessions: $loadingSessions, sessionsRead: $sessionsRead, handoffsOpen: $handoffsOpen, fromChat: $fromChat)';
}


}

/// @nodoc
abstract mixin class _$WorkStateCopyWith<$Res> implements $WorkStateCopyWith<$Res> {
  factory _$WorkStateCopyWith(_WorkState value, $Res Function(_WorkState) _then) = __$WorkStateCopyWithImpl;
@override @useResult
$Res call({
 TaskScope taskScope, String? selectedTaskId, bool showingSession, Set<String> archivedIds, Set<String> disconnected, String? taskQuery, List<Task>? tasks, List<WorkSession> sessions, Map<String, TaskDetail> details, String? taskError, bool sessionError, bool loadingTasks, bool loadingSessions, bool sessionsRead, bool handoffsOpen, bool fromChat
});




}
/// @nodoc
class __$WorkStateCopyWithImpl<$Res>
    implements _$WorkStateCopyWith<$Res> {
  __$WorkStateCopyWithImpl(this._self, this._then);

  final _WorkState _self;
  final $Res Function(_WorkState) _then;

/// Create a copy of WorkState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? taskScope = null,Object? selectedTaskId = freezed,Object? showingSession = null,Object? archivedIds = null,Object? disconnected = null,Object? taskQuery = freezed,Object? tasks = freezed,Object? sessions = null,Object? details = null,Object? taskError = freezed,Object? sessionError = null,Object? loadingTasks = null,Object? loadingSessions = null,Object? sessionsRead = null,Object? handoffsOpen = null,Object? fromChat = null,}) {
  return _then(_WorkState(
taskScope: null == taskScope ? _self.taskScope : taskScope // ignore: cast_nullable_to_non_nullable
as TaskScope,selectedTaskId: freezed == selectedTaskId ? _self.selectedTaskId : selectedTaskId // ignore: cast_nullable_to_non_nullable
as String?,showingSession: null == showingSession ? _self.showingSession : showingSession // ignore: cast_nullable_to_non_nullable
as bool,archivedIds: null == archivedIds ? _self._archivedIds : archivedIds // ignore: cast_nullable_to_non_nullable
as Set<String>,disconnected: null == disconnected ? _self._disconnected : disconnected // ignore: cast_nullable_to_non_nullable
as Set<String>,taskQuery: freezed == taskQuery ? _self.taskQuery : taskQuery // ignore: cast_nullable_to_non_nullable
as String?,tasks: freezed == tasks ? _self._tasks : tasks // ignore: cast_nullable_to_non_nullable
as List<Task>?,sessions: null == sessions ? _self._sessions : sessions // ignore: cast_nullable_to_non_nullable
as List<WorkSession>,details: null == details ? _self._details : details // ignore: cast_nullable_to_non_nullable
as Map<String, TaskDetail>,taskError: freezed == taskError ? _self.taskError : taskError // ignore: cast_nullable_to_non_nullable
as String?,sessionError: null == sessionError ? _self.sessionError : sessionError // ignore: cast_nullable_to_non_nullable
as bool,loadingTasks: null == loadingTasks ? _self.loadingTasks : loadingTasks // ignore: cast_nullable_to_non_nullable
as bool,loadingSessions: null == loadingSessions ? _self.loadingSessions : loadingSessions // ignore: cast_nullable_to_non_nullable
as bool,sessionsRead: null == sessionsRead ? _self.sessionsRead : sessionsRead // ignore: cast_nullable_to_non_nullable
as bool,handoffsOpen: null == handoffsOpen ? _self.handoffsOpen : handoffsOpen // ignore: cast_nullable_to_non_nullable
as bool,fromChat: null == fromChat ? _self.fromChat : fromChat // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

// dart format on
