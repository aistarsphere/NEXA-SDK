import 'package:meta/meta.dart';

/// What the server actually used for one voice session: the activated
/// configuration, the speech/model/voice providers and the noise isolation
/// state. Read-only, from `effective_config` in the create response or
/// `GET /v1/sdk/voice/sessions/{id}/config`.
///
/// Every field may be null (an older gateway, or a value the server does
/// not know). Show "Unknown" for null and never fill a value from local
/// settings. All times are UTC.
@immutable
final class VoiceEffectiveConfig {
  const VoiceEffectiveConfig({
    this.voiceSessionId,
    this.source,
    this.configuration,
    this.stt,
    this.llm,
    this.tts,
    this.isolation,
    this.resolvedAt,
    this.generatedAt,
  });

  /// Null when [json] is not an object.
  static VoiceEffectiveConfig? fromJson(Object? json) {
    if (json is! Map) return null;
    return VoiceEffectiveConfig(
      voiceSessionId: _str(json['voice_session_id']),
      source: _str(json['source']),
      configuration: VoiceConfigProfile.fromJson(json['configuration']),
      stt: VoiceModelChoice.fromJson(json['stt']),
      llm: VoiceModelChoice.fromJson(json['llm']),
      tts: VoiceModelChoice.fromJson(json['tts']),
      isolation: VoiceIsolationConfig.fromJson(json['isolation']),
      resolvedAt: _time(json['resolved_at']),
      generatedAt: _time(json['generated_at']),
    );
  }

  final String? voiceSessionId;

  /// Where the configuration came from, e.g. `global_profile`.
  final String? source;
  final VoiceConfigProfile? configuration;
  final VoiceModelChoice? stt;
  final VoiceModelChoice? llm;
  final VoiceModelChoice? tts;
  final VoiceIsolationConfig? isolation;

  /// When the server resolved the configuration for this call.
  final DateTime? resolvedAt;

  /// When the server produced this answer.
  final DateTime? generatedAt;
}

/// The activated configuration profile.
@immutable
final class VoiceConfigProfile {
  const VoiceConfigProfile({
    this.profileCode,
    this.name,
    this.version,
    this.activatedAt,
  });

  static VoiceConfigProfile? fromJson(Object? json) => json is Map
      ? VoiceConfigProfile(
          profileCode: _str(json['profile_code']),
          // The server sends `profile_name` (handoff note said `name`).
          name: _str(json['profile_name']) ?? _str(json['name']),
          version: json['version'] is int ? json['version'] as int : null,
          activatedAt: _time(json['activated_at']),
        )
      : null;

  final String? profileCode;
  final String? name;
  final int? version;
  final DateTime? activatedAt;
}

/// One stage's provider and model (`voice` for text to speech only).
@immutable
final class VoiceModelChoice {
  const VoiceModelChoice({this.provider, this.model, this.voice});

  static VoiceModelChoice? fromJson(Object? json) => json is Map
      ? VoiceModelChoice(
          provider: _str(json['provider']),
          model: _str(json['model']),
          voice: _str(json['voice']),
        )
      : null;

  final String? provider;
  final String? model;
  final String? voice;
}

/// Server-side noise isolation: the configured mode and what actually runs.
@immutable
final class VoiceIsolationConfig {
  const VoiceIsolationConfig({
    this.mode,
    this.enabled,
    this.runtimeState,
    this.runtimeDetail,
    this.runtimeAt,
  });

  static VoiceIsolationConfig? fromJson(Object? json) {
    if (json is! Map) return null;
    final runtime = json['runtime'];
    final rt = runtime is Map ? runtime : const <String, Object?>{};
    return VoiceIsolationConfig(
      mode: _str(json['mode']),
      enabled: json['enabled'] is bool ? json['enabled'] as bool : null,
      runtimeState: _str(rt['state']),
      runtimeDetail: _str(rt['detail']),
      runtimeAt: _time(rt['at']),
    );
  }

  final String? mode;
  final bool? enabled;

  /// Known only a few seconds after the call connects (read again then).
  final String? runtimeState;
  final String? runtimeDetail;
  final DateTime? runtimeAt;
}

String? _str(Object? v) => v is String && v.isNotEmpty ? v : null;

DateTime? _time(Object? v) =>
    v is String ? DateTime.tryParse(v)?.toUtc() : null;
