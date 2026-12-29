// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'chat_controller.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$ChatState {

 String get roomId; RoomDirectory get directory; List<ChatMessage> get messages; Map<String, int> get seen; String? get version; String? get error; int? get more; bool get sending; ChatMessage? get quote; List<PlatformFile> get attachments; String get draft; String? get linked;/// Rooms where a reply is being written, with the message that will take its place once that is known.
 Map<String, String?> get writing;
/// Create a copy of ChatState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ChatStateCopyWith<ChatState> get copyWith => _$ChatStateCopyWithImpl<ChatState>(this as ChatState, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as ChatState;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ChatState&&(identical(other.roomId, _this.roomId) || other.roomId == _this.roomId)&&(identical(other.directory, _this.directory) || other.directory == _this.directory)&&const DeepCollectionEquality().equals(other.messages, _this.messages)&&const DeepCollectionEquality().equals(other.seen, _this.seen)&&(identical(other.version, _this.version) || other.version == _this.version)&&(identical(other.error, _this.error) || other.error == _this.error)&&(identical(other.more, _this.more) || other.more == _this.more)&&(identical(other.sending, _this.sending) || other.sending == _this.sending)&&(identical(other.quote, _this.quote) || other.quote == _this.quote)&&const DeepCollectionEquality().equals(other.attachments, _this.attachments)&&(identical(other.draft, _this.draft) || other.draft == _this.draft)&&(identical(other.linked, _this.linked) || other.linked == _this.linked)&&const DeepCollectionEquality().equals(other.writing, _this.writing));
}


@override
int get hashCode {
  final _this = this as ChatState;
  return Object.hash(runtimeType,_this.roomId,_this.directory,const DeepCollectionEquality().hash(_this.messages),const DeepCollectionEquality().hash(_this.seen),_this.version,_this.error,_this.more,_this.sending,_this.quote,const DeepCollectionEquality().hash(_this.attachments),_this.draft,_this.linked,const DeepCollectionEquality().hash(_this.writing));
}

@override
String toString() {
  final _this = this as ChatState;
  return 'ChatState(roomId: ${_this.roomId}, directory: ${_this.directory}, messages: ${_this.messages}, seen: ${_this.seen}, version: ${_this.version}, error: ${_this.error}, more: ${_this.more}, sending: ${_this.sending}, quote: ${_this.quote}, attachments: ${_this.attachments}, draft: ${_this.draft}, linked: ${_this.linked}, writing: ${_this.writing})';
}


}

/// @nodoc
abstract mixin class $ChatStateCopyWith<$Res>  {
  factory $ChatStateCopyWith(ChatState value, $Res Function(ChatState) _then) = _$ChatStateCopyWithImpl;
@useResult
$Res call({
 String roomId, RoomDirectory directory, List<ChatMessage> messages, Map<String, int> seen, String? version, String? error, int? more, bool sending, ChatMessage? quote, List<PlatformFile> attachments, String draft, String? linked, Map<String, String?> writing
});


$RoomDirectoryCopyWith<$Res> get directory;$ChatMessageCopyWith<$Res>? get quote;

}
/// @nodoc
class _$ChatStateCopyWithImpl<$Res>
    implements $ChatStateCopyWith<$Res> {
  _$ChatStateCopyWithImpl(this._self, this._then);

  final ChatState _self;
  final $Res Function(ChatState) _then;

/// Create a copy of ChatState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? roomId = null,Object? directory = null,Object? messages = null,Object? seen = null,Object? version = freezed,Object? error = freezed,Object? more = freezed,Object? sending = null,Object? quote = freezed,Object? attachments = null,Object? draft = null,Object? linked = freezed,Object? writing = null,}) {
  return _then(ChatState(
roomId: null == roomId ? _self.roomId : roomId // ignore: cast_nullable_to_non_nullable
as String,directory: null == directory ? _self.directory : directory // ignore: cast_nullable_to_non_nullable
as RoomDirectory,messages: null == messages ? _self.messages : messages // ignore: cast_nullable_to_non_nullable
as List<ChatMessage>,seen: null == seen ? _self.seen : seen // ignore: cast_nullable_to_non_nullable
as Map<String, int>,version: freezed == version ? _self.version : version // ignore: cast_nullable_to_non_nullable
as String?,error: freezed == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as String?,more: freezed == more ? _self.more : more // ignore: cast_nullable_to_non_nullable
as int?,sending: null == sending ? _self.sending : sending // ignore: cast_nullable_to_non_nullable
as bool,quote: freezed == quote ? _self.quote : quote // ignore: cast_nullable_to_non_nullable
as ChatMessage?,attachments: null == attachments ? _self.attachments : attachments // ignore: cast_nullable_to_non_nullable
as List<PlatformFile>,draft: null == draft ? _self.draft : draft // ignore: cast_nullable_to_non_nullable
as String,linked: freezed == linked ? _self.linked : linked // ignore: cast_nullable_to_non_nullable
as String?,writing: null == writing ? _self.writing : writing // ignore: cast_nullable_to_non_nullable
as Map<String, String?>,
  ));
}
/// Create a copy of ChatState
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$RoomDirectoryCopyWith<$Res> get directory {
  
  return $RoomDirectoryCopyWith<$Res>(_self.directory, (value) {
    return _then(_self.copyWith(directory: value));
  });
}/// Create a copy of ChatState
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$ChatMessageCopyWith<$Res>? get quote {
    if (_self.quote == null) {
    return null;
  }

  return $ChatMessageCopyWith<$Res>(_self.quote!, (value) {
    return _then(_self.copyWith(quote: value));
  });
}
}


/// Adds pattern-matching-related methods to [ChatState].
extension ChatStatePatterns on ChatState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _ChatState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _ChatState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _ChatState value)  $default,){
final _that = this;
switch (_that) {
case _ChatState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _ChatState value)?  $default,){
final _that = this;
switch (_that) {
case _ChatState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String roomId,  RoomDirectory directory,  List<ChatMessage> messages,  Map<String, int> seen,  String? version,  String? error,  int? more,  bool sending,  ChatMessage? quote,  List<PlatformFile> attachments,  String draft,  String? linked,  Map<String, String?> writing)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _ChatState() when $default != null:
return $default(_that.roomId,_that.directory,_that.messages,_that.seen,_that.version,_that.error,_that.more,_that.sending,_that.quote,_that.attachments,_that.draft,_that.linked,_that.writing);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String roomId,  RoomDirectory directory,  List<ChatMessage> messages,  Map<String, int> seen,  String? version,  String? error,  int? more,  bool sending,  ChatMessage? quote,  List<PlatformFile> attachments,  String draft,  String? linked,  Map<String, String?> writing)  $default,) {final _that = this;
switch (_that) {
case _ChatState():
return $default(_that.roomId,_that.directory,_that.messages,_that.seen,_that.version,_that.error,_that.more,_that.sending,_that.quote,_that.attachments,_that.draft,_that.linked,_that.writing);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String roomId,  RoomDirectory directory,  List<ChatMessage> messages,  Map<String, int> seen,  String? version,  String? error,  int? more,  bool sending,  ChatMessage? quote,  List<PlatformFile> attachments,  String draft,  String? linked,  Map<String, String?> writing)?  $default,) {final _that = this;
switch (_that) {
case _ChatState() when $default != null:
return $default(_that.roomId,_that.directory,_that.messages,_that.seen,_that.version,_that.error,_that.more,_that.sending,_that.quote,_that.attachments,_that.draft,_that.linked,_that.writing);case _:
  return null;

}
}

}

/// @nodoc


class _ChatState implements ChatState {
  const _ChatState({this.roomId = 'chat', this.directory = const RoomDirectory([], []),  List<ChatMessage> messages = const [],  Map<String, int> seen = const {}, this.version, this.error, this.more, this.sending = false, this.quote,  List<PlatformFile> attachments = const [], this.draft = '', this.linked,  Map<String, String?> writing = const {}}): _messages = messages,_seen = seen,_attachments = attachments,_writing = writing;
  

@override@JsonKey() final  String roomId;
@override@JsonKey() final  RoomDirectory directory;
 final  List<ChatMessage> _messages;
@override@JsonKey() List<ChatMessage> get messages {
  if (_messages is EqualUnmodifiableListView) return _messages;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_messages);
}

 final  Map<String, int> _seen;
@override@JsonKey() Map<String, int> get seen {
  if (_seen is EqualUnmodifiableMapView) return _seen;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_seen);
}

@override final  String? version;
@override final  String? error;
@override final  int? more;
@override@JsonKey() final  bool sending;
@override final  ChatMessage? quote;
 final  List<PlatformFile> _attachments;
@override@JsonKey() List<PlatformFile> get attachments {
  if (_attachments is EqualUnmodifiableListView) return _attachments;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_attachments);
}

@override@JsonKey() final  String draft;
@override final  String? linked;
/// Rooms where a reply is being written, with the message that will take its place once that is known.
 final  Map<String, String?> _writing;
/// Rooms where a reply is being written, with the message that will take its place once that is known.
@override@JsonKey() Map<String, String?> get writing {
  if (_writing is EqualUnmodifiableMapView) return _writing;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_writing);
}


/// Create a copy of ChatState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ChatStateCopyWith<_ChatState> get copyWith => __$ChatStateCopyWithImpl<_ChatState>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _ChatState&&(identical(other.roomId, roomId) || other.roomId == roomId)&&(identical(other.directory, directory) || other.directory == directory)&&const DeepCollectionEquality().equals(other.messages, _messages)&&const DeepCollectionEquality().equals(other.seen, _seen)&&(identical(other.version, version) || other.version == version)&&(identical(other.error, error) || other.error == error)&&(identical(other.more, more) || other.more == more)&&(identical(other.sending, sending) || other.sending == sending)&&(identical(other.quote, quote) || other.quote == quote)&&const DeepCollectionEquality().equals(other.attachments, _attachments)&&(identical(other.draft, draft) || other.draft == draft)&&(identical(other.linked, linked) || other.linked == linked)&&const DeepCollectionEquality().equals(other.writing, _writing));
}


@override
int get hashCode {
    return Object.hash(runtimeType,roomId,directory,const DeepCollectionEquality().hash(_messages),const DeepCollectionEquality().hash(_seen),version,error,more,sending,quote,const DeepCollectionEquality().hash(_attachments),draft,linked,const DeepCollectionEquality().hash(_writing));
}

@override
String toString() {
    return 'ChatState(roomId: $roomId, directory: $directory, messages: $messages, seen: $seen, version: $version, error: $error, more: $more, sending: $sending, quote: $quote, attachments: $attachments, draft: $draft, linked: $linked, writing: $writing)';
}


}

/// @nodoc
abstract mixin class _$ChatStateCopyWith<$Res> implements $ChatStateCopyWith<$Res> {
  factory _$ChatStateCopyWith(_ChatState value, $Res Function(_ChatState) _then) = __$ChatStateCopyWithImpl;
@override @useResult
$Res call({
 String roomId, RoomDirectory directory, List<ChatMessage> messages, Map<String, int> seen, String? version, String? error, int? more, bool sending, ChatMessage? quote, List<PlatformFile> attachments, String draft, String? linked, Map<String, String?> writing
});


@override $RoomDirectoryCopyWith<$Res> get directory;@override $ChatMessageCopyWith<$Res>? get quote;

}
/// @nodoc
class __$ChatStateCopyWithImpl<$Res>
    implements _$ChatStateCopyWith<$Res> {
  __$ChatStateCopyWithImpl(this._self, this._then);

  final _ChatState _self;
  final $Res Function(_ChatState) _then;

/// Create a copy of ChatState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? roomId = null,Object? directory = null,Object? messages = null,Object? seen = null,Object? version = freezed,Object? error = freezed,Object? more = freezed,Object? sending = null,Object? quote = freezed,Object? attachments = null,Object? draft = null,Object? linked = freezed,Object? writing = null,}) {
  return _then(_ChatState(
roomId: null == roomId ? _self.roomId : roomId // ignore: cast_nullable_to_non_nullable
as String,directory: null == directory ? _self.directory : directory // ignore: cast_nullable_to_non_nullable
as RoomDirectory,messages: null == messages ? _self._messages : messages // ignore: cast_nullable_to_non_nullable
as List<ChatMessage>,seen: null == seen ? _self._seen : seen // ignore: cast_nullable_to_non_nullable
as Map<String, int>,version: freezed == version ? _self.version : version // ignore: cast_nullable_to_non_nullable
as String?,error: freezed == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as String?,more: freezed == more ? _self.more : more // ignore: cast_nullable_to_non_nullable
as int?,sending: null == sending ? _self.sending : sending // ignore: cast_nullable_to_non_nullable
as bool,quote: freezed == quote ? _self.quote : quote // ignore: cast_nullable_to_non_nullable
as ChatMessage?,attachments: null == attachments ? _self._attachments : attachments // ignore: cast_nullable_to_non_nullable
as List<PlatformFile>,draft: null == draft ? _self.draft : draft // ignore: cast_nullable_to_non_nullable
as String,linked: freezed == linked ? _self.linked : linked // ignore: cast_nullable_to_non_nullable
as String?,writing: null == writing ? _self._writing : writing // ignore: cast_nullable_to_non_nullable
as Map<String, String?>,
  ));
}

/// Create a copy of ChatState
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$RoomDirectoryCopyWith<$Res> get directory {
  
  return $RoomDirectoryCopyWith<$Res>(_self.directory, (value) {
    return _then(_self.copyWith(directory: value));
  });
}/// Create a copy of ChatState
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$ChatMessageCopyWith<$Res>? get quote {
    if (_self.quote == null) {
    return null;
  }

  return $ChatMessageCopyWith<$Res>(_self.quote!, (value) {
    return _then(_self.copyWith(quote: value));
  });
}
}

// dart format on
