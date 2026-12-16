// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'models.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$ServiceHealth {

 String get id; String get name; bool get ok; String get detail;
/// Create a copy of ServiceHealth
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ServiceHealthCopyWith<ServiceHealth> get copyWith => _$ServiceHealthCopyWithImpl<ServiceHealth>(this as ServiceHealth, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as ServiceHealth;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ServiceHealth&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.name, _this.name) || other.name == _this.name)&&(identical(other.ok, _this.ok) || other.ok == _this.ok)&&(identical(other.detail, _this.detail) || other.detail == _this.detail));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as ServiceHealth;
  return Object.hash(runtimeType,_this.id,_this.name,_this.ok,_this.detail);
}

@override
String toString() {
  final _this = this as ServiceHealth;
  return 'ServiceHealth(id: ${_this.id}, name: ${_this.name}, ok: ${_this.ok}, detail: ${_this.detail})';
}


}

/// @nodoc
abstract mixin class $ServiceHealthCopyWith<$Res>  {
  factory $ServiceHealthCopyWith(ServiceHealth value, $Res Function(ServiceHealth) _then) = _$ServiceHealthCopyWithImpl;
@useResult
$Res call({
 String id, String name, bool ok, String detail
});




}
/// @nodoc
class _$ServiceHealthCopyWithImpl<$Res>
    implements $ServiceHealthCopyWith<$Res> {
  _$ServiceHealthCopyWithImpl(this._self, this._then);

  final ServiceHealth _self;
  final $Res Function(ServiceHealth) _then;

/// Create a copy of ServiceHealth
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? name = null,Object? ok = null,Object? detail = null,}) {
  return _then(ServiceHealth(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,ok: null == ok ? _self.ok : ok // ignore: cast_nullable_to_non_nullable
as bool,detail: null == detail ? _self.detail : detail // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [ServiceHealth].
extension ServiceHealthPatterns on ServiceHealth {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _ServiceHealth value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _ServiceHealth() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _ServiceHealth value)  $default,){
final _that = this;
switch (_that) {
case _ServiceHealth():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _ServiceHealth value)?  $default,){
final _that = this;
switch (_that) {
case _ServiceHealth() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String name,  bool ok,  String detail)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _ServiceHealth() when $default != null:
return $default(_that.id,_that.name,_that.ok,_that.detail);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String name,  bool ok,  String detail)  $default,) {final _that = this;
switch (_that) {
case _ServiceHealth():
return $default(_that.id,_that.name,_that.ok,_that.detail);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String name,  bool ok,  String detail)?  $default,) {final _that = this;
switch (_that) {
case _ServiceHealth() when $default != null:
return $default(_that.id,_that.name,_that.ok,_that.detail);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _ServiceHealth implements ServiceHealth {
  const _ServiceHealth({required this.id, required this.name, required this.ok, required this.detail});
  factory _ServiceHealth.fromJson(Map<String, dynamic> json) => _$ServiceHealthFromJson(json);

@override final  String id;
@override final  String name;
@override final  bool ok;
@override final  String detail;

/// Create a copy of ServiceHealth
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ServiceHealthCopyWith<_ServiceHealth> get copyWith => __$ServiceHealthCopyWithImpl<_ServiceHealth>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _ServiceHealth&&(identical(other.id, id) || other.id == id)&&(identical(other.name, name) || other.name == name)&&(identical(other.ok, ok) || other.ok == ok)&&(identical(other.detail, detail) || other.detail == detail));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,id,name,ok,detail);
}

@override
String toString() {
    return 'ServiceHealth(id: $id, name: $name, ok: $ok, detail: $detail)';
}


}

/// @nodoc
abstract mixin class _$ServiceHealthCopyWith<$Res> implements $ServiceHealthCopyWith<$Res> {
  factory _$ServiceHealthCopyWith(_ServiceHealth value, $Res Function(_ServiceHealth) _then) = __$ServiceHealthCopyWithImpl;
@override @useResult
$Res call({
 String id, String name, bool ok, String detail
});




}
/// @nodoc
class __$ServiceHealthCopyWithImpl<$Res>
    implements _$ServiceHealthCopyWith<$Res> {
  __$ServiceHealthCopyWithImpl(this._self, this._then);

  final _ServiceHealth _self;
  final $Res Function(_ServiceHealth) _then;

/// Create a copy of ServiceHealth
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? name = null,Object? ok = null,Object? detail = null,}) {
  return _then(_ServiceHealth(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,ok: null == ok ? _self.ok : ok // ignore: cast_nullable_to_non_nullable
as bool,detail: null == detail ? _self.detail : detail // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}


/// @nodoc
mixin _$Dashboard {

 DateTime get generatedAt; List<Task> get needsInput; List<Task> get active; Map<String, int> get counts; Usage get usage; List<ServiceHealth> get services;
/// Create a copy of Dashboard
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$DashboardCopyWith<Dashboard> get copyWith => _$DashboardCopyWithImpl<Dashboard>(this as Dashboard, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as Dashboard;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Dashboard&&(identical(other.generatedAt, _this.generatedAt) || other.generatedAt == _this.generatedAt)&&const DeepCollectionEquality().equals(other.needsInput, _this.needsInput)&&const DeepCollectionEquality().equals(other.active, _this.active)&&const DeepCollectionEquality().equals(other.counts, _this.counts)&&(identical(other.usage, _this.usage) || other.usage == _this.usage)&&const DeepCollectionEquality().equals(other.services, _this.services));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as Dashboard;
  return Object.hash(runtimeType,_this.generatedAt,const DeepCollectionEquality().hash(_this.needsInput),const DeepCollectionEquality().hash(_this.active),const DeepCollectionEquality().hash(_this.counts),_this.usage,const DeepCollectionEquality().hash(_this.services));
}

@override
String toString() {
  final _this = this as Dashboard;
  return 'Dashboard(generatedAt: ${_this.generatedAt}, needsInput: ${_this.needsInput}, active: ${_this.active}, counts: ${_this.counts}, usage: ${_this.usage}, services: ${_this.services})';
}


}

/// @nodoc
abstract mixin class $DashboardCopyWith<$Res>  {
  factory $DashboardCopyWith(Dashboard value, $Res Function(Dashboard) _then) = _$DashboardCopyWithImpl;
@useResult
$Res call({
 DateTime generatedAt, List<Task> needsInput, List<Task> active, Map<String, int> counts, Usage usage, List<ServiceHealth> services
});


$UsageCopyWith<$Res> get usage;

}
/// @nodoc
class _$DashboardCopyWithImpl<$Res>
    implements $DashboardCopyWith<$Res> {
  _$DashboardCopyWithImpl(this._self, this._then);

  final Dashboard _self;
  final $Res Function(Dashboard) _then;

/// Create a copy of Dashboard
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? generatedAt = null,Object? needsInput = null,Object? active = null,Object? counts = null,Object? usage = null,Object? services = null,}) {
  return _then(Dashboard(
generatedAt: null == generatedAt ? _self.generatedAt : generatedAt // ignore: cast_nullable_to_non_nullable
as DateTime,needsInput: null == needsInput ? _self.needsInput : needsInput // ignore: cast_nullable_to_non_nullable
as List<Task>,active: null == active ? _self.active : active // ignore: cast_nullable_to_non_nullable
as List<Task>,counts: null == counts ? _self.counts : counts // ignore: cast_nullable_to_non_nullable
as Map<String, int>,usage: null == usage ? _self.usage : usage // ignore: cast_nullable_to_non_nullable
as Usage,services: null == services ? _self.services : services // ignore: cast_nullable_to_non_nullable
as List<ServiceHealth>,
  ));
}
/// Create a copy of Dashboard
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$UsageCopyWith<$Res> get usage {
  
  return $UsageCopyWith<$Res>(_self.usage, (value) {
    return _then(_self.copyWith(usage: value));
  });
}
}


/// Adds pattern-matching-related methods to [Dashboard].
extension DashboardPatterns on Dashboard {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Dashboard value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Dashboard() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Dashboard value)  $default,){
final _that = this;
switch (_that) {
case _Dashboard():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Dashboard value)?  $default,){
final _that = this;
switch (_that) {
case _Dashboard() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( DateTime generatedAt,  List<Task> needsInput,  List<Task> active,  Map<String, int> counts,  Usage usage,  List<ServiceHealth> services)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Dashboard() when $default != null:
return $default(_that.generatedAt,_that.needsInput,_that.active,_that.counts,_that.usage,_that.services);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( DateTime generatedAt,  List<Task> needsInput,  List<Task> active,  Map<String, int> counts,  Usage usage,  List<ServiceHealth> services)  $default,) {final _that = this;
switch (_that) {
case _Dashboard():
return $default(_that.generatedAt,_that.needsInput,_that.active,_that.counts,_that.usage,_that.services);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( DateTime generatedAt,  List<Task> needsInput,  List<Task> active,  Map<String, int> counts,  Usage usage,  List<ServiceHealth> services)?  $default,) {final _that = this;
switch (_that) {
case _Dashboard() when $default != null:
return $default(_that.generatedAt,_that.needsInput,_that.active,_that.counts,_that.usage,_that.services);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _Dashboard implements Dashboard {
  const _Dashboard({required this.generatedAt, required  List<Task> needsInput, required  List<Task> active, required  Map<String, int> counts, required this.usage, required  List<ServiceHealth> services}): _needsInput = needsInput,_active = active,_counts = counts,_services = services;
  factory _Dashboard.fromJson(Map<String, dynamic> json) => _$DashboardFromJson(json);

@override final  DateTime generatedAt;
 final  List<Task> _needsInput;
@override List<Task> get needsInput {
  if (_needsInput is EqualUnmodifiableListView) return _needsInput;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_needsInput);
}

 final  List<Task> _active;
@override List<Task> get active {
  if (_active is EqualUnmodifiableListView) return _active;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_active);
}

 final  Map<String, int> _counts;
@override Map<String, int> get counts {
  if (_counts is EqualUnmodifiableMapView) return _counts;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableMapView(_counts);
}

@override final  Usage usage;
 final  List<ServiceHealth> _services;
@override List<ServiceHealth> get services {
  if (_services is EqualUnmodifiableListView) return _services;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_services);
}


/// Create a copy of Dashboard
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$DashboardCopyWith<_Dashboard> get copyWith => __$DashboardCopyWithImpl<_Dashboard>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Dashboard&&(identical(other.generatedAt, generatedAt) || other.generatedAt == generatedAt)&&const DeepCollectionEquality().equals(other.needsInput, _needsInput)&&const DeepCollectionEquality().equals(other.active, _active)&&const DeepCollectionEquality().equals(other.counts, _counts)&&(identical(other.usage, usage) || other.usage == usage)&&const DeepCollectionEquality().equals(other.services, _services));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,generatedAt,const DeepCollectionEquality().hash(_needsInput),const DeepCollectionEquality().hash(_active),const DeepCollectionEquality().hash(_counts),usage,const DeepCollectionEquality().hash(_services));
}

@override
String toString() {
    return 'Dashboard(generatedAt: $generatedAt, needsInput: $needsInput, active: $active, counts: $counts, usage: $usage, services: $services)';
}


}

/// @nodoc
abstract mixin class _$DashboardCopyWith<$Res> implements $DashboardCopyWith<$Res> {
  factory _$DashboardCopyWith(_Dashboard value, $Res Function(_Dashboard) _then) = __$DashboardCopyWithImpl;
@override @useResult
$Res call({
 DateTime generatedAt, List<Task> needsInput, List<Task> active, Map<String, int> counts, Usage usage, List<ServiceHealth> services
});


@override $UsageCopyWith<$Res> get usage;

}
/// @nodoc
class __$DashboardCopyWithImpl<$Res>
    implements _$DashboardCopyWith<$Res> {
  __$DashboardCopyWithImpl(this._self, this._then);

  final _Dashboard _self;
  final $Res Function(_Dashboard) _then;

/// Create a copy of Dashboard
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? generatedAt = null,Object? needsInput = null,Object? active = null,Object? counts = null,Object? usage = null,Object? services = null,}) {
  return _then(_Dashboard(
generatedAt: null == generatedAt ? _self.generatedAt : generatedAt // ignore: cast_nullable_to_non_nullable
as DateTime,needsInput: null == needsInput ? _self._needsInput : needsInput // ignore: cast_nullable_to_non_nullable
as List<Task>,active: null == active ? _self._active : active // ignore: cast_nullable_to_non_nullable
as List<Task>,counts: null == counts ? _self._counts : counts // ignore: cast_nullable_to_non_nullable
as Map<String, int>,usage: null == usage ? _self.usage : usage // ignore: cast_nullable_to_non_nullable
as Usage,services: null == services ? _self._services : services // ignore: cast_nullable_to_non_nullable
as List<ServiceHealth>,
  ));
}

/// Create a copy of Dashboard
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$UsageCopyWith<$Res> get usage {
  
  return $UsageCopyWith<$Res>(_self.usage, (value) {
    return _then(_self.copyWith(usage: value));
  });
}
}

// dart format on
