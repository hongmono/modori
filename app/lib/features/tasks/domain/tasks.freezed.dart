// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'tasks.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$CheckSummary {

 SummaryState get state; int get passed; int get total;
/// Create a copy of CheckSummary
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CheckSummaryCopyWith<CheckSummary> get copyWith => _$CheckSummaryCopyWithImpl<CheckSummary>(this as CheckSummary, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as CheckSummary;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CheckSummary&&(identical(other.state, _this.state) || other.state == _this.state)&&(identical(other.passed, _this.passed) || other.passed == _this.passed)&&(identical(other.total, _this.total) || other.total == _this.total));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as CheckSummary;
  return Object.hash(runtimeType,_this.state,_this.passed,_this.total);
}

@override
String toString() {
  final _this = this as CheckSummary;
  return 'CheckSummary(state: ${_this.state}, passed: ${_this.passed}, total: ${_this.total})';
}


}

/// @nodoc
abstract mixin class $CheckSummaryCopyWith<$Res>  {
  factory $CheckSummaryCopyWith(CheckSummary value, $Res Function(CheckSummary) _then) = _$CheckSummaryCopyWithImpl;
@useResult
$Res call({
 SummaryState state, int passed, int total
});




}
/// @nodoc
class _$CheckSummaryCopyWithImpl<$Res>
    implements $CheckSummaryCopyWith<$Res> {
  _$CheckSummaryCopyWithImpl(this._self, this._then);

  final CheckSummary _self;
  final $Res Function(CheckSummary) _then;

/// Create a copy of CheckSummary
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? state = null,Object? passed = null,Object? total = null,}) {
  return _then(CheckSummary(
state: null == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as SummaryState,passed: null == passed ? _self.passed : passed // ignore: cast_nullable_to_non_nullable
as int,total: null == total ? _self.total : total // ignore: cast_nullable_to_non_nullable
as int,
  ));
}

}


/// Adds pattern-matching-related methods to [CheckSummary].
extension CheckSummaryPatterns on CheckSummary {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _CheckSummary value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _CheckSummary() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _CheckSummary value)  $default,){
final _that = this;
switch (_that) {
case _CheckSummary():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _CheckSummary value)?  $default,){
final _that = this;
switch (_that) {
case _CheckSummary() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( SummaryState state,  int passed,  int total)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _CheckSummary() when $default != null:
return $default(_that.state,_that.passed,_that.total);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( SummaryState state,  int passed,  int total)  $default,) {final _that = this;
switch (_that) {
case _CheckSummary():
return $default(_that.state,_that.passed,_that.total);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( SummaryState state,  int passed,  int total)?  $default,) {final _that = this;
switch (_that) {
case _CheckSummary() when $default != null:
return $default(_that.state,_that.passed,_that.total);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _CheckSummary implements CheckSummary {
  const _CheckSummary({required this.state, required this.passed, required this.total});
  factory _CheckSummary.fromJson(Map<String, dynamic> json) => _$CheckSummaryFromJson(json);

@override final  SummaryState state;
@override final  int passed;
@override final  int total;

/// Create a copy of CheckSummary
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$CheckSummaryCopyWith<_CheckSummary> get copyWith => __$CheckSummaryCopyWithImpl<_CheckSummary>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _CheckSummary&&(identical(other.state, state) || other.state == state)&&(identical(other.passed, passed) || other.passed == passed)&&(identical(other.total, total) || other.total == total));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,state,passed,total);
}

@override
String toString() {
    return 'CheckSummary(state: $state, passed: $passed, total: $total)';
}


}

/// @nodoc
abstract mixin class _$CheckSummaryCopyWith<$Res> implements $CheckSummaryCopyWith<$Res> {
  factory _$CheckSummaryCopyWith(_CheckSummary value, $Res Function(_CheckSummary) _then) = __$CheckSummaryCopyWithImpl;
@override @useResult
$Res call({
 SummaryState state, int passed, int total
});




}
/// @nodoc
class __$CheckSummaryCopyWithImpl<$Res>
    implements _$CheckSummaryCopyWith<$Res> {
  __$CheckSummaryCopyWithImpl(this._self, this._then);

  final _CheckSummary _self;
  final $Res Function(_CheckSummary) _then;

/// Create a copy of CheckSummary
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? state = null,Object? passed = null,Object? total = null,}) {
  return _then(_CheckSummary(
state: null == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as SummaryState,passed: null == passed ? _self.passed : passed // ignore: cast_nullable_to_non_nullable
as int,total: null == total ? _self.total : total // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}


/// @nodoc
mixin _$Task {

 String get id; String get title; TaskState get state; bool get needsInput; String? get link; DateTime? get lastActivityAt; CheckSummary get check;
/// Create a copy of Task
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TaskCopyWith<Task> get copyWith => _$TaskCopyWithImpl<Task>(this as Task, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as Task;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Task&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.title, _this.title) || other.title == _this.title)&&(identical(other.state, _this.state) || other.state == _this.state)&&(identical(other.needsInput, _this.needsInput) || other.needsInput == _this.needsInput)&&(identical(other.link, _this.link) || other.link == _this.link)&&(identical(other.lastActivityAt, _this.lastActivityAt) || other.lastActivityAt == _this.lastActivityAt)&&(identical(other.check, _this.check) || other.check == _this.check));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as Task;
  return Object.hash(runtimeType,_this.id,_this.title,_this.state,_this.needsInput,_this.link,_this.lastActivityAt,_this.check);
}

@override
String toString() {
  final _this = this as Task;
  return 'Task(id: ${_this.id}, title: ${_this.title}, state: ${_this.state}, needsInput: ${_this.needsInput}, link: ${_this.link}, lastActivityAt: ${_this.lastActivityAt}, check: ${_this.check})';
}


}

/// @nodoc
abstract mixin class $TaskCopyWith<$Res>  {
  factory $TaskCopyWith(Task value, $Res Function(Task) _then) = _$TaskCopyWithImpl;
@useResult
$Res call({
 String id, String title, TaskState state, bool needsInput, String? link, DateTime? lastActivityAt, CheckSummary check
});


$CheckSummaryCopyWith<$Res> get check;

}
/// @nodoc
class _$TaskCopyWithImpl<$Res>
    implements $TaskCopyWith<$Res> {
  _$TaskCopyWithImpl(this._self, this._then);

  final Task _self;
  final $Res Function(Task) _then;

/// Create a copy of Task
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? title = null,Object? state = null,Object? needsInput = null,Object? link = freezed,Object? lastActivityAt = freezed,Object? check = null,}) {
  return _then(Task(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,state: null == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as TaskState,needsInput: null == needsInput ? _self.needsInput : needsInput // ignore: cast_nullable_to_non_nullable
as bool,link: freezed == link ? _self.link : link // ignore: cast_nullable_to_non_nullable
as String?,lastActivityAt: freezed == lastActivityAt ? _self.lastActivityAt : lastActivityAt // ignore: cast_nullable_to_non_nullable
as DateTime?,check: null == check ? _self.check : check // ignore: cast_nullable_to_non_nullable
as CheckSummary,
  ));
}
/// Create a copy of Task
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$CheckSummaryCopyWith<$Res> get check {
  
  return $CheckSummaryCopyWith<$Res>(_self.check, (value) {
    return _then(_self.copyWith(check: value));
  });
}
}


/// Adds pattern-matching-related methods to [Task].
extension TaskPatterns on Task {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Task value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Task() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Task value)  $default,){
final _that = this;
switch (_that) {
case _Task():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Task value)?  $default,){
final _that = this;
switch (_that) {
case _Task() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String title,  TaskState state,  bool needsInput,  String? link,  DateTime? lastActivityAt,  CheckSummary check)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Task() when $default != null:
return $default(_that.id,_that.title,_that.state,_that.needsInput,_that.link,_that.lastActivityAt,_that.check);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String title,  TaskState state,  bool needsInput,  String? link,  DateTime? lastActivityAt,  CheckSummary check)  $default,) {final _that = this;
switch (_that) {
case _Task():
return $default(_that.id,_that.title,_that.state,_that.needsInput,_that.link,_that.lastActivityAt,_that.check);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String title,  TaskState state,  bool needsInput,  String? link,  DateTime? lastActivityAt,  CheckSummary check)?  $default,) {final _that = this;
switch (_that) {
case _Task() when $default != null:
return $default(_that.id,_that.title,_that.state,_that.needsInput,_that.link,_that.lastActivityAt,_that.check);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _Task implements Task {
  const _Task({required this.id, required this.title, required this.state, required this.needsInput, required this.link, required this.lastActivityAt, required this.check});
  factory _Task.fromJson(Map<String, dynamic> json) => _$TaskFromJson(json);

@override final  String id;
@override final  String title;
@override final  TaskState state;
@override final  bool needsInput;
@override final  String? link;
@override final  DateTime? lastActivityAt;
@override final  CheckSummary check;

/// Create a copy of Task
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$TaskCopyWith<_Task> get copyWith => __$TaskCopyWithImpl<_Task>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Task&&(identical(other.id, id) || other.id == id)&&(identical(other.title, title) || other.title == title)&&(identical(other.state, state) || other.state == state)&&(identical(other.needsInput, needsInput) || other.needsInput == needsInput)&&(identical(other.link, link) || other.link == link)&&(identical(other.lastActivityAt, lastActivityAt) || other.lastActivityAt == lastActivityAt)&&(identical(other.check, check) || other.check == check));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,id,title,state,needsInput,link,lastActivityAt,check);
}

@override
String toString() {
    return 'Task(id: $id, title: $title, state: $state, needsInput: $needsInput, link: $link, lastActivityAt: $lastActivityAt, check: $check)';
}


}

/// @nodoc
abstract mixin class _$TaskCopyWith<$Res> implements $TaskCopyWith<$Res> {
  factory _$TaskCopyWith(_Task value, $Res Function(_Task) _then) = __$TaskCopyWithImpl;
@override @useResult
$Res call({
 String id, String title, TaskState state, bool needsInput, String? link, DateTime? lastActivityAt, CheckSummary check
});


@override $CheckSummaryCopyWith<$Res> get check;

}
/// @nodoc
class __$TaskCopyWithImpl<$Res>
    implements _$TaskCopyWith<$Res> {
  __$TaskCopyWithImpl(this._self, this._then);

  final _Task _self;
  final $Res Function(_Task) _then;

/// Create a copy of Task
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? title = null,Object? state = null,Object? needsInput = null,Object? link = freezed,Object? lastActivityAt = freezed,Object? check = null,}) {
  return _then(_Task(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,state: null == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as TaskState,needsInput: null == needsInput ? _self.needsInput : needsInput // ignore: cast_nullable_to_non_nullable
as bool,link: freezed == link ? _self.link : link // ignore: cast_nullable_to_non_nullable
as String?,lastActivityAt: freezed == lastActivityAt ? _self.lastActivityAt : lastActivityAt // ignore: cast_nullable_to_non_nullable
as DateTime?,check: null == check ? _self.check : check // ignore: cast_nullable_to_non_nullable
as CheckSummary,
  ));
}

/// Create a copy of Task
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$CheckSummaryCopyWith<$Res> get check {
  
  return $CheckSummaryCopyWith<$Res>(_self.check, (value) {
    return _then(_self.copyWith(check: value));
  });
}
}


/// @nodoc
mixin _$DoneCheck {

 String get what;@JsonKey(name: 'kind', fromJson: _manual) bool get manual; String? get cmd; CheckStatus get status;
/// Create a copy of DoneCheck
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$DoneCheckCopyWith<DoneCheck> get copyWith => _$DoneCheckCopyWithImpl<DoneCheck>(this as DoneCheck, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as DoneCheck;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is DoneCheck&&(identical(other.what, _this.what) || other.what == _this.what)&&(identical(other.manual, _this.manual) || other.manual == _this.manual)&&(identical(other.cmd, _this.cmd) || other.cmd == _this.cmd)&&(identical(other.status, _this.status) || other.status == _this.status));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as DoneCheck;
  return Object.hash(runtimeType,_this.what,_this.manual,_this.cmd,_this.status);
}

@override
String toString() {
  final _this = this as DoneCheck;
  return 'DoneCheck(what: ${_this.what}, manual: ${_this.manual}, cmd: ${_this.cmd}, status: ${_this.status})';
}


}

/// @nodoc
abstract mixin class $DoneCheckCopyWith<$Res>  {
  factory $DoneCheckCopyWith(DoneCheck value, $Res Function(DoneCheck) _then) = _$DoneCheckCopyWithImpl;
@useResult
$Res call({
 String what,@JsonKey(name: 'kind', fromJson: _manual) bool manual, String? cmd, CheckStatus status
});




}
/// @nodoc
class _$DoneCheckCopyWithImpl<$Res>
    implements $DoneCheckCopyWith<$Res> {
  _$DoneCheckCopyWithImpl(this._self, this._then);

  final DoneCheck _self;
  final $Res Function(DoneCheck) _then;

/// Create a copy of DoneCheck
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? what = null,Object? manual = null,Object? cmd = freezed,Object? status = null,}) {
  return _then(DoneCheck(
what: null == what ? _self.what : what // ignore: cast_nullable_to_non_nullable
as String,manual: null == manual ? _self.manual : manual // ignore: cast_nullable_to_non_nullable
as bool,cmd: freezed == cmd ? _self.cmd : cmd // ignore: cast_nullable_to_non_nullable
as String?,status: null == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as CheckStatus,
  ));
}

}


/// Adds pattern-matching-related methods to [DoneCheck].
extension DoneCheckPatterns on DoneCheck {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _DoneCheck value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _DoneCheck() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _DoneCheck value)  $default,){
final _that = this;
switch (_that) {
case _DoneCheck():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _DoneCheck value)?  $default,){
final _that = this;
switch (_that) {
case _DoneCheck() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String what, @JsonKey(name: 'kind', fromJson: _manual)  bool manual,  String? cmd,  CheckStatus status)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _DoneCheck() when $default != null:
return $default(_that.what,_that.manual,_that.cmd,_that.status);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String what, @JsonKey(name: 'kind', fromJson: _manual)  bool manual,  String? cmd,  CheckStatus status)  $default,) {final _that = this;
switch (_that) {
case _DoneCheck():
return $default(_that.what,_that.manual,_that.cmd,_that.status);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String what, @JsonKey(name: 'kind', fromJson: _manual)  bool manual,  String? cmd,  CheckStatus status)?  $default,) {final _that = this;
switch (_that) {
case _DoneCheck() when $default != null:
return $default(_that.what,_that.manual,_that.cmd,_that.status);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _DoneCheck implements DoneCheck {
  const _DoneCheck({required this.what, @JsonKey(name: 'kind', fromJson: _manual) required this.manual, required this.cmd, required this.status});
  factory _DoneCheck.fromJson(Map<String, dynamic> json) => _$DoneCheckFromJson(json);

@override final  String what;
@override@JsonKey(name: 'kind', fromJson: _manual) final  bool manual;
@override final  String? cmd;
@override final  CheckStatus status;

/// Create a copy of DoneCheck
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$DoneCheckCopyWith<_DoneCheck> get copyWith => __$DoneCheckCopyWithImpl<_DoneCheck>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _DoneCheck&&(identical(other.what, what) || other.what == what)&&(identical(other.manual, manual) || other.manual == manual)&&(identical(other.cmd, cmd) || other.cmd == cmd)&&(identical(other.status, status) || other.status == status));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,what,manual,cmd,status);
}

@override
String toString() {
    return 'DoneCheck(what: $what, manual: $manual, cmd: $cmd, status: $status)';
}


}

/// @nodoc
abstract mixin class _$DoneCheckCopyWith<$Res> implements $DoneCheckCopyWith<$Res> {
  factory _$DoneCheckCopyWith(_DoneCheck value, $Res Function(_DoneCheck) _then) = __$DoneCheckCopyWithImpl;
@override @useResult
$Res call({
 String what,@JsonKey(name: 'kind', fromJson: _manual) bool manual, String? cmd, CheckStatus status
});




}
/// @nodoc
class __$DoneCheckCopyWithImpl<$Res>
    implements _$DoneCheckCopyWith<$Res> {
  __$DoneCheckCopyWithImpl(this._self, this._then);

  final _DoneCheck _self;
  final $Res Function(_DoneCheck) _then;

/// Create a copy of DoneCheck
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? what = null,Object? manual = null,Object? cmd = freezed,Object? status = null,}) {
  return _then(_DoneCheck(
what: null == what ? _self.what : what // ignore: cast_nullable_to_non_nullable
as String,manual: null == manual ? _self.manual : manual // ignore: cast_nullable_to_non_nullable
as bool,cmd: freezed == cmd ? _self.cmd : cmd // ignore: cast_nullable_to_non_nullable
as String?,status: null == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as CheckStatus,
  ));
}


}


/// @nodoc
mixin _$TaskActivity {

 DateTime get at;@JsonKey(name: 'type', fromJson: _needsInput) bool get needsInput; String? get outcome;
/// Create a copy of TaskActivity
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TaskActivityCopyWith<TaskActivity> get copyWith => _$TaskActivityCopyWithImpl<TaskActivity>(this as TaskActivity, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as TaskActivity;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TaskActivity&&(identical(other.at, _this.at) || other.at == _this.at)&&(identical(other.needsInput, _this.needsInput) || other.needsInput == _this.needsInput)&&(identical(other.outcome, _this.outcome) || other.outcome == _this.outcome));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as TaskActivity;
  return Object.hash(runtimeType,_this.at,_this.needsInput,_this.outcome);
}

@override
String toString() {
  final _this = this as TaskActivity;
  return 'TaskActivity(at: ${_this.at}, needsInput: ${_this.needsInput}, outcome: ${_this.outcome})';
}


}

/// @nodoc
abstract mixin class $TaskActivityCopyWith<$Res>  {
  factory $TaskActivityCopyWith(TaskActivity value, $Res Function(TaskActivity) _then) = _$TaskActivityCopyWithImpl;
@useResult
$Res call({
 DateTime at,@JsonKey(name: 'type', fromJson: _needsInput) bool needsInput, String? outcome
});




}
/// @nodoc
class _$TaskActivityCopyWithImpl<$Res>
    implements $TaskActivityCopyWith<$Res> {
  _$TaskActivityCopyWithImpl(this._self, this._then);

  final TaskActivity _self;
  final $Res Function(TaskActivity) _then;

/// Create a copy of TaskActivity
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? at = null,Object? needsInput = null,Object? outcome = freezed,}) {
  return _then(TaskActivity(
at: null == at ? _self.at : at // ignore: cast_nullable_to_non_nullable
as DateTime,needsInput: null == needsInput ? _self.needsInput : needsInput // ignore: cast_nullable_to_non_nullable
as bool,outcome: freezed == outcome ? _self.outcome : outcome // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [TaskActivity].
extension TaskActivityPatterns on TaskActivity {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _TaskActivity value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _TaskActivity() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _TaskActivity value)  $default,){
final _that = this;
switch (_that) {
case _TaskActivity():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _TaskActivity value)?  $default,){
final _that = this;
switch (_that) {
case _TaskActivity() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( DateTime at, @JsonKey(name: 'type', fromJson: _needsInput)  bool needsInput,  String? outcome)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _TaskActivity() when $default != null:
return $default(_that.at,_that.needsInput,_that.outcome);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( DateTime at, @JsonKey(name: 'type', fromJson: _needsInput)  bool needsInput,  String? outcome)  $default,) {final _that = this;
switch (_that) {
case _TaskActivity():
return $default(_that.at,_that.needsInput,_that.outcome);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( DateTime at, @JsonKey(name: 'type', fromJson: _needsInput)  bool needsInput,  String? outcome)?  $default,) {final _that = this;
switch (_that) {
case _TaskActivity() when $default != null:
return $default(_that.at,_that.needsInput,_that.outcome);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _TaskActivity implements TaskActivity {
  const _TaskActivity({required this.at, @JsonKey(name: 'type', fromJson: _needsInput) required this.needsInput, required this.outcome});
  factory _TaskActivity.fromJson(Map<String, dynamic> json) => _$TaskActivityFromJson(json);

@override final  DateTime at;
@override@JsonKey(name: 'type', fromJson: _needsInput) final  bool needsInput;
@override final  String? outcome;

/// Create a copy of TaskActivity
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$TaskActivityCopyWith<_TaskActivity> get copyWith => __$TaskActivityCopyWithImpl<_TaskActivity>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _TaskActivity&&(identical(other.at, at) || other.at == at)&&(identical(other.needsInput, needsInput) || other.needsInput == needsInput)&&(identical(other.outcome, outcome) || other.outcome == outcome));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,at,needsInput,outcome);
}

@override
String toString() {
    return 'TaskActivity(at: $at, needsInput: $needsInput, outcome: $outcome)';
}


}

/// @nodoc
abstract mixin class _$TaskActivityCopyWith<$Res> implements $TaskActivityCopyWith<$Res> {
  factory _$TaskActivityCopyWith(_TaskActivity value, $Res Function(_TaskActivity) _then) = __$TaskActivityCopyWithImpl;
@override @useResult
$Res call({
 DateTime at,@JsonKey(name: 'type', fromJson: _needsInput) bool needsInput, String? outcome
});




}
/// @nodoc
class __$TaskActivityCopyWithImpl<$Res>
    implements _$TaskActivityCopyWith<$Res> {
  __$TaskActivityCopyWithImpl(this._self, this._then);

  final _TaskActivity _self;
  final $Res Function(_TaskActivity) _then;

/// Create a copy of TaskActivity
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? at = null,Object? needsInput = null,Object? outcome = freezed,}) {
  return _then(_TaskActivity(
at: null == at ? _self.at : at // ignore: cast_nullable_to_non_nullable
as DateTime,needsInput: null == needsInput ? _self.needsInput : needsInput // ignore: cast_nullable_to_non_nullable
as bool,outcome: freezed == outcome ? _self.outcome : outcome // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}


/// @nodoc
mixin _$TaskDetail {

@JsonKey(readValue: _wholeTask) Task get task; String? get runIn; List<DoneCheck> get checks; List<TaskActivity> get activity;
/// Create a copy of TaskDetail
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TaskDetailCopyWith<TaskDetail> get copyWith => _$TaskDetailCopyWithImpl<TaskDetail>(this as TaskDetail, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as TaskDetail;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TaskDetail&&(identical(other.task, _this.task) || other.task == _this.task)&&(identical(other.runIn, _this.runIn) || other.runIn == _this.runIn)&&const DeepCollectionEquality().equals(other.checks, _this.checks)&&const DeepCollectionEquality().equals(other.activity, _this.activity));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as TaskDetail;
  return Object.hash(runtimeType,_this.task,_this.runIn,const DeepCollectionEquality().hash(_this.checks),const DeepCollectionEquality().hash(_this.activity));
}

@override
String toString() {
  final _this = this as TaskDetail;
  return 'TaskDetail(task: ${_this.task}, runIn: ${_this.runIn}, checks: ${_this.checks}, activity: ${_this.activity})';
}


}

/// @nodoc
abstract mixin class $TaskDetailCopyWith<$Res>  {
  factory $TaskDetailCopyWith(TaskDetail value, $Res Function(TaskDetail) _then) = _$TaskDetailCopyWithImpl;
@useResult
$Res call({
@JsonKey(readValue: _wholeTask) Task task, String? runIn, List<DoneCheck> checks, List<TaskActivity> activity
});


$TaskCopyWith<$Res> get task;

}
/// @nodoc
class _$TaskDetailCopyWithImpl<$Res>
    implements $TaskDetailCopyWith<$Res> {
  _$TaskDetailCopyWithImpl(this._self, this._then);

  final TaskDetail _self;
  final $Res Function(TaskDetail) _then;

/// Create a copy of TaskDetail
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? task = null,Object? runIn = freezed,Object? checks = null,Object? activity = null,}) {
  return _then(TaskDetail(
task: null == task ? _self.task : task // ignore: cast_nullable_to_non_nullable
as Task,runIn: freezed == runIn ? _self.runIn : runIn // ignore: cast_nullable_to_non_nullable
as String?,checks: null == checks ? _self.checks : checks // ignore: cast_nullable_to_non_nullable
as List<DoneCheck>,activity: null == activity ? _self.activity : activity // ignore: cast_nullable_to_non_nullable
as List<TaskActivity>,
  ));
}
/// Create a copy of TaskDetail
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$TaskCopyWith<$Res> get task {
  
  return $TaskCopyWith<$Res>(_self.task, (value) {
    return _then(_self.copyWith(task: value));
  });
}
}


/// Adds pattern-matching-related methods to [TaskDetail].
extension TaskDetailPatterns on TaskDetail {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _TaskDetail value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _TaskDetail() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _TaskDetail value)  $default,){
final _that = this;
switch (_that) {
case _TaskDetail():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _TaskDetail value)?  $default,){
final _that = this;
switch (_that) {
case _TaskDetail() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function(@JsonKey(readValue: _wholeTask)  Task task,  String? runIn,  List<DoneCheck> checks,  List<TaskActivity> activity)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _TaskDetail() when $default != null:
return $default(_that.task,_that.runIn,_that.checks,_that.activity);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function(@JsonKey(readValue: _wholeTask)  Task task,  String? runIn,  List<DoneCheck> checks,  List<TaskActivity> activity)  $default,) {final _that = this;
switch (_that) {
case _TaskDetail():
return $default(_that.task,_that.runIn,_that.checks,_that.activity);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function(@JsonKey(readValue: _wholeTask)  Task task,  String? runIn,  List<DoneCheck> checks,  List<TaskActivity> activity)?  $default,) {final _that = this;
switch (_that) {
case _TaskDetail() when $default != null:
return $default(_that.task,_that.runIn,_that.checks,_that.activity);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _TaskDetail implements TaskDetail {
  const _TaskDetail({@JsonKey(readValue: _wholeTask) required this.task, required this.runIn, required  List<DoneCheck> checks, required  List<TaskActivity> activity}): _checks = checks,_activity = activity;
  factory _TaskDetail.fromJson(Map<String, dynamic> json) => _$TaskDetailFromJson(json);

@override@JsonKey(readValue: _wholeTask) final  Task task;
@override final  String? runIn;
 final  List<DoneCheck> _checks;
@override List<DoneCheck> get checks {
  if (_checks is EqualUnmodifiableListView) return _checks;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_checks);
}

 final  List<TaskActivity> _activity;
@override List<TaskActivity> get activity {
  if (_activity is EqualUnmodifiableListView) return _activity;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_activity);
}


/// Create a copy of TaskDetail
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$TaskDetailCopyWith<_TaskDetail> get copyWith => __$TaskDetailCopyWithImpl<_TaskDetail>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _TaskDetail&&(identical(other.task, task) || other.task == task)&&(identical(other.runIn, runIn) || other.runIn == runIn)&&const DeepCollectionEquality().equals(other.checks, _checks)&&const DeepCollectionEquality().equals(other.activity, _activity));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,task,runIn,const DeepCollectionEquality().hash(_checks),const DeepCollectionEquality().hash(_activity));
}

@override
String toString() {
    return 'TaskDetail(task: $task, runIn: $runIn, checks: $checks, activity: $activity)';
}


}

/// @nodoc
abstract mixin class _$TaskDetailCopyWith<$Res> implements $TaskDetailCopyWith<$Res> {
  factory _$TaskDetailCopyWith(_TaskDetail value, $Res Function(_TaskDetail) _then) = __$TaskDetailCopyWithImpl;
@override @useResult
$Res call({
@JsonKey(readValue: _wholeTask) Task task, String? runIn, List<DoneCheck> checks, List<TaskActivity> activity
});


@override $TaskCopyWith<$Res> get task;

}
/// @nodoc
class __$TaskDetailCopyWithImpl<$Res>
    implements _$TaskDetailCopyWith<$Res> {
  __$TaskDetailCopyWithImpl(this._self, this._then);

  final _TaskDetail _self;
  final $Res Function(_TaskDetail) _then;

/// Create a copy of TaskDetail
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? task = null,Object? runIn = freezed,Object? checks = null,Object? activity = null,}) {
  return _then(_TaskDetail(
task: null == task ? _self.task : task // ignore: cast_nullable_to_non_nullable
as Task,runIn: freezed == runIn ? _self.runIn : runIn // ignore: cast_nullable_to_non_nullable
as String?,checks: null == checks ? _self._checks : checks // ignore: cast_nullable_to_non_nullable
as List<DoneCheck>,activity: null == activity ? _self._activity : activity // ignore: cast_nullable_to_non_nullable
as List<TaskActivity>,
  ));
}

/// Create a copy of TaskDetail
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$TaskCopyWith<$Res> get task {
  
  return $TaskCopyWith<$Res>(_self.task, (value) {
    return _then(_self.copyWith(task: value));
  });
}
}


/// @nodoc
mixin _$SessionRequest {

 String get text;@JsonKey(unknownEnumValue: SessionState.done) SessionState get state;
/// Create a copy of SessionRequest
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SessionRequestCopyWith<SessionRequest> get copyWith => _$SessionRequestCopyWithImpl<SessionRequest>(this as SessionRequest, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as SessionRequest;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is SessionRequest&&(identical(other.text, _this.text) || other.text == _this.text)&&(identical(other.state, _this.state) || other.state == _this.state));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as SessionRequest;
  return Object.hash(runtimeType,_this.text,_this.state);
}

@override
String toString() {
  final _this = this as SessionRequest;
  return 'SessionRequest(text: ${_this.text}, state: ${_this.state})';
}


}

/// @nodoc
abstract mixin class $SessionRequestCopyWith<$Res>  {
  factory $SessionRequestCopyWith(SessionRequest value, $Res Function(SessionRequest) _then) = _$SessionRequestCopyWithImpl;
@useResult
$Res call({
 String text,@JsonKey(unknownEnumValue: SessionState.done) SessionState state
});




}
/// @nodoc
class _$SessionRequestCopyWithImpl<$Res>
    implements $SessionRequestCopyWith<$Res> {
  _$SessionRequestCopyWithImpl(this._self, this._then);

  final SessionRequest _self;
  final $Res Function(SessionRequest) _then;

/// Create a copy of SessionRequest
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? text = null,Object? state = null,}) {
  return _then(SessionRequest(
text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,state: null == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as SessionState,
  ));
}

}


/// Adds pattern-matching-related methods to [SessionRequest].
extension SessionRequestPatterns on SessionRequest {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _SessionRequest value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _SessionRequest() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _SessionRequest value)  $default,){
final _that = this;
switch (_that) {
case _SessionRequest():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _SessionRequest value)?  $default,){
final _that = this;
switch (_that) {
case _SessionRequest() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String text, @JsonKey(unknownEnumValue: SessionState.done)  SessionState state)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _SessionRequest() when $default != null:
return $default(_that.text,_that.state);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String text, @JsonKey(unknownEnumValue: SessionState.done)  SessionState state)  $default,) {final _that = this;
switch (_that) {
case _SessionRequest():
return $default(_that.text,_that.state);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String text, @JsonKey(unknownEnumValue: SessionState.done)  SessionState state)?  $default,) {final _that = this;
switch (_that) {
case _SessionRequest() when $default != null:
return $default(_that.text,_that.state);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _SessionRequest implements SessionRequest {
  const _SessionRequest({required this.text, @JsonKey(unknownEnumValue: SessionState.done) required this.state});
  factory _SessionRequest.fromJson(Map<String, dynamic> json) => _$SessionRequestFromJson(json);

@override final  String text;
@override@JsonKey(unknownEnumValue: SessionState.done) final  SessionState state;

/// Create a copy of SessionRequest
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$SessionRequestCopyWith<_SessionRequest> get copyWith => __$SessionRequestCopyWithImpl<_SessionRequest>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _SessionRequest&&(identical(other.text, text) || other.text == text)&&(identical(other.state, state) || other.state == state));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,text,state);
}

@override
String toString() {
    return 'SessionRequest(text: $text, state: $state)';
}


}

/// @nodoc
abstract mixin class _$SessionRequestCopyWith<$Res> implements $SessionRequestCopyWith<$Res> {
  factory _$SessionRequestCopyWith(_SessionRequest value, $Res Function(_SessionRequest) _then) = __$SessionRequestCopyWithImpl;
@override @useResult
$Res call({
 String text,@JsonKey(unknownEnumValue: SessionState.done) SessionState state
});




}
/// @nodoc
class __$SessionRequestCopyWithImpl<$Res>
    implements _$SessionRequestCopyWith<$Res> {
  __$SessionRequestCopyWithImpl(this._self, this._then);

  final _SessionRequest _self;
  final $Res Function(_SessionRequest) _then;

/// Create a copy of SessionRequest
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? text = null,Object? state = null,}) {
  return _then(_SessionRequest(
text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,state: null == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as SessionState,
  ));
}


}


/// @nodoc
mixin _$WorkOrigin {

 String get room; int get seq; String get text;
/// Create a copy of WorkOrigin
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$WorkOriginCopyWith<WorkOrigin> get copyWith => _$WorkOriginCopyWithImpl<WorkOrigin>(this as WorkOrigin, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as WorkOrigin;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is WorkOrigin&&(identical(other.room, _this.room) || other.room == _this.room)&&(identical(other.seq, _this.seq) || other.seq == _this.seq)&&(identical(other.text, _this.text) || other.text == _this.text));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as WorkOrigin;
  return Object.hash(runtimeType,_this.room,_this.seq,_this.text);
}

@override
String toString() {
  final _this = this as WorkOrigin;
  return 'WorkOrigin(room: ${_this.room}, seq: ${_this.seq}, text: ${_this.text})';
}


}

/// @nodoc
abstract mixin class $WorkOriginCopyWith<$Res>  {
  factory $WorkOriginCopyWith(WorkOrigin value, $Res Function(WorkOrigin) _then) = _$WorkOriginCopyWithImpl;
@useResult
$Res call({
 String room, int seq, String text
});




}
/// @nodoc
class _$WorkOriginCopyWithImpl<$Res>
    implements $WorkOriginCopyWith<$Res> {
  _$WorkOriginCopyWithImpl(this._self, this._then);

  final WorkOrigin _self;
  final $Res Function(WorkOrigin) _then;

/// Create a copy of WorkOrigin
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? room = null,Object? seq = null,Object? text = null,}) {
  return _then(WorkOrigin(
room: null == room ? _self.room : room // ignore: cast_nullable_to_non_nullable
as String,seq: null == seq ? _self.seq : seq // ignore: cast_nullable_to_non_nullable
as int,text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [WorkOrigin].
extension WorkOriginPatterns on WorkOrigin {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _WorkOrigin value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _WorkOrigin() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _WorkOrigin value)  $default,){
final _that = this;
switch (_that) {
case _WorkOrigin():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _WorkOrigin value)?  $default,){
final _that = this;
switch (_that) {
case _WorkOrigin() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String room,  int seq,  String text)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _WorkOrigin() when $default != null:
return $default(_that.room,_that.seq,_that.text);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String room,  int seq,  String text)  $default,) {final _that = this;
switch (_that) {
case _WorkOrigin():
return $default(_that.room,_that.seq,_that.text);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String room,  int seq,  String text)?  $default,) {final _that = this;
switch (_that) {
case _WorkOrigin() when $default != null:
return $default(_that.room,_that.seq,_that.text);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _WorkOrigin implements WorkOrigin {
  const _WorkOrigin({required this.room, required this.seq, this.text = ''});
  factory _WorkOrigin.fromJson(Map<String, dynamic> json) => _$WorkOriginFromJson(json);

@override final  String room;
@override final  int seq;
@override@JsonKey() final  String text;

/// Create a copy of WorkOrigin
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$WorkOriginCopyWith<_WorkOrigin> get copyWith => __$WorkOriginCopyWithImpl<_WorkOrigin>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _WorkOrigin&&(identical(other.room, room) || other.room == room)&&(identical(other.seq, seq) || other.seq == seq)&&(identical(other.text, text) || other.text == text));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,room,seq,text);
}

@override
String toString() {
    return 'WorkOrigin(room: $room, seq: $seq, text: $text)';
}


}

/// @nodoc
abstract mixin class _$WorkOriginCopyWith<$Res> implements $WorkOriginCopyWith<$Res> {
  factory _$WorkOriginCopyWith(_WorkOrigin value, $Res Function(_WorkOrigin) _then) = __$WorkOriginCopyWithImpl;
@override @useResult
$Res call({
 String room, int seq, String text
});




}
/// @nodoc
class __$WorkOriginCopyWithImpl<$Res>
    implements _$WorkOriginCopyWith<$Res> {
  __$WorkOriginCopyWithImpl(this._self, this._then);

  final _WorkOrigin _self;
  final $Res Function(_WorkOrigin) _then;

/// Create a copy of WorkOrigin
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? room = null,Object? seq = null,Object? text = null,}) {
  return _then(_WorkOrigin(
room: null == room ? _self.room : room // ignore: cast_nullable_to_non_nullable
as String,seq: null == seq ? _self.seq : seq // ignore: cast_nullable_to_non_nullable
as int,text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}


/// @nodoc
mixin _$WorkSession {

 String get id; String get title; String get progress; String? get sessionTitle; String? get model; bool get pending; List<SessionRequest> get requests; List<String> get steps;@JsonKey(readValue: _state, unknownEnumValue: SessionState.working) SessionState get state;/// Where the work is, in the words of whoever wrote the row. The app knows no tool.
 String? get source;/// Who has the work, as a short id such as helper. Provisional.
 String? get assignee;/// The name to show for [assignee], such as 도우미. Provisional.
 String? get assigneeName;/// Who or what it waits for.
 String? get waitingOn;/// When [progress] was last checked, and whether that is too long ago to believe.
 DateTime? get progressAt; bool get stale;/// The assistant does this itself.
 bool get own;/// It has a conversation of its own, which the owner opens and puts away.
 bool get thread; WorkOrigin? get origin; DateTime get startedAt;/// When the current or last turn began. A session can take many turns, and
/// its own start says nothing about the work going on now. Null when nobody knows.
 DateTime? get turnStartedAt; DateTime get updatedAt;@JsonKey(readValue: _link) Uri? get link;
/// Create a copy of WorkSession
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$WorkSessionCopyWith<WorkSession> get copyWith => _$WorkSessionCopyWithImpl<WorkSession>(this as WorkSession, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as WorkSession;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is WorkSession&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.title, _this.title) || other.title == _this.title)&&(identical(other.progress, _this.progress) || other.progress == _this.progress)&&(identical(other.sessionTitle, _this.sessionTitle) || other.sessionTitle == _this.sessionTitle)&&(identical(other.model, _this.model) || other.model == _this.model)&&(identical(other.pending, _this.pending) || other.pending == _this.pending)&&const DeepCollectionEquality().equals(other.requests, _this.requests)&&const DeepCollectionEquality().equals(other.steps, _this.steps)&&(identical(other.state, _this.state) || other.state == _this.state)&&(identical(other.source, _this.source) || other.source == _this.source)&&(identical(other.assignee, _this.assignee) || other.assignee == _this.assignee)&&(identical(other.assigneeName, _this.assigneeName) || other.assigneeName == _this.assigneeName)&&(identical(other.waitingOn, _this.waitingOn) || other.waitingOn == _this.waitingOn)&&(identical(other.progressAt, _this.progressAt) || other.progressAt == _this.progressAt)&&(identical(other.stale, _this.stale) || other.stale == _this.stale)&&(identical(other.own, _this.own) || other.own == _this.own)&&(identical(other.thread, _this.thread) || other.thread == _this.thread)&&(identical(other.origin, _this.origin) || other.origin == _this.origin)&&(identical(other.startedAt, _this.startedAt) || other.startedAt == _this.startedAt)&&(identical(other.turnStartedAt, _this.turnStartedAt) || other.turnStartedAt == _this.turnStartedAt)&&(identical(other.updatedAt, _this.updatedAt) || other.updatedAt == _this.updatedAt)&&(identical(other.link, _this.link) || other.link == _this.link));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as WorkSession;
  return Object.hashAll([runtimeType,_this.id,_this.title,_this.progress,_this.sessionTitle,_this.model,_this.pending,const DeepCollectionEquality().hash(_this.requests),const DeepCollectionEquality().hash(_this.steps),_this.state,_this.source,_this.assignee,_this.assigneeName,_this.waitingOn,_this.progressAt,_this.stale,_this.own,_this.thread,_this.origin,_this.startedAt,_this.turnStartedAt,_this.updatedAt,_this.link]);
}

@override
String toString() {
  final _this = this as WorkSession;
  return 'WorkSession(id: ${_this.id}, title: ${_this.title}, progress: ${_this.progress}, sessionTitle: ${_this.sessionTitle}, model: ${_this.model}, pending: ${_this.pending}, requests: ${_this.requests}, steps: ${_this.steps}, state: ${_this.state}, source: ${_this.source}, assignee: ${_this.assignee}, assigneeName: ${_this.assigneeName}, waitingOn: ${_this.waitingOn}, progressAt: ${_this.progressAt}, stale: ${_this.stale}, own: ${_this.own}, thread: ${_this.thread}, origin: ${_this.origin}, startedAt: ${_this.startedAt}, turnStartedAt: ${_this.turnStartedAt}, updatedAt: ${_this.updatedAt}, link: ${_this.link})';
}


}

/// @nodoc
abstract mixin class $WorkSessionCopyWith<$Res>  {
  factory $WorkSessionCopyWith(WorkSession value, $Res Function(WorkSession) _then) = _$WorkSessionCopyWithImpl;
@useResult
$Res call({
 String id, String title, String progress, String? sessionTitle, String? model, bool pending, List<SessionRequest> requests, List<String> steps,@JsonKey(readValue: _state, unknownEnumValue: SessionState.working) SessionState state, String? source, String? assignee, String? assigneeName, String? waitingOn, DateTime? progressAt, bool stale, bool own, bool thread, WorkOrigin? origin, DateTime startedAt, DateTime? turnStartedAt, DateTime updatedAt,@JsonKey(readValue: _link) Uri? link
});


$WorkOriginCopyWith<$Res>? get origin;

}
/// @nodoc
class _$WorkSessionCopyWithImpl<$Res>
    implements $WorkSessionCopyWith<$Res> {
  _$WorkSessionCopyWithImpl(this._self, this._then);

  final WorkSession _self;
  final $Res Function(WorkSession) _then;

/// Create a copy of WorkSession
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? title = null,Object? progress = null,Object? sessionTitle = freezed,Object? model = freezed,Object? pending = null,Object? requests = null,Object? steps = null,Object? state = null,Object? source = freezed,Object? assignee = freezed,Object? assigneeName = freezed,Object? waitingOn = freezed,Object? progressAt = freezed,Object? stale = null,Object? own = null,Object? thread = null,Object? origin = freezed,Object? startedAt = null,Object? turnStartedAt = freezed,Object? updatedAt = null,Object? link = freezed,}) {
  return _then(WorkSession(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,progress: null == progress ? _self.progress : progress // ignore: cast_nullable_to_non_nullable
as String,sessionTitle: freezed == sessionTitle ? _self.sessionTitle : sessionTitle // ignore: cast_nullable_to_non_nullable
as String?,model: freezed == model ? _self.model : model // ignore: cast_nullable_to_non_nullable
as String?,pending: null == pending ? _self.pending : pending // ignore: cast_nullable_to_non_nullable
as bool,requests: null == requests ? _self.requests : requests // ignore: cast_nullable_to_non_nullable
as List<SessionRequest>,steps: null == steps ? _self.steps : steps // ignore: cast_nullable_to_non_nullable
as List<String>,state: null == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as SessionState,source: freezed == source ? _self.source : source // ignore: cast_nullable_to_non_nullable
as String?,assignee: freezed == assignee ? _self.assignee : assignee // ignore: cast_nullable_to_non_nullable
as String?,assigneeName: freezed == assigneeName ? _self.assigneeName : assigneeName // ignore: cast_nullable_to_non_nullable
as String?,waitingOn: freezed == waitingOn ? _self.waitingOn : waitingOn // ignore: cast_nullable_to_non_nullable
as String?,progressAt: freezed == progressAt ? _self.progressAt : progressAt // ignore: cast_nullable_to_non_nullable
as DateTime?,stale: null == stale ? _self.stale : stale // ignore: cast_nullable_to_non_nullable
as bool,own: null == own ? _self.own : own // ignore: cast_nullable_to_non_nullable
as bool,thread: null == thread ? _self.thread : thread // ignore: cast_nullable_to_non_nullable
as bool,origin: freezed == origin ? _self.origin : origin // ignore: cast_nullable_to_non_nullable
as WorkOrigin?,startedAt: null == startedAt ? _self.startedAt : startedAt // ignore: cast_nullable_to_non_nullable
as DateTime,turnStartedAt: freezed == turnStartedAt ? _self.turnStartedAt : turnStartedAt // ignore: cast_nullable_to_non_nullable
as DateTime?,updatedAt: null == updatedAt ? _self.updatedAt : updatedAt // ignore: cast_nullable_to_non_nullable
as DateTime,link: freezed == link ? _self.link : link // ignore: cast_nullable_to_non_nullable
as Uri?,
  ));
}
/// Create a copy of WorkSession
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$WorkOriginCopyWith<$Res>? get origin {
    if (_self.origin == null) {
    return null;
  }

  return $WorkOriginCopyWith<$Res>(_self.origin!, (value) {
    return _then(_self.copyWith(origin: value));
  });
}
}


/// Adds pattern-matching-related methods to [WorkSession].
extension WorkSessionPatterns on WorkSession {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _WorkSession value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _WorkSession() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _WorkSession value)  $default,){
final _that = this;
switch (_that) {
case _WorkSession():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _WorkSession value)?  $default,){
final _that = this;
switch (_that) {
case _WorkSession() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String title,  String progress,  String? sessionTitle,  String? model,  bool pending,  List<SessionRequest> requests,  List<String> steps, @JsonKey(readValue: _state, unknownEnumValue: SessionState.working)  SessionState state,  String? source,  String? assignee,  String? assigneeName,  String? waitingOn,  DateTime? progressAt,  bool stale,  bool own,  bool thread,  WorkOrigin? origin,  DateTime startedAt,  DateTime? turnStartedAt,  DateTime updatedAt, @JsonKey(readValue: _link)  Uri? link)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _WorkSession() when $default != null:
return $default(_that.id,_that.title,_that.progress,_that.sessionTitle,_that.model,_that.pending,_that.requests,_that.steps,_that.state,_that.source,_that.assignee,_that.assigneeName,_that.waitingOn,_that.progressAt,_that.stale,_that.own,_that.thread,_that.origin,_that.startedAt,_that.turnStartedAt,_that.updatedAt,_that.link);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String title,  String progress,  String? sessionTitle,  String? model,  bool pending,  List<SessionRequest> requests,  List<String> steps, @JsonKey(readValue: _state, unknownEnumValue: SessionState.working)  SessionState state,  String? source,  String? assignee,  String? assigneeName,  String? waitingOn,  DateTime? progressAt,  bool stale,  bool own,  bool thread,  WorkOrigin? origin,  DateTime startedAt,  DateTime? turnStartedAt,  DateTime updatedAt, @JsonKey(readValue: _link)  Uri? link)  $default,) {final _that = this;
switch (_that) {
case _WorkSession():
return $default(_that.id,_that.title,_that.progress,_that.sessionTitle,_that.model,_that.pending,_that.requests,_that.steps,_that.state,_that.source,_that.assignee,_that.assigneeName,_that.waitingOn,_that.progressAt,_that.stale,_that.own,_that.thread,_that.origin,_that.startedAt,_that.turnStartedAt,_that.updatedAt,_that.link);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String title,  String progress,  String? sessionTitle,  String? model,  bool pending,  List<SessionRequest> requests,  List<String> steps, @JsonKey(readValue: _state, unknownEnumValue: SessionState.working)  SessionState state,  String? source,  String? assignee,  String? assigneeName,  String? waitingOn,  DateTime? progressAt,  bool stale,  bool own,  bool thread,  WorkOrigin? origin,  DateTime startedAt,  DateTime? turnStartedAt,  DateTime updatedAt, @JsonKey(readValue: _link)  Uri? link)?  $default,) {final _that = this;
switch (_that) {
case _WorkSession() when $default != null:
return $default(_that.id,_that.title,_that.progress,_that.sessionTitle,_that.model,_that.pending,_that.requests,_that.steps,_that.state,_that.source,_that.assignee,_that.assigneeName,_that.waitingOn,_that.progressAt,_that.stale,_that.own,_that.thread,_that.origin,_that.startedAt,_that.turnStartedAt,_that.updatedAt,_that.link);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _WorkSession extends WorkSession {
  const _WorkSession({required this.id, required this.title, required this.progress, required this.sessionTitle, this.model, this.pending = false,  List<SessionRequest> requests = const [],  List<String> steps = const [], @JsonKey(readValue: _state, unknownEnumValue: SessionState.working) required this.state, this.source, this.assignee, this.assigneeName, this.waitingOn, this.progressAt, this.stale = false, this.own = false, this.thread = false, this.origin, required this.startedAt, this.turnStartedAt, required this.updatedAt, @JsonKey(readValue: _link) required this.link}): _requests = requests,_steps = steps,super._();
  factory _WorkSession.fromJson(Map<String, dynamic> json) => _$WorkSessionFromJson(json);

@override final  String id;
@override final  String title;
@override final  String progress;
@override final  String? sessionTitle;
@override final  String? model;
@override@JsonKey() final  bool pending;
 final  List<SessionRequest> _requests;
@override@JsonKey() List<SessionRequest> get requests {
  if (_requests is EqualUnmodifiableListView) return _requests;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_requests);
}

 final  List<String> _steps;
@override@JsonKey() List<String> get steps {
  if (_steps is EqualUnmodifiableListView) return _steps;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_steps);
}

@override@JsonKey(readValue: _state, unknownEnumValue: SessionState.working) final  SessionState state;
/// Where the work is, in the words of whoever wrote the row. The app knows no tool.
@override final  String? source;
/// Who has the work, as a short id such as helper. Provisional.
@override final  String? assignee;
/// The name to show for [assignee], such as 도우미. Provisional.
@override final  String? assigneeName;
/// Who or what it waits for.
@override final  String? waitingOn;
/// When [progress] was last checked, and whether that is too long ago to believe.
@override final  DateTime? progressAt;
@override@JsonKey() final  bool stale;
/// The assistant does this itself.
@override@JsonKey() final  bool own;
/// It has a conversation of its own, which the owner opens and puts away.
@override@JsonKey() final  bool thread;
@override final  WorkOrigin? origin;
@override final  DateTime startedAt;
/// When the current or last turn began. A session can take many turns, and
/// its own start says nothing about the work going on now. Null when nobody knows.
@override final  DateTime? turnStartedAt;
@override final  DateTime updatedAt;
@override@JsonKey(readValue: _link) final  Uri? link;

/// Create a copy of WorkSession
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$WorkSessionCopyWith<_WorkSession> get copyWith => __$WorkSessionCopyWithImpl<_WorkSession>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _WorkSession&&(identical(other.id, id) || other.id == id)&&(identical(other.title, title) || other.title == title)&&(identical(other.progress, progress) || other.progress == progress)&&(identical(other.sessionTitle, sessionTitle) || other.sessionTitle == sessionTitle)&&(identical(other.model, model) || other.model == model)&&(identical(other.pending, pending) || other.pending == pending)&&const DeepCollectionEquality().equals(other.requests, _requests)&&const DeepCollectionEquality().equals(other.steps, _steps)&&(identical(other.state, state) || other.state == state)&&(identical(other.source, source) || other.source == source)&&(identical(other.assignee, assignee) || other.assignee == assignee)&&(identical(other.assigneeName, assigneeName) || other.assigneeName == assigneeName)&&(identical(other.waitingOn, waitingOn) || other.waitingOn == waitingOn)&&(identical(other.progressAt, progressAt) || other.progressAt == progressAt)&&(identical(other.stale, stale) || other.stale == stale)&&(identical(other.own, own) || other.own == own)&&(identical(other.thread, thread) || other.thread == thread)&&(identical(other.origin, origin) || other.origin == origin)&&(identical(other.startedAt, startedAt) || other.startedAt == startedAt)&&(identical(other.turnStartedAt, turnStartedAt) || other.turnStartedAt == turnStartedAt)&&(identical(other.updatedAt, updatedAt) || other.updatedAt == updatedAt)&&(identical(other.link, link) || other.link == link));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hashAll([runtimeType,id,title,progress,sessionTitle,model,pending,const DeepCollectionEquality().hash(_requests),const DeepCollectionEquality().hash(_steps),state,source,assignee,assigneeName,waitingOn,progressAt,stale,own,thread,origin,startedAt,turnStartedAt,updatedAt,link]);
}

@override
String toString() {
    return 'WorkSession(id: $id, title: $title, progress: $progress, sessionTitle: $sessionTitle, model: $model, pending: $pending, requests: $requests, steps: $steps, state: $state, source: $source, assignee: $assignee, assigneeName: $assigneeName, waitingOn: $waitingOn, progressAt: $progressAt, stale: $stale, own: $own, thread: $thread, origin: $origin, startedAt: $startedAt, turnStartedAt: $turnStartedAt, updatedAt: $updatedAt, link: $link)';
}


}

/// @nodoc
abstract mixin class _$WorkSessionCopyWith<$Res> implements $WorkSessionCopyWith<$Res> {
  factory _$WorkSessionCopyWith(_WorkSession value, $Res Function(_WorkSession) _then) = __$WorkSessionCopyWithImpl;
@override @useResult
$Res call({
 String id, String title, String progress, String? sessionTitle, String? model, bool pending, List<SessionRequest> requests, List<String> steps,@JsonKey(readValue: _state, unknownEnumValue: SessionState.working) SessionState state, String? source, String? assignee, String? assigneeName, String? waitingOn, DateTime? progressAt, bool stale, bool own, bool thread, WorkOrigin? origin, DateTime startedAt, DateTime? turnStartedAt, DateTime updatedAt,@JsonKey(readValue: _link) Uri? link
});


@override $WorkOriginCopyWith<$Res>? get origin;

}
/// @nodoc
class __$WorkSessionCopyWithImpl<$Res>
    implements _$WorkSessionCopyWith<$Res> {
  __$WorkSessionCopyWithImpl(this._self, this._then);

  final _WorkSession _self;
  final $Res Function(_WorkSession) _then;

/// Create a copy of WorkSession
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? title = null,Object? progress = null,Object? sessionTitle = freezed,Object? model = freezed,Object? pending = null,Object? requests = null,Object? steps = null,Object? state = null,Object? source = freezed,Object? assignee = freezed,Object? assigneeName = freezed,Object? waitingOn = freezed,Object? progressAt = freezed,Object? stale = null,Object? own = null,Object? thread = null,Object? origin = freezed,Object? startedAt = null,Object? turnStartedAt = freezed,Object? updatedAt = null,Object? link = freezed,}) {
  return _then(_WorkSession(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,progress: null == progress ? _self.progress : progress // ignore: cast_nullable_to_non_nullable
as String,sessionTitle: freezed == sessionTitle ? _self.sessionTitle : sessionTitle // ignore: cast_nullable_to_non_nullable
as String?,model: freezed == model ? _self.model : model // ignore: cast_nullable_to_non_nullable
as String?,pending: null == pending ? _self.pending : pending // ignore: cast_nullable_to_non_nullable
as bool,requests: null == requests ? _self._requests : requests // ignore: cast_nullable_to_non_nullable
as List<SessionRequest>,steps: null == steps ? _self._steps : steps // ignore: cast_nullable_to_non_nullable
as List<String>,state: null == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as SessionState,source: freezed == source ? _self.source : source // ignore: cast_nullable_to_non_nullable
as String?,assignee: freezed == assignee ? _self.assignee : assignee // ignore: cast_nullable_to_non_nullable
as String?,assigneeName: freezed == assigneeName ? _self.assigneeName : assigneeName // ignore: cast_nullable_to_non_nullable
as String?,waitingOn: freezed == waitingOn ? _self.waitingOn : waitingOn // ignore: cast_nullable_to_non_nullable
as String?,progressAt: freezed == progressAt ? _self.progressAt : progressAt // ignore: cast_nullable_to_non_nullable
as DateTime?,stale: null == stale ? _self.stale : stale // ignore: cast_nullable_to_non_nullable
as bool,own: null == own ? _self.own : own // ignore: cast_nullable_to_non_nullable
as bool,thread: null == thread ? _self.thread : thread // ignore: cast_nullable_to_non_nullable
as bool,origin: freezed == origin ? _self.origin : origin // ignore: cast_nullable_to_non_nullable
as WorkOrigin?,startedAt: null == startedAt ? _self.startedAt : startedAt // ignore: cast_nullable_to_non_nullable
as DateTime,turnStartedAt: freezed == turnStartedAt ? _self.turnStartedAt : turnStartedAt // ignore: cast_nullable_to_non_nullable
as DateTime?,updatedAt: null == updatedAt ? _self.updatedAt : updatedAt // ignore: cast_nullable_to_non_nullable
as DateTime,link: freezed == link ? _self.link : link // ignore: cast_nullable_to_non_nullable
as Uri?,
  ));
}

/// Create a copy of WorkSession
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$WorkOriginCopyWith<$Res>? get origin {
    if (_self.origin == null) {
    return null;
  }

  return $WorkOriginCopyWith<$Res>(_self.origin!, (value) {
    return _then(_self.copyWith(origin: value));
  });
}
}

// dart format on
