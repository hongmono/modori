// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'space_sync.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$SpaceState {

 List<Space>? get index; Map<String, Space> get details; bool get busy; bool get chat; String? get error;
/// Create a copy of SpaceState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SpaceStateCopyWith<SpaceState> get copyWith => _$SpaceStateCopyWithImpl<SpaceState>(this as SpaceState, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as SpaceState;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is SpaceState&&const DeepCollectionEquality().equals(other.index, _this.index)&&const DeepCollectionEquality().equals(other.details, _this.details)&&(identical(other.busy, _this.busy) || other.busy == _this.busy)&&(identical(other.chat, _this.chat) || other.chat == _this.chat)&&(identical(other.error, _this.error) || other.error == _this.error));
}


@override
int get hashCode {
  final _this = this as SpaceState;
  return Object.hash(runtimeType,const DeepCollectionEquality().hash(_this.index),const DeepCollectionEquality().hash(_this.details),_this.busy,_this.chat,_this.error);
}

@override
String toString() {
  final _this = this as SpaceState;
  return 'SpaceState(index: ${_this.index}, details: ${_this.details}, busy: ${_this.busy}, chat: ${_this.chat}, error: ${_this.error})';
}


}

/// @nodoc
abstract mixin class $SpaceStateCopyWith<$Res>  {
  factory $SpaceStateCopyWith(SpaceState value, $Res Function(SpaceState) _then) = _$SpaceStateCopyWithImpl;
@useResult
$Res call({
 List<Space>? index, Map<String, Space> details, bool busy, bool chat, String? error
});




}
/// @nodoc
class _$SpaceStateCopyWithImpl<$Res>
    implements $SpaceStateCopyWith<$Res> {
  _$SpaceStateCopyWithImpl(this._self, this._then);

  final SpaceState _self;
  final $Res Function(SpaceState) _then;

/// Create a copy of SpaceState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? index = freezed,Object? details = null,Object? busy = null,Object? chat = null,Object? error = freezed,}) {
  return _then(SpaceState(
index: freezed == index ? _self.index : index // ignore: cast_nullable_to_non_nullable
as List<Space>?,details: null == details ? _self.details : details // ignore: cast_nullable_to_non_nullable
as Map<String, Space>,busy: null == busy ? _self.busy : busy // ignore: cast_nullable_to_non_nullable
as bool,chat: null == chat ? _self.chat : chat // ignore: cast_nullable_to_non_nullable
as bool,error: freezed == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [SpaceState].
extension SpaceStatePatterns on SpaceState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _SpaceState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _SpaceState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _SpaceState value)  $default,){
final _that = this;
switch (_that) {
case _SpaceState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _SpaceState value)?  $default,){
final _that = this;
switch (_that) {
case _SpaceState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( List<Space>? index,  Map<String, Space> details,  bool busy,  bool chat,  String? error)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _SpaceState() when $default != null:
return $default(_that.index,_that.details,_that.busy,_that.chat,_that.error);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( List<Space>? index,  Map<String, Space> details,  bool busy,  bool chat,  String? error)  $default,) {final _that = this;
switch (_that) {
case _SpaceState():
return $default(_that.index,_that.details,_that.busy,_that.chat,_that.error);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( List<Space>? index,  Map<String, Space> details,  bool busy,  bool chat,  String? error)?  $default,) {final _that = this;
switch (_that) {
case _SpaceState() when $default != null:
return $default(_that.index,_that.details,_that.busy,_that.chat,_that.error);case _:
  return null;

}
}

}

/// @nodoc


class _SpaceState implements SpaceState {
  const _SpaceState({ List<Space>? index,  Map<String, Space> details = const {}, this.busy = false, this.chat = false, this.error}): _index = index,_details = details;
  

 final  List<Space>? _index;
@override List<Space>? get index {
  final value = _index;
  if (value == null) return null;
  if (_index is EqualUnmodifiableListView) return _index;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(value);
}

 final  Map<String, Space> _details;
@override@JsonKey() Map<String, Space> get details {
  if (_details is EqualUnmodifiableMapView) return _details;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_details);
}

@override@JsonKey() final  bool busy;
@override@JsonKey() final  bool chat;
@override final  String? error;

/// Create a copy of SpaceState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$SpaceStateCopyWith<_SpaceState> get copyWith => __$SpaceStateCopyWithImpl<_SpaceState>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _SpaceState&&const DeepCollectionEquality().equals(other.index, _index)&&const DeepCollectionEquality().equals(other.details, _details)&&(identical(other.busy, busy) || other.busy == busy)&&(identical(other.chat, chat) || other.chat == chat)&&(identical(other.error, error) || other.error == error));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(_index),const DeepCollectionEquality().hash(_details),busy,chat,error);
}

@override
String toString() {
    return 'SpaceState(index: $index, details: $details, busy: $busy, chat: $chat, error: $error)';
}


}

/// @nodoc
abstract mixin class _$SpaceStateCopyWith<$Res> implements $SpaceStateCopyWith<$Res> {
  factory _$SpaceStateCopyWith(_SpaceState value, $Res Function(_SpaceState) _then) = __$SpaceStateCopyWithImpl;
@override @useResult
$Res call({
 List<Space>? index, Map<String, Space> details, bool busy, bool chat, String? error
});




}
/// @nodoc
class __$SpaceStateCopyWithImpl<$Res>
    implements _$SpaceStateCopyWith<$Res> {
  __$SpaceStateCopyWithImpl(this._self, this._then);

  final _SpaceState _self;
  final $Res Function(_SpaceState) _then;

/// Create a copy of SpaceState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? index = freezed,Object? details = null,Object? busy = null,Object? chat = null,Object? error = freezed,}) {
  return _then(_SpaceState(
index: freezed == index ? _self._index : index // ignore: cast_nullable_to_non_nullable
as List<Space>?,details: null == details ? _self._details : details // ignore: cast_nullable_to_non_nullable
as Map<String, Space>,busy: null == busy ? _self.busy : busy // ignore: cast_nullable_to_non_nullable
as bool,chat: null == chat ? _self.chat : chat // ignore: cast_nullable_to_non_nullable
as bool,error: freezed == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
