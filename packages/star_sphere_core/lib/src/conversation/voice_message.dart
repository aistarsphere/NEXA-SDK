import 'package:freezed_annotation/freezed_annotation.dart';

part 'voice_message.freezed.dart';

/// Transcript state of a voice message (`labeeb.sdk/1` part `status`).
enum VoiceTranscriptStatus {
  /// Not transcribed yet (or the turn was cancelled before).
  pending,

  /// The platform's speech recognition produced the transcript.
  transcribed,

  /// Speech recognition failed (see [VoiceMessagePart.errorCode]).
  failed,
}

/// Client-side upload state of a voice message (never on the wire).
enum VoiceUploadPhase {
  /// Uploaded (or known to the server): nothing left to upload.
  none,

  /// The recording is being uploaded; see [VoiceMessagePart.uploadProgress].
  uploading,

  /// The upload could not reach the server; it resumes by itself for the
  /// user's own pending send.
  waitingNetwork,

  /// The upload failed; the user may retry (the audio stays on the device).
  failed,
}

/// Error codes of `message_failed` that concern a voice message's
/// transcript (Engine guide "Voice messages in text chat" §4).
abstract final class VoiceMessageErrorCodes {
  static const transcriptionFailed = 'voice_transcription_failed';
  static const transcriptEmpty = 'voice_transcript_empty';

  /// Synchronous refusals of `POST /messages` for a voice message.
  static const tooLong = 'voice_message_too_long';
  static const tooLarge = 'voice_message_too_large';
  static const formatUnsupported = 'voice_format_unsupported';
  static const notAudio = 'voice_asset_not_audio';

  /// Client-only: the turn ended without a transcript (stopped, failed for
  /// another reason, session over; history `status: pending` of an old
  /// turn). Shown as "no transcript", never as work in progress.
  static const notTranscribed = 'voice_not_transcribed';

  /// Codes that mean the transcript (not the delivery) failed.
  static const transcript = {transcriptionFailed, transcriptEmpty};

  /// Refusals a resend cannot fix (the recording itself is refused).
  static const permanent = {
    tooLong,
    tooLarge,
    formatUnsupported,
    notAudio,
    'validation_failed',
    'conversation_required',
    'capability_not_granted',
  };
}

/// The `voice_message` part of a user message, plus the client-only state
/// of a recording that is still on this device ([localId], [localPath],
/// [peaks], upload progress).
///
/// Wire shape (`user_message_accepted.voice_message`,
/// `user_message_transcribed.voice_message`, history `parts[]`):
/// `{"type": "voice_message", "asset_id", "mime", "size_bytes",
/// "duration_ms", "status", "transcript"?, "language"?, "error_code"?}`.
/// A deleted recording is the part `{"type": "deleted_asset"}`.
@freezed
abstract class VoiceMessagePart with _$VoiceMessagePart {
  const VoiceMessagePart._();

  const factory VoiceMessagePart({
    /// `ast_*` once uploaded.
    String? assetId,
    @Default('audio/wav') String mime,
    int? sizeBytes,
    @Default(0) int durationMs,
    @Default(VoiceTranscriptStatus.pending) VoiceTranscriptStatus status,
    String? transcript,

    /// BCP-47 tag reported by speech recognition (optional).
    String? language,

    /// Why the transcript failed (`voice_transcription_failed`,
    /// `voice_transcript_empty`).
    String? errorCode,

    /// Whether resending the same recording may help (`message_failed`
    /// `retryable`; false when speech recognition is not available).
    @Default(true) bool transcriptRetryable,

    /// The recording was deleted (`deleted_asset`): not playable, the
    /// transcript stays readable.
    @Default(false) bool deleted,

    /// Stable client id of a recording made on this device (survives a
    /// retry, which changes the message's idempotency key).
    String? localId,

    /// The WAV on this device (private temporary directory).
    String? localPath,

    /// Waveform peaks 0..1 computed from the recording (empty: unknown).
    @Default(<double>[]) List<double> peaks,
    @Default(VoiceUploadPhase.none) VoiceUploadPhase uploadPhase,

    /// 0..1 while [uploadPhase] is [VoiceUploadPhase.uploading].
    @Default(0) double uploadProgress,
  }) = _VoiceMessagePart;

  /// Parses a wire part. Tolerant: unknown or malformed members are
  /// dropped, an unknown `status` is `pending`. Null when [json] is not a
  /// voice part.
  static VoiceMessagePart? tryParse(Object? json) {
    if (json is! Map) return null;
    final type = json['type'];
    if (type == 'deleted_asset') {
      return const VoiceMessagePart(deleted: true);
    }
    if (type != null && type != 'voice_message') return null;
    String? str(String k) {
      final v = json[k];
      return v is String && v.isNotEmpty ? v : null;
    }

    int? integer(String k) {
      final v = json[k];
      return v is int ? v : (v is num ? v.round() : null);
    }

    return VoiceMessagePart(
      assetId: str('asset_id'),
      mime: str('mime') ?? 'audio/wav',
      sizeBytes: integer('size_bytes'),
      durationMs: (integer('duration_ms') ?? 0).clamp(0, 1 << 31),
      status: switch (json['status']) {
        'transcribed' => VoiceTranscriptStatus.transcribed,
        'failed' => VoiceTranscriptStatus.failed,
        _ => VoiceTranscriptStatus.pending,
      },
      transcript: json['transcript'] is String
          ? json['transcript']! as String
          : null,
      language: str('language'),
      errorCode: str('error_code'),
    );
  }

  /// The voice part among history `parts` (`voice_message`, or a
  /// `deleted_asset` when [deletedIsVoice] says the deleted asset was a
  /// recording). Null when there is none.
  static VoiceMessagePart? fromParts(
    List<Map<String, Object?>> parts, {
    bool deletedIsVoice = false,
  }) {
    for (final p in parts) {
      if (p['type'] == 'voice_message') return tryParse(p);
    }
    if (deletedIsVoice && parts.any((p) => p['type'] == 'deleted_asset')) {
      return const VoiceMessagePart(deleted: true);
    }
    return null;
  }

  /// [server] (a wire part) applied over this local part: the server's
  /// fields win, the device's own ([localId], [localPath], [peaks]) stay.
  /// A server `pending` never takes back a transcript or failure already
  /// shown.
  VoiceMessagePart mergeServer(VoiceMessagePart server) {
    final keepStatus =
        server.status == VoiceTranscriptStatus.pending &&
        status != VoiceTranscriptStatus.pending;
    return copyWith(
      assetId: server.assetId ?? assetId,
      mime: server.mime,
      sizeBytes: server.sizeBytes ?? sizeBytes,
      durationMs: server.durationMs > 0 ? server.durationMs : durationMs,
      status: keepStatus ? status : server.status,
      transcript: server.transcript ?? transcript,
      language: server.language ?? language,
      errorCode: keepStatus ? errorCode : server.errorCode ?? errorCode,
      deleted: server.deleted || deleted,
      uploadPhase: VoiceUploadPhase.none,
    );
  }

  /// The recording can be played (here or after a download).
  bool get playable => !deleted && (localPath != null || assetId != null);

  Duration get duration => Duration(milliseconds: durationMs);

  bool get transcribing =>
      status == VoiceTranscriptStatus.pending &&
      errorCode == null &&
      uploadPhase == VoiceUploadPhase.none &&
      !deleted;
}
