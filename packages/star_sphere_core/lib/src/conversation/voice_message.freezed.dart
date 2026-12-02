// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'voice_message.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$VoiceMessagePart {

/// `ast_*` once uploaded.
 String? get assetId; String get mime; int? get sizeBytes; int get durationMs; VoiceTranscriptStatus get status; String? get transcript;/// BCP-47 tag reported by speech recognition (optional).
 String? get language;/// Why the transcript failed (`voice_transcription_failed`,
/// `voice_transcript_empty`).
 String? get errorCode;/// Whether resending the same recording may help (`message_failed`
/// `retryable`; false when speech recognition is not available).
 bool get transcriptRetryable;/// The recording was deleted (`deleted_asset`): not playable, the
/// transcript stays readable.
 bool get deleted;/// Stable client id of a recording made on this device (survives a
/// retry, which changes the message's idempotency key).
 String? get localId;/// The WAV on this device (private temporary directory).
 String? get localPath;/// Waveform peaks 0..1 computed from the recording (empty: unknown).
 List<double> get peaks; VoiceUploadPhase get uploadPhase;/// 0..1 while [uploadPhase] is [VoiceUploadPhase.uploading].
 double get uploadProgress;
/// Create a copy of VoiceMessagePart
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$VoiceMessagePartCopyWith<VoiceMessagePart> get copyWith => _$VoiceMessagePartCopyWithImpl<VoiceMessagePart>(this as VoiceMessagePart, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is VoiceMessagePart&&(identical(other.assetId, assetId) || other.assetId == assetId)&&(identical(other.mime, mime) || other.mime == mime)&&(identical(other.sizeBytes, sizeBytes) || other.sizeBytes == sizeBytes)&&(identical(other.durationMs, durationMs) || other.durationMs == durationMs)&&(identical(other.status, status) || other.status == status)&&(identical(other.transcript, transcript) || other.transcript == transcript)&&(identical(other.language, language) || other.language == language)&&(identical(other.errorCode, errorCode) || other.errorCode == errorCode)&&(identical(other.transcriptRetryable, transcriptRetryable) || other.transcriptRetryable == transcriptRetryable)&&(identical(other.deleted, deleted) || other.deleted == deleted)&&(identical(other.localId, localId) || other.localId == localId)&&(identical(other.localPath, localPath) || other.localPath == localPath)&&const DeepCollectionEquality().equals(other.peaks, peaks)&&(identical(other.uploadPhase, uploadPhase) || other.uploadPhase == uploadPhase)&&(identical(other.uploadProgress, uploadProgress) || other.uploadProgress == uploadProgress));
}


@override
int get hashCode => Object.hash(runtimeType,assetId,mime,sizeBytes,durationMs,status,transcript,language,errorCode,transcriptRetryable,deleted,localId,localPath,const DeepCollectionEquality().hash(peaks),uploadPhase,uploadProgress);

@override
String toString() {
  return 'VoiceMessagePart(assetId: $assetId, mime: $mime, sizeBytes: $sizeBytes, durationMs: $durationMs, status: $status, transcript: $transcript, language: $language, errorCode: $errorCode, transcriptRetryable: $transcriptRetryable, deleted: $deleted, localId: $localId, localPath: $localPath, peaks: $peaks, uploadPhase: $uploadPhase, uploadProgress: $uploadProgress)';
}


}

/// @nodoc
abstract mixin class $VoiceMessagePartCopyWith<$Res>  {
  factory $VoiceMessagePartCopyWith(VoiceMessagePart value, $Res Function(VoiceMessagePart) _then) = _$VoiceMessagePartCopyWithImpl;
@useResult
$Res call({
 String? assetId, String mime, int? sizeBytes, int durationMs, VoiceTranscriptStatus status, String? transcript, String? language, String? errorCode, bool transcriptRetryable, bool deleted, String? localId, String? localPath, List<double> peaks, VoiceUploadPhase uploadPhase, double uploadProgress
});




}
/// @nodoc
class _$VoiceMessagePartCopyWithImpl<$Res>
    implements $VoiceMessagePartCopyWith<$Res> {
  _$VoiceMessagePartCopyWithImpl(this._self, this._then);

  final VoiceMessagePart _self;
  final $Res Function(VoiceMessagePart) _then;

/// Create a copy of VoiceMessagePart
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? assetId = freezed,Object? mime = null,Object? sizeBytes = freezed,Object? durationMs = null,Object? status = null,Object? transcript = freezed,Object? language = freezed,Object? errorCode = freezed,Object? transcriptRetryable = null,Object? deleted = null,Object? localId = freezed,Object? localPath = freezed,Object? peaks = null,Object? uploadPhase = null,Object? uploadProgress = null,}) {
  return _then(_self.copyWith(
assetId: freezed == assetId ? _self.assetId : assetId // ignore: cast_nullable_to_non_nullable
as String?,mime: null == mime ? _self.mime : mime // ignore: cast_nullable_to_non_nullable
as String,sizeBytes: freezed == sizeBytes ? _self.sizeBytes : sizeBytes // ignore: cast_nullable_to_non_nullable
as int?,durationMs: null == durationMs ? _self.durationMs : durationMs // ignore: cast_nullable_to_non_nullable
as int,status: null == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as VoiceTranscriptStatus,transcript: freezed == transcript ? _self.transcript : transcript // ignore: cast_nullable_to_non_nullable
as String?,language: freezed == language ? _self.language : language // ignore: cast_nullable_to_non_nullable
as String?,errorCode: freezed == errorCode ? _self.errorCode : errorCode // ignore: cast_nullable_to_non_nullable
as String?,transcriptRetryable: null == transcriptRetryable ? _self.transcriptRetryable : transcriptRetryable // ignore: cast_nullable_to_non_nullable
as bool,deleted: null == deleted ? _self.deleted : deleted // ignore: cast_nullable_to_non_nullable
as bool,localId: freezed == localId ? _self.localId : localId // ignore: cast_nullable_to_non_nullable
as String?,localPath: freezed == localPath ? _self.localPath : localPath // ignore: cast_nullable_to_non_nullable
as String?,peaks: null == peaks ? _self.peaks : peaks // ignore: cast_nullable_to_non_nullable
as List<double>,uploadPhase: null == uploadPhase ? _self.uploadPhase : uploadPhase // ignore: cast_nullable_to_non_nullable
as VoiceUploadPhase,uploadProgress: null == uploadProgress ? _self.uploadProgress : uploadProgress // ignore: cast_nullable_to_non_nullable
as double,
  ));
}

}


/// Adds pattern-matching-related methods to [VoiceMessagePart].
extension VoiceMessagePartPatterns on VoiceMessagePart {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _VoiceMessagePart value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _VoiceMessagePart() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _VoiceMessagePart value)  $default,){
final _that = this;
switch (_that) {
case _VoiceMessagePart():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _VoiceMessagePart value)?  $default,){
final _that = this;
switch (_that) {
case _VoiceMessagePart() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String? assetId,  String mime,  int? sizeBytes,  int durationMs,  VoiceTranscriptStatus status,  String? transcript,  String? language,  String? errorCode,  bool transcriptRetryable,  bool deleted,  String? localId,  String? localPath,  List<double> peaks,  VoiceUploadPhase uploadPhase,  double uploadProgress)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _VoiceMessagePart() when $default != null:
return $default(_that.assetId,_that.mime,_that.sizeBytes,_that.durationMs,_that.status,_that.transcript,_that.language,_that.errorCode,_that.transcriptRetryable,_that.deleted,_that.localId,_that.localPath,_that.peaks,_that.uploadPhase,_that.uploadProgress);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String? assetId,  String mime,  int? sizeBytes,  int durationMs,  VoiceTranscriptStatus status,  String? transcript,  String? language,  String? errorCode,  bool transcriptRetryable,  bool deleted,  String? localId,  String? localPath,  List<double> peaks,  VoiceUploadPhase uploadPhase,  double uploadProgress)  $default,) {final _that = this;
switch (_that) {
case _VoiceMessagePart():
return $default(_that.assetId,_that.mime,_that.sizeBytes,_that.durationMs,_that.status,_that.transcript,_that.language,_that.errorCode,_that.transcriptRetryable,_that.deleted,_that.localId,_that.localPath,_that.peaks,_that.uploadPhase,_that.uploadProgress);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String? assetId,  String mime,  int? sizeBytes,  int durationMs,  VoiceTranscriptStatus status,  String? transcript,  String? language,  String? errorCode,  bool transcriptRetryable,  bool deleted,  String? localId,  String? localPath,  List<double> peaks,  VoiceUploadPhase uploadPhase,  double uploadProgress)?  $default,) {final _that = this;
switch (_that) {
case _VoiceMessagePart() when $default != null:
return $default(_that.assetId,_that.mime,_that.sizeBytes,_that.durationMs,_that.status,_that.transcript,_that.language,_that.errorCode,_that.transcriptRetryable,_that.deleted,_that.localId,_that.localPath,_that.peaks,_that.uploadPhase,_that.uploadProgress);case _:
  return null;

}
}

}

/// @nodoc


class _VoiceMessagePart extends VoiceMessagePart {
  const _VoiceMessagePart({this.assetId, this.mime = 'audio/wav', this.sizeBytes, this.durationMs = 0, this.status = VoiceTranscriptStatus.pending, this.transcript, this.language, this.errorCode, this.transcriptRetryable = true, this.deleted = false, this.localId, this.localPath, final  List<double> peaks = const <double>[], this.uploadPhase = VoiceUploadPhase.none, this.uploadProgress = 0}): _peaks = peaks,super._();
  

/// `ast_*` once uploaded.
@override final  String? assetId;
@override@JsonKey() final  String mime;
@override final  int? sizeBytes;
@override@JsonKey() final  int durationMs;
@override@JsonKey() final  VoiceTranscriptStatus status;
@override final  String? transcript;
/// BCP-47 tag reported by speech recognition (optional).
@override final  String? language;
/// Why the transcript failed (`voice_transcription_failed`,
/// `voice_transcript_empty`).
@override final  String? errorCode;
/// Whether resending the same recording may help (`message_failed`
/// `retryable`; false when speech recognition is not available).
@override@JsonKey() final  bool transcriptRetryable;
/// The recording was deleted (`deleted_asset`): not playable, the
/// transcript stays readable.
@override@JsonKey() final  bool deleted;
/// Stable client id of a recording made on this device (survives a
/// retry, which changes the message's idempotency key).
@override final  String? localId;
/// The WAV on this device (private temporary directory).
@override final  String? localPath;
/// Waveform peaks 0..1 computed from the recording (empty: unknown).
 final  List<double> _peaks;
/// Waveform peaks 0..1 computed from the recording (empty: unknown).
@override@JsonKey() List<double> get peaks {
  if (_peaks is EqualUnmodifiableListView) return _peaks;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_peaks);
}

@override@JsonKey() final  VoiceUploadPhase uploadPhase;
/// 0..1 while [uploadPhase] is [VoiceUploadPhase.uploading].
@override@JsonKey() final  double uploadProgress;

/// Create a copy of VoiceMessagePart
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$VoiceMessagePartCopyWith<_VoiceMessagePart> get copyWith => __$VoiceMessagePartCopyWithImpl<_VoiceMessagePart>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _VoiceMessagePart&&(identical(other.assetId, assetId) || other.assetId == assetId)&&(identical(other.mime, mime) || other.mime == mime)&&(identical(other.sizeBytes, sizeBytes) || other.sizeBytes == sizeBytes)&&(identical(other.durationMs, durationMs) || other.durationMs == durationMs)&&(identical(other.status, status) || other.status == status)&&(identical(other.transcript, transcript) || other.transcript == transcript)&&(identical(other.language, language) || other.language == language)&&(identical(other.errorCode, errorCode) || other.errorCode == errorCode)&&(identical(other.transcriptRetryable, transcriptRetryable) || other.transcriptRetryable == transcriptRetryable)&&(identical(other.deleted, deleted) || other.deleted == deleted)&&(identical(other.localId, localId) || other.localId == localId)&&(identical(other.localPath, localPath) || other.localPath == localPath)&&const DeepCollectionEquality().equals(other._peaks, _peaks)&&(identical(other.uploadPhase, uploadPhase) || other.uploadPhase == uploadPhase)&&(identical(other.uploadProgress, uploadProgress) || other.uploadProgress == uploadProgress));
}


@override
int get hashCode => Object.hash(runtimeType,assetId,mime,sizeBytes,durationMs,status,transcript,language,errorCode,transcriptRetryable,deleted,localId,localPath,const DeepCollectionEquality().hash(_peaks),uploadPhase,uploadProgress);

@override
String toString() {
  return 'VoiceMessagePart(assetId: $assetId, mime: $mime, sizeBytes: $sizeBytes, durationMs: $durationMs, status: $status, transcript: $transcript, language: $language, errorCode: $errorCode, transcriptRetryable: $transcriptRetryable, deleted: $deleted, localId: $localId, localPath: $localPath, peaks: $peaks, uploadPhase: $uploadPhase, uploadProgress: $uploadProgress)';
}


}

/// @nodoc
abstract mixin class _$VoiceMessagePartCopyWith<$Res> implements $VoiceMessagePartCopyWith<$Res> {
  factory _$VoiceMessagePartCopyWith(_VoiceMessagePart value, $Res Function(_VoiceMessagePart) _then) = __$VoiceMessagePartCopyWithImpl;
@override @useResult
$Res call({
 String? assetId, String mime, int? sizeBytes, int durationMs, VoiceTranscriptStatus status, String? transcript, String? language, String? errorCode, bool transcriptRetryable, bool deleted, String? localId, String? localPath, List<double> peaks, VoiceUploadPhase uploadPhase, double uploadProgress
});




}
/// @nodoc
class __$VoiceMessagePartCopyWithImpl<$Res>
    implements _$VoiceMessagePartCopyWith<$Res> {
  __$VoiceMessagePartCopyWithImpl(this._self, this._then);

  final _VoiceMessagePart _self;
  final $Res Function(_VoiceMessagePart) _then;

/// Create a copy of VoiceMessagePart
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? assetId = freezed,Object? mime = null,Object? sizeBytes = freezed,Object? durationMs = null,Object? status = null,Object? transcript = freezed,Object? language = freezed,Object? errorCode = freezed,Object? transcriptRetryable = null,Object? deleted = null,Object? localId = freezed,Object? localPath = freezed,Object? peaks = null,Object? uploadPhase = null,Object? uploadProgress = null,}) {
  return _then(_VoiceMessagePart(
assetId: freezed == assetId ? _self.assetId : assetId // ignore: cast_nullable_to_non_nullable
as String?,mime: null == mime ? _self.mime : mime // ignore: cast_nullable_to_non_nullable
as String,sizeBytes: freezed == sizeBytes ? _self.sizeBytes : sizeBytes // ignore: cast_nullable_to_non_nullable
as int?,durationMs: null == durationMs ? _self.durationMs : durationMs // ignore: cast_nullable_to_non_nullable
as int,status: null == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as VoiceTranscriptStatus,transcript: freezed == transcript ? _self.transcript : transcript // ignore: cast_nullable_to_non_nullable
as String?,language: freezed == language ? _self.language : language // ignore: cast_nullable_to_non_nullable
as String?,errorCode: freezed == errorCode ? _self.errorCode : errorCode // ignore: cast_nullable_to_non_nullable
as String?,transcriptRetryable: null == transcriptRetryable ? _self.transcriptRetryable : transcriptRetryable // ignore: cast_nullable_to_non_nullable
as bool,deleted: null == deleted ? _self.deleted : deleted // ignore: cast_nullable_to_non_nullable
as bool,localId: freezed == localId ? _self.localId : localId // ignore: cast_nullable_to_non_nullable
as String?,localPath: freezed == localPath ? _self.localPath : localPath // ignore: cast_nullable_to_non_nullable
as String?,peaks: null == peaks ? _self._peaks : peaks // ignore: cast_nullable_to_non_nullable
as List<double>,uploadPhase: null == uploadPhase ? _self.uploadPhase : uploadPhase // ignore: cast_nullable_to_non_nullable
as VoiceUploadPhase,uploadProgress: null == uploadProgress ? _self.uploadProgress : uploadProgress // ignore: cast_nullable_to_non_nullable
as double,
  ));
}


}

// dart format on
