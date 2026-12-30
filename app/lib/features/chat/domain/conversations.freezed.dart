// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'conversations.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$Room {

 String get id; String get title; String? get forum; String? get version; List<String> get tags; bool get readOnly;/// Whether there is a place to write. Buttons in messages work without it.
 bool get input; int get activity;@JsonKey(readValue: _status) String? get status; int get lastReply; int? get readSeq; int get unreadCount;/// The one piece of work that [status] is about.
 String? get thread;/// Set on the thread of handed-over work, see [RoomDirectory.threads].
@JsonKey(unknownEnumValue: ThreadState.done) ThreadState? get state; String? get ai; DateTime? get startedAt; DateTime? get updatedAt;/// Put away by the owner or by itself. Null on a hub that cannot do it.
 bool? get archived;
/// Create a copy of Room
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RoomCopyWith<Room> get copyWith => _$RoomCopyWithImpl<Room>(this as Room, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as Room;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Room&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.title, _this.title) || other.title == _this.title)&&(identical(other.forum, _this.forum) || other.forum == _this.forum)&&(identical(other.version, _this.version) || other.version == _this.version)&&const DeepCollectionEquality().equals(other.tags, _this.tags)&&(identical(other.readOnly, _this.readOnly) || other.readOnly == _this.readOnly)&&(identical(other.input, _this.input) || other.input == _this.input)&&(identical(other.activity, _this.activity) || other.activity == _this.activity)&&(identical(other.status, _this.status) || other.status == _this.status)&&(identical(other.lastReply, _this.lastReply) || other.lastReply == _this.lastReply)&&(identical(other.readSeq, _this.readSeq) || other.readSeq == _this.readSeq)&&(identical(other.unreadCount, _this.unreadCount) || other.unreadCount == _this.unreadCount)&&(identical(other.thread, _this.thread) || other.thread == _this.thread)&&(identical(other.state, _this.state) || other.state == _this.state)&&(identical(other.ai, _this.ai) || other.ai == _this.ai)&&(identical(other.startedAt, _this.startedAt) || other.startedAt == _this.startedAt)&&(identical(other.updatedAt, _this.updatedAt) || other.updatedAt == _this.updatedAt)&&(identical(other.archived, _this.archived) || other.archived == _this.archived));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as Room;
  return Object.hash(runtimeType,_this.id,_this.title,_this.forum,_this.version,const DeepCollectionEquality().hash(_this.tags),_this.readOnly,_this.input,_this.activity,_this.status,_this.lastReply,_this.readSeq,_this.unreadCount,_this.thread,_this.state,_this.ai,_this.startedAt,_this.updatedAt,_this.archived);
}

@override
String toString() {
  final _this = this as Room;
  return 'Room(id: ${_this.id}, title: ${_this.title}, forum: ${_this.forum}, version: ${_this.version}, tags: ${_this.tags}, readOnly: ${_this.readOnly}, input: ${_this.input}, activity: ${_this.activity}, status: ${_this.status}, lastReply: ${_this.lastReply}, readSeq: ${_this.readSeq}, unreadCount: ${_this.unreadCount}, thread: ${_this.thread}, state: ${_this.state}, ai: ${_this.ai}, startedAt: ${_this.startedAt}, updatedAt: ${_this.updatedAt}, archived: ${_this.archived})';
}


}

/// @nodoc
abstract mixin class $RoomCopyWith<$Res>  {
  factory $RoomCopyWith(Room value, $Res Function(Room) _then) = _$RoomCopyWithImpl;
@useResult
$Res call({
 String id, String title, String? forum, String? version, List<String> tags, bool readOnly, bool input, int activity,@JsonKey(readValue: _status) String? status, int lastReply, int? readSeq, int unreadCount, String? thread,@JsonKey(unknownEnumValue: ThreadState.done) ThreadState? state, String? ai, DateTime? startedAt, DateTime? updatedAt, bool? archived
});




}
/// @nodoc
class _$RoomCopyWithImpl<$Res>
    implements $RoomCopyWith<$Res> {
  _$RoomCopyWithImpl(this._self, this._then);

  final Room _self;
  final $Res Function(Room) _then;

/// Create a copy of Room
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? title = null,Object? forum = freezed,Object? version = freezed,Object? tags = null,Object? readOnly = null,Object? input = null,Object? activity = null,Object? status = freezed,Object? lastReply = null,Object? readSeq = freezed,Object? unreadCount = null,Object? thread = freezed,Object? state = freezed,Object? ai = freezed,Object? startedAt = freezed,Object? updatedAt = freezed,Object? archived = freezed,}) {
  return _then(Room(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,forum: freezed == forum ? _self.forum : forum // ignore: cast_nullable_to_non_nullable
as String?,version: freezed == version ? _self.version : version // ignore: cast_nullable_to_non_nullable
as String?,tags: null == tags ? _self.tags : tags // ignore: cast_nullable_to_non_nullable
as List<String>,readOnly: null == readOnly ? _self.readOnly : readOnly // ignore: cast_nullable_to_non_nullable
as bool,input: null == input ? _self.input : input // ignore: cast_nullable_to_non_nullable
as bool,activity: null == activity ? _self.activity : activity // ignore: cast_nullable_to_non_nullable
as int,status: freezed == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as String?,lastReply: null == lastReply ? _self.lastReply : lastReply // ignore: cast_nullable_to_non_nullable
as int,readSeq: freezed == readSeq ? _self.readSeq : readSeq // ignore: cast_nullable_to_non_nullable
as int?,unreadCount: null == unreadCount ? _self.unreadCount : unreadCount // ignore: cast_nullable_to_non_nullable
as int,thread: freezed == thread ? _self.thread : thread // ignore: cast_nullable_to_non_nullable
as String?,state: freezed == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as ThreadState?,ai: freezed == ai ? _self.ai : ai // ignore: cast_nullable_to_non_nullable
as String?,startedAt: freezed == startedAt ? _self.startedAt : startedAt // ignore: cast_nullable_to_non_nullable
as DateTime?,updatedAt: freezed == updatedAt ? _self.updatedAt : updatedAt // ignore: cast_nullable_to_non_nullable
as DateTime?,archived: freezed == archived ? _self.archived : archived // ignore: cast_nullable_to_non_nullable
as bool?,
  ));
}

}


/// Adds pattern-matching-related methods to [Room].
extension RoomPatterns on Room {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Room value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Room() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Room value)  $default,){
final _that = this;
switch (_that) {
case _Room():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Room value)?  $default,){
final _that = this;
switch (_that) {
case _Room() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String title,  String? forum,  String? version,  List<String> tags,  bool readOnly,  bool input,  int activity, @JsonKey(readValue: _status)  String? status,  int lastReply,  int? readSeq,  int unreadCount,  String? thread, @JsonKey(unknownEnumValue: ThreadState.done)  ThreadState? state,  String? ai,  DateTime? startedAt,  DateTime? updatedAt,  bool? archived)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Room() when $default != null:
return $default(_that.id,_that.title,_that.forum,_that.version,_that.tags,_that.readOnly,_that.input,_that.activity,_that.status,_that.lastReply,_that.readSeq,_that.unreadCount,_that.thread,_that.state,_that.ai,_that.startedAt,_that.updatedAt,_that.archived);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String title,  String? forum,  String? version,  List<String> tags,  bool readOnly,  bool input,  int activity, @JsonKey(readValue: _status)  String? status,  int lastReply,  int? readSeq,  int unreadCount,  String? thread, @JsonKey(unknownEnumValue: ThreadState.done)  ThreadState? state,  String? ai,  DateTime? startedAt,  DateTime? updatedAt,  bool? archived)  $default,) {final _that = this;
switch (_that) {
case _Room():
return $default(_that.id,_that.title,_that.forum,_that.version,_that.tags,_that.readOnly,_that.input,_that.activity,_that.status,_that.lastReply,_that.readSeq,_that.unreadCount,_that.thread,_that.state,_that.ai,_that.startedAt,_that.updatedAt,_that.archived);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String title,  String? forum,  String? version,  List<String> tags,  bool readOnly,  bool input,  int activity, @JsonKey(readValue: _status)  String? status,  int lastReply,  int? readSeq,  int unreadCount,  String? thread, @JsonKey(unknownEnumValue: ThreadState.done)  ThreadState? state,  String? ai,  DateTime? startedAt,  DateTime? updatedAt,  bool? archived)?  $default,) {final _that = this;
switch (_that) {
case _Room() when $default != null:
return $default(_that.id,_that.title,_that.forum,_that.version,_that.tags,_that.readOnly,_that.input,_that.activity,_that.status,_that.lastReply,_that.readSeq,_that.unreadCount,_that.thread,_that.state,_that.ai,_that.startedAt,_that.updatedAt,_that.archived);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _Room extends Room {
  const _Room({required this.id, required this.title, required this.forum, required this.version, required  List<String> tags, this.readOnly = false, this.input = true, this.activity = 0, @JsonKey(readValue: _status) required this.status, this.lastReply = 0, required this.readSeq, this.unreadCount = 0, this.thread, @JsonKey(unknownEnumValue: ThreadState.done) this.state, this.ai, this.startedAt, this.updatedAt, this.archived}): _tags = tags,super._();
  factory _Room.fromJson(Map<String, dynamic> json) => _$RoomFromJson(json);

@override final  String id;
@override final  String title;
@override final  String? forum;
@override final  String? version;
 final  List<String> _tags;
@override List<String> get tags {
  if (_tags is EqualUnmodifiableListView) return _tags;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_tags);
}

@override@JsonKey() final  bool readOnly;
/// Whether there is a place to write. Buttons in messages work without it.
@override@JsonKey() final  bool input;
@override@JsonKey() final  int activity;
@override@JsonKey(readValue: _status) final  String? status;
@override@JsonKey() final  int lastReply;
@override final  int? readSeq;
@override@JsonKey() final  int unreadCount;
/// The one piece of work that [status] is about.
@override final  String? thread;
/// Set on the thread of handed-over work, see [RoomDirectory.threads].
@override@JsonKey(unknownEnumValue: ThreadState.done) final  ThreadState? state;
@override final  String? ai;
@override final  DateTime? startedAt;
@override final  DateTime? updatedAt;
/// Put away by the owner or by itself. Null on a hub that cannot do it.
@override final  bool? archived;

/// Create a copy of Room
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$RoomCopyWith<_Room> get copyWith => __$RoomCopyWithImpl<_Room>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Room&&(identical(other.id, id) || other.id == id)&&(identical(other.title, title) || other.title == title)&&(identical(other.forum, forum) || other.forum == forum)&&(identical(other.version, version) || other.version == version)&&const DeepCollectionEquality().equals(other.tags, _tags)&&(identical(other.readOnly, readOnly) || other.readOnly == readOnly)&&(identical(other.input, input) || other.input == input)&&(identical(other.activity, activity) || other.activity == activity)&&(identical(other.status, status) || other.status == status)&&(identical(other.lastReply, lastReply) || other.lastReply == lastReply)&&(identical(other.readSeq, readSeq) || other.readSeq == readSeq)&&(identical(other.unreadCount, unreadCount) || other.unreadCount == unreadCount)&&(identical(other.thread, thread) || other.thread == thread)&&(identical(other.state, state) || other.state == state)&&(identical(other.ai, ai) || other.ai == ai)&&(identical(other.startedAt, startedAt) || other.startedAt == startedAt)&&(identical(other.updatedAt, updatedAt) || other.updatedAt == updatedAt)&&(identical(other.archived, archived) || other.archived == archived));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,id,title,forum,version,const DeepCollectionEquality().hash(_tags),readOnly,input,activity,status,lastReply,readSeq,unreadCount,thread,state,ai,startedAt,updatedAt,archived);
}

@override
String toString() {
    return 'Room(id: $id, title: $title, forum: $forum, version: $version, tags: $tags, readOnly: $readOnly, input: $input, activity: $activity, status: $status, lastReply: $lastReply, readSeq: $readSeq, unreadCount: $unreadCount, thread: $thread, state: $state, ai: $ai, startedAt: $startedAt, updatedAt: $updatedAt, archived: $archived)';
}


}

/// @nodoc
abstract mixin class _$RoomCopyWith<$Res> implements $RoomCopyWith<$Res> {
  factory _$RoomCopyWith(_Room value, $Res Function(_Room) _then) = __$RoomCopyWithImpl;
@override @useResult
$Res call({
 String id, String title, String? forum, String? version, List<String> tags, bool readOnly, bool input, int activity,@JsonKey(readValue: _status) String? status, int lastReply, int? readSeq, int unreadCount, String? thread,@JsonKey(unknownEnumValue: ThreadState.done) ThreadState? state, String? ai, DateTime? startedAt, DateTime? updatedAt, bool? archived
});




}
/// @nodoc
class __$RoomCopyWithImpl<$Res>
    implements _$RoomCopyWith<$Res> {
  __$RoomCopyWithImpl(this._self, this._then);

  final _Room _self;
  final $Res Function(_Room) _then;

/// Create a copy of Room
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? title = null,Object? forum = freezed,Object? version = freezed,Object? tags = null,Object? readOnly = null,Object? input = null,Object? activity = null,Object? status = freezed,Object? lastReply = null,Object? readSeq = freezed,Object? unreadCount = null,Object? thread = freezed,Object? state = freezed,Object? ai = freezed,Object? startedAt = freezed,Object? updatedAt = freezed,Object? archived = freezed,}) {
  return _then(_Room(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,forum: freezed == forum ? _self.forum : forum // ignore: cast_nullable_to_non_nullable
as String?,version: freezed == version ? _self.version : version // ignore: cast_nullable_to_non_nullable
as String?,tags: null == tags ? _self._tags : tags // ignore: cast_nullable_to_non_nullable
as List<String>,readOnly: null == readOnly ? _self.readOnly : readOnly // ignore: cast_nullable_to_non_nullable
as bool,input: null == input ? _self.input : input // ignore: cast_nullable_to_non_nullable
as bool,activity: null == activity ? _self.activity : activity // ignore: cast_nullable_to_non_nullable
as int,status: freezed == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as String?,lastReply: null == lastReply ? _self.lastReply : lastReply // ignore: cast_nullable_to_non_nullable
as int,readSeq: freezed == readSeq ? _self.readSeq : readSeq // ignore: cast_nullable_to_non_nullable
as int?,unreadCount: null == unreadCount ? _self.unreadCount : unreadCount // ignore: cast_nullable_to_non_nullable
as int,thread: freezed == thread ? _self.thread : thread // ignore: cast_nullable_to_non_nullable
as String?,state: freezed == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as ThreadState?,ai: freezed == ai ? _self.ai : ai // ignore: cast_nullable_to_non_nullable
as String?,startedAt: freezed == startedAt ? _self.startedAt : startedAt // ignore: cast_nullable_to_non_nullable
as DateTime?,updatedAt: freezed == updatedAt ? _self.updatedAt : updatedAt // ignore: cast_nullable_to_non_nullable
as DateTime?,archived: freezed == archived ? _self.archived : archived // ignore: cast_nullable_to_non_nullable
as bool?,
  ));
}


}


/// @nodoc
mixin _$Channel {

 String get id; String get title;@JsonKey(name: 'kind', fromJson: _forum) bool get isForum;
/// Create a copy of Channel
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ChannelCopyWith<Channel> get copyWith => _$ChannelCopyWithImpl<Channel>(this as Channel, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as Channel;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Channel&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.title, _this.title) || other.title == _this.title)&&(identical(other.isForum, _this.isForum) || other.isForum == _this.isForum));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as Channel;
  return Object.hash(runtimeType,_this.id,_this.title,_this.isForum);
}

@override
String toString() {
  final _this = this as Channel;
  return 'Channel(id: ${_this.id}, title: ${_this.title}, isForum: ${_this.isForum})';
}


}

/// @nodoc
abstract mixin class $ChannelCopyWith<$Res>  {
  factory $ChannelCopyWith(Channel value, $Res Function(Channel) _then) = _$ChannelCopyWithImpl;
@useResult
$Res call({
 String id, String title,@JsonKey(name: 'kind', fromJson: _forum) bool isForum
});




}
/// @nodoc
class _$ChannelCopyWithImpl<$Res>
    implements $ChannelCopyWith<$Res> {
  _$ChannelCopyWithImpl(this._self, this._then);

  final Channel _self;
  final $Res Function(Channel) _then;

/// Create a copy of Channel
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? title = null,Object? isForum = null,}) {
  return _then(Channel(
null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,isForum: null == isForum ? _self.isForum : isForum // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [Channel].
extension ChannelPatterns on Channel {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Channel value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Channel() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Channel value)  $default,){
final _that = this;
switch (_that) {
case _Channel():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Channel value)?  $default,){
final _that = this;
switch (_that) {
case _Channel() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String title, @JsonKey(name: 'kind', fromJson: _forum)  bool isForum)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Channel() when $default != null:
return $default(_that.id,_that.title,_that.isForum);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String title, @JsonKey(name: 'kind', fromJson: _forum)  bool isForum)  $default,) {final _that = this;
switch (_that) {
case _Channel():
return $default(_that.id,_that.title,_that.isForum);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String title, @JsonKey(name: 'kind', fromJson: _forum)  bool isForum)?  $default,) {final _that = this;
switch (_that) {
case _Channel() when $default != null:
return $default(_that.id,_that.title,_that.isForum);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _Channel implements Channel {
  const _Channel(this.id, this.title, {@JsonKey(name: 'kind', fromJson: _forum) required this.isForum});
  factory _Channel.fromJson(Map<String, dynamic> json) => _$ChannelFromJson(json);

@override final  String id;
@override final  String title;
@override@JsonKey(name: 'kind', fromJson: _forum) final  bool isForum;

/// Create a copy of Channel
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ChannelCopyWith<_Channel> get copyWith => __$ChannelCopyWithImpl<_Channel>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Channel&&(identical(other.id, id) || other.id == id)&&(identical(other.title, title) || other.title == title)&&(identical(other.isForum, isForum) || other.isForum == isForum));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,id,title,isForum);
}

@override
String toString() {
    return 'Channel(id: $id, title: $title, isForum: $isForum)';
}


}

/// @nodoc
abstract mixin class _$ChannelCopyWith<$Res> implements $ChannelCopyWith<$Res> {
  factory _$ChannelCopyWith(_Channel value, $Res Function(_Channel) _then) = __$ChannelCopyWithImpl;
@override @useResult
$Res call({
 String id, String title,@JsonKey(name: 'kind', fromJson: _forum) bool isForum
});




}
/// @nodoc
class __$ChannelCopyWithImpl<$Res>
    implements _$ChannelCopyWith<$Res> {
  __$ChannelCopyWithImpl(this._self, this._then);

  final _Channel _self;
  final $Res Function(_Channel) _then;

/// Create a copy of Channel
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? title = null,Object? isForum = null,}) {
  return _then(_Channel(
null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,isForum: null == isForum ? _self.isForum : isForum // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}


/// @nodoc
mixin _$RoomDirectory {

 List<Room> get rooms;@JsonKey(readValue: _readChannels) List<Channel> get channels;@JsonKey(fromJson: _readLooks) Map<String, ChannelLook>? get looks; List<Room> get threads;
/// Create a copy of RoomDirectory
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RoomDirectoryCopyWith<RoomDirectory> get copyWith => _$RoomDirectoryCopyWithImpl<RoomDirectory>(this as RoomDirectory, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as RoomDirectory;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RoomDirectory&&const DeepCollectionEquality().equals(other.rooms, _this.rooms)&&const DeepCollectionEquality().equals(other.channels, _this.channels)&&const DeepCollectionEquality().equals(other.looks, _this.looks)&&const DeepCollectionEquality().equals(other.threads, _this.threads));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as RoomDirectory;
  return Object.hash(runtimeType,const DeepCollectionEquality().hash(_this.rooms),const DeepCollectionEquality().hash(_this.channels),const DeepCollectionEquality().hash(_this.looks),const DeepCollectionEquality().hash(_this.threads));
}

@override
String toString() {
  final _this = this as RoomDirectory;
  return 'RoomDirectory(rooms: ${_this.rooms}, channels: ${_this.channels}, looks: ${_this.looks}, threads: ${_this.threads})';
}


}

/// @nodoc
abstract mixin class $RoomDirectoryCopyWith<$Res>  {
  factory $RoomDirectoryCopyWith(RoomDirectory value, $Res Function(RoomDirectory) _then) = _$RoomDirectoryCopyWithImpl;
@useResult
$Res call({
 List<Room> rooms,@JsonKey(readValue: _readChannels) List<Channel> channels,@JsonKey(fromJson: _readLooks) Map<String, ChannelLook>? looks, List<Room> threads
});




}
/// @nodoc
class _$RoomDirectoryCopyWithImpl<$Res>
    implements $RoomDirectoryCopyWith<$Res> {
  _$RoomDirectoryCopyWithImpl(this._self, this._then);

  final RoomDirectory _self;
  final $Res Function(RoomDirectory) _then;

/// Create a copy of RoomDirectory
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? rooms = null,Object? channels = null,Object? looks = freezed,Object? threads = null,}) {
  return _then(RoomDirectory(
null == rooms ? _self.rooms : rooms // ignore: cast_nullable_to_non_nullable
as List<Room>,null == channels ? _self.channels : channels // ignore: cast_nullable_to_non_nullable
as List<Channel>,looks: freezed == looks ? _self.looks : looks // ignore: cast_nullable_to_non_nullable
as Map<String, ChannelLook>?,threads: null == threads ? _self.threads : threads // ignore: cast_nullable_to_non_nullable
as List<Room>,
  ));
}

}


/// Adds pattern-matching-related methods to [RoomDirectory].
extension RoomDirectoryPatterns on RoomDirectory {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _RoomDirectory value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _RoomDirectory() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _RoomDirectory value)  $default,){
final _that = this;
switch (_that) {
case _RoomDirectory():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _RoomDirectory value)?  $default,){
final _that = this;
switch (_that) {
case _RoomDirectory() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( List<Room> rooms, @JsonKey(readValue: _readChannels)  List<Channel> channels, @JsonKey(fromJson: _readLooks)  Map<String, ChannelLook>? looks,  List<Room> threads)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _RoomDirectory() when $default != null:
return $default(_that.rooms,_that.channels,_that.looks,_that.threads);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( List<Room> rooms, @JsonKey(readValue: _readChannels)  List<Channel> channels, @JsonKey(fromJson: _readLooks)  Map<String, ChannelLook>? looks,  List<Room> threads)  $default,) {final _that = this;
switch (_that) {
case _RoomDirectory():
return $default(_that.rooms,_that.channels,_that.looks,_that.threads);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( List<Room> rooms, @JsonKey(readValue: _readChannels)  List<Channel> channels, @JsonKey(fromJson: _readLooks)  Map<String, ChannelLook>? looks,  List<Room> threads)?  $default,) {final _that = this;
switch (_that) {
case _RoomDirectory() when $default != null:
return $default(_that.rooms,_that.channels,_that.looks,_that.threads);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _RoomDirectory implements RoomDirectory {
  const _RoomDirectory( List<Room> rooms, @JsonKey(readValue: _readChannels)  List<Channel> channels, {@JsonKey(fromJson: _readLooks)  Map<String, ChannelLook>? looks,  List<Room> threads = const []}): _rooms = rooms,_channels = channels,_looks = looks,_threads = threads;
  factory _RoomDirectory.fromJson(Map<String, dynamic> json) => _$RoomDirectoryFromJson(json);

 final  List<Room> _rooms;
@override List<Room> get rooms {
  if (_rooms is EqualUnmodifiableListView) return _rooms;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_rooms);
}

 final  List<Channel> _channels;
@override@JsonKey(readValue: _readChannels) List<Channel> get channels {
  if (_channels is EqualUnmodifiableListView) return _channels;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_channels);
}

 final  Map<String, ChannelLook>? _looks;
@override@JsonKey(fromJson: _readLooks) Map<String, ChannelLook>? get looks {
  final value = _looks;
  if (value == null) return null;
  if (_looks is EqualUnmodifiableMapView) return _looks;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

 final  List<Room> _threads;
@override@JsonKey() List<Room> get threads {
  if (_threads is EqualUnmodifiableListView) return _threads;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_threads);
}


/// Create a copy of RoomDirectory
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$RoomDirectoryCopyWith<_RoomDirectory> get copyWith => __$RoomDirectoryCopyWithImpl<_RoomDirectory>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _RoomDirectory&&const DeepCollectionEquality().equals(other.rooms, _rooms)&&const DeepCollectionEquality().equals(other.channels, _channels)&&const DeepCollectionEquality().equals(other.looks, _looks)&&const DeepCollectionEquality().equals(other.threads, _threads));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(_rooms),const DeepCollectionEquality().hash(_channels),const DeepCollectionEquality().hash(_looks),const DeepCollectionEquality().hash(_threads));
}

@override
String toString() {
    return 'RoomDirectory(rooms: $rooms, channels: $channels, looks: $looks, threads: $threads)';
}


}

/// @nodoc
abstract mixin class _$RoomDirectoryCopyWith<$Res> implements $RoomDirectoryCopyWith<$Res> {
  factory _$RoomDirectoryCopyWith(_RoomDirectory value, $Res Function(_RoomDirectory) _then) = __$RoomDirectoryCopyWithImpl;
@override @useResult
$Res call({
 List<Room> rooms,@JsonKey(readValue: _readChannels) List<Channel> channels,@JsonKey(fromJson: _readLooks) Map<String, ChannelLook>? looks, List<Room> threads
});




}
/// @nodoc
class __$RoomDirectoryCopyWithImpl<$Res>
    implements _$RoomDirectoryCopyWith<$Res> {
  __$RoomDirectoryCopyWithImpl(this._self, this._then);

  final _RoomDirectory _self;
  final $Res Function(_RoomDirectory) _then;

/// Create a copy of RoomDirectory
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? rooms = null,Object? channels = null,Object? looks = freezed,Object? threads = null,}) {
  return _then(_RoomDirectory(
null == rooms ? _self._rooms : rooms // ignore: cast_nullable_to_non_nullable
as List<Room>,null == channels ? _self._channels : channels // ignore: cast_nullable_to_non_nullable
as List<Channel>,looks: freezed == looks ? _self._looks : looks // ignore: cast_nullable_to_non_nullable
as Map<String, ChannelLook>?,threads: null == threads ? _self._threads : threads // ignore: cast_nullable_to_non_nullable
as List<Room>,
  ));
}


}


/// @nodoc
mixin _$ChatMessage {

 int get seq; String get id;@JsonKey(name: 'channelId') String get room; String get text; String get author;@JsonKey(name: 'timestamp') DateTime get at;@JsonKey(name: 'deliveredAt', fromJson: _delivered) bool get delivered; bool get edited; bool get closed; Json? get question; Json? get login;/// The A2UI surface the hub built for this message. It is the only one in a
/// conversation that takes input. Null on older hubs.
 Json? get input; String? get answer; String? get replyTo; String? get replyPreview; List<String> get ownerReactions; List<String> get reactions;@JsonKey(name: 'attachments') List<Json> get files; List<Json> get blocks; List<Json> get htmlCards;/// Set on what was said in a voice call, and on the lines that begin and end one.
@JsonKey(name: 'call') CallMark? get spoken;/// What the assistant gave the work to do. Only in a thread.
 bool get order;/// What the work did, one line each. Only in a thread.
 List<String> get steps;/// The work this message is about, with `id` and `title`.
 List<Json> get works;
/// Create a copy of ChatMessage
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ChatMessageCopyWith<ChatMessage> get copyWith => _$ChatMessageCopyWithImpl<ChatMessage>(this as ChatMessage, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as ChatMessage;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ChatMessage&&(identical(other.seq, _this.seq) || other.seq == _this.seq)&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.room, _this.room) || other.room == _this.room)&&(identical(other.text, _this.text) || other.text == _this.text)&&(identical(other.author, _this.author) || other.author == _this.author)&&(identical(other.at, _this.at) || other.at == _this.at)&&(identical(other.delivered, _this.delivered) || other.delivered == _this.delivered)&&(identical(other.edited, _this.edited) || other.edited == _this.edited)&&(identical(other.closed, _this.closed) || other.closed == _this.closed)&&const DeepCollectionEquality().equals(other.question, _this.question)&&const DeepCollectionEquality().equals(other.login, _this.login)&&const DeepCollectionEquality().equals(other.input, _this.input)&&(identical(other.answer, _this.answer) || other.answer == _this.answer)&&(identical(other.replyTo, _this.replyTo) || other.replyTo == _this.replyTo)&&(identical(other.replyPreview, _this.replyPreview) || other.replyPreview == _this.replyPreview)&&const DeepCollectionEquality().equals(other.ownerReactions, _this.ownerReactions)&&const DeepCollectionEquality().equals(other.reactions, _this.reactions)&&const DeepCollectionEquality().equals(other.files, _this.files)&&const DeepCollectionEquality().equals(other.blocks, _this.blocks)&&const DeepCollectionEquality().equals(other.htmlCards, _this.htmlCards)&&(identical(other.spoken, _this.spoken) || other.spoken == _this.spoken)&&(identical(other.order, _this.order) || other.order == _this.order)&&const DeepCollectionEquality().equals(other.steps, _this.steps)&&const DeepCollectionEquality().equals(other.works, _this.works));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as ChatMessage;
  return Object.hashAll([runtimeType,_this.seq,_this.id,_this.room,_this.text,_this.author,_this.at,_this.delivered,_this.edited,_this.closed,const DeepCollectionEquality().hash(_this.question),const DeepCollectionEquality().hash(_this.login),const DeepCollectionEquality().hash(_this.input),_this.answer,_this.replyTo,_this.replyPreview,const DeepCollectionEquality().hash(_this.ownerReactions),const DeepCollectionEquality().hash(_this.reactions),const DeepCollectionEquality().hash(_this.files),const DeepCollectionEquality().hash(_this.blocks),const DeepCollectionEquality().hash(_this.htmlCards),_this.spoken,_this.order,const DeepCollectionEquality().hash(_this.steps),const DeepCollectionEquality().hash(_this.works)]);
}

@override
String toString() {
  final _this = this as ChatMessage;
  return 'ChatMessage(seq: ${_this.seq}, id: ${_this.id}, room: ${_this.room}, text: ${_this.text}, author: ${_this.author}, at: ${_this.at}, delivered: ${_this.delivered}, edited: ${_this.edited}, closed: ${_this.closed}, question: ${_this.question}, login: ${_this.login}, input: ${_this.input}, answer: ${_this.answer}, replyTo: ${_this.replyTo}, replyPreview: ${_this.replyPreview}, ownerReactions: ${_this.ownerReactions}, reactions: ${_this.reactions}, files: ${_this.files}, blocks: ${_this.blocks}, htmlCards: ${_this.htmlCards}, spoken: ${_this.spoken}, order: ${_this.order}, steps: ${_this.steps}, works: ${_this.works})';
}


}

/// @nodoc
abstract mixin class $ChatMessageCopyWith<$Res>  {
  factory $ChatMessageCopyWith(ChatMessage value, $Res Function(ChatMessage) _then) = _$ChatMessageCopyWithImpl;
@useResult
$Res call({
 int seq, String id,@JsonKey(name: 'channelId') String room, String text, String author,@JsonKey(name: 'timestamp') DateTime at,@JsonKey(name: 'deliveredAt', fromJson: _delivered) bool delivered, bool edited, bool closed, Json? question, Json? login, Json? input, String? answer, String? replyTo, String? replyPreview, List<String> ownerReactions, List<String> reactions,@JsonKey(name: 'attachments') List<Json> files, List<Json> blocks, List<Json> htmlCards,@JsonKey(name: 'call') CallMark? spoken, bool order, List<String> steps, List<Json> works
});


$CallMarkCopyWith<$Res>? get spoken;

}
/// @nodoc
class _$ChatMessageCopyWithImpl<$Res>
    implements $ChatMessageCopyWith<$Res> {
  _$ChatMessageCopyWithImpl(this._self, this._then);

  final ChatMessage _self;
  final $Res Function(ChatMessage) _then;

/// Create a copy of ChatMessage
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? seq = null,Object? id = null,Object? room = null,Object? text = null,Object? author = null,Object? at = null,Object? delivered = null,Object? edited = null,Object? closed = null,Object? question = freezed,Object? login = freezed,Object? input = freezed,Object? answer = freezed,Object? replyTo = freezed,Object? replyPreview = freezed,Object? ownerReactions = null,Object? reactions = null,Object? files = null,Object? blocks = null,Object? htmlCards = null,Object? spoken = freezed,Object? order = null,Object? steps = null,Object? works = null,}) {
  return _then(ChatMessage(
seq: null == seq ? _self.seq : seq // ignore: cast_nullable_to_non_nullable
as int,id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,room: null == room ? _self.room : room // ignore: cast_nullable_to_non_nullable
as String,text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,author: null == author ? _self.author : author // ignore: cast_nullable_to_non_nullable
as String,at: null == at ? _self.at : at // ignore: cast_nullable_to_non_nullable
as DateTime,delivered: null == delivered ? _self.delivered : delivered // ignore: cast_nullable_to_non_nullable
as bool,edited: null == edited ? _self.edited : edited // ignore: cast_nullable_to_non_nullable
as bool,closed: null == closed ? _self.closed : closed // ignore: cast_nullable_to_non_nullable
as bool,question: freezed == question ? _self.question : question // ignore: cast_nullable_to_non_nullable
as Json?,login: freezed == login ? _self.login : login // ignore: cast_nullable_to_non_nullable
as Json?,input: freezed == input ? _self.input : input // ignore: cast_nullable_to_non_nullable
as Json?,answer: freezed == answer ? _self.answer : answer // ignore: cast_nullable_to_non_nullable
as String?,replyTo: freezed == replyTo ? _self.replyTo : replyTo // ignore: cast_nullable_to_non_nullable
as String?,replyPreview: freezed == replyPreview ? _self.replyPreview : replyPreview // ignore: cast_nullable_to_non_nullable
as String?,ownerReactions: null == ownerReactions ? _self.ownerReactions : ownerReactions // ignore: cast_nullable_to_non_nullable
as List<String>,reactions: null == reactions ? _self.reactions : reactions // ignore: cast_nullable_to_non_nullable
as List<String>,files: null == files ? _self.files : files // ignore: cast_nullable_to_non_nullable
as List<Json>,blocks: null == blocks ? _self.blocks : blocks // ignore: cast_nullable_to_non_nullable
as List<Json>,htmlCards: null == htmlCards ? _self.htmlCards : htmlCards // ignore: cast_nullable_to_non_nullable
as List<Json>,spoken: freezed == spoken ? _self.spoken : spoken // ignore: cast_nullable_to_non_nullable
as CallMark?,order: null == order ? _self.order : order // ignore: cast_nullable_to_non_nullable
as bool,steps: null == steps ? _self.steps : steps // ignore: cast_nullable_to_non_nullable
as List<String>,works: null == works ? _self.works : works // ignore: cast_nullable_to_non_nullable
as List<Json>,
  ));
}
/// Create a copy of ChatMessage
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$CallMarkCopyWith<$Res>? get spoken {
    if (_self.spoken == null) {
    return null;
  }

  return $CallMarkCopyWith<$Res>(_self.spoken!, (value) {
    return _then(_self.copyWith(spoken: value));
  });
}
}


/// Adds pattern-matching-related methods to [ChatMessage].
extension ChatMessagePatterns on ChatMessage {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _ChatMessage value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _ChatMessage() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _ChatMessage value)  $default,){
final _that = this;
switch (_that) {
case _ChatMessage():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _ChatMessage value)?  $default,){
final _that = this;
switch (_that) {
case _ChatMessage() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( int seq,  String id, @JsonKey(name: 'channelId')  String room,  String text,  String author, @JsonKey(name: 'timestamp')  DateTime at, @JsonKey(name: 'deliveredAt', fromJson: _delivered)  bool delivered,  bool edited,  bool closed,  Json? question,  Json? login,  Json? input,  String? answer,  String? replyTo,  String? replyPreview,  List<String> ownerReactions,  List<String> reactions, @JsonKey(name: 'attachments')  List<Json> files,  List<Json> blocks,  List<Json> htmlCards, @JsonKey(name: 'call')  CallMark? spoken,  bool order,  List<String> steps,  List<Json> works)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _ChatMessage() when $default != null:
return $default(_that.seq,_that.id,_that.room,_that.text,_that.author,_that.at,_that.delivered,_that.edited,_that.closed,_that.question,_that.login,_that.input,_that.answer,_that.replyTo,_that.replyPreview,_that.ownerReactions,_that.reactions,_that.files,_that.blocks,_that.htmlCards,_that.spoken,_that.order,_that.steps,_that.works);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( int seq,  String id, @JsonKey(name: 'channelId')  String room,  String text,  String author, @JsonKey(name: 'timestamp')  DateTime at, @JsonKey(name: 'deliveredAt', fromJson: _delivered)  bool delivered,  bool edited,  bool closed,  Json? question,  Json? login,  Json? input,  String? answer,  String? replyTo,  String? replyPreview,  List<String> ownerReactions,  List<String> reactions, @JsonKey(name: 'attachments')  List<Json> files,  List<Json> blocks,  List<Json> htmlCards, @JsonKey(name: 'call')  CallMark? spoken,  bool order,  List<String> steps,  List<Json> works)  $default,) {final _that = this;
switch (_that) {
case _ChatMessage():
return $default(_that.seq,_that.id,_that.room,_that.text,_that.author,_that.at,_that.delivered,_that.edited,_that.closed,_that.question,_that.login,_that.input,_that.answer,_that.replyTo,_that.replyPreview,_that.ownerReactions,_that.reactions,_that.files,_that.blocks,_that.htmlCards,_that.spoken,_that.order,_that.steps,_that.works);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( int seq,  String id, @JsonKey(name: 'channelId')  String room,  String text,  String author, @JsonKey(name: 'timestamp')  DateTime at, @JsonKey(name: 'deliveredAt', fromJson: _delivered)  bool delivered,  bool edited,  bool closed,  Json? question,  Json? login,  Json? input,  String? answer,  String? replyTo,  String? replyPreview,  List<String> ownerReactions,  List<String> reactions, @JsonKey(name: 'attachments')  List<Json> files,  List<Json> blocks,  List<Json> htmlCards, @JsonKey(name: 'call')  CallMark? spoken,  bool order,  List<String> steps,  List<Json> works)?  $default,) {final _that = this;
switch (_that) {
case _ChatMessage() when $default != null:
return $default(_that.seq,_that.id,_that.room,_that.text,_that.author,_that.at,_that.delivered,_that.edited,_that.closed,_that.question,_that.login,_that.input,_that.answer,_that.replyTo,_that.replyPreview,_that.ownerReactions,_that.reactions,_that.files,_that.blocks,_that.htmlCards,_that.spoken,_that.order,_that.steps,_that.works);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _ChatMessage extends ChatMessage {
  const _ChatMessage({required this.seq, required this.id, @JsonKey(name: 'channelId') required this.room, required this.text, required this.author, @JsonKey(name: 'timestamp') required this.at, @JsonKey(name: 'deliveredAt', fromJson: _delivered) required this.delivered, this.edited = false, this.closed = false, required  Json? question, required  Json? login, required  Json? input, required this.answer, required this.replyTo, required this.replyPreview,  List<String> ownerReactions = const [], required  List<String> reactions, @JsonKey(name: 'attachments') required  List<Json> files,  List<Json> blocks = const [],  List<Json> htmlCards = const [], @JsonKey(name: 'call') this.spoken, this.order = false,  List<String> steps = const [],  List<Json> works = const []}): _question = question,_login = login,_input = input,_ownerReactions = ownerReactions,_reactions = reactions,_files = files,_blocks = blocks,_htmlCards = htmlCards,_steps = steps,_works = works,super._();
  factory _ChatMessage.fromJson(Map<String, dynamic> json) => _$ChatMessageFromJson(json);

@override final  int seq;
@override final  String id;
@override@JsonKey(name: 'channelId') final  String room;
@override final  String text;
@override final  String author;
@override@JsonKey(name: 'timestamp') final  DateTime at;
@override@JsonKey(name: 'deliveredAt', fromJson: _delivered) final  bool delivered;
@override@JsonKey() final  bool edited;
@override@JsonKey() final  bool closed;
 final  Json? _question;
@override Json? get question {
  final value = _question;
  if (value == null) return null;
  if (_question is EqualUnmodifiableMapView) return _question;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

 final  Json? _login;
@override Json? get login {
  final value = _login;
  if (value == null) return null;
  if (_login is EqualUnmodifiableMapView) return _login;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

/// The A2UI surface the hub built for this message. It is the only one in a
/// conversation that takes input. Null on older hubs.
 final  Json? _input;
/// The A2UI surface the hub built for this message. It is the only one in a
/// conversation that takes input. Null on older hubs.
@override Json? get input {
  final value = _input;
  if (value == null) return null;
  if (_input is EqualUnmodifiableMapView) return _input;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

@override final  String? answer;
@override final  String? replyTo;
@override final  String? replyPreview;
 final  List<String> _ownerReactions;
@override@JsonKey() List<String> get ownerReactions {
  if (_ownerReactions is EqualUnmodifiableListView) return _ownerReactions;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_ownerReactions);
}

 final  List<String> _reactions;
@override List<String> get reactions {
  if (_reactions is EqualUnmodifiableListView) return _reactions;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_reactions);
}

 final  List<Json> _files;
@override@JsonKey(name: 'attachments') List<Json> get files {
  if (_files is EqualUnmodifiableListView) return _files;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_files);
}

 final  List<Json> _blocks;
@override@JsonKey() List<Json> get blocks {
  if (_blocks is EqualUnmodifiableListView) return _blocks;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_blocks);
}

 final  List<Json> _htmlCards;
@override@JsonKey() List<Json> get htmlCards {
  if (_htmlCards is EqualUnmodifiableListView) return _htmlCards;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_htmlCards);
}

/// Set on what was said in a voice call, and on the lines that begin and end one.
@override@JsonKey(name: 'call') final  CallMark? spoken;
/// What the assistant gave the work to do. Only in a thread.
@override@JsonKey() final  bool order;
/// What the work did, one line each. Only in a thread.
 final  List<String> _steps;
/// What the work did, one line each. Only in a thread.
@override@JsonKey() List<String> get steps {
  if (_steps is EqualUnmodifiableListView) return _steps;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_steps);
}

/// The work this message is about, with `id` and `title`.
 final  List<Json> _works;
/// The work this message is about, with `id` and `title`.
@override@JsonKey() List<Json> get works {
  if (_works is EqualUnmodifiableListView) return _works;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_works);
}


/// Create a copy of ChatMessage
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ChatMessageCopyWith<_ChatMessage> get copyWith => __$ChatMessageCopyWithImpl<_ChatMessage>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _ChatMessage&&(identical(other.seq, seq) || other.seq == seq)&&(identical(other.id, id) || other.id == id)&&(identical(other.room, room) || other.room == room)&&(identical(other.text, text) || other.text == text)&&(identical(other.author, author) || other.author == author)&&(identical(other.at, at) || other.at == at)&&(identical(other.delivered, delivered) || other.delivered == delivered)&&(identical(other.edited, edited) || other.edited == edited)&&(identical(other.closed, closed) || other.closed == closed)&&const DeepCollectionEquality().equals(other.question, _question)&&const DeepCollectionEquality().equals(other.login, _login)&&const DeepCollectionEquality().equals(other.input, _input)&&(identical(other.answer, answer) || other.answer == answer)&&(identical(other.replyTo, replyTo) || other.replyTo == replyTo)&&(identical(other.replyPreview, replyPreview) || other.replyPreview == replyPreview)&&const DeepCollectionEquality().equals(other.ownerReactions, _ownerReactions)&&const DeepCollectionEquality().equals(other.reactions, _reactions)&&const DeepCollectionEquality().equals(other.files, _files)&&const DeepCollectionEquality().equals(other.blocks, _blocks)&&const DeepCollectionEquality().equals(other.htmlCards, _htmlCards)&&(identical(other.spoken, spoken) || other.spoken == spoken)&&(identical(other.order, order) || other.order == order)&&const DeepCollectionEquality().equals(other.steps, _steps)&&const DeepCollectionEquality().equals(other.works, _works));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hashAll([runtimeType,seq,id,room,text,author,at,delivered,edited,closed,const DeepCollectionEquality().hash(_question),const DeepCollectionEquality().hash(_login),const DeepCollectionEquality().hash(_input),answer,replyTo,replyPreview,const DeepCollectionEquality().hash(_ownerReactions),const DeepCollectionEquality().hash(_reactions),const DeepCollectionEquality().hash(_files),const DeepCollectionEquality().hash(_blocks),const DeepCollectionEquality().hash(_htmlCards),spoken,order,const DeepCollectionEquality().hash(_steps),const DeepCollectionEquality().hash(_works)]);
}

@override
String toString() {
    return 'ChatMessage(seq: $seq, id: $id, room: $room, text: $text, author: $author, at: $at, delivered: $delivered, edited: $edited, closed: $closed, question: $question, login: $login, input: $input, answer: $answer, replyTo: $replyTo, replyPreview: $replyPreview, ownerReactions: $ownerReactions, reactions: $reactions, files: $files, blocks: $blocks, htmlCards: $htmlCards, spoken: $spoken, order: $order, steps: $steps, works: $works)';
}


}

/// @nodoc
abstract mixin class _$ChatMessageCopyWith<$Res> implements $ChatMessageCopyWith<$Res> {
  factory _$ChatMessageCopyWith(_ChatMessage value, $Res Function(_ChatMessage) _then) = __$ChatMessageCopyWithImpl;
@override @useResult
$Res call({
 int seq, String id,@JsonKey(name: 'channelId') String room, String text, String author,@JsonKey(name: 'timestamp') DateTime at,@JsonKey(name: 'deliveredAt', fromJson: _delivered) bool delivered, bool edited, bool closed, Json? question, Json? login, Json? input, String? answer, String? replyTo, String? replyPreview, List<String> ownerReactions, List<String> reactions,@JsonKey(name: 'attachments') List<Json> files, List<Json> blocks, List<Json> htmlCards,@JsonKey(name: 'call') CallMark? spoken, bool order, List<String> steps, List<Json> works
});


@override $CallMarkCopyWith<$Res>? get spoken;

}
/// @nodoc
class __$ChatMessageCopyWithImpl<$Res>
    implements _$ChatMessageCopyWith<$Res> {
  __$ChatMessageCopyWithImpl(this._self, this._then);

  final _ChatMessage _self;
  final $Res Function(_ChatMessage) _then;

/// Create a copy of ChatMessage
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? seq = null,Object? id = null,Object? room = null,Object? text = null,Object? author = null,Object? at = null,Object? delivered = null,Object? edited = null,Object? closed = null,Object? question = freezed,Object? login = freezed,Object? input = freezed,Object? answer = freezed,Object? replyTo = freezed,Object? replyPreview = freezed,Object? ownerReactions = null,Object? reactions = null,Object? files = null,Object? blocks = null,Object? htmlCards = null,Object? spoken = freezed,Object? order = null,Object? steps = null,Object? works = null,}) {
  return _then(_ChatMessage(
seq: null == seq ? _self.seq : seq // ignore: cast_nullable_to_non_nullable
as int,id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,room: null == room ? _self.room : room // ignore: cast_nullable_to_non_nullable
as String,text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,author: null == author ? _self.author : author // ignore: cast_nullable_to_non_nullable
as String,at: null == at ? _self.at : at // ignore: cast_nullable_to_non_nullable
as DateTime,delivered: null == delivered ? _self.delivered : delivered // ignore: cast_nullable_to_non_nullable
as bool,edited: null == edited ? _self.edited : edited // ignore: cast_nullable_to_non_nullable
as bool,closed: null == closed ? _self.closed : closed // ignore: cast_nullable_to_non_nullable
as bool,question: freezed == question ? _self._question : question // ignore: cast_nullable_to_non_nullable
as Json?,login: freezed == login ? _self._login : login // ignore: cast_nullable_to_non_nullable
as Json?,input: freezed == input ? _self._input : input // ignore: cast_nullable_to_non_nullable
as Json?,answer: freezed == answer ? _self.answer : answer // ignore: cast_nullable_to_non_nullable
as String?,replyTo: freezed == replyTo ? _self.replyTo : replyTo // ignore: cast_nullable_to_non_nullable
as String?,replyPreview: freezed == replyPreview ? _self.replyPreview : replyPreview // ignore: cast_nullable_to_non_nullable
as String?,ownerReactions: null == ownerReactions ? _self._ownerReactions : ownerReactions // ignore: cast_nullable_to_non_nullable
as List<String>,reactions: null == reactions ? _self._reactions : reactions // ignore: cast_nullable_to_non_nullable
as List<String>,files: null == files ? _self._files : files // ignore: cast_nullable_to_non_nullable
as List<Json>,blocks: null == blocks ? _self._blocks : blocks // ignore: cast_nullable_to_non_nullable
as List<Json>,htmlCards: null == htmlCards ? _self._htmlCards : htmlCards // ignore: cast_nullable_to_non_nullable
as List<Json>,spoken: freezed == spoken ? _self.spoken : spoken // ignore: cast_nullable_to_non_nullable
as CallMark?,order: null == order ? _self.order : order // ignore: cast_nullable_to_non_nullable
as bool,steps: null == steps ? _self._steps : steps // ignore: cast_nullable_to_non_nullable
as List<String>,works: null == works ? _self._works : works // ignore: cast_nullable_to_non_nullable
as List<Json>,
  ));
}

/// Create a copy of ChatMessage
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$CallMarkCopyWith<$Res>? get spoken {
    if (_self.spoken == null) {
    return null;
  }

  return $CallMarkCopyWith<$Res>(_self.spoken!, (value) {
    return _then(_self.copyWith(spoken: value));
  });
}
}


/// @nodoc
mixin _$CallMark {

 String get id;@JsonKey(unknownEnumValue: CallKind.turn) CallKind get kind;/// How long the call was. Only on its end.
 int? get seconds;/// The owner spoke on before the answer was over.
 bool get interrupted;
/// Create a copy of CallMark
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CallMarkCopyWith<CallMark> get copyWith => _$CallMarkCopyWithImpl<CallMark>(this as CallMark, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as CallMark;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CallMark&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.kind, _this.kind) || other.kind == _this.kind)&&(identical(other.seconds, _this.seconds) || other.seconds == _this.seconds)&&(identical(other.interrupted, _this.interrupted) || other.interrupted == _this.interrupted));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as CallMark;
  return Object.hash(runtimeType,_this.id,_this.kind,_this.seconds,_this.interrupted);
}

@override
String toString() {
  final _this = this as CallMark;
  return 'CallMark(id: ${_this.id}, kind: ${_this.kind}, seconds: ${_this.seconds}, interrupted: ${_this.interrupted})';
}


}

/// @nodoc
abstract mixin class $CallMarkCopyWith<$Res>  {
  factory $CallMarkCopyWith(CallMark value, $Res Function(CallMark) _then) = _$CallMarkCopyWithImpl;
@useResult
$Res call({
 String id,@JsonKey(unknownEnumValue: CallKind.turn) CallKind kind, int? seconds, bool interrupted
});




}
/// @nodoc
class _$CallMarkCopyWithImpl<$Res>
    implements $CallMarkCopyWith<$Res> {
  _$CallMarkCopyWithImpl(this._self, this._then);

  final CallMark _self;
  final $Res Function(CallMark) _then;

/// Create a copy of CallMark
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? kind = null,Object? seconds = freezed,Object? interrupted = null,}) {
  return _then(CallMark(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,kind: null == kind ? _self.kind : kind // ignore: cast_nullable_to_non_nullable
as CallKind,seconds: freezed == seconds ? _self.seconds : seconds // ignore: cast_nullable_to_non_nullable
as int?,interrupted: null == interrupted ? _self.interrupted : interrupted // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [CallMark].
extension CallMarkPatterns on CallMark {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _CallMark value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _CallMark() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _CallMark value)  $default,){
final _that = this;
switch (_that) {
case _CallMark():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _CallMark value)?  $default,){
final _that = this;
switch (_that) {
case _CallMark() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id, @JsonKey(unknownEnumValue: CallKind.turn)  CallKind kind,  int? seconds,  bool interrupted)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _CallMark() when $default != null:
return $default(_that.id,_that.kind,_that.seconds,_that.interrupted);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id, @JsonKey(unknownEnumValue: CallKind.turn)  CallKind kind,  int? seconds,  bool interrupted)  $default,) {final _that = this;
switch (_that) {
case _CallMark():
return $default(_that.id,_that.kind,_that.seconds,_that.interrupted);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id, @JsonKey(unknownEnumValue: CallKind.turn)  CallKind kind,  int? seconds,  bool interrupted)?  $default,) {final _that = this;
switch (_that) {
case _CallMark() when $default != null:
return $default(_that.id,_that.kind,_that.seconds,_that.interrupted);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _CallMark implements CallMark {
  const _CallMark({required this.id, @JsonKey(unknownEnumValue: CallKind.turn) required this.kind, this.seconds, this.interrupted = false});
  factory _CallMark.fromJson(Map<String, dynamic> json) => _$CallMarkFromJson(json);

@override final  String id;
@override@JsonKey(unknownEnumValue: CallKind.turn) final  CallKind kind;
/// How long the call was. Only on its end.
@override final  int? seconds;
/// The owner spoke on before the answer was over.
@override@JsonKey() final  bool interrupted;

/// Create a copy of CallMark
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$CallMarkCopyWith<_CallMark> get copyWith => __$CallMarkCopyWithImpl<_CallMark>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _CallMark&&(identical(other.id, id) || other.id == id)&&(identical(other.kind, kind) || other.kind == kind)&&(identical(other.seconds, seconds) || other.seconds == seconds)&&(identical(other.interrupted, interrupted) || other.interrupted == interrupted));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,id,kind,seconds,interrupted);
}

@override
String toString() {
    return 'CallMark(id: $id, kind: $kind, seconds: $seconds, interrupted: $interrupted)';
}


}

/// @nodoc
abstract mixin class _$CallMarkCopyWith<$Res> implements $CallMarkCopyWith<$Res> {
  factory _$CallMarkCopyWith(_CallMark value, $Res Function(_CallMark) _then) = __$CallMarkCopyWithImpl;
@override @useResult
$Res call({
 String id,@JsonKey(unknownEnumValue: CallKind.turn) CallKind kind, int? seconds, bool interrupted
});




}
/// @nodoc
class __$CallMarkCopyWithImpl<$Res>
    implements _$CallMarkCopyWith<$Res> {
  __$CallMarkCopyWithImpl(this._self, this._then);

  final _CallMark _self;
  final $Res Function(_CallMark) _then;

/// Create a copy of CallMark
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? kind = null,Object? seconds = freezed,Object? interrupted = null,}) {
  return _then(_CallMark(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,kind: null == kind ? _self.kind : kind // ignore: cast_nullable_to_non_nullable
as CallKind,seconds: freezed == seconds ? _self.seconds : seconds // ignore: cast_nullable_to_non_nullable
as int?,interrupted: null == interrupted ? _self.interrupted : interrupted // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

// dart format on
