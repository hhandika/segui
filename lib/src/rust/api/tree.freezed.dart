// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'tree.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$TreeRenamingParams {
  String get field0;

  /// Create a copy of TreeRenamingParams
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $TreeRenamingParamsCopyWith<TreeRenamingParams> get copyWith =>
      _$TreeRenamingParamsCopyWithImpl<TreeRenamingParams>(
          this as TreeRenamingParams, _$identity);

  @override
  bool operator ==(Object other) {
    final _this = this as TreeRenamingParams;
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is TreeRenamingParams &&
            (identical(other.field0, _this.field0) ||
                other.field0 == _this.field0));
  }

  @override
  int get hashCode {
    final _this = this as TreeRenamingParams;
    return Object.hash(runtimeType, _this.field0);
  }

  @override
  String toString() {
    final _this = this as TreeRenamingParams;
    return 'TreeRenamingParams(field0: ${_this.field0})';
  }
}

/// @nodoc
abstract mixin class $TreeRenamingParamsCopyWith<$Res> {
  factory $TreeRenamingParamsCopyWith(
          TreeRenamingParams value, $Res Function(TreeRenamingParams) _then) =
      _$TreeRenamingParamsCopyWithImpl;
  @useResult
  $Res call({String field0});
}

/// @nodoc
class _$TreeRenamingParamsCopyWithImpl<$Res>
    implements $TreeRenamingParamsCopyWith<$Res> {
  _$TreeRenamingParamsCopyWithImpl(this._self, this._then);

  final TreeRenamingParams _self;
  final $Res Function(TreeRenamingParams) _then;

  /// Create a copy of TreeRenamingParams
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? field0 = null,
  }) {
    return _then(_self.copyWith(
      field0: null == field0
          ? _self.field0
          : field0 // ignore: cast_nullable_to_non_nullable
              as String,
    ));
  }
}

/// Adds pattern-matching-related methods to [TreeRenamingParams].
extension TreeRenamingParamsPatterns on TreeRenamingParams {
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

  @optionalTypeArgs
  TResult maybeMap<TResult extends Object?>({
    TResult Function(TreeRenamingParams_RenameId value)? renameId,
    TResult Function(TreeRenamingParams_RemoveStr value)? removeStr,
    TResult Function(TreeRenamingParams_RemoveRegex value)? removeRegex,
    TResult Function(TreeRenamingParams_ReplaceStr value)? replaceStr,
    TResult Function(TreeRenamingParams_ReplaceRegex value)? replaceRegex,
    required TResult orElse(),
  }) {
    final _that = this;
    switch (_that) {
      case TreeRenamingParams_RenameId() when renameId != null:
        return renameId(_that);
      case TreeRenamingParams_RemoveStr() when removeStr != null:
        return removeStr(_that);
      case TreeRenamingParams_RemoveRegex() when removeRegex != null:
        return removeRegex(_that);
      case TreeRenamingParams_ReplaceStr() when replaceStr != null:
        return replaceStr(_that);
      case TreeRenamingParams_ReplaceRegex() when replaceRegex != null:
        return replaceRegex(_that);
      case _:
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

  @optionalTypeArgs
  TResult map<TResult extends Object?>({
    required TResult Function(TreeRenamingParams_RenameId value) renameId,
    required TResult Function(TreeRenamingParams_RemoveStr value) removeStr,
    required TResult Function(TreeRenamingParams_RemoveRegex value) removeRegex,
    required TResult Function(TreeRenamingParams_ReplaceStr value) replaceStr,
    required TResult Function(TreeRenamingParams_ReplaceRegex value)
        replaceRegex,
  }) {
    final _that = this;
    switch (_that) {
      case TreeRenamingParams_RenameId():
        return renameId(_that);
      case TreeRenamingParams_RemoveStr():
        return removeStr(_that);
      case TreeRenamingParams_RemoveRegex():
        return removeRegex(_that);
      case TreeRenamingParams_ReplaceStr():
        return replaceStr(_that);
      case TreeRenamingParams_ReplaceRegex():
        return replaceRegex(_that);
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

  @optionalTypeArgs
  TResult? mapOrNull<TResult extends Object?>({
    TResult? Function(TreeRenamingParams_RenameId value)? renameId,
    TResult? Function(TreeRenamingParams_RemoveStr value)? removeStr,
    TResult? Function(TreeRenamingParams_RemoveRegex value)? removeRegex,
    TResult? Function(TreeRenamingParams_ReplaceStr value)? replaceStr,
    TResult? Function(TreeRenamingParams_ReplaceRegex value)? replaceRegex,
  }) {
    final _that = this;
    switch (_that) {
      case TreeRenamingParams_RenameId() when renameId != null:
        return renameId(_that);
      case TreeRenamingParams_RemoveStr() when removeStr != null:
        return removeStr(_that);
      case TreeRenamingParams_RemoveRegex() when removeRegex != null:
        return removeRegex(_that);
      case TreeRenamingParams_ReplaceStr() when replaceStr != null:
        return replaceStr(_that);
      case TreeRenamingParams_ReplaceRegex() when replaceRegex != null:
        return replaceRegex(_that);
      case _:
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

  @optionalTypeArgs
  TResult maybeWhen<TResult extends Object?>({
    TResult Function(String field0)? renameId,
    TResult Function(String field0)? removeStr,
    TResult Function(String field0, bool field1)? removeRegex,
    TResult Function(String field0, String field1)? replaceStr,
    TResult Function(String field0, String field1, bool field2)? replaceRegex,
    required TResult orElse(),
  }) {
    final _that = this;
    switch (_that) {
      case TreeRenamingParams_RenameId() when renameId != null:
        return renameId(_that.field0);
      case TreeRenamingParams_RemoveStr() when removeStr != null:
        return removeStr(_that.field0);
      case TreeRenamingParams_RemoveRegex() when removeRegex != null:
        return removeRegex(_that.field0, _that.field1);
      case TreeRenamingParams_ReplaceStr() when replaceStr != null:
        return replaceStr(_that.field0, _that.field1);
      case TreeRenamingParams_ReplaceRegex() when replaceRegex != null:
        return replaceRegex(_that.field0, _that.field1, _that.field2);
      case _:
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

  @optionalTypeArgs
  TResult when<TResult extends Object?>({
    required TResult Function(String field0) renameId,
    required TResult Function(String field0) removeStr,
    required TResult Function(String field0, bool field1) removeRegex,
    required TResult Function(String field0, String field1) replaceStr,
    required TResult Function(String field0, String field1, bool field2)
        replaceRegex,
  }) {
    final _that = this;
    switch (_that) {
      case TreeRenamingParams_RenameId():
        return renameId(_that.field0);
      case TreeRenamingParams_RemoveStr():
        return removeStr(_that.field0);
      case TreeRenamingParams_RemoveRegex():
        return removeRegex(_that.field0, _that.field1);
      case TreeRenamingParams_ReplaceStr():
        return replaceStr(_that.field0, _that.field1);
      case TreeRenamingParams_ReplaceRegex():
        return replaceRegex(_that.field0, _that.field1, _that.field2);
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

  @optionalTypeArgs
  TResult? whenOrNull<TResult extends Object?>({
    TResult? Function(String field0)? renameId,
    TResult? Function(String field0)? removeStr,
    TResult? Function(String field0, bool field1)? removeRegex,
    TResult? Function(String field0, String field1)? replaceStr,
    TResult? Function(String field0, String field1, bool field2)? replaceRegex,
  }) {
    final _that = this;
    switch (_that) {
      case TreeRenamingParams_RenameId() when renameId != null:
        return renameId(_that.field0);
      case TreeRenamingParams_RemoveStr() when removeStr != null:
        return removeStr(_that.field0);
      case TreeRenamingParams_RemoveRegex() when removeRegex != null:
        return removeRegex(_that.field0, _that.field1);
      case TreeRenamingParams_ReplaceStr() when replaceStr != null:
        return replaceStr(_that.field0, _that.field1);
      case TreeRenamingParams_ReplaceRegex() when replaceRegex != null:
        return replaceRegex(_that.field0, _that.field1, _that.field2);
      case _:
        return null;
    }
  }
}

/// @nodoc

class TreeRenamingParams_RenameId extends TreeRenamingParams {
  const TreeRenamingParams_RenameId(this.field0) : super._();

  @override
  final String field0;

  /// Create a copy of TreeRenamingParams
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $TreeRenamingParams_RenameIdCopyWith<TreeRenamingParams_RenameId>
      get copyWith => _$TreeRenamingParams_RenameIdCopyWithImpl<
          TreeRenamingParams_RenameId>(this, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is TreeRenamingParams_RenameId &&
            (identical(other.field0, field0) || other.field0 == field0));
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, field0);
  }

  @override
  String toString() {
    return 'TreeRenamingParams.renameId(field0: $field0)';
  }
}

/// @nodoc
abstract mixin class $TreeRenamingParams_RenameIdCopyWith<$Res>
    implements $TreeRenamingParamsCopyWith<$Res> {
  factory $TreeRenamingParams_RenameIdCopyWith(
          TreeRenamingParams_RenameId value,
          $Res Function(TreeRenamingParams_RenameId) _then) =
      _$TreeRenamingParams_RenameIdCopyWithImpl;
  @override
  @useResult
  $Res call({String field0});
}

/// @nodoc
class _$TreeRenamingParams_RenameIdCopyWithImpl<$Res>
    implements $TreeRenamingParams_RenameIdCopyWith<$Res> {
  _$TreeRenamingParams_RenameIdCopyWithImpl(this._self, this._then);

  final TreeRenamingParams_RenameId _self;
  final $Res Function(TreeRenamingParams_RenameId) _then;

  /// Create a copy of TreeRenamingParams
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call({
    Object? field0 = null,
  }) {
    return _then(TreeRenamingParams_RenameId(
      null == field0
          ? _self.field0
          : field0 // ignore: cast_nullable_to_non_nullable
              as String,
    ));
  }
}

/// @nodoc

class TreeRenamingParams_RemoveStr extends TreeRenamingParams {
  const TreeRenamingParams_RemoveStr(this.field0) : super._();

  @override
  final String field0;

  /// Create a copy of TreeRenamingParams
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $TreeRenamingParams_RemoveStrCopyWith<TreeRenamingParams_RemoveStr>
      get copyWith => _$TreeRenamingParams_RemoveStrCopyWithImpl<
          TreeRenamingParams_RemoveStr>(this, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is TreeRenamingParams_RemoveStr &&
            (identical(other.field0, field0) || other.field0 == field0));
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, field0);
  }

  @override
  String toString() {
    return 'TreeRenamingParams.removeStr(field0: $field0)';
  }
}

/// @nodoc
abstract mixin class $TreeRenamingParams_RemoveStrCopyWith<$Res>
    implements $TreeRenamingParamsCopyWith<$Res> {
  factory $TreeRenamingParams_RemoveStrCopyWith(
          TreeRenamingParams_RemoveStr value,
          $Res Function(TreeRenamingParams_RemoveStr) _then) =
      _$TreeRenamingParams_RemoveStrCopyWithImpl;
  @override
  @useResult
  $Res call({String field0});
}

/// @nodoc
class _$TreeRenamingParams_RemoveStrCopyWithImpl<$Res>
    implements $TreeRenamingParams_RemoveStrCopyWith<$Res> {
  _$TreeRenamingParams_RemoveStrCopyWithImpl(this._self, this._then);

  final TreeRenamingParams_RemoveStr _self;
  final $Res Function(TreeRenamingParams_RemoveStr) _then;

  /// Create a copy of TreeRenamingParams
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call({
    Object? field0 = null,
  }) {
    return _then(TreeRenamingParams_RemoveStr(
      null == field0
          ? _self.field0
          : field0 // ignore: cast_nullable_to_non_nullable
              as String,
    ));
  }
}

/// @nodoc

class TreeRenamingParams_RemoveRegex extends TreeRenamingParams {
  const TreeRenamingParams_RemoveRegex(this.field0, this.field1) : super._();

  @override
  final String field0;
  final bool field1;

  /// Create a copy of TreeRenamingParams
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $TreeRenamingParams_RemoveRegexCopyWith<TreeRenamingParams_RemoveRegex>
      get copyWith => _$TreeRenamingParams_RemoveRegexCopyWithImpl<
          TreeRenamingParams_RemoveRegex>(this, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is TreeRenamingParams_RemoveRegex &&
            (identical(other.field0, field0) || other.field0 == field0) &&
            (identical(other.field1, field1) || other.field1 == field1));
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, field0, field1);
  }

  @override
  String toString() {
    return 'TreeRenamingParams.removeRegex(field0: $field0, field1: $field1)';
  }
}

/// @nodoc
abstract mixin class $TreeRenamingParams_RemoveRegexCopyWith<$Res>
    implements $TreeRenamingParamsCopyWith<$Res> {
  factory $TreeRenamingParams_RemoveRegexCopyWith(
          TreeRenamingParams_RemoveRegex value,
          $Res Function(TreeRenamingParams_RemoveRegex) _then) =
      _$TreeRenamingParams_RemoveRegexCopyWithImpl;
  @override
  @useResult
  $Res call({String field0, bool field1});
}

/// @nodoc
class _$TreeRenamingParams_RemoveRegexCopyWithImpl<$Res>
    implements $TreeRenamingParams_RemoveRegexCopyWith<$Res> {
  _$TreeRenamingParams_RemoveRegexCopyWithImpl(this._self, this._then);

  final TreeRenamingParams_RemoveRegex _self;
  final $Res Function(TreeRenamingParams_RemoveRegex) _then;

  /// Create a copy of TreeRenamingParams
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call({
    Object? field0 = null,
    Object? field1 = null,
  }) {
    return _then(TreeRenamingParams_RemoveRegex(
      null == field0
          ? _self.field0
          : field0 // ignore: cast_nullable_to_non_nullable
              as String,
      null == field1
          ? _self.field1
          : field1 // ignore: cast_nullable_to_non_nullable
              as bool,
    ));
  }
}

/// @nodoc

class TreeRenamingParams_ReplaceStr extends TreeRenamingParams {
  const TreeRenamingParams_ReplaceStr(this.field0, this.field1) : super._();

  @override
  final String field0;
  final String field1;

  /// Create a copy of TreeRenamingParams
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $TreeRenamingParams_ReplaceStrCopyWith<TreeRenamingParams_ReplaceStr>
      get copyWith => _$TreeRenamingParams_ReplaceStrCopyWithImpl<
          TreeRenamingParams_ReplaceStr>(this, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is TreeRenamingParams_ReplaceStr &&
            (identical(other.field0, field0) || other.field0 == field0) &&
            (identical(other.field1, field1) || other.field1 == field1));
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, field0, field1);
  }

  @override
  String toString() {
    return 'TreeRenamingParams.replaceStr(field0: $field0, field1: $field1)';
  }
}

/// @nodoc
abstract mixin class $TreeRenamingParams_ReplaceStrCopyWith<$Res>
    implements $TreeRenamingParamsCopyWith<$Res> {
  factory $TreeRenamingParams_ReplaceStrCopyWith(
          TreeRenamingParams_ReplaceStr value,
          $Res Function(TreeRenamingParams_ReplaceStr) _then) =
      _$TreeRenamingParams_ReplaceStrCopyWithImpl;
  @override
  @useResult
  $Res call({String field0, String field1});
}

/// @nodoc
class _$TreeRenamingParams_ReplaceStrCopyWithImpl<$Res>
    implements $TreeRenamingParams_ReplaceStrCopyWith<$Res> {
  _$TreeRenamingParams_ReplaceStrCopyWithImpl(this._self, this._then);

  final TreeRenamingParams_ReplaceStr _self;
  final $Res Function(TreeRenamingParams_ReplaceStr) _then;

  /// Create a copy of TreeRenamingParams
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call({
    Object? field0 = null,
    Object? field1 = null,
  }) {
    return _then(TreeRenamingParams_ReplaceStr(
      null == field0
          ? _self.field0
          : field0 // ignore: cast_nullable_to_non_nullable
              as String,
      null == field1
          ? _self.field1
          : field1 // ignore: cast_nullable_to_non_nullable
              as String,
    ));
  }
}

/// @nodoc

class TreeRenamingParams_ReplaceRegex extends TreeRenamingParams {
  const TreeRenamingParams_ReplaceRegex(this.field0, this.field1, this.field2)
      : super._();

  @override
  final String field0;
  final String field1;
  final bool field2;

  /// Create a copy of TreeRenamingParams
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $TreeRenamingParams_ReplaceRegexCopyWith<TreeRenamingParams_ReplaceRegex>
      get copyWith => _$TreeRenamingParams_ReplaceRegexCopyWithImpl<
          TreeRenamingParams_ReplaceRegex>(this, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is TreeRenamingParams_ReplaceRegex &&
            (identical(other.field0, field0) || other.field0 == field0) &&
            (identical(other.field1, field1) || other.field1 == field1) &&
            (identical(other.field2, field2) || other.field2 == field2));
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, field0, field1, field2);
  }

  @override
  String toString() {
    return 'TreeRenamingParams.replaceRegex(field0: $field0, field1: $field1, field2: $field2)';
  }
}

/// @nodoc
abstract mixin class $TreeRenamingParams_ReplaceRegexCopyWith<$Res>
    implements $TreeRenamingParamsCopyWith<$Res> {
  factory $TreeRenamingParams_ReplaceRegexCopyWith(
          TreeRenamingParams_ReplaceRegex value,
          $Res Function(TreeRenamingParams_ReplaceRegex) _then) =
      _$TreeRenamingParams_ReplaceRegexCopyWithImpl;
  @override
  @useResult
  $Res call({String field0, String field1, bool field2});
}

/// @nodoc
class _$TreeRenamingParams_ReplaceRegexCopyWithImpl<$Res>
    implements $TreeRenamingParams_ReplaceRegexCopyWith<$Res> {
  _$TreeRenamingParams_ReplaceRegexCopyWithImpl(this._self, this._then);

  final TreeRenamingParams_ReplaceRegex _self;
  final $Res Function(TreeRenamingParams_ReplaceRegex) _then;

  /// Create a copy of TreeRenamingParams
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call({
    Object? field0 = null,
    Object? field1 = null,
    Object? field2 = null,
  }) {
    return _then(TreeRenamingParams_ReplaceRegex(
      null == field0
          ? _self.field0
          : field0 // ignore: cast_nullable_to_non_nullable
              as String,
      null == field1
          ? _self.field1
          : field1 // ignore: cast_nullable_to_non_nullable
              as String,
      null == field2
          ? _self.field2
          : field2 // ignore: cast_nullable_to_non_nullable
              as bool,
    ));
  }
}

// dart format on
