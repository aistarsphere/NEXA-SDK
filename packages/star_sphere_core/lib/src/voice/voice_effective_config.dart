import 'package:meta/meta.dart';

/// The configuration a voice session actually runs with, as the gateway
/// froze it when the session was created (read-only diagnostics).
///
/// Wire: `GET /v1/sdk/voice/sessions/{id}/config` and, additively, the
/// `effective_config` object of the `POST /v1/sdk/voice/sessions` response
/// (older gateways omit it). Contract status: proposed by the gateway team,
/// not yet validated against a deployed gateway.
///
/// Parsing is tolerant by design: every value is nullable, a wrong JSON type
/// becomes null, unknown keys are ignored and an unknown isolation state
/// becomes [VoiceIsolationRuntimeState.unknown]. Nothing is ever filled in
/// from local settings or cached model choices: a value the server did not
/// send stays null and is shown as unknown.
/// All times are UTC.
@immutable
final class VoiceEffectiveConfig {
  const VoiceEffectiveConfig({
    this.voiceSessionId,
    this.source,
    this.configuration = const VoiceConfigurationRef(),
    this.stt = const VoiceModelRef(),
    this.llm = const VoiceModelRef(),
    this.tts = const VoiceTtsRef(),
    this.isolation = const VoiceIsolationConfig(),
    this.resolvedAt,
    this.generatedAt,
  });

  /// Parses the wire object. Returns null when [json] is not a JSON object
  /// (absent key, `null`, a list, a string ...); never throws.
  static VoiceEffectiveConfig? tryParse(Object? json) {
    if (json is! Map) return null;
    return VoiceEffectiveConfig(
      voiceSessionId: _string(json['voice_session_id']),
      source: _string(json['source']),
      configuration: VoiceConfigurationRef._parse(json['configuration']),
      stt: VoiceModelRef._parse(json['stt']),
      llm: VoiceModelRef._parse(json['llm']),
      tts: VoiceTtsRef._parse(json['tts']),
      isolation: VoiceIsolationConfig._parse(json['isolation']),
      resolvedAt: _time(json['resolved_at']),
      generatedAt: _time(json['generated_at']),
    );
  }

  /// `voice_session_id`.
  final String? voiceSessionId;

  /// `source`: where the configuration came from (today `global_profile`).
  /// Kept verbatim; an unknown value is shown as received.
  final String? source;

  /// `configuration`: the profile the session was resolved from.
  final VoiceConfigurationRef configuration;

  /// `stt`: speech-to-text provider and model.
  final VoiceModelRef stt;

  /// `llm`: language model provider and model.
  final VoiceModelRef llm;

  /// `tts`: text-to-speech provider, model and voice.
  final VoiceTtsRef tts;

  /// `isolation`: voice isolation (noise / background speech) settings and
  /// what the agent reported at runtime.
  final VoiceIsolationConfig isolation;

  /// `resolved_at`: when the server froze this snapshot for the session.
  final DateTime? resolvedAt;

  /// `generated_at`: when the server produced this response.
  final DateTime? generatedAt;

  @override
  bool operator ==(Object other) =>
      other is VoiceEffectiveConfig &&
      other.voiceSessionId == voiceSessionId &&
      other.source == source &&
      other.configuration == configuration &&
      other.stt == stt &&
      other.llm == llm &&
      other.tts == tts &&
      other.isolation == isolation &&
      other.resolvedAt == resolvedAt &&
      other.generatedAt == generatedAt;

  @override
  int get hashCode => Object.hash(
    voiceSessionId,
    source,
    configuration,
    stt,
    llm,
    tts,
    isolation,
    resolvedAt,
    generatedAt,
  );

  @override
  String toString() =>
      'VoiceEffectiveConfig($voiceSessionId, source: $source, '
      '$configuration, stt: $stt, llm: $llm, tts: $tts, $isolation, '
      'resolvedAt: $resolvedAt, generatedAt: $generatedAt)';
}

/// `configuration` of [VoiceEffectiveConfig]: the server profile.
@immutable
final class VoiceConfigurationRef {
  const VoiceConfigurationRef({
    this.profileCode,
    this.profileName,
    this.version,
    this.activatedAt,
  });

  static VoiceConfigurationRef _parse(Object? json) => json is Map
      ? VoiceConfigurationRef(
          profileCode: _string(json['profile_code']),
          // Production sends `profile_name`; the handoff note said `name`.
          profileName: _string(json['profile_name']) ?? _string(json['name']),
          version: _int(json['version']),
          activatedAt: _time(json['activated_at']),
        )
      : const VoiceConfigurationRef();

  final String? profileCode;
  final String? profileName;

  /// Version of the profile that was active when the session started.
  final int? version;

  /// When that version was activated.
  final DateTime? activatedAt;

  @override
  bool operator ==(Object other) =>
      other is VoiceConfigurationRef &&
      other.profileCode == profileCode &&
      other.profileName == profileName &&
      other.version == version &&
      other.activatedAt == activatedAt;

  @override
  int get hashCode =>
      Object.hash(profileCode, profileName, version, activatedAt);

  @override
  String toString() =>
      'configuration($profileCode, $profileName, v$version, $activatedAt)';
}

/// `stt` / `llm` of [VoiceEffectiveConfig].
@immutable
final class VoiceModelRef {
  const VoiceModelRef({this.provider, this.model});

  static VoiceModelRef _parse(Object? json) => json is Map
      ? VoiceModelRef(
          provider: _string(json['provider']),
          model: _string(json['model']),
        )
      : const VoiceModelRef();

  final String? provider;
  final String? model;

  @override
  bool operator ==(Object other) =>
      other is VoiceModelRef &&
      other.provider == provider &&
      other.model == model;

  @override
  int get hashCode => Object.hash(provider, model);

  @override
  String toString() => '$provider/$model';
}

/// `tts` of [VoiceEffectiveConfig].
@immutable
final class VoiceTtsRef {
  const VoiceTtsRef({this.provider, this.model, this.voice});

  static VoiceTtsRef _parse(Object? json) => json is Map
      ? VoiceTtsRef(
          provider: _string(json['provider']),
          model: _string(json['model']),
          voice: _string(json['voice']),
        )
      : const VoiceTtsRef();

  final String? provider;
  final String? model;

  /// The speaker / voice name the server resolved.
  final String? voice;

  @override
  bool operator ==(Object other) =>
      other is VoiceTtsRef &&
      other.provider == provider &&
      other.model == model &&
      other.voice == voice;

  @override
  int get hashCode => Object.hash(provider, model, voice);

  @override
  String toString() => '$provider/$model ($voice)';
}

/// `isolation` of [VoiceEffectiveConfig].
@immutable
final class VoiceIsolationConfig {
  const VoiceIsolationConfig({
    this.mode,
    this.enabled,
    this.runtime = const VoiceIsolationRuntime(),
  });

  static VoiceIsolationConfig _parse(Object? json) => json is Map
      ? VoiceIsolationConfig(
          mode: _string(json['mode']),
          enabled: json['enabled'] is bool ? json['enabled']! as bool : null,
          runtime: VoiceIsolationRuntime._parse(json['runtime']),
        )
      : const VoiceIsolationConfig();

  /// Configured isolation mode (server vocabulary, shown verbatim).
  final String? mode;

  /// Whether isolation is configured on. Null when not reported.
  final bool? enabled;

  /// What the agent reported once the call ran (may arrive a few seconds
  /// after the call starts).
  final VoiceIsolationRuntime runtime;

  @override
  bool operator ==(Object other) =>
      other is VoiceIsolationConfig &&
      other.mode == mode &&
      other.enabled == enabled &&
      other.runtime == runtime;

  @override
  int get hashCode => Object.hash(mode, enabled, runtime);

  @override
  String toString() => 'isolation($mode, enabled: $enabled, $runtime)';
}

/// Runtime isolation state reported by the agent.
enum VoiceIsolationRuntimeState {
  active('active'),
  bypassed('bypassed'),
  failed('failed'),

  /// Not reported yet, absent, or a value this SDK does not know.
  unknown('unknown');

  const VoiceIsolationRuntimeState(this.wire);
  final String wire;

  static VoiceIsolationRuntimeState fromWire(Object? value) {
    for (final s in values) {
      if (s.wire == value) return s;
    }
    return unknown;
  }
}

/// `isolation.runtime` of [VoiceEffectiveConfig].
@immutable
final class VoiceIsolationRuntime {
  const VoiceIsolationRuntime({
    this.state = VoiceIsolationRuntimeState.unknown,
    this.detail,
    this.at,
  });

  static VoiceIsolationRuntime _parse(Object? json) => json is Map
      ? VoiceIsolationRuntime(
          state: VoiceIsolationRuntimeState.fromWire(json['state']),
          detail: _string(json['detail']),
          at: _time(json['at']),
        )
      : const VoiceIsolationRuntime();

  final VoiceIsolationRuntimeState state;

  /// Free-text detail from the agent (e.g. why isolation was bypassed).
  final String? detail;

  /// When the agent reported [state].
  final DateTime? at;

  @override
  bool operator ==(Object other) =>
      other is VoiceIsolationRuntime &&
      other.state == state &&
      other.detail == detail &&
      other.at == at;

  @override
  int get hashCode => Object.hash(state, detail, at);

  @override
  String toString() => 'runtime(${state.wire}, $detail, $at)';
}

String? _string(Object? v) => v is String && v.isNotEmpty ? v : null;

int? _int(Object? v) => switch (v) {
  final int i => i,
  final double d when d.isFinite && d == d.truncateToDouble() => d.toInt(),
  _ => null,
};

/// Server times, always in UTC (shown as UTC, never converted to local).
DateTime? _time(Object? v) =>
    v is String ? DateTime.tryParse(v)?.toUtc() : null;
