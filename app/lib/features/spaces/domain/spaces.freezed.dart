// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'spaces.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$Space {

 String get id; String get title; String get placement; int get revision; int get contentVersion; bool get forum; bool get attached; bool get visible;@JsonKey(name: 'refreshFailed', defaultValue: false) bool get failed;@JsonKey(fromJson: _attempt) DateTime? get lastAttempt;@JsonKey(readValue: _htmlVersion) int? get htmlVersion; Json? get schedule; Json? get screen; Json? get data; List<Json> get posts; Json? get page; Json? get selected; Json? get summary;
/// Create a copy of Space
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SpaceCopyWith<Space> get copyWith => _$SpaceCopyWithImpl<Space>(this as Space, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as Space;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Space&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.title, _this.title) || other.title == _this.title)&&(identical(other.placement, _this.placement) || other.placement == _this.placement)&&(identical(other.revision, _this.revision) || other.revision == _this.revision)&&(identical(other.contentVersion, _this.contentVersion) || other.contentVersion == _this.contentVersion)&&(identical(other.forum, _this.forum) || other.forum == _this.forum)&&(identical(other.attached, _this.attached) || other.attached == _this.attached)&&(identical(other.visible, _this.visible) || other.visible == _this.visible)&&(identical(other.failed, _this.failed) || other.failed == _this.failed)&&(identical(other.lastAttempt, _this.lastAttempt) || other.lastAttempt == _this.lastAttempt)&&(identical(other.htmlVersion, _this.htmlVersion) || other.htmlVersion == _this.htmlVersion)&&const DeepCollectionEquality().equals(other.schedule, _this.schedule)&&const DeepCollectionEquality().equals(other.screen, _this.screen)&&const DeepCollectionEquality().equals(other.data, _this.data)&&const DeepCollectionEquality().equals(other.posts, _this.posts)&&const DeepCollectionEquality().equals(other.page, _this.page)&&const DeepCollectionEquality().equals(other.selected, _this.selected)&&const DeepCollectionEquality().equals(other.summary, _this.summary));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as Space;
  return Object.hash(runtimeType,_this.id,_this.title,_this.placement,_this.revision,_this.contentVersion,_this.forum,_this.attached,_this.visible,_this.failed,_this.lastAttempt,_this.htmlVersion,const DeepCollectionEquality().hash(_this.schedule),const DeepCollectionEquality().hash(_this.screen),const DeepCollectionEquality().hash(_this.data),const DeepCollectionEquality().hash(_this.posts),const DeepCollectionEquality().hash(_this.page),const DeepCollectionEquality().hash(_this.selected),const DeepCollectionEquality().hash(_this.summary));
}

@override
String toString() {
  final _this = this as Space;
  return 'Space(id: ${_this.id}, title: ${_this.title}, placement: ${_this.placement}, revision: ${_this.revision}, contentVersion: ${_this.contentVersion}, forum: ${_this.forum}, attached: ${_this.attached}, visible: ${_this.visible}, failed: ${_this.failed}, lastAttempt: ${_this.lastAttempt}, htmlVersion: ${_this.htmlVersion}, schedule: ${_this.schedule}, screen: ${_this.screen}, data: ${_this.data}, posts: ${_this.posts}, page: ${_this.page}, selected: ${_this.selected}, summary: ${_this.summary})';
}


}

/// @nodoc
abstract mixin class $SpaceCopyWith<$Res>  {
  factory $SpaceCopyWith(Space value, $Res Function(Space) _then) = _$SpaceCopyWithImpl;
@useResult
$Res call({
 String id, String title, String placement, int revision, int contentVersion, bool forum, bool attached, bool visible,@JsonKey(name: 'refreshFailed', defaultValue: false) bool failed,@JsonKey(fromJson: _attempt) DateTime? lastAttempt,@JsonKey(readValue: _htmlVersion) int? htmlVersion, Json? schedule, Json? screen, Json? data, List<Json> posts, Json? page, Json? selected, Json? summary
});




}
/// @nodoc
class _$SpaceCopyWithImpl<$Res>
    implements $SpaceCopyWith<$Res> {
  _$SpaceCopyWithImpl(this._self, this._then);

  final Space _self;
  final $Res Function(Space) _then;

/// Create a copy of Space
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? title = null,Object? placement = null,Object? revision = null,Object? contentVersion = null,Object? forum = null,Object? attached = null,Object? visible = null,Object? failed = null,Object? lastAttempt = freezed,Object? htmlVersion = freezed,Object? schedule = freezed,Object? screen = freezed,Object? data = freezed,Object? posts = null,Object? page = freezed,Object? selected = freezed,Object? summary = freezed,}) {
  return _then(Space(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,placement: null == placement ? _self.placement : placement // ignore: cast_nullable_to_non_nullable
as String,revision: null == revision ? _self.revision : revision // ignore: cast_nullable_to_non_nullable
as int,contentVersion: null == contentVersion ? _self.contentVersion : contentVersion // ignore: cast_nullable_to_non_nullable
as int,forum: null == forum ? _self.forum : forum // ignore: cast_nullable_to_non_nullable
as bool,attached: null == attached ? _self.attached : attached // ignore: cast_nullable_to_non_nullable
as bool,visible: null == visible ? _self.visible : visible // ignore: cast_nullable_to_non_nullable
as bool,failed: null == failed ? _self.failed : failed // ignore: cast_nullable_to_non_nullable
as bool,lastAttempt: freezed == lastAttempt ? _self.lastAttempt : lastAttempt // ignore: cast_nullable_to_non_nullable
as DateTime?,htmlVersion: freezed == htmlVersion ? _self.htmlVersion : htmlVersion // ignore: cast_nullable_to_non_nullable
as int?,schedule: freezed == schedule ? _self.schedule : schedule // ignore: cast_nullable_to_non_nullable
as Json?,screen: freezed == screen ? _self.screen : screen // ignore: cast_nullable_to_non_nullable
as Json?,data: freezed == data ? _self.data : data // ignore: cast_nullable_to_non_nullable
as Json?,posts: null == posts ? _self.posts : posts // ignore: cast_nullable_to_non_nullable
as List<Json>,page: freezed == page ? _self.page : page // ignore: cast_nullable_to_non_nullable
as Json?,selected: freezed == selected ? _self.selected : selected // ignore: cast_nullable_to_non_nullable
as Json?,summary: freezed == summary ? _self.summary : summary // ignore: cast_nullable_to_non_nullable
as Json?,
  ));
}

}


/// Adds pattern-matching-related methods to [Space].
extension SpacePatterns on Space {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Space value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Space() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Space value)  $default,){
final _that = this;
switch (_that) {
case _Space():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Space value)?  $default,){
final _that = this;
switch (_that) {
case _Space() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String title,  String placement,  int revision,  int contentVersion,  bool forum,  bool attached,  bool visible, @JsonKey(name: 'refreshFailed', defaultValue: false)  bool failed, @JsonKey(fromJson: _attempt)  DateTime? lastAttempt, @JsonKey(readValue: _htmlVersion)  int? htmlVersion,  Json? schedule,  Json? screen,  Json? data,  List<Json> posts,  Json? page,  Json? selected,  Json? summary)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Space() when $default != null:
return $default(_that.id,_that.title,_that.placement,_that.revision,_that.contentVersion,_that.forum,_that.attached,_that.visible,_that.failed,_that.lastAttempt,_that.htmlVersion,_that.schedule,_that.screen,_that.data,_that.posts,_that.page,_that.selected,_that.summary);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String title,  String placement,  int revision,  int contentVersion,  bool forum,  bool attached,  bool visible, @JsonKey(name: 'refreshFailed', defaultValue: false)  bool failed, @JsonKey(fromJson: _attempt)  DateTime? lastAttempt, @JsonKey(readValue: _htmlVersion)  int? htmlVersion,  Json? schedule,  Json? screen,  Json? data,  List<Json> posts,  Json? page,  Json? selected,  Json? summary)  $default,) {final _that = this;
switch (_that) {
case _Space():
return $default(_that.id,_that.title,_that.placement,_that.revision,_that.contentVersion,_that.forum,_that.attached,_that.visible,_that.failed,_that.lastAttempt,_that.htmlVersion,_that.schedule,_that.screen,_that.data,_that.posts,_that.page,_that.selected,_that.summary);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String title,  String placement,  int revision,  int contentVersion,  bool forum,  bool attached,  bool visible, @JsonKey(name: 'refreshFailed', defaultValue: false)  bool failed, @JsonKey(fromJson: _attempt)  DateTime? lastAttempt, @JsonKey(readValue: _htmlVersion)  int? htmlVersion,  Json? schedule,  Json? screen,  Json? data,  List<Json> posts,  Json? page,  Json? selected,  Json? summary)?  $default,) {final _that = this;
switch (_that) {
case _Space() when $default != null:
return $default(_that.id,_that.title,_that.placement,_that.revision,_that.contentVersion,_that.forum,_that.attached,_that.visible,_that.failed,_that.lastAttempt,_that.htmlVersion,_that.schedule,_that.screen,_that.data,_that.posts,_that.page,_that.selected,_that.summary);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _Space extends Space {
  const _Space({required this.id, required this.title, required this.placement, required this.revision, required this.contentVersion, this.forum = false, this.attached = false, this.visible = false, @JsonKey(name: 'refreshFailed', defaultValue: false) required this.failed, @JsonKey(fromJson: _attempt) required this.lastAttempt, @JsonKey(readValue: _htmlVersion) required this.htmlVersion, required  Json? schedule, required  Json? screen, required  Json? data,  List<Json> posts = const [], required  Json? page, required  Json? selected, required  Json? summary}): _schedule = schedule,_screen = screen,_data = data,_posts = posts,_page = page,_selected = selected,_summary = summary,super._();
  factory _Space.fromJson(Map<String, dynamic> json) => _$SpaceFromJson(json);

@override final  String id;
@override final  String title;
@override final  String placement;
@override final  int revision;
@override final  int contentVersion;
@override@JsonKey() final  bool forum;
@override@JsonKey() final  bool attached;
@override@JsonKey() final  bool visible;
@override@JsonKey(name: 'refreshFailed', defaultValue: false) final  bool failed;
@override@JsonKey(fromJson: _attempt) final  DateTime? lastAttempt;
@override@JsonKey(readValue: _htmlVersion) final  int? htmlVersion;
 final  Json? _schedule;
@override Json? get schedule {
  final value = _schedule;
  if (value == null) return null;
  if (_schedule is EqualUnmodifiableMapView) return _schedule;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

 final  Json? _screen;
@override Json? get screen {
  final value = _screen;
  if (value == null) return null;
  if (_screen is EqualUnmodifiableMapView) return _screen;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

 final  Json? _data;
@override Json? get data {
  final value = _data;
  if (value == null) return null;
  if (_data is EqualUnmodifiableMapView) return _data;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

 final  List<Json> _posts;
@override@JsonKey() List<Json> get posts {
  if (_posts is EqualUnmodifiableListView) return _posts;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_posts);
}

 final  Json? _page;
@override Json? get page {
  final value = _page;
  if (value == null) return null;
  if (_page is EqualUnmodifiableMapView) return _page;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

 final  Json? _selected;
@override Json? get selected {
  final value = _selected;
  if (value == null) return null;
  if (_selected is EqualUnmodifiableMapView) return _selected;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}

 final  Json? _summary;
@override Json? get summary {
  final value = _summary;
  if (value == null) return null;
  if (_summary is EqualUnmodifiableMapView) return _summary;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(value);
}


/// Create a copy of Space
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$SpaceCopyWith<_Space> get copyWith => __$SpaceCopyWithImpl<_Space>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Space&&(identical(other.id, id) || other.id == id)&&(identical(other.title, title) || other.title == title)&&(identical(other.placement, placement) || other.placement == placement)&&(identical(other.revision, revision) || other.revision == revision)&&(identical(other.contentVersion, contentVersion) || other.contentVersion == contentVersion)&&(identical(other.forum, forum) || other.forum == forum)&&(identical(other.attached, attached) || other.attached == attached)&&(identical(other.visible, visible) || other.visible == visible)&&(identical(other.failed, failed) || other.failed == failed)&&(identical(other.lastAttempt, lastAttempt) || other.lastAttempt == lastAttempt)&&(identical(other.htmlVersion, htmlVersion) || other.htmlVersion == htmlVersion)&&const DeepCollectionEquality().equals(other.schedule, _schedule)&&const DeepCollectionEquality().equals(other.screen, _screen)&&const DeepCollectionEquality().equals(other.data, _data)&&const DeepCollectionEquality().equals(other.posts, _posts)&&const DeepCollectionEquality().equals(other.page, _page)&&const DeepCollectionEquality().equals(other.selected, _selected)&&const DeepCollectionEquality().equals(other.summary, _summary));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,id,title,placement,revision,contentVersion,forum,attached,visible,failed,lastAttempt,htmlVersion,const DeepCollectionEquality().hash(_schedule),const DeepCollectionEquality().hash(_screen),const DeepCollectionEquality().hash(_data),const DeepCollectionEquality().hash(_posts),const DeepCollectionEquality().hash(_page),const DeepCollectionEquality().hash(_selected),const DeepCollectionEquality().hash(_summary));
}

@override
String toString() {
    return 'Space(id: $id, title: $title, placement: $placement, revision: $revision, contentVersion: $contentVersion, forum: $forum, attached: $attached, visible: $visible, failed: $failed, lastAttempt: $lastAttempt, htmlVersion: $htmlVersion, schedule: $schedule, screen: $screen, data: $data, posts: $posts, page: $page, selected: $selected, summary: $summary)';
}


}

/// @nodoc
abstract mixin class _$SpaceCopyWith<$Res> implements $SpaceCopyWith<$Res> {
  factory _$SpaceCopyWith(_Space value, $Res Function(_Space) _then) = __$SpaceCopyWithImpl;
@override @useResult
$Res call({
 String id, String title, String placement, int revision, int contentVersion, bool forum, bool attached, bool visible,@JsonKey(name: 'refreshFailed', defaultValue: false) bool failed,@JsonKey(fromJson: _attempt) DateTime? lastAttempt,@JsonKey(readValue: _htmlVersion) int? htmlVersion, Json? schedule, Json? screen, Json? data, List<Json> posts, Json? page, Json? selected, Json? summary
});




}
/// @nodoc
class __$SpaceCopyWithImpl<$Res>
    implements _$SpaceCopyWith<$Res> {
  __$SpaceCopyWithImpl(this._self, this._then);

  final _Space _self;
  final $Res Function(_Space) _then;

/// Create a copy of Space
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? title = null,Object? placement = null,Object? revision = null,Object? contentVersion = null,Object? forum = null,Object? attached = null,Object? visible = null,Object? failed = null,Object? lastAttempt = freezed,Object? htmlVersion = freezed,Object? schedule = freezed,Object? screen = freezed,Object? data = freezed,Object? posts = null,Object? page = freezed,Object? selected = freezed,Object? summary = freezed,}) {
  return _then(_Space(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,placement: null == placement ? _self.placement : placement // ignore: cast_nullable_to_non_nullable
as String,revision: null == revision ? _self.revision : revision // ignore: cast_nullable_to_non_nullable
as int,contentVersion: null == contentVersion ? _self.contentVersion : contentVersion // ignore: cast_nullable_to_non_nullable
as int,forum: null == forum ? _self.forum : forum // ignore: cast_nullable_to_non_nullable
as bool,attached: null == attached ? _self.attached : attached // ignore: cast_nullable_to_non_nullable
as bool,visible: null == visible ? _self.visible : visible // ignore: cast_nullable_to_non_nullable
as bool,failed: null == failed ? _self.failed : failed // ignore: cast_nullable_to_non_nullable
as bool,lastAttempt: freezed == lastAttempt ? _self.lastAttempt : lastAttempt // ignore: cast_nullable_to_non_nullable
as DateTime?,htmlVersion: freezed == htmlVersion ? _self.htmlVersion : htmlVersion // ignore: cast_nullable_to_non_nullable
as int?,schedule: freezed == schedule ? _self._schedule : schedule // ignore: cast_nullable_to_non_nullable
as Json?,screen: freezed == screen ? _self._screen : screen // ignore: cast_nullable_to_non_nullable
as Json?,data: freezed == data ? _self._data : data // ignore: cast_nullable_to_non_nullable
as Json?,posts: null == posts ? _self._posts : posts // ignore: cast_nullable_to_non_nullable
as List<Json>,page: freezed == page ? _self._page : page // ignore: cast_nullable_to_non_nullable
as Json?,selected: freezed == selected ? _self._selected : selected // ignore: cast_nullable_to_non_nullable
as Json?,summary: freezed == summary ? _self._summary : summary // ignore: cast_nullable_to_non_nullable
as Json?,
  ));
}


}

// dart format on
