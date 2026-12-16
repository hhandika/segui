// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'alignment.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$FilteringParams {
  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is FilteringParams);
  }

  @override
  int get hashCode => runtimeType.hashCode;

  @override
  String toString() {
    return 'FilteringParams()';
  }
}

/// @nodoc
class $FilteringParamsCopyWith<$Res> {
  $FilteringParamsCopyWith(
      FilteringParams _, $Res Function(FilteringParams) __);
}

/// Adds pattern-matching-related methods to [FilteringParams].
extension FilteringParamsPatterns on FilteringParams {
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
    TResult Function(FilteringParams_MinTax value)? minTax,
    TResult Function(FilteringParams_AlnLen value)? alnLen,
    TResult Function(FilteringParams_MaxAlnLen value)? maxAlnLen,
    TResult Function(FilteringParams_ParsInf value)? parsInf,
    TResult Function(FilteringParams_MaxParsInf value)? maxParsInf,
    TResult Function(FilteringParams_PercInf value)? percInf,
    TResult Function(FilteringParams_MissingData value)? missingData,
    TResult Function(FilteringParams_TaxonAll value)? taxonAll,
    TResult Function(FilteringParams_None value)? none,
    required TResult orElse(),
  }) {
    final _that = this;
    switch (_that) {
      case FilteringParams_MinTax() when minTax != null:
        return minTax(_that);
      case FilteringParams_AlnLen() when alnLen != null:
        return alnLen(_that);
      case FilteringParams_MaxAlnLen() when maxAlnLen != null:
        return maxAlnLen(_that);
      case FilteringParams_ParsInf() when parsInf != null:
        return parsInf(_that);
      case FilteringParams_MaxParsInf() when maxParsInf != null:
        return maxParsInf(_that);
      case FilteringParams_PercInf() when percInf != null:
        return percInf(_that);
      case FilteringParams_MissingData() when missingData != null:
        return missingData(_that);
      case FilteringParams_TaxonAll() when taxonAll != null:
        return taxonAll(_that);
      case FilteringParams_None() when none != null:
        return none(_that);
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
    required TResult Function(FilteringParams_MinTax value) minTax,
    required TResult Function(FilteringParams_AlnLen value) alnLen,
    required TResult Function(FilteringParams_MaxAlnLen value) maxAlnLen,
    required TResult Function(FilteringParams_ParsInf value) parsInf,
    required TResult Function(FilteringParams_MaxParsInf value) maxParsInf,
    required TResult Function(FilteringParams_PercInf value) percInf,
    required TResult Function(FilteringParams_MissingData value) missingData,
    required TResult Function(FilteringParams_TaxonAll value) taxonAll,
    required TResult Function(FilteringParams_None value) none,
  }) {
    final _that = this;
    switch (_that) {
      case FilteringParams_MinTax():
        return minTax(_that);
      case FilteringParams_AlnLen():
        return alnLen(_that);
      case FilteringParams_MaxAlnLen():
        return maxAlnLen(_that);
      case FilteringParams_ParsInf():
        return parsInf(_that);
      case FilteringParams_MaxParsInf():
        return maxParsInf(_that);
      case FilteringParams_PercInf():
        return percInf(_that);
      case FilteringParams_MissingData():
        return missingData(_that);
      case FilteringParams_TaxonAll():
        return taxonAll(_that);
      case FilteringParams_None():
        return none(_that);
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
    TResult? Function(FilteringParams_MinTax value)? minTax,
    TResult? Function(FilteringParams_AlnLen value)? alnLen,
    TResult? Function(FilteringParams_MaxAlnLen value)? maxAlnLen,
    TResult? Function(FilteringParams_ParsInf value)? parsInf,
    TResult? Function(FilteringParams_MaxParsInf value)? maxParsInf,
    TResult? Function(FilteringParams_PercInf value)? percInf,
    TResult? Function(FilteringParams_MissingData value)? missingData,
    TResult? Function(FilteringParams_TaxonAll value)? taxonAll,
    TResult? Function(FilteringParams_None value)? none,
  }) {
    final _that = this;
    switch (_that) {
      case FilteringParams_MinTax() when minTax != null:
        return minTax(_that);
      case FilteringParams_AlnLen() when alnLen != null:
        return alnLen(_that);
      case FilteringParams_MaxAlnLen() when maxAlnLen != null:
        return maxAlnLen(_that);
      case FilteringParams_ParsInf() when parsInf != null:
        return parsInf(_that);
      case FilteringParams_MaxParsInf() when maxParsInf != null:
        return maxParsInf(_that);
      case FilteringParams_PercInf() when percInf != null:
        return percInf(_that);
      case FilteringParams_MissingData() when missingData != null:
        return missingData(_that);
      case FilteringParams_TaxonAll() when taxonAll != null:
        return taxonAll(_that);
      case FilteringParams_None() when none != null:
        return none(_that);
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
    TResult Function(double field0)? minTax,
    TResult Function(BigInt field0)? alnLen,
    TResult Function(BigInt field0)? maxAlnLen,
    TResult Function(BigInt field0)? parsInf,
    TResult Function(BigInt field0)? maxParsInf,
    TResult Function(double field0)? percInf,
    TResult Function(double field0)? missingData,
    TResult Function(List<String> field0)? taxonAll,
    TResult Function()? none,
    required TResult orElse(),
  }) {
    final _that = this;
    switch (_that) {
      case FilteringParams_MinTax() when minTax != null:
        return minTax(_that.field0);
      case FilteringParams_AlnLen() when alnLen != null:
        return alnLen(_that.field0);
      case FilteringParams_MaxAlnLen() when maxAlnLen != null:
        return maxAlnLen(_that.field0);
      case FilteringParams_ParsInf() when parsInf != null:
        return parsInf(_that.field0);
      case FilteringParams_MaxParsInf() when maxParsInf != null:
        return maxParsInf(_that.field0);
      case FilteringParams_PercInf() when percInf != null:
        return percInf(_that.field0);
      case FilteringParams_MissingData() when missingData != null:
        return missingData(_that.field0);
      case FilteringParams_TaxonAll() when taxonAll != null:
        return taxonAll(_that.field0);
      case FilteringParams_None() when none != null:
        return none();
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
    required TResult Function(double field0) minTax,
    required TResult Function(BigInt field0) alnLen,
    required TResult Function(BigInt field0) maxAlnLen,
    required TResult Function(BigInt field0) parsInf,
    required TResult Function(BigInt field0) maxParsInf,
    required TResult Function(double field0) percInf,
    required TResult Function(double field0) missingData,
    required TResult Function(List<String> field0) taxonAll,
    required TResult Function() none,
  }) {
    final _that = this;
    switch (_that) {
      case FilteringParams_MinTax():
        return minTax(_that.field0);
      case FilteringParams_AlnLen():
        return alnLen(_that.field0);
      case FilteringParams_MaxAlnLen():
        return maxAlnLen(_that.field0);
      case FilteringParams_ParsInf():
        return parsInf(_that.field0);
      case FilteringParams_MaxParsInf():
        return maxParsInf(_that.field0);
      case FilteringParams_PercInf():
        return percInf(_that.field0);
      case FilteringParams_MissingData():
        return missingData(_that.field0);
      case FilteringParams_TaxonAll():
        return taxonAll(_that.field0);
      case FilteringParams_None():
        return none();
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
    TResult? Function(double field0)? minTax,
    TResult? Function(BigInt field0)? alnLen,
    TResult? Function(BigInt field0)? maxAlnLen,
    TResult? Function(BigInt field0)? parsInf,
    TResult? Function(BigInt field0)? maxParsInf,
    TResult? Function(double field0)? percInf,
    TResult? Function(double field0)? missingData,
    TResult? Function(List<String> field0)? taxonAll,
    TResult? Function()? none,
  }) {
    final _that = this;
    switch (_that) {
      case FilteringParams_MinTax() when minTax != null:
        return minTax(_that.field0);
      case FilteringParams_AlnLen() when alnLen != null:
        return alnLen(_that.field0);
      case FilteringParams_MaxAlnLen() when maxAlnLen != null:
        return maxAlnLen(_that.field0);
      case FilteringParams_ParsInf() when parsInf != null:
        return parsInf(_that.field0);
      case FilteringParams_MaxParsInf() when maxParsInf != null:
        return maxParsInf(_that.field0);
      case FilteringParams_PercInf() when percInf != null:
        return percInf(_that.field0);
      case FilteringParams_MissingData() when missingData != null:
        return missingData(_that.field0);
      case FilteringParams_TaxonAll() when taxonAll != null:
        return taxonAll(_that.field0);
      case FilteringParams_None() when none != null:
        return none();
      case _:
        return null;
    }
  }
}

/// @nodoc

class FilteringParams_MinTax extends FilteringParams {
  const FilteringParams_MinTax(this.field0) : super._();

  final double field0;

  /// Create a copy of FilteringParams
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $FilteringParams_MinTaxCopyWith<FilteringParams_MinTax> get copyWith =>
      _$FilteringParams_MinTaxCopyWithImpl<FilteringParams_MinTax>(
          this, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is FilteringParams_MinTax &&
            (identical(other.field0, field0) || other.field0 == field0));
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, field0);
  }

  @override
  String toString() {
    return 'FilteringParams.minTax(field0: $field0)';
  }
}

/// @nodoc
abstract mixin class $FilteringParams_MinTaxCopyWith<$Res>
    implements $FilteringParamsCopyWith<$Res> {
  factory $FilteringParams_MinTaxCopyWith(FilteringParams_MinTax value,
          $Res Function(FilteringParams_MinTax) _then) =
      _$FilteringParams_MinTaxCopyWithImpl;
  @useResult
  $Res call({double field0});
}

/// @nodoc
class _$FilteringParams_MinTaxCopyWithImpl<$Res>
    implements $FilteringParams_MinTaxCopyWith<$Res> {
  _$FilteringParams_MinTaxCopyWithImpl(this._self, this._then);

  final FilteringParams_MinTax _self;
  final $Res Function(FilteringParams_MinTax) _then;

  /// Create a copy of FilteringParams
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  $Res call({
    Object? field0 = null,
  }) {
    return _then(FilteringParams_MinTax(
      null == field0
          ? _self.field0
          : field0 // ignore: cast_nullable_to_non_nullable
              as double,
    ));
  }
}

/// @nodoc

class FilteringParams_AlnLen extends FilteringParams {
  const FilteringParams_AlnLen(this.field0) : super._();

  final BigInt field0;

  /// Create a copy of FilteringParams
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $FilteringParams_AlnLenCopyWith<FilteringParams_AlnLen> get copyWith =>
      _$FilteringParams_AlnLenCopyWithImpl<FilteringParams_AlnLen>(
          this, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is FilteringParams_AlnLen &&
            (identical(other.field0, field0) || other.field0 == field0));
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, field0);
  }

  @override
  String toString() {
    return 'FilteringParams.alnLen(field0: $field0)';
  }
}

/// @nodoc
abstract mixin class $FilteringParams_AlnLenCopyWith<$Res>
    implements $FilteringParamsCopyWith<$Res> {
  factory $FilteringParams_AlnLenCopyWith(FilteringParams_AlnLen value,
          $Res Function(FilteringParams_AlnLen) _then) =
      _$FilteringParams_AlnLenCopyWithImpl;
  @useResult
  $Res call({BigInt field0});
}

/// @nodoc
class _$FilteringParams_AlnLenCopyWithImpl<$Res>
    implements $FilteringParams_AlnLenCopyWith<$Res> {
  _$FilteringParams_AlnLenCopyWithImpl(this._self, this._then);

  final FilteringParams_AlnLen _self;
  final $Res Function(FilteringParams_AlnLen) _then;

  /// Create a copy of FilteringParams
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  $Res call({
    Object? field0 = null,
  }) {
    return _then(FilteringParams_AlnLen(
      null == field0
          ? _self.field0
          : field0 // ignore: cast_nullable_to_non_nullable
              as BigInt,
    ));
  }
}

/// @nodoc

class FilteringParams_MaxAlnLen extends FilteringParams {
  const FilteringParams_MaxAlnLen(this.field0) : super._();

  final BigInt field0;

  /// Create a copy of FilteringParams
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $FilteringParams_MaxAlnLenCopyWith<FilteringParams_MaxAlnLen> get copyWith =>
      _$FilteringParams_MaxAlnLenCopyWithImpl<FilteringParams_MaxAlnLen>(
          this, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is FilteringParams_MaxAlnLen &&
            (identical(other.field0, field0) || other.field0 == field0));
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, field0);
  }

  @override
  String toString() {
    return 'FilteringParams.maxAlnLen(field0: $field0)';
  }
}

/// @nodoc
abstract mixin class $FilteringParams_MaxAlnLenCopyWith<$Res>
    implements $FilteringParamsCopyWith<$Res> {
  factory $FilteringParams_MaxAlnLenCopyWith(FilteringParams_MaxAlnLen value,
          $Res Function(FilteringParams_MaxAlnLen) _then) =
      _$FilteringParams_MaxAlnLenCopyWithImpl;
  @useResult
  $Res call({BigInt field0});
}

/// @nodoc
class _$FilteringParams_MaxAlnLenCopyWithImpl<$Res>
    implements $FilteringParams_MaxAlnLenCopyWith<$Res> {
  _$FilteringParams_MaxAlnLenCopyWithImpl(this._self, this._then);

  final FilteringParams_MaxAlnLen _self;
  final $Res Function(FilteringParams_MaxAlnLen) _then;

  /// Create a copy of FilteringParams
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  $Res call({
    Object? field0 = null,
  }) {
    return _then(FilteringParams_MaxAlnLen(
      null == field0
          ? _self.field0
          : field0 // ignore: cast_nullable_to_non_nullable
              as BigInt,
    ));
  }
}

/// @nodoc

class FilteringParams_ParsInf extends FilteringParams {
  const FilteringParams_ParsInf(this.field0) : super._();

  final BigInt field0;

  /// Create a copy of FilteringParams
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $FilteringParams_ParsInfCopyWith<FilteringParams_ParsInf> get copyWith =>
      _$FilteringParams_ParsInfCopyWithImpl<FilteringParams_ParsInf>(
          this, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is FilteringParams_ParsInf &&
            (identical(other.field0, field0) || other.field0 == field0));
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, field0);
  }

  @override
  String toString() {
    return 'FilteringParams.parsInf(field0: $field0)';
  }
}

/// @nodoc
abstract mixin class $FilteringParams_ParsInfCopyWith<$Res>
    implements $FilteringParamsCopyWith<$Res> {
  factory $FilteringParams_ParsInfCopyWith(FilteringParams_ParsInf value,
          $Res Function(FilteringParams_ParsInf) _then) =
      _$FilteringParams_ParsInfCopyWithImpl;
  @useResult
  $Res call({BigInt field0});
}

/// @nodoc
class _$FilteringParams_ParsInfCopyWithImpl<$Res>
    implements $FilteringParams_ParsInfCopyWith<$Res> {
  _$FilteringParams_ParsInfCopyWithImpl(this._self, this._then);

  final FilteringParams_ParsInf _self;
  final $Res Function(FilteringParams_ParsInf) _then;

  /// Create a copy of FilteringParams
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  $Res call({
    Object? field0 = null,
  }) {
    return _then(FilteringParams_ParsInf(
      null == field0
          ? _self.field0
          : field0 // ignore: cast_nullable_to_non_nullable
              as BigInt,
    ));
  }
}

/// @nodoc

class FilteringParams_MaxParsInf extends FilteringParams {
  const FilteringParams_MaxParsInf(this.field0) : super._();

  final BigInt field0;

  /// Create a copy of FilteringParams
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $FilteringParams_MaxParsInfCopyWith<FilteringParams_MaxParsInf>
      get copyWith =>
          _$FilteringParams_MaxParsInfCopyWithImpl<FilteringParams_MaxParsInf>(
              this, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is FilteringParams_MaxParsInf &&
            (identical(other.field0, field0) || other.field0 == field0));
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, field0);
  }

  @override
  String toString() {
    return 'FilteringParams.maxParsInf(field0: $field0)';
  }
}

/// @nodoc
abstract mixin class $FilteringParams_MaxParsInfCopyWith<$Res>
    implements $FilteringParamsCopyWith<$Res> {
  factory $FilteringParams_MaxParsInfCopyWith(FilteringParams_MaxParsInf value,
          $Res Function(FilteringParams_MaxParsInf) _then) =
      _$FilteringParams_MaxParsInfCopyWithImpl;
  @useResult
  $Res call({BigInt field0});
}

/// @nodoc
class _$FilteringParams_MaxParsInfCopyWithImpl<$Res>
    implements $FilteringParams_MaxParsInfCopyWith<$Res> {
  _$FilteringParams_MaxParsInfCopyWithImpl(this._self, this._then);

  final FilteringParams_MaxParsInf _self;
  final $Res Function(FilteringParams_MaxParsInf) _then;

  /// Create a copy of FilteringParams
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  $Res call({
    Object? field0 = null,
  }) {
    return _then(FilteringParams_MaxParsInf(
      null == field0
          ? _self.field0
          : field0 // ignore: cast_nullable_to_non_nullable
              as BigInt,
    ));
  }
}

/// @nodoc

class FilteringParams_PercInf extends FilteringParams {
  const FilteringParams_PercInf(this.field0) : super._();

  final double field0;

  /// Create a copy of FilteringParams
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $FilteringParams_PercInfCopyWith<FilteringParams_PercInf> get copyWith =>
      _$FilteringParams_PercInfCopyWithImpl<FilteringParams_PercInf>(
          this, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is FilteringParams_PercInf &&
            (identical(other.field0, field0) || other.field0 == field0));
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, field0);
  }

  @override
  String toString() {
    return 'FilteringParams.percInf(field0: $field0)';
  }
}

/// @nodoc
abstract mixin class $FilteringParams_PercInfCopyWith<$Res>
    implements $FilteringParamsCopyWith<$Res> {
  factory $FilteringParams_PercInfCopyWith(FilteringParams_PercInf value,
          $Res Function(FilteringParams_PercInf) _then) =
      _$FilteringParams_PercInfCopyWithImpl;
  @useResult
  $Res call({double field0});
}

/// @nodoc
class _$FilteringParams_PercInfCopyWithImpl<$Res>
    implements $FilteringParams_PercInfCopyWith<$Res> {
  _$FilteringParams_PercInfCopyWithImpl(this._self, this._then);

  final FilteringParams_PercInf _self;
  final $Res Function(FilteringParams_PercInf) _then;

  /// Create a copy of FilteringParams
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  $Res call({
    Object? field0 = null,
  }) {
    return _then(FilteringParams_PercInf(
      null == field0
          ? _self.field0
          : field0 // ignore: cast_nullable_to_non_nullable
              as double,
    ));
  }
}

/// @nodoc

class FilteringParams_MissingData extends FilteringParams {
  const FilteringParams_MissingData(this.field0) : super._();

  final double field0;

  /// Create a copy of FilteringParams
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $FilteringParams_MissingDataCopyWith<FilteringParams_MissingData>
      get copyWith => _$FilteringParams_MissingDataCopyWithImpl<
          FilteringParams_MissingData>(this, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is FilteringParams_MissingData &&
            (identical(other.field0, field0) || other.field0 == field0));
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, field0);
  }

  @override
  String toString() {
    return 'FilteringParams.missingData(field0: $field0)';
  }
}

/// @nodoc
abstract mixin class $FilteringParams_MissingDataCopyWith<$Res>
    implements $FilteringParamsCopyWith<$Res> {
  factory $FilteringParams_MissingDataCopyWith(
          FilteringParams_MissingData value,
          $Res Function(FilteringParams_MissingData) _then) =
      _$FilteringParams_MissingDataCopyWithImpl;
  @useResult
  $Res call({double field0});
}

/// @nodoc
class _$FilteringParams_MissingDataCopyWithImpl<$Res>
    implements $FilteringParams_MissingDataCopyWith<$Res> {
  _$FilteringParams_MissingDataCopyWithImpl(this._self, this._then);

  final FilteringParams_MissingData _self;
  final $Res Function(FilteringParams_MissingData) _then;

  /// Create a copy of FilteringParams
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  $Res call({
    Object? field0 = null,
  }) {
    return _then(FilteringParams_MissingData(
      null == field0
          ? _self.field0
          : field0 // ignore: cast_nullable_to_non_nullable
              as double,
    ));
  }
}

/// @nodoc

class FilteringParams_TaxonAll extends FilteringParams {
  const FilteringParams_TaxonAll(List<String> field0)
      : _field0 = field0,
        super._();

  final List<String> _field0;
  List<String> get field0 {
    if (_field0 is EqualUnmodifiableListView) return _field0;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableListView(_field0);
  }

  /// Create a copy of FilteringParams
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $FilteringParams_TaxonAllCopyWith<FilteringParams_TaxonAll> get copyWith =>
      _$FilteringParams_TaxonAllCopyWithImpl<FilteringParams_TaxonAll>(
          this, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is FilteringParams_TaxonAll &&
            const DeepCollectionEquality().equals(other.field0, _field0));
  }

  @override
  int get hashCode {
    return Object.hash(
        runtimeType, const DeepCollectionEquality().hash(_field0));
  }

  @override
  String toString() {
    return 'FilteringParams.taxonAll(field0: $field0)';
  }
}

/// @nodoc
abstract mixin class $FilteringParams_TaxonAllCopyWith<$Res>
    implements $FilteringParamsCopyWith<$Res> {
  factory $FilteringParams_TaxonAllCopyWith(FilteringParams_TaxonAll value,
          $Res Function(FilteringParams_TaxonAll) _then) =
      _$FilteringParams_TaxonAllCopyWithImpl;
  @useResult
  $Res call({List<String> field0});
}

/// @nodoc
class _$FilteringParams_TaxonAllCopyWithImpl<$Res>
    implements $FilteringParams_TaxonAllCopyWith<$Res> {
  _$FilteringParams_TaxonAllCopyWithImpl(this._self, this._then);

  final FilteringParams_TaxonAll _self;
  final $Res Function(FilteringParams_TaxonAll) _then;

  /// Create a copy of FilteringParams
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  $Res call({
    Object? field0 = null,
  }) {
    return _then(FilteringParams_TaxonAll(
      null == field0
          ? _self._field0
          : field0 // ignore: cast_nullable_to_non_nullable
              as List<String>,
    ));
  }
}

/// @nodoc

class FilteringParams_None extends FilteringParams {
  const FilteringParams_None() : super._();

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is FilteringParams_None);
  }

  @override
  int get hashCode => runtimeType.hashCode;

  @override
  String toString() {
    return 'FilteringParams.none()';
  }
}

/// @nodoc
mixin _$TrimmingParams {
  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is TrimmingParams);
  }

  @override
  int get hashCode => runtimeType.hashCode;

  @override
  String toString() {
    return 'TrimmingParams()';
  }
}

/// @nodoc
class $TrimmingParamsCopyWith<$Res> {
  $TrimmingParamsCopyWith(TrimmingParams _, $Res Function(TrimmingParams) __);
}

/// Adds pattern-matching-related methods to [TrimmingParams].
extension TrimmingParamsPatterns on TrimmingParams {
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
    TResult Function(TrimmingParams_MissingData value)? missingData,
    TResult Function(TrimmingParams_ParsInf value)? parsInf,
    TResult Function(TrimmingParams_None value)? none,
    required TResult orElse(),
  }) {
    final _that = this;
    switch (_that) {
      case TrimmingParams_MissingData() when missingData != null:
        return missingData(_that);
      case TrimmingParams_ParsInf() when parsInf != null:
        return parsInf(_that);
      case TrimmingParams_None() when none != null:
        return none(_that);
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
    required TResult Function(TrimmingParams_MissingData value) missingData,
    required TResult Function(TrimmingParams_ParsInf value) parsInf,
    required TResult Function(TrimmingParams_None value) none,
  }) {
    final _that = this;
    switch (_that) {
      case TrimmingParams_MissingData():
        return missingData(_that);
      case TrimmingParams_ParsInf():
        return parsInf(_that);
      case TrimmingParams_None():
        return none(_that);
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
    TResult? Function(TrimmingParams_MissingData value)? missingData,
    TResult? Function(TrimmingParams_ParsInf value)? parsInf,
    TResult? Function(TrimmingParams_None value)? none,
  }) {
    final _that = this;
    switch (_that) {
      case TrimmingParams_MissingData() when missingData != null:
        return missingData(_that);
      case TrimmingParams_ParsInf() when parsInf != null:
        return parsInf(_that);
      case TrimmingParams_None() when none != null:
        return none(_that);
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
    TResult Function(double field0)? missingData,
    TResult Function(BigInt field0)? parsInf,
    TResult Function()? none,
    required TResult orElse(),
  }) {
    final _that = this;
    switch (_that) {
      case TrimmingParams_MissingData() when missingData != null:
        return missingData(_that.field0);
      case TrimmingParams_ParsInf() when parsInf != null:
        return parsInf(_that.field0);
      case TrimmingParams_None() when none != null:
        return none();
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
    required TResult Function(double field0) missingData,
    required TResult Function(BigInt field0) parsInf,
    required TResult Function() none,
  }) {
    final _that = this;
    switch (_that) {
      case TrimmingParams_MissingData():
        return missingData(_that.field0);
      case TrimmingParams_ParsInf():
        return parsInf(_that.field0);
      case TrimmingParams_None():
        return none();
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
    TResult? Function(double field0)? missingData,
    TResult? Function(BigInt field0)? parsInf,
    TResult? Function()? none,
  }) {
    final _that = this;
    switch (_that) {
      case TrimmingParams_MissingData() when missingData != null:
        return missingData(_that.field0);
      case TrimmingParams_ParsInf() when parsInf != null:
        return parsInf(_that.field0);
      case TrimmingParams_None() when none != null:
        return none();
      case _:
        return null;
    }
  }
}

/// @nodoc

class TrimmingParams_MissingData extends TrimmingParams {
  const TrimmingParams_MissingData(this.field0) : super._();

  final double field0;

  /// Create a copy of TrimmingParams
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $TrimmingParams_MissingDataCopyWith<TrimmingParams_MissingData>
      get copyWith =>
          _$TrimmingParams_MissingDataCopyWithImpl<TrimmingParams_MissingData>(
              this, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is TrimmingParams_MissingData &&
            (identical(other.field0, field0) || other.field0 == field0));
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, field0);
  }

  @override
  String toString() {
    return 'TrimmingParams.missingData(field0: $field0)';
  }
}

/// @nodoc
abstract mixin class $TrimmingParams_MissingDataCopyWith<$Res>
    implements $TrimmingParamsCopyWith<$Res> {
  factory $TrimmingParams_MissingDataCopyWith(TrimmingParams_MissingData value,
          $Res Function(TrimmingParams_MissingData) _then) =
      _$TrimmingParams_MissingDataCopyWithImpl;
  @useResult
  $Res call({double field0});
}

/// @nodoc
class _$TrimmingParams_MissingDataCopyWithImpl<$Res>
    implements $TrimmingParams_MissingDataCopyWith<$Res> {
  _$TrimmingParams_MissingDataCopyWithImpl(this._self, this._then);

  final TrimmingParams_MissingData _self;
  final $Res Function(TrimmingParams_MissingData) _then;

  /// Create a copy of TrimmingParams
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  $Res call({
    Object? field0 = null,
  }) {
    return _then(TrimmingParams_MissingData(
      null == field0
          ? _self.field0
          : field0 // ignore: cast_nullable_to_non_nullable
              as double,
    ));
  }
}

/// @nodoc

class TrimmingParams_ParsInf extends TrimmingParams {
  const TrimmingParams_ParsInf(this.field0) : super._();

  final BigInt field0;

  /// Create a copy of TrimmingParams
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $TrimmingParams_ParsInfCopyWith<TrimmingParams_ParsInf> get copyWith =>
      _$TrimmingParams_ParsInfCopyWithImpl<TrimmingParams_ParsInf>(
          this, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is TrimmingParams_ParsInf &&
            (identical(other.field0, field0) || other.field0 == field0));
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, field0);
  }

  @override
  String toString() {
    return 'TrimmingParams.parsInf(field0: $field0)';
  }
}

/// @nodoc
abstract mixin class $TrimmingParams_ParsInfCopyWith<$Res>
    implements $TrimmingParamsCopyWith<$Res> {
  factory $TrimmingParams_ParsInfCopyWith(TrimmingParams_ParsInf value,
          $Res Function(TrimmingParams_ParsInf) _then) =
      _$TrimmingParams_ParsInfCopyWithImpl;
  @useResult
  $Res call({BigInt field0});
}

/// @nodoc
class _$TrimmingParams_ParsInfCopyWithImpl<$Res>
    implements $TrimmingParams_ParsInfCopyWith<$Res> {
  _$TrimmingParams_ParsInfCopyWithImpl(this._self, this._then);

  final TrimmingParams_ParsInf _self;
  final $Res Function(TrimmingParams_ParsInf) _then;

  /// Create a copy of TrimmingParams
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  $Res call({
    Object? field0 = null,
  }) {
    return _then(TrimmingParams_ParsInf(
      null == field0
          ? _self.field0
          : field0 // ignore: cast_nullable_to_non_nullable
              as BigInt,
    ));
  }
}

/// @nodoc

class TrimmingParams_None extends TrimmingParams {
  const TrimmingParams_None() : super._();

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is TrimmingParams_None);
  }

  @override
  int get hashCode => runtimeType.hashCode;

  @override
  String toString() {
    return 'TrimmingParams.none()';
  }
}

// dart format on
