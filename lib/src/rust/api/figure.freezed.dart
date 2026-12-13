// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'figure.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$TreeFigureLegendEntry {
  String get label;

  /// Create a copy of TreeFigureLegendEntry
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $TreeFigureLegendEntryCopyWith<TreeFigureLegendEntry> get copyWith =>
      _$TreeFigureLegendEntryCopyWithImpl<TreeFigureLegendEntry>(
          this as TreeFigureLegendEntry, _$identity);

  @override
  bool operator ==(Object other) {
    final _this = this as TreeFigureLegendEntry;
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is TreeFigureLegendEntry &&
            (identical(other.label, _this.label) ||
                other.label == _this.label));
  }

  @override
  int get hashCode {
    final _this = this as TreeFigureLegendEntry;
    return Object.hash(runtimeType, _this.label);
  }

  @override
  String toString() {
    final _this = this as TreeFigureLegendEntry;
    return 'TreeFigureLegendEntry(label: ${_this.label})';
  }
}

/// @nodoc
abstract mixin class $TreeFigureLegendEntryCopyWith<$Res> {
  factory $TreeFigureLegendEntryCopyWith(TreeFigureLegendEntry value,
          $Res Function(TreeFigureLegendEntry) _then) =
      _$TreeFigureLegendEntryCopyWithImpl;
  @useResult
  $Res call({String label});
}

/// @nodoc
class _$TreeFigureLegendEntryCopyWithImpl<$Res>
    implements $TreeFigureLegendEntryCopyWith<$Res> {
  _$TreeFigureLegendEntryCopyWithImpl(this._self, this._then);

  final TreeFigureLegendEntry _self;
  final $Res Function(TreeFigureLegendEntry) _then;

  /// Create a copy of TreeFigureLegendEntry
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? label = null,
  }) {
    return _then(_self.copyWith(
      label: null == label
          ? _self.label
          : label // ignore: cast_nullable_to_non_nullable
              as String,
    ));
  }
}

/// Adds pattern-matching-related methods to [TreeFigureLegendEntry].
extension TreeFigureLegendEntryPatterns on TreeFigureLegendEntry {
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
    TResult Function(TreeFigureLegendEntry_Symbols value)? symbols,
    TResult Function(TreeFigureLegendEntry_Colors value)? colors,
    TResult Function(TreeFigureLegendEntry_Bars value)? bars,
    TResult Function(TreeFigureLegendEntry_Note value)? note,
    required TResult orElse(),
  }) {
    final _that = this;
    switch (_that) {
      case TreeFigureLegendEntry_Symbols() when symbols != null:
        return symbols(_that);
      case TreeFigureLegendEntry_Colors() when colors != null:
        return colors(_that);
      case TreeFigureLegendEntry_Bars() when bars != null:
        return bars(_that);
      case TreeFigureLegendEntry_Note() when note != null:
        return note(_that);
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
    required TResult Function(TreeFigureLegendEntry_Symbols value) symbols,
    required TResult Function(TreeFigureLegendEntry_Colors value) colors,
    required TResult Function(TreeFigureLegendEntry_Bars value) bars,
    required TResult Function(TreeFigureLegendEntry_Note value) note,
  }) {
    final _that = this;
    switch (_that) {
      case TreeFigureLegendEntry_Symbols():
        return symbols(_that);
      case TreeFigureLegendEntry_Colors():
        return colors(_that);
      case TreeFigureLegendEntry_Bars():
        return bars(_that);
      case TreeFigureLegendEntry_Note():
        return note(_that);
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
    TResult? Function(TreeFigureLegendEntry_Symbols value)? symbols,
    TResult? Function(TreeFigureLegendEntry_Colors value)? colors,
    TResult? Function(TreeFigureLegendEntry_Bars value)? bars,
    TResult? Function(TreeFigureLegendEntry_Note value)? note,
  }) {
    final _that = this;
    switch (_that) {
      case TreeFigureLegendEntry_Symbols() when symbols != null:
        return symbols(_that);
      case TreeFigureLegendEntry_Colors() when colors != null:
        return colors(_that);
      case TreeFigureLegendEntry_Bars() when bars != null:
        return bars(_that);
      case TreeFigureLegendEntry_Note() when note != null:
        return note(_that);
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
    TResult Function(String strong, String weak, String label)? symbols,
    TResult Function(String label, String min, String max)? colors,
    TResult Function(String label)? bars,
    TResult Function(String label, String value)? note,
    required TResult orElse(),
  }) {
    final _that = this;
    switch (_that) {
      case TreeFigureLegendEntry_Symbols() when symbols != null:
        return symbols(_that.strong, _that.weak, _that.label);
      case TreeFigureLegendEntry_Colors() when colors != null:
        return colors(_that.label, _that.min, _that.max);
      case TreeFigureLegendEntry_Bars() when bars != null:
        return bars(_that.label);
      case TreeFigureLegendEntry_Note() when note != null:
        return note(_that.label, _that.value);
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
    required TResult Function(String strong, String weak, String label) symbols,
    required TResult Function(String label, String min, String max) colors,
    required TResult Function(String label) bars,
    required TResult Function(String label, String value) note,
  }) {
    final _that = this;
    switch (_that) {
      case TreeFigureLegendEntry_Symbols():
        return symbols(_that.strong, _that.weak, _that.label);
      case TreeFigureLegendEntry_Colors():
        return colors(_that.label, _that.min, _that.max);
      case TreeFigureLegendEntry_Bars():
        return bars(_that.label);
      case TreeFigureLegendEntry_Note():
        return note(_that.label, _that.value);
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
    TResult? Function(String strong, String weak, String label)? symbols,
    TResult? Function(String label, String min, String max)? colors,
    TResult? Function(String label)? bars,
    TResult? Function(String label, String value)? note,
  }) {
    final _that = this;
    switch (_that) {
      case TreeFigureLegendEntry_Symbols() when symbols != null:
        return symbols(_that.strong, _that.weak, _that.label);
      case TreeFigureLegendEntry_Colors() when colors != null:
        return colors(_that.label, _that.min, _that.max);
      case TreeFigureLegendEntry_Bars() when bars != null:
        return bars(_that.label);
      case TreeFigureLegendEntry_Note() when note != null:
        return note(_that.label, _that.value);
      case _:
        return null;
    }
  }
}

/// @nodoc

class TreeFigureLegendEntry_Symbols extends TreeFigureLegendEntry {
  const TreeFigureLegendEntry_Symbols(
      {required this.strong, required this.weak, required this.label})
      : super._();

  final String strong;
  final String weak;
  @override
  final String label;

  /// Create a copy of TreeFigureLegendEntry
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $TreeFigureLegendEntry_SymbolsCopyWith<TreeFigureLegendEntry_Symbols>
      get copyWith => _$TreeFigureLegendEntry_SymbolsCopyWithImpl<
          TreeFigureLegendEntry_Symbols>(this, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is TreeFigureLegendEntry_Symbols &&
            (identical(other.strong, strong) || other.strong == strong) &&
            (identical(other.weak, weak) || other.weak == weak) &&
            (identical(other.label, label) || other.label == label));
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, strong, weak, label);
  }

  @override
  String toString() {
    return 'TreeFigureLegendEntry.symbols(strong: $strong, weak: $weak, label: $label)';
  }
}

/// @nodoc
abstract mixin class $TreeFigureLegendEntry_SymbolsCopyWith<$Res>
    implements $TreeFigureLegendEntryCopyWith<$Res> {
  factory $TreeFigureLegendEntry_SymbolsCopyWith(
          TreeFigureLegendEntry_Symbols value,
          $Res Function(TreeFigureLegendEntry_Symbols) _then) =
      _$TreeFigureLegendEntry_SymbolsCopyWithImpl;
  @override
  @useResult
  $Res call({String strong, String weak, String label});
}

/// @nodoc
class _$TreeFigureLegendEntry_SymbolsCopyWithImpl<$Res>
    implements $TreeFigureLegendEntry_SymbolsCopyWith<$Res> {
  _$TreeFigureLegendEntry_SymbolsCopyWithImpl(this._self, this._then);

  final TreeFigureLegendEntry_Symbols _self;
  final $Res Function(TreeFigureLegendEntry_Symbols) _then;

  /// Create a copy of TreeFigureLegendEntry
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call({
    Object? strong = null,
    Object? weak = null,
    Object? label = null,
  }) {
    return _then(TreeFigureLegendEntry_Symbols(
      strong: null == strong
          ? _self.strong
          : strong // ignore: cast_nullable_to_non_nullable
              as String,
      weak: null == weak
          ? _self.weak
          : weak // ignore: cast_nullable_to_non_nullable
              as String,
      label: null == label
          ? _self.label
          : label // ignore: cast_nullable_to_non_nullable
              as String,
    ));
  }
}

/// @nodoc

class TreeFigureLegendEntry_Colors extends TreeFigureLegendEntry {
  const TreeFigureLegendEntry_Colors(
      {required this.label, required this.min, required this.max})
      : super._();

  @override
  final String label;
  final String min;
  final String max;

  /// Create a copy of TreeFigureLegendEntry
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $TreeFigureLegendEntry_ColorsCopyWith<TreeFigureLegendEntry_Colors>
      get copyWith => _$TreeFigureLegendEntry_ColorsCopyWithImpl<
          TreeFigureLegendEntry_Colors>(this, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is TreeFigureLegendEntry_Colors &&
            (identical(other.label, label) || other.label == label) &&
            (identical(other.min, min) || other.min == min) &&
            (identical(other.max, max) || other.max == max));
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, label, min, max);
  }

  @override
  String toString() {
    return 'TreeFigureLegendEntry.colors(label: $label, min: $min, max: $max)';
  }
}

/// @nodoc
abstract mixin class $TreeFigureLegendEntry_ColorsCopyWith<$Res>
    implements $TreeFigureLegendEntryCopyWith<$Res> {
  factory $TreeFigureLegendEntry_ColorsCopyWith(
          TreeFigureLegendEntry_Colors value,
          $Res Function(TreeFigureLegendEntry_Colors) _then) =
      _$TreeFigureLegendEntry_ColorsCopyWithImpl;
  @override
  @useResult
  $Res call({String label, String min, String max});
}

/// @nodoc
class _$TreeFigureLegendEntry_ColorsCopyWithImpl<$Res>
    implements $TreeFigureLegendEntry_ColorsCopyWith<$Res> {
  _$TreeFigureLegendEntry_ColorsCopyWithImpl(this._self, this._then);

  final TreeFigureLegendEntry_Colors _self;
  final $Res Function(TreeFigureLegendEntry_Colors) _then;

  /// Create a copy of TreeFigureLegendEntry
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call({
    Object? label = null,
    Object? min = null,
    Object? max = null,
  }) {
    return _then(TreeFigureLegendEntry_Colors(
      label: null == label
          ? _self.label
          : label // ignore: cast_nullable_to_non_nullable
              as String,
      min: null == min
          ? _self.min
          : min // ignore: cast_nullable_to_non_nullable
              as String,
      max: null == max
          ? _self.max
          : max // ignore: cast_nullable_to_non_nullable
              as String,
    ));
  }
}

/// @nodoc

class TreeFigureLegendEntry_Bars extends TreeFigureLegendEntry {
  const TreeFigureLegendEntry_Bars({required this.label}) : super._();

  @override
  final String label;

  /// Create a copy of TreeFigureLegendEntry
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $TreeFigureLegendEntry_BarsCopyWith<TreeFigureLegendEntry_Bars>
      get copyWith =>
          _$TreeFigureLegendEntry_BarsCopyWithImpl<TreeFigureLegendEntry_Bars>(
              this, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is TreeFigureLegendEntry_Bars &&
            (identical(other.label, label) || other.label == label));
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, label);
  }

  @override
  String toString() {
    return 'TreeFigureLegendEntry.bars(label: $label)';
  }
}

/// @nodoc
abstract mixin class $TreeFigureLegendEntry_BarsCopyWith<$Res>
    implements $TreeFigureLegendEntryCopyWith<$Res> {
  factory $TreeFigureLegendEntry_BarsCopyWith(TreeFigureLegendEntry_Bars value,
          $Res Function(TreeFigureLegendEntry_Bars) _then) =
      _$TreeFigureLegendEntry_BarsCopyWithImpl;
  @override
  @useResult
  $Res call({String label});
}

/// @nodoc
class _$TreeFigureLegendEntry_BarsCopyWithImpl<$Res>
    implements $TreeFigureLegendEntry_BarsCopyWith<$Res> {
  _$TreeFigureLegendEntry_BarsCopyWithImpl(this._self, this._then);

  final TreeFigureLegendEntry_Bars _self;
  final $Res Function(TreeFigureLegendEntry_Bars) _then;

  /// Create a copy of TreeFigureLegendEntry
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call({
    Object? label = null,
  }) {
    return _then(TreeFigureLegendEntry_Bars(
      label: null == label
          ? _self.label
          : label // ignore: cast_nullable_to_non_nullable
              as String,
    ));
  }
}

/// @nodoc

class TreeFigureLegendEntry_Note extends TreeFigureLegendEntry {
  const TreeFigureLegendEntry_Note({required this.label, required this.value})
      : super._();

  @override
  final String label;
  final String value;

  /// Create a copy of TreeFigureLegendEntry
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $TreeFigureLegendEntry_NoteCopyWith<TreeFigureLegendEntry_Note>
      get copyWith =>
          _$TreeFigureLegendEntry_NoteCopyWithImpl<TreeFigureLegendEntry_Note>(
              this, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is TreeFigureLegendEntry_Note &&
            (identical(other.label, label) || other.label == label) &&
            (identical(other.value, value) || other.value == value));
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, label, value);
  }

  @override
  String toString() {
    return 'TreeFigureLegendEntry.note(label: $label, value: $value)';
  }
}

/// @nodoc
abstract mixin class $TreeFigureLegendEntry_NoteCopyWith<$Res>
    implements $TreeFigureLegendEntryCopyWith<$Res> {
  factory $TreeFigureLegendEntry_NoteCopyWith(TreeFigureLegendEntry_Note value,
          $Res Function(TreeFigureLegendEntry_Note) _then) =
      _$TreeFigureLegendEntry_NoteCopyWithImpl;
  @override
  @useResult
  $Res call({String label, String value});
}

/// @nodoc
class _$TreeFigureLegendEntry_NoteCopyWithImpl<$Res>
    implements $TreeFigureLegendEntry_NoteCopyWith<$Res> {
  _$TreeFigureLegendEntry_NoteCopyWithImpl(this._self, this._then);

  final TreeFigureLegendEntry_Note _self;
  final $Res Function(TreeFigureLegendEntry_Note) _then;

  /// Create a copy of TreeFigureLegendEntry
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call({
    Object? label = null,
    Object? value = null,
  }) {
    return _then(TreeFigureLegendEntry_Note(
      label: null == label
          ? _self.label
          : label // ignore: cast_nullable_to_non_nullable
              as String,
      value: null == value
          ? _self.value
          : value // ignore: cast_nullable_to_non_nullable
              as String,
    ));
  }
}

// dart format on
