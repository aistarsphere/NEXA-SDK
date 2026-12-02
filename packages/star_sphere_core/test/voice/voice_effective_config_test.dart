// Tolerant parsing of the effective voice configuration
// (`GET /v1/sdk/voice/sessions/{id}/config` and `effective_config` of the
// create response). Contract proposed by the gateway team; these payloads are
// written from that proposal, not captured from a deployed gateway.
import 'dart:convert';

import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:test/test.dart';

const fullPayload = '''
{
  "voice_session_id": "vs_1",
  "source": "global_profile",
  "configuration": {
    "profile_code": "platform-default",
    "profile_name": "Platform default",
    "version": 7,
    "activated_at": "2026-11-20T10:00:00Z"
  },
  "stt": {"provider": "deepgram", "model": "nova-3"},
  "llm": {"provider": "openai", "model": "gpt-4.1-mini"},
  "tts": {"provider": "elevenlabs", "model": "flash_v2_5", "voice": "Sara"},
  "isolation": {
    "mode": "krisp_bvc",
    "enabled": true,
    "runtime": {"state": "active", "detail": "model loaded", "at": "2026-11-25T09:00:03Z"}
  },
  "resolved_at": "2026-11-25T09:00:00Z",
  "generated_at": "2026-11-25T09:00:05Z"
}
''';

void main() {
  test('full payload: every field', () {
    final c = VoiceEffectiveConfig.tryParse(jsonDecode(fullPayload))!;
    expect(c.voiceSessionId, 'vs_1');
    expect(c.source, 'global_profile');
    expect(c.configuration.profileCode, 'platform-default');
    expect(c.configuration.profileName, 'Platform default');
    expect(c.configuration.version, 7);
    expect(c.configuration.activatedAt, DateTime.utc(2026, 11, 20, 10));
    expect(c.stt, const VoiceModelRef(provider: 'deepgram', model: 'nova-3'));
    expect(c.llm.provider, 'openai');
    expect(c.llm.model, 'gpt-4.1-mini');
    expect(c.tts.provider, 'elevenlabs');
    expect(c.tts.model, 'flash_v2_5');
    expect(c.tts.voice, 'Sara');
    expect(c.isolation.mode, 'krisp_bvc');
    expect(c.isolation.enabled, isTrue);
    expect(c.isolation.runtime.state, VoiceIsolationRuntimeState.active);
    expect(c.isolation.runtime.detail, 'model loaded');
    expect(c.isolation.runtime.at, DateTime.utc(2026, 11, 25, 9, 0, 3));
    expect(c.resolvedAt, DateTime.utc(2026, 11, 25, 9));
    expect(c.generatedAt, DateTime.utc(2026, 11, 25, 9, 0, 5));
    // Value semantics.
    expect(VoiceEffectiveConfig.tryParse(jsonDecode(fullPayload)), c);
  });

  test('all-null payload: nothing is invented', () {
    final c = VoiceEffectiveConfig.tryParse(
      jsonDecode('''
      {
        "voice_session_id": "vs_1", "source": null,
        "configuration": {"profile_code": null, "profile_name": null,
                          "version": null, "activated_at": null},
        "stt": {"provider": null, "model": null},
        "llm": {"provider": null, "model": null},
        "tts": {"provider": null, "model": null, "voice": null},
        "isolation": {"mode": null, "enabled": null,
          "runtime": {"state": "unknown", "detail": null, "at": null}},
        "resolved_at": null, "generated_at": "2026-11-25T09:00:05Z"
      }
      '''),
    )!;
    expect(c.source, isNull);
    expect(c.configuration, const VoiceConfigurationRef());
    expect(c.stt, const VoiceModelRef());
    expect(c.llm, const VoiceModelRef());
    expect(c.tts, const VoiceTtsRef());
    expect(c.isolation.mode, isNull);
    expect(c.isolation.enabled, isNull);
    expect(c.isolation.runtime.state, VoiceIsolationRuntimeState.unknown);
    expect(c.isolation.runtime.detail, isNull);
    expect(c.resolvedAt, isNull);
    expect(c.generatedAt, isNotNull);
  });

  test('missing objects and keys read as unknown', () {
    final c = VoiceEffectiveConfig.tryParse(<String, Object?>{})!;
    expect(c, const VoiceEffectiveConfig());
    expect(c.isolation.runtime.state, VoiceIsolationRuntimeState.unknown);
  });

  test('unknown keys are ignored, unknown enum values become unknown', () {
    final json = jsonDecode(fullPayload) as Map<String, Object?>;
    json['future_block'] = {'x': 1};
    (json['stt']! as Map)['language'] = 'ar';
    (json['isolation']! as Map)['runtime'] = {
      'state': 'warming_up',
      'detail': 'new state',
      'extra': true,
    };
    final c = VoiceEffectiveConfig.tryParse(json)!;
    expect(c.stt.provider, 'deepgram');
    expect(c.isolation.runtime.state, VoiceIsolationRuntimeState.unknown);
    expect(c.isolation.runtime.detail, 'new state');
    expect(
      VoiceIsolationRuntimeState.fromWire(null),
      VoiceIsolationRuntimeState.unknown,
    );
    expect(
      VoiceIsolationRuntimeState.fromWire('bypassed'),
      VoiceIsolationRuntimeState.bypassed,
    );
    expect(
      VoiceIsolationRuntimeState.fromWire(42),
      VoiceIsolationRuntimeState.unknown,
    );
  });

  test('malformed values become null instead of throwing', () {
    final c = VoiceEffectiveConfig.tryParse({
      'voice_session_id': 12,
      'source': ['global_profile'],
      'configuration': 'platform-default',
      'stt': {'provider': 1, 'model': true},
      'llm': null,
      'tts': {'provider': '', 'model': 'm', 'voice': 3.5},
      'isolation': {
        'mode': {'a': 1},
        'enabled': 'yes',
        'runtime': {'state': 1, 'detail': <Object?>[], 'at': 'yesterday'},
      },
      'resolved_at': 1732525200,
      'generated_at': 'not a date',
    })!;
    expect(c.voiceSessionId, isNull);
    expect(c.source, isNull);
    expect(c.configuration, const VoiceConfigurationRef());
    expect(c.stt, const VoiceModelRef());
    expect(c.llm, const VoiceModelRef());
    expect(c.tts, const VoiceTtsRef(model: 'm'));
    expect(c.isolation.mode, isNull);
    expect(c.isolation.enabled, isNull);
    expect(c.isolation.runtime, const VoiceIsolationRuntime());
    expect(c.resolvedAt, isNull);
    expect(c.generatedAt, isNull);
  });

  test('version: integral numbers only', () {
    int? version(Object? v) => VoiceEffectiveConfig.tryParse({
      'configuration': {'version': v},
    })!.configuration.version;
    expect(version(3), 3);
    expect(version(3.0), 3);
    expect(version(3.5), isNull);
    expect(version('3'), isNull);
  });

  test('a payload that is not an object is no configuration', () {
    for (final bad in <Object?>[
      null,
      'x',
      1,
      true,
      <Object?>[],
      [fullPayload],
    ]) {
      expect(VoiceEffectiveConfig.tryParse(bad), isNull, reason: '$bad');
    }
  });

  // From main (ef198bc / 2e1fbca): the production field is `profile_name`;
  // the handoff note's `name` is still read; times are UTC.
  test('the production response of 2026-11-25 (profile_name, microsecond '
      'timestamps, UTC)', () {
    final c = VoiceEffectiveConfig.tryParse(
      jsonDecode(r'''
{"voice_session_id":"vs_BTSZvdJsrwOCV-kWFXLnZA","source":"global_profile",
 "configuration":{"profile_code":"platform-default","profile_name":"Platform default","version":28,"activated_at":"2026-11-25T15:59:36Z"},
 "stt":{"provider":"openrouter","model":"deepgram/nova-3"},
 "llm":{"provider":"openrouter","model":"anthropic/claude-haiku-5.5"},
 "tts":{"provider":"openrouter","model":"google/gemini-3.1-flash-tts-preview","voice":"Leda"},
 "isolation":{"mode":"hush","enabled":true,"runtime":{"state":"active","detail":null,"at":"2026-11-25T20:58:35.563222Z"}},
 "resolved_at":"2026-11-25T20:58:28.902424Z","generated_at":"2026-11-25T20:59:03.643822Z"}
'''),
    )!;
    expect(c.configuration.profileName, 'Platform default');
    expect(c.configuration.profileCode, 'platform-default');
    expect(c.configuration.version, 28);
    expect(c.stt.model, 'deepgram/nova-3');
    expect(c.tts.voice, 'Leda');
    expect(c.isolation.runtime.state, VoiceIsolationRuntimeState.active);
    expect(c.isolation.runtime.detail, isNull);
    expect(
      c.isolation.runtime.at,
      DateTime.utc(2026, 11, 25, 20, 58, 35, 563, 222),
    );
    expect(c.resolvedAt!.isUtc, isTrue);
    expect(c.generatedAt!.isUtc, isTrue);
    expect(c.configuration.activatedAt!.isUtc, isTrue);
  });

  test('configuration.name is read when profile_name is absent', () {
    final c = VoiceEffectiveConfig.tryParse({
      'configuration': {'name': 'Platform default'},
    })!;
    expect(c.configuration.profileName, 'Platform default');
    final empty = VoiceEffectiveConfig.tryParse({
      'configuration': {'name': ''},
    })!;
    expect(empty.configuration.profileName, isNull);
  });

  test('a time with an offset is normalised to UTC', () {
    final c = VoiceEffectiveConfig.tryParse({
      'resolved_at': '2026-11-25T19:00:00+03:00',
    })!;
    expect(c.resolvedAt, DateTime.utc(2026, 11, 25, 16));
    expect(c.resolvedAt!.isUtc, isTrue);
  });
}
