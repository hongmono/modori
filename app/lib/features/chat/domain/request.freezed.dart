// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'request.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$AssistantRequest {

 String get id; DateTime get at; String get source; String get title; String get text; String? get thread; RequestState get state; String? get answer; DateTime? get answeredAt;
/// Create a copy of AssistantRequest
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AssistantRequestCopyWith<AssistantRequest> get copyWith => _$AssistantRequestCopyWithImpl<AssistantRequest>(this as AssistantRequest, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as AssistantRequest;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AssistantRequest&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.at, _this.at) || other.at == _this.at)&&(identical(other.source, _this.source) || other.source == _this.source)&&(identical(other.title, _this.title) || other.title == _this.title)&&(identical(other.text, _this.text) || other.text == _this.text)&&(identical(other.thread, _this.thread) || other.thread == _this.thread)&&(identical(other.state, _this.state) || other.state == _this.state)&&(identical(other.answer, _this.answer) || other.answer == _this.answer)&&(identical(other.answeredAt, _this.answeredAt) || other.answeredAt == _this.answeredAt));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as AssistantRequest;
  return Object.hash(runtimeType,_this.id,_this.at,_this.source,_this.title,_this.text,_this.thread,_this.state,_this.answer,_this.answeredAt);
}

@override
String toString() {
  final _this = this as AssistantRequest;
  return 'AssistantRequest(id: ${_this.id}, at: ${_this.at}, source: ${_this.source}, title: ${_this.title}, text: ${_this.text}, thread: ${_this.thread}, state: ${_this.state}, answer: ${_this.answer}, answeredAt: ${_this.answeredAt})';
}


}

/// @nodoc
abstract mixin class $AssistantRequestCopyWith<$Res>  {
  factory $AssistantRequestCopyWith(AssistantRequest value, $Res Function(AssistantRequest) _then) = _$AssistantRequestCopyWithImpl;
@useResult
$Res call({
 String id, DateTime at, String source, String title, String text, String? thread, RequestState state, String? answer, DateTime? answeredAt
});




}
/// @nodoc
class _$AssistantRequestCopyWithImpl<$Res>
    implements $AssistantRequestCopyWith<$Res> {
  _$AssistantRequestCopyWithImpl(this._self, this._then);

  final AssistantRequest _self;
  final $Res Function(AssistantRequest) _then;

/// Create a copy of AssistantRequest
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? at = null,Object? source = null,Object? title = null,Object? text = null,Object? thread = freezed,Object? state = null,Object? answer = freezed,Object? answeredAt = freezed,}) {
  return _then(AssistantRequest(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,at: null == at ? _self.at : at // ignore: cast_nullable_to_non_nullable
as DateTime,source: null == source ? _self.source : source // ignore: cast_nullable_to_non_nullable
as String,title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,thread: freezed == thread ? _self.thread : thread // ignore: cast_nullable_to_non_nullable
as String?,state: null == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as RequestState,answer: freezed == answer ? _self.answer : answer // ignore: cast_nullable_to_non_nullable
as String?,answeredAt: freezed == answeredAt ? _self.answeredAt : answeredAt // ignore: cast_nullable_to_non_nullable
as DateTime?,
  ));
}

}


/// Adds pattern-matching-related methods to [AssistantRequest].
extension AssistantRequestPatterns on AssistantRequest {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _AssistantRequest value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _AssistantRequest() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _AssistantRequest value)  $default,){
final _that = this;
switch (_that) {
case _AssistantRequest():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _AssistantRequest value)?  $default,){
final _that = this;
switch (_that) {
case _AssistantRequest() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  DateTime at,  String source,  String title,  String text,  String? thread,  RequestState state,  String? answer,  DateTime? answeredAt)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _AssistantRequest() when $default != null:
return $default(_that.id,_that.at,_that.source,_that.title,_that.text,_that.thread,_that.state,_that.answer,_that.answeredAt);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  DateTime at,  String source,  String title,  String text,  String? thread,  RequestState state,  String? answer,  DateTime? answeredAt)  $default,) {final _that = this;
switch (_that) {
case _AssistantRequest():
return $default(_that.id,_that.at,_that.source,_that.title,_that.text,_that.thread,_that.state,_that.answer,_that.answeredAt);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  DateTime at,  String source,  String title,  String text,  String? thread,  RequestState state,  String? answer,  DateTime? answeredAt)?  $default,) {final _that = this;
switch (_that) {
case _AssistantRequest() when $default != null:
return $default(_that.id,_that.at,_that.source,_that.title,_that.text,_that.thread,_that.state,_that.answer,_that.answeredAt);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _AssistantRequest implements AssistantRequest {
  const _AssistantRequest({required this.id, required this.at, required this.source, required this.title, required this.text, required this.thread, required this.state, required this.answer, required this.answeredAt});
  factory _AssistantRequest.fromJson(Map<String, dynamic> json) => _$AssistantRequestFromJson(json);

@override final  String id;
@override final  DateTime at;
@override final  String source;
@override final  String title;
@override final  String text;
@override final  String? thread;
@override final  RequestState state;
@override final  String? answer;
@override final  DateTime? answeredAt;

/// Create a copy of AssistantRequest
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$AssistantRequestCopyWith<_AssistantRequest> get copyWith => __$AssistantRequestCopyWithImpl<_AssistantRequest>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _AssistantRequest&&(identical(other.id, id) || other.id == id)&&(identical(other.at, at) || other.at == at)&&(identical(other.source, source) || other.source == source)&&(identical(other.title, title) || other.title == title)&&(identical(other.text, text) || other.text == text)&&(identical(other.thread, thread) || other.thread == thread)&&(identical(other.state, state) || other.state == state)&&(identical(other.answer, answer) || other.answer == answer)&&(identical(other.answeredAt, answeredAt) || other.answeredAt == answeredAt));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,id,at,source,title,text,thread,state,answer,answeredAt);
}

@override
String toString() {
    return 'AssistantRequest(id: $id, at: $at, source: $source, title: $title, text: $text, thread: $thread, state: $state, answer: $answer, answeredAt: $answeredAt)';
}


}

/// @nodoc
abstract mixin class _$AssistantRequestCopyWith<$Res> implements $AssistantRequestCopyWith<$Res> {
  factory _$AssistantRequestCopyWith(_AssistantRequest value, $Res Function(_AssistantRequest) _then) = __$AssistantRequestCopyWithImpl;
@override @useResult
$Res call({
 String id, DateTime at, String source, String title, String text, String? thread, RequestState state, String? answer, DateTime? answeredAt
});




}
/// @nodoc
class __$AssistantRequestCopyWithImpl<$Res>
    implements _$AssistantRequestCopyWith<$Res> {
  __$AssistantRequestCopyWithImpl(this._self, this._then);

  final _AssistantRequest _self;
  final $Res Function(_AssistantRequest) _then;

/// Create a copy of AssistantRequest
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? at = null,Object? source = null,Object? title = null,Object? text = null,Object? thread = freezed,Object? state = null,Object? answer = freezed,Object? answeredAt = freezed,}) {
  return _then(_AssistantRequest(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,at: null == at ? _self.at : at // ignore: cast_nullable_to_non_nullable
as DateTime,source: null == source ? _self.source : source // ignore: cast_nullable_to_non_nullable
as String,title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,thread: freezed == thread ? _self.thread : thread // ignore: cast_nullable_to_non_nullable
as String?,state: null == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as RequestState,answer: freezed == answer ? _self.answer : answer // ignore: cast_nullable_to_non_nullable
as String?,answeredAt: freezed == answeredAt ? _self.answeredAt : answeredAt // ignore: cast_nullable_to_non_nullable
as DateTime?,
  ));
}


}

// dart format on
