// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'settings.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$UsageWindow {

@JsonKey(fromJson: _round) int? get pct; DateTime? get resetsAt;
/// Create a copy of UsageWindow
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$UsageWindowCopyWith<UsageWindow> get copyWith => _$UsageWindowCopyWithImpl<UsageWindow>(this as UsageWindow, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as UsageWindow;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is UsageWindow&&(identical(other.pct, _this.pct) || other.pct == _this.pct)&&(identical(other.resetsAt, _this.resetsAt) || other.resetsAt == _this.resetsAt));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as UsageWindow;
  return Object.hash(runtimeType,_this.pct,_this.resetsAt);
}

@override
String toString() {
  final _this = this as UsageWindow;
  return 'UsageWindow(pct: ${_this.pct}, resetsAt: ${_this.resetsAt})';
}


}

/// @nodoc
abstract mixin class $UsageWindowCopyWith<$Res>  {
  factory $UsageWindowCopyWith(UsageWindow value, $Res Function(UsageWindow) _then) = _$UsageWindowCopyWithImpl;
@useResult
$Res call({
@JsonKey(fromJson: _round) int? pct, DateTime? resetsAt
});




}
/// @nodoc
class _$UsageWindowCopyWithImpl<$Res>
    implements $UsageWindowCopyWith<$Res> {
  _$UsageWindowCopyWithImpl(this._self, this._then);

  final UsageWindow _self;
  final $Res Function(UsageWindow) _then;

/// Create a copy of UsageWindow
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? pct = freezed,Object? resetsAt = freezed,}) {
  return _then(UsageWindow(
pct: freezed == pct ? _self.pct : pct // ignore: cast_nullable_to_non_nullable
as int?,resetsAt: freezed == resetsAt ? _self.resetsAt : resetsAt // ignore: cast_nullable_to_non_nullable
as DateTime?,
  ));
}

}


/// Adds pattern-matching-related methods to [UsageWindow].
extension UsageWindowPatterns on UsageWindow {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _UsageWindow value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _UsageWindow() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _UsageWindow value)  $default,){
final _that = this;
switch (_that) {
case _UsageWindow():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _UsageWindow value)?  $default,){
final _that = this;
switch (_that) {
case _UsageWindow() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function(@JsonKey(fromJson: _round)  int? pct,  DateTime? resetsAt)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _UsageWindow() when $default != null:
return $default(_that.pct,_that.resetsAt);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function(@JsonKey(fromJson: _round)  int? pct,  DateTime? resetsAt)  $default,) {final _that = this;
switch (_that) {
case _UsageWindow():
return $default(_that.pct,_that.resetsAt);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function(@JsonKey(fromJson: _round)  int? pct,  DateTime? resetsAt)?  $default,) {final _that = this;
switch (_that) {
case _UsageWindow() when $default != null:
return $default(_that.pct,_that.resetsAt);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _UsageWindow implements UsageWindow {
  const _UsageWindow({@JsonKey(fromJson: _round) required this.pct, required this.resetsAt});
  factory _UsageWindow.fromJson(Map<String, dynamic> json) => _$UsageWindowFromJson(json);

@override@JsonKey(fromJson: _round) final  int? pct;
@override final  DateTime? resetsAt;

/// Create a copy of UsageWindow
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$UsageWindowCopyWith<_UsageWindow> get copyWith => __$UsageWindowCopyWithImpl<_UsageWindow>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _UsageWindow&&(identical(other.pct, pct) || other.pct == pct)&&(identical(other.resetsAt, resetsAt) || other.resetsAt == resetsAt));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,pct,resetsAt);
}

@override
String toString() {
    return 'UsageWindow(pct: $pct, resetsAt: $resetsAt)';
}


}

/// @nodoc
abstract mixin class _$UsageWindowCopyWith<$Res> implements $UsageWindowCopyWith<$Res> {
  factory _$UsageWindowCopyWith(_UsageWindow value, $Res Function(_UsageWindow) _then) = __$UsageWindowCopyWithImpl;
@override @useResult
$Res call({
@JsonKey(fromJson: _round) int? pct, DateTime? resetsAt
});




}
/// @nodoc
class __$UsageWindowCopyWithImpl<$Res>
    implements _$UsageWindowCopyWith<$Res> {
  __$UsageWindowCopyWithImpl(this._self, this._then);

  final _UsageWindow _self;
  final $Res Function(_UsageWindow) _then;

/// Create a copy of UsageWindow
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? pct = freezed,Object? resetsAt = freezed,}) {
  return _then(_UsageWindow(
pct: freezed == pct ? _self.pct : pct // ignore: cast_nullable_to_non_nullable
as int?,resetsAt: freezed == resetsAt ? _self.resetsAt : resetsAt // ignore: cast_nullable_to_non_nullable
as DateTime?,
  ));
}


}


/// @nodoc
mixin _$QuotaWindow {

 int? get remaining;@JsonKey(name: 'resetsAt') DateTime? get reset;
/// Create a copy of QuotaWindow
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$QuotaWindowCopyWith<QuotaWindow> get copyWith => _$QuotaWindowCopyWithImpl<QuotaWindow>(this as QuotaWindow, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as QuotaWindow;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is QuotaWindow&&(identical(other.remaining, _this.remaining) || other.remaining == _this.remaining)&&(identical(other.reset, _this.reset) || other.reset == _this.reset));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as QuotaWindow;
  return Object.hash(runtimeType,_this.remaining,_this.reset);
}

@override
String toString() {
  final _this = this as QuotaWindow;
  return 'QuotaWindow(remaining: ${_this.remaining}, reset: ${_this.reset})';
}


}

/// @nodoc
abstract mixin class $QuotaWindowCopyWith<$Res>  {
  factory $QuotaWindowCopyWith(QuotaWindow value, $Res Function(QuotaWindow) _then) = _$QuotaWindowCopyWithImpl;
@useResult
$Res call({
 int? remaining,@JsonKey(name: 'resetsAt') DateTime? reset
});




}
/// @nodoc
class _$QuotaWindowCopyWithImpl<$Res>
    implements $QuotaWindowCopyWith<$Res> {
  _$QuotaWindowCopyWithImpl(this._self, this._then);

  final QuotaWindow _self;
  final $Res Function(QuotaWindow) _then;

/// Create a copy of QuotaWindow
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? remaining = freezed,Object? reset = freezed,}) {
  return _then(QuotaWindow(
remaining: freezed == remaining ? _self.remaining : remaining // ignore: cast_nullable_to_non_nullable
as int?,reset: freezed == reset ? _self.reset : reset // ignore: cast_nullable_to_non_nullable
as DateTime?,
  ));
}

}


/// Adds pattern-matching-related methods to [QuotaWindow].
extension QuotaWindowPatterns on QuotaWindow {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _QuotaWindow value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _QuotaWindow() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _QuotaWindow value)  $default,){
final _that = this;
switch (_that) {
case _QuotaWindow():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _QuotaWindow value)?  $default,){
final _that = this;
switch (_that) {
case _QuotaWindow() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( int? remaining, @JsonKey(name: 'resetsAt')  DateTime? reset)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _QuotaWindow() when $default != null:
return $default(_that.remaining,_that.reset);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( int? remaining, @JsonKey(name: 'resetsAt')  DateTime? reset)  $default,) {final _that = this;
switch (_that) {
case _QuotaWindow():
return $default(_that.remaining,_that.reset);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( int? remaining, @JsonKey(name: 'resetsAt')  DateTime? reset)?  $default,) {final _that = this;
switch (_that) {
case _QuotaWindow() when $default != null:
return $default(_that.remaining,_that.reset);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _QuotaWindow implements QuotaWindow {
  const _QuotaWindow({required this.remaining, @JsonKey(name: 'resetsAt') required this.reset});
  factory _QuotaWindow.fromJson(Map<String, dynamic> json) => _$QuotaWindowFromJson(json);

@override final  int? remaining;
@override@JsonKey(name: 'resetsAt') final  DateTime? reset;

/// Create a copy of QuotaWindow
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$QuotaWindowCopyWith<_QuotaWindow> get copyWith => __$QuotaWindowCopyWithImpl<_QuotaWindow>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _QuotaWindow&&(identical(other.remaining, remaining) || other.remaining == remaining)&&(identical(other.reset, reset) || other.reset == reset));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,remaining,reset);
}

@override
String toString() {
    return 'QuotaWindow(remaining: $remaining, reset: $reset)';
}


}

/// @nodoc
abstract mixin class _$QuotaWindowCopyWith<$Res> implements $QuotaWindowCopyWith<$Res> {
  factory _$QuotaWindowCopyWith(_QuotaWindow value, $Res Function(_QuotaWindow) _then) = __$QuotaWindowCopyWithImpl;
@override @useResult
$Res call({
 int? remaining,@JsonKey(name: 'resetsAt') DateTime? reset
});




}
/// @nodoc
class __$QuotaWindowCopyWithImpl<$Res>
    implements _$QuotaWindowCopyWith<$Res> {
  __$QuotaWindowCopyWithImpl(this._self, this._then);

  final _QuotaWindow _self;
  final $Res Function(_QuotaWindow) _then;

/// Create a copy of QuotaWindow
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? remaining = freezed,Object? reset = freezed,}) {
  return _then(_QuotaWindow(
remaining: freezed == remaining ? _self.remaining : remaining // ignore: cast_nullable_to_non_nullable
as int?,reset: freezed == reset ? _self.reset : reset // ignore: cast_nullable_to_non_nullable
as DateTime?,
  ));
}


}


/// @nodoc
mixin _$Credit {

 String get kind; String get unit; num get amount; DateTime? get expiresAt;
/// Create a copy of Credit
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CreditCopyWith<Credit> get copyWith => _$CreditCopyWithImpl<Credit>(this as Credit, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as Credit;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Credit&&(identical(other.kind, _this.kind) || other.kind == _this.kind)&&(identical(other.unit, _this.unit) || other.unit == _this.unit)&&(identical(other.amount, _this.amount) || other.amount == _this.amount)&&(identical(other.expiresAt, _this.expiresAt) || other.expiresAt == _this.expiresAt));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as Credit;
  return Object.hash(runtimeType,_this.kind,_this.unit,_this.amount,_this.expiresAt);
}

@override
String toString() {
  final _this = this as Credit;
  return 'Credit(kind: ${_this.kind}, unit: ${_this.unit}, amount: ${_this.amount}, expiresAt: ${_this.expiresAt})';
}


}

/// @nodoc
abstract mixin class $CreditCopyWith<$Res>  {
  factory $CreditCopyWith(Credit value, $Res Function(Credit) _then) = _$CreditCopyWithImpl;
@useResult
$Res call({
 String kind, String unit, num amount, DateTime? expiresAt
});




}
/// @nodoc
class _$CreditCopyWithImpl<$Res>
    implements $CreditCopyWith<$Res> {
  _$CreditCopyWithImpl(this._self, this._then);

  final Credit _self;
  final $Res Function(Credit) _then;

/// Create a copy of Credit
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? kind = null,Object? unit = null,Object? amount = null,Object? expiresAt = freezed,}) {
  return _then(Credit(
kind: null == kind ? _self.kind : kind // ignore: cast_nullable_to_non_nullable
as String,unit: null == unit ? _self.unit : unit // ignore: cast_nullable_to_non_nullable
as String,amount: null == amount ? _self.amount : amount // ignore: cast_nullable_to_non_nullable
as num,expiresAt: freezed == expiresAt ? _self.expiresAt : expiresAt // ignore: cast_nullable_to_non_nullable
as DateTime?,
  ));
}

}


/// Adds pattern-matching-related methods to [Credit].
extension CreditPatterns on Credit {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Credit value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Credit() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Credit value)  $default,){
final _that = this;
switch (_that) {
case _Credit():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Credit value)?  $default,){
final _that = this;
switch (_that) {
case _Credit() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String kind,  String unit,  num amount,  DateTime? expiresAt)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Credit() when $default != null:
return $default(_that.kind,_that.unit,_that.amount,_that.expiresAt);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String kind,  String unit,  num amount,  DateTime? expiresAt)  $default,) {final _that = this;
switch (_that) {
case _Credit():
return $default(_that.kind,_that.unit,_that.amount,_that.expiresAt);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String kind,  String unit,  num amount,  DateTime? expiresAt)?  $default,) {final _that = this;
switch (_that) {
case _Credit() when $default != null:
return $default(_that.kind,_that.unit,_that.amount,_that.expiresAt);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _Credit implements Credit {
  const _Credit({required this.kind, required this.unit, required this.amount, required this.expiresAt});
  factory _Credit.fromJson(Map<String, dynamic> json) => _$CreditFromJson(json);

@override final  String kind;
@override final  String unit;
@override final  num amount;
@override final  DateTime? expiresAt;

/// Create a copy of Credit
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$CreditCopyWith<_Credit> get copyWith => __$CreditCopyWithImpl<_Credit>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Credit&&(identical(other.kind, kind) || other.kind == kind)&&(identical(other.unit, unit) || other.unit == unit)&&(identical(other.amount, amount) || other.amount == amount)&&(identical(other.expiresAt, expiresAt) || other.expiresAt == expiresAt));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,kind,unit,amount,expiresAt);
}

@override
String toString() {
    return 'Credit(kind: $kind, unit: $unit, amount: $amount, expiresAt: $expiresAt)';
}


}

/// @nodoc
abstract mixin class _$CreditCopyWith<$Res> implements $CreditCopyWith<$Res> {
  factory _$CreditCopyWith(_Credit value, $Res Function(_Credit) _then) = __$CreditCopyWithImpl;
@override @useResult
$Res call({
 String kind, String unit, num amount, DateTime? expiresAt
});




}
/// @nodoc
class __$CreditCopyWithImpl<$Res>
    implements _$CreditCopyWith<$Res> {
  __$CreditCopyWithImpl(this._self, this._then);

  final _Credit _self;
  final $Res Function(_Credit) _then;

/// Create a copy of Credit
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? kind = null,Object? unit = null,Object? amount = null,Object? expiresAt = freezed,}) {
  return _then(_Credit(
kind: null == kind ? _self.kind : kind // ignore: cast_nullable_to_non_nullable
as String,unit: null == unit ? _self.unit : unit // ignore: cast_nullable_to_non_nullable
as String,amount: null == amount ? _self.amount : amount // ignore: cast_nullable_to_non_nullable
as num,expiresAt: freezed == expiresAt ? _self.expiresAt : expiresAt // ignore: cast_nullable_to_non_nullable
as DateTime?,
  ));
}


}


/// @nodoc
mixin _$ProviderQuota {

 String get id; DateTime? get at;@JsonKey(fromJson: _window) QuotaWindow get five;@JsonKey(fromJson: _window) QuotaWindow get week; List<Credit> get credits; bool get stale;
/// Create a copy of ProviderQuota
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ProviderQuotaCopyWith<ProviderQuota> get copyWith => _$ProviderQuotaCopyWithImpl<ProviderQuota>(this as ProviderQuota, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as ProviderQuota;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ProviderQuota&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.at, _this.at) || other.at == _this.at)&&(identical(other.five, _this.five) || other.five == _this.five)&&(identical(other.week, _this.week) || other.week == _this.week)&&const DeepCollectionEquality().equals(other.credits, _this.credits)&&(identical(other.stale, _this.stale) || other.stale == _this.stale));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as ProviderQuota;
  return Object.hash(runtimeType,_this.id,_this.at,_this.five,_this.week,const DeepCollectionEquality().hash(_this.credits),_this.stale);
}

@override
String toString() {
  final _this = this as ProviderQuota;
  return 'ProviderQuota(id: ${_this.id}, at: ${_this.at}, five: ${_this.five}, week: ${_this.week}, credits: ${_this.credits}, stale: ${_this.stale})';
}


}

/// @nodoc
abstract mixin class $ProviderQuotaCopyWith<$Res>  {
  factory $ProviderQuotaCopyWith(ProviderQuota value, $Res Function(ProviderQuota) _then) = _$ProviderQuotaCopyWithImpl;
@useResult
$Res call({
 String id, DateTime? at,@JsonKey(fromJson: _window) QuotaWindow five,@JsonKey(fromJson: _window) QuotaWindow week, List<Credit> credits, bool stale
});


$QuotaWindowCopyWith<$Res> get five;$QuotaWindowCopyWith<$Res> get week;

}
/// @nodoc
class _$ProviderQuotaCopyWithImpl<$Res>
    implements $ProviderQuotaCopyWith<$Res> {
  _$ProviderQuotaCopyWithImpl(this._self, this._then);

  final ProviderQuota _self;
  final $Res Function(ProviderQuota) _then;

/// Create a copy of ProviderQuota
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? at = freezed,Object? five = null,Object? week = null,Object? credits = null,Object? stale = null,}) {
  return _then(ProviderQuota(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,at: freezed == at ? _self.at : at // ignore: cast_nullable_to_non_nullable
as DateTime?,five: null == five ? _self.five : five // ignore: cast_nullable_to_non_nullable
as QuotaWindow,week: null == week ? _self.week : week // ignore: cast_nullable_to_non_nullable
as QuotaWindow,credits: null == credits ? _self.credits : credits // ignore: cast_nullable_to_non_nullable
as List<Credit>,stale: null == stale ? _self.stale : stale // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}
/// Create a copy of ProviderQuota
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$QuotaWindowCopyWith<$Res> get five {
  
  return $QuotaWindowCopyWith<$Res>(_self.five, (value) {
    return _then(_self.copyWith(five: value));
  });
}/// Create a copy of ProviderQuota
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$QuotaWindowCopyWith<$Res> get week {
  
  return $QuotaWindowCopyWith<$Res>(_self.week, (value) {
    return _then(_self.copyWith(week: value));
  });
}
}


/// Adds pattern-matching-related methods to [ProviderQuota].
extension ProviderQuotaPatterns on ProviderQuota {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _ProviderQuota value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _ProviderQuota() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _ProviderQuota value)  $default,){
final _that = this;
switch (_that) {
case _ProviderQuota():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _ProviderQuota value)?  $default,){
final _that = this;
switch (_that) {
case _ProviderQuota() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  DateTime? at, @JsonKey(fromJson: _window)  QuotaWindow five, @JsonKey(fromJson: _window)  QuotaWindow week,  List<Credit> credits,  bool stale)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _ProviderQuota() when $default != null:
return $default(_that.id,_that.at,_that.five,_that.week,_that.credits,_that.stale);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  DateTime? at, @JsonKey(fromJson: _window)  QuotaWindow five, @JsonKey(fromJson: _window)  QuotaWindow week,  List<Credit> credits,  bool stale)  $default,) {final _that = this;
switch (_that) {
case _ProviderQuota():
return $default(_that.id,_that.at,_that.five,_that.week,_that.credits,_that.stale);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  DateTime? at, @JsonKey(fromJson: _window)  QuotaWindow five, @JsonKey(fromJson: _window)  QuotaWindow week,  List<Credit> credits,  bool stale)?  $default,) {final _that = this;
switch (_that) {
case _ProviderQuota() when $default != null:
return $default(_that.id,_that.at,_that.five,_that.week,_that.credits,_that.stale);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _ProviderQuota implements ProviderQuota {
  const _ProviderQuota({required this.id, required this.at, @JsonKey(fromJson: _window) required this.five, @JsonKey(fromJson: _window) required this.week,  List<Credit> credits = const [], this.stale = false}): _credits = credits;
  factory _ProviderQuota.fromJson(Map<String, dynamic> json) => _$ProviderQuotaFromJson(json);

@override final  String id;
@override final  DateTime? at;
@override@JsonKey(fromJson: _window) final  QuotaWindow five;
@override@JsonKey(fromJson: _window) final  QuotaWindow week;
 final  List<Credit> _credits;
@override@JsonKey() List<Credit> get credits {
  if (_credits is EqualUnmodifiableListView) return _credits;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_credits);
}

@override@JsonKey() final  bool stale;

/// Create a copy of ProviderQuota
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ProviderQuotaCopyWith<_ProviderQuota> get copyWith => __$ProviderQuotaCopyWithImpl<_ProviderQuota>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _ProviderQuota&&(identical(other.id, id) || other.id == id)&&(identical(other.at, at) || other.at == at)&&(identical(other.five, five) || other.five == five)&&(identical(other.week, week) || other.week == week)&&const DeepCollectionEquality().equals(other.credits, _credits)&&(identical(other.stale, stale) || other.stale == stale));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,id,at,five,week,const DeepCollectionEquality().hash(_credits),stale);
}

@override
String toString() {
    return 'ProviderQuota(id: $id, at: $at, five: $five, week: $week, credits: $credits, stale: $stale)';
}


}

/// @nodoc
abstract mixin class _$ProviderQuotaCopyWith<$Res> implements $ProviderQuotaCopyWith<$Res> {
  factory _$ProviderQuotaCopyWith(_ProviderQuota value, $Res Function(_ProviderQuota) _then) = __$ProviderQuotaCopyWithImpl;
@override @useResult
$Res call({
 String id, DateTime? at,@JsonKey(fromJson: _window) QuotaWindow five,@JsonKey(fromJson: _window) QuotaWindow week, List<Credit> credits, bool stale
});


@override $QuotaWindowCopyWith<$Res> get five;@override $QuotaWindowCopyWith<$Res> get week;

}
/// @nodoc
class __$ProviderQuotaCopyWithImpl<$Res>
    implements _$ProviderQuotaCopyWith<$Res> {
  __$ProviderQuotaCopyWithImpl(this._self, this._then);

  final _ProviderQuota _self;
  final $Res Function(_ProviderQuota) _then;

/// Create a copy of ProviderQuota
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? at = freezed,Object? five = null,Object? week = null,Object? credits = null,Object? stale = null,}) {
  return _then(_ProviderQuota(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,at: freezed == at ? _self.at : at // ignore: cast_nullable_to_non_nullable
as DateTime?,five: null == five ? _self.five : five // ignore: cast_nullable_to_non_nullable
as QuotaWindow,week: null == week ? _self.week : week // ignore: cast_nullable_to_non_nullable
as QuotaWindow,credits: null == credits ? _self._credits : credits // ignore: cast_nullable_to_non_nullable
as List<Credit>,stale: null == stale ? _self.stale : stale // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

/// Create a copy of ProviderQuota
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$QuotaWindowCopyWith<$Res> get five {
  
  return $QuotaWindowCopyWith<$Res>(_self.five, (value) {
    return _then(_self.copyWith(five: value));
  });
}/// Create a copy of ProviderQuota
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$QuotaWindowCopyWith<$Res> get week {
  
  return $QuotaWindowCopyWith<$Res>(_self.week, (value) {
    return _then(_self.copyWith(week: value));
  });
}
}


/// @nodoc
mixin _$Usage {

 List<ProviderQuota> get providers; DateTime? get at; bool get stale; UsageWindow get five; UsageWindow get week;
/// Create a copy of Usage
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$UsageCopyWith<Usage> get copyWith => _$UsageCopyWithImpl<Usage>(this as Usage, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as Usage;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Usage&&const DeepCollectionEquality().equals(other.providers, _this.providers)&&(identical(other.at, _this.at) || other.at == _this.at)&&(identical(other.stale, _this.stale) || other.stale == _this.stale)&&(identical(other.five, _this.five) || other.five == _this.five)&&(identical(other.week, _this.week) || other.week == _this.week));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as Usage;
  return Object.hash(runtimeType,const DeepCollectionEquality().hash(_this.providers),_this.at,_this.stale,_this.five,_this.week);
}

@override
String toString() {
  final _this = this as Usage;
  return 'Usage(providers: ${_this.providers}, at: ${_this.at}, stale: ${_this.stale}, five: ${_this.five}, week: ${_this.week})';
}


}

/// @nodoc
abstract mixin class $UsageCopyWith<$Res>  {
  factory $UsageCopyWith(Usage value, $Res Function(Usage) _then) = _$UsageCopyWithImpl;
@useResult
$Res call({
 List<ProviderQuota> providers, DateTime? at, bool stale, UsageWindow five, UsageWindow week
});


$UsageWindowCopyWith<$Res> get five;$UsageWindowCopyWith<$Res> get week;

}
/// @nodoc
class _$UsageCopyWithImpl<$Res>
    implements $UsageCopyWith<$Res> {
  _$UsageCopyWithImpl(this._self, this._then);

  final Usage _self;
  final $Res Function(Usage) _then;

/// Create a copy of Usage
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? providers = null,Object? at = freezed,Object? stale = null,Object? five = null,Object? week = null,}) {
  return _then(Usage(
providers: null == providers ? _self.providers : providers // ignore: cast_nullable_to_non_nullable
as List<ProviderQuota>,at: freezed == at ? _self.at : at // ignore: cast_nullable_to_non_nullable
as DateTime?,stale: null == stale ? _self.stale : stale // ignore: cast_nullable_to_non_nullable
as bool,five: null == five ? _self.five : five // ignore: cast_nullable_to_non_nullable
as UsageWindow,week: null == week ? _self.week : week // ignore: cast_nullable_to_non_nullable
as UsageWindow,
  ));
}
/// Create a copy of Usage
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$UsageWindowCopyWith<$Res> get five {
  
  return $UsageWindowCopyWith<$Res>(_self.five, (value) {
    return _then(_self.copyWith(five: value));
  });
}/// Create a copy of Usage
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$UsageWindowCopyWith<$Res> get week {
  
  return $UsageWindowCopyWith<$Res>(_self.week, (value) {
    return _then(_self.copyWith(week: value));
  });
}
}


/// Adds pattern-matching-related methods to [Usage].
extension UsagePatterns on Usage {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Usage value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Usage() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Usage value)  $default,){
final _that = this;
switch (_that) {
case _Usage():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Usage value)?  $default,){
final _that = this;
switch (_that) {
case _Usage() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( List<ProviderQuota> providers,  DateTime? at,  bool stale,  UsageWindow five,  UsageWindow week)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Usage() when $default != null:
return $default(_that.providers,_that.at,_that.stale,_that.five,_that.week);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( List<ProviderQuota> providers,  DateTime? at,  bool stale,  UsageWindow five,  UsageWindow week)  $default,) {final _that = this;
switch (_that) {
case _Usage():
return $default(_that.providers,_that.at,_that.stale,_that.five,_that.week);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( List<ProviderQuota> providers,  DateTime? at,  bool stale,  UsageWindow five,  UsageWindow week)?  $default,) {final _that = this;
switch (_that) {
case _Usage() when $default != null:
return $default(_that.providers,_that.at,_that.stale,_that.five,_that.week);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _Usage implements Usage {
  const _Usage({ List<ProviderQuota> providers = const [], required this.at, required this.stale, required this.five, required this.week}): _providers = providers;
  factory _Usage.fromJson(Map<String, dynamic> json) => _$UsageFromJson(json);

 final  List<ProviderQuota> _providers;
@override@JsonKey() List<ProviderQuota> get providers {
  if (_providers is EqualUnmodifiableListView) return _providers;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_providers);
}

@override final  DateTime? at;
@override final  bool stale;
@override final  UsageWindow five;
@override final  UsageWindow week;

/// Create a copy of Usage
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$UsageCopyWith<_Usage> get copyWith => __$UsageCopyWithImpl<_Usage>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Usage&&const DeepCollectionEquality().equals(other.providers, _providers)&&(identical(other.at, at) || other.at == at)&&(identical(other.stale, stale) || other.stale == stale)&&(identical(other.five, five) || other.five == five)&&(identical(other.week, week) || other.week == week));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(_providers),at,stale,five,week);
}

@override
String toString() {
    return 'Usage(providers: $providers, at: $at, stale: $stale, five: $five, week: $week)';
}


}

/// @nodoc
abstract mixin class _$UsageCopyWith<$Res> implements $UsageCopyWith<$Res> {
  factory _$UsageCopyWith(_Usage value, $Res Function(_Usage) _then) = __$UsageCopyWithImpl;
@override @useResult
$Res call({
 List<ProviderQuota> providers, DateTime? at, bool stale, UsageWindow five, UsageWindow week
});


@override $UsageWindowCopyWith<$Res> get five;@override $UsageWindowCopyWith<$Res> get week;

}
/// @nodoc
class __$UsageCopyWithImpl<$Res>
    implements _$UsageCopyWith<$Res> {
  __$UsageCopyWithImpl(this._self, this._then);

  final _Usage _self;
  final $Res Function(_Usage) _then;

/// Create a copy of Usage
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? providers = null,Object? at = freezed,Object? stale = null,Object? five = null,Object? week = null,}) {
  return _then(_Usage(
providers: null == providers ? _self._providers : providers // ignore: cast_nullable_to_non_nullable
as List<ProviderQuota>,at: freezed == at ? _self.at : at // ignore: cast_nullable_to_non_nullable
as DateTime?,stale: null == stale ? _self.stale : stale // ignore: cast_nullable_to_non_nullable
as bool,five: null == five ? _self.five : five // ignore: cast_nullable_to_non_nullable
as UsageWindow,week: null == week ? _self.week : week // ignore: cast_nullable_to_non_nullable
as UsageWindow,
  ));
}

/// Create a copy of Usage
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$UsageWindowCopyWith<$Res> get five {
  
  return $UsageWindowCopyWith<$Res>(_self.five, (value) {
    return _then(_self.copyWith(five: value));
  });
}/// Create a copy of Usage
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$UsageWindowCopyWith<$Res> get week {
  
  return $UsageWindowCopyWith<$Res>(_self.week, (value) {
    return _then(_self.copyWith(week: value));
  });
}
}


/// @nodoc
mixin _$AppRelease {

 String get versionName; int get versionCode; String get sha256; int get size;
/// Create a copy of AppRelease
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AppReleaseCopyWith<AppRelease> get copyWith => _$AppReleaseCopyWithImpl<AppRelease>(this as AppRelease, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as AppRelease;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AppRelease&&(identical(other.versionName, _this.versionName) || other.versionName == _this.versionName)&&(identical(other.versionCode, _this.versionCode) || other.versionCode == _this.versionCode)&&(identical(other.sha256, _this.sha256) || other.sha256 == _this.sha256)&&(identical(other.size, _this.size) || other.size == _this.size));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as AppRelease;
  return Object.hash(runtimeType,_this.versionName,_this.versionCode,_this.sha256,_this.size);
}

@override
String toString() {
  final _this = this as AppRelease;
  return 'AppRelease(versionName: ${_this.versionName}, versionCode: ${_this.versionCode}, sha256: ${_this.sha256}, size: ${_this.size})';
}


}

/// @nodoc
abstract mixin class $AppReleaseCopyWith<$Res>  {
  factory $AppReleaseCopyWith(AppRelease value, $Res Function(AppRelease) _then) = _$AppReleaseCopyWithImpl;
@useResult
$Res call({
 String versionName, int versionCode, String sha256, int size
});




}
/// @nodoc
class _$AppReleaseCopyWithImpl<$Res>
    implements $AppReleaseCopyWith<$Res> {
  _$AppReleaseCopyWithImpl(this._self, this._then);

  final AppRelease _self;
  final $Res Function(AppRelease) _then;

/// Create a copy of AppRelease
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? versionName = null,Object? versionCode = null,Object? sha256 = null,Object? size = null,}) {
  return _then(AppRelease(
versionName: null == versionName ? _self.versionName : versionName // ignore: cast_nullable_to_non_nullable
as String,versionCode: null == versionCode ? _self.versionCode : versionCode // ignore: cast_nullable_to_non_nullable
as int,sha256: null == sha256 ? _self.sha256 : sha256 // ignore: cast_nullable_to_non_nullable
as String,size: null == size ? _self.size : size // ignore: cast_nullable_to_non_nullable
as int,
  ));
}

}


/// Adds pattern-matching-related methods to [AppRelease].
extension AppReleasePatterns on AppRelease {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _AppRelease value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _AppRelease() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _AppRelease value)  $default,){
final _that = this;
switch (_that) {
case _AppRelease():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _AppRelease value)?  $default,){
final _that = this;
switch (_that) {
case _AppRelease() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String versionName,  int versionCode,  String sha256,  int size)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _AppRelease() when $default != null:
return $default(_that.versionName,_that.versionCode,_that.sha256,_that.size);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String versionName,  int versionCode,  String sha256,  int size)  $default,) {final _that = this;
switch (_that) {
case _AppRelease():
return $default(_that.versionName,_that.versionCode,_that.sha256,_that.size);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String versionName,  int versionCode,  String sha256,  int size)?  $default,) {final _that = this;
switch (_that) {
case _AppRelease() when $default != null:
return $default(_that.versionName,_that.versionCode,_that.sha256,_that.size);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable(createToJson: false)

class _AppRelease implements AppRelease {
  const _AppRelease({required this.versionName, required this.versionCode, required this.sha256, required this.size});
  factory _AppRelease.fromJson(Map<String, dynamic> json) => _$AppReleaseFromJson(json);

@override final  String versionName;
@override final  int versionCode;
@override final  String sha256;
@override final  int size;

/// Create a copy of AppRelease
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$AppReleaseCopyWith<_AppRelease> get copyWith => __$AppReleaseCopyWithImpl<_AppRelease>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _AppRelease&&(identical(other.versionName, versionName) || other.versionName == versionName)&&(identical(other.versionCode, versionCode) || other.versionCode == versionCode)&&(identical(other.sha256, sha256) || other.sha256 == sha256)&&(identical(other.size, size) || other.size == size));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,versionName,versionCode,sha256,size);
}

@override
String toString() {
    return 'AppRelease(versionName: $versionName, versionCode: $versionCode, sha256: $sha256, size: $size)';
}


}

/// @nodoc
abstract mixin class _$AppReleaseCopyWith<$Res> implements $AppReleaseCopyWith<$Res> {
  factory _$AppReleaseCopyWith(_AppRelease value, $Res Function(_AppRelease) _then) = __$AppReleaseCopyWithImpl;
@override @useResult
$Res call({
 String versionName, int versionCode, String sha256, int size
});




}
/// @nodoc
class __$AppReleaseCopyWithImpl<$Res>
    implements _$AppReleaseCopyWith<$Res> {
  __$AppReleaseCopyWithImpl(this._self, this._then);

  final _AppRelease _self;
  final $Res Function(_AppRelease) _then;

/// Create a copy of AppRelease
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? versionName = null,Object? versionCode = null,Object? sha256 = null,Object? size = null,}) {
  return _then(_AppRelease(
versionName: null == versionName ? _self.versionName : versionName // ignore: cast_nullable_to_non_nullable
as String,versionCode: null == versionCode ? _self.versionCode : versionCode // ignore: cast_nullable_to_non_nullable
as int,sha256: null == sha256 ? _self.sha256 : sha256 // ignore: cast_nullable_to_non_nullable
as String,size: null == size ? _self.size : size // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

// dart format on
