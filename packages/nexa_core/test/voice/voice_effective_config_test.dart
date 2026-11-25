import 'dart:convert';

import 'package:nexa_core/nexa_core.dart';
import 'package:test/test.dart';

void main() {
  test('parses the backend example (2026-11-25 handoff)', () {
    final c = VoiceEffectiveConfig.fromJson({
      'voice_session_id': 'vs_1',
      'source': 'global_profile',
      'configuration': {
        'profile_code': 'platform_default',
        'profile_name': 'Platform default',
        'version': 28,
        'activated_at': '2026-11-25T15:59:36Z',
      },
      'stt': {'provider': 'openrouter', 'model': 'stt-model'},
      'llm': {'provider': 'openrouter', 'model': 'anthropic/claude-haiku-5.5'},
      'tts': {
        'provider': 'openrouter',
        'model': 'tts-preview',
        'voice': 'Leda',
      },
      'isolation': {
        'mode': 'hush',
        'enabled': true,
        'runtime': {
          'state': 'active',
          'detail': null,
          'at': '2026-11-25T16:00:01Z',
        },
      },
      'resolved_at': '2026-11-25T16:00:00Z',
      'generated_at': '2026-11-25T16:00:05Z',
    })!;
    expect(c.voiceSessionId, 'vs_1');
    expect(c.source, 'global_profile');
    expect(c.configuration!.name, 'Platform default');
    expect(c.configuration!.version, 28);
    expect(
      c.configuration!.activatedAt,
      DateTime.utc(2026, 11, 25, 15, 59, 36),
    );
    expect(c.llm!.model, 'anthropic/claude-haiku-5.5');
    expect(c.tts!.voice, 'Leda');
    expect(c.isolation!.mode, 'hush');
    expect(c.isolation!.enabled, isTrue);
    expect(c.isolation!.runtimeState, 'active');
    expect(c.isolation!.runtimeDetail, isNull);
    expect(c.generatedAt!.isUtc, isTrue);
  });

  test('any field may be missing, null or of the wrong type: null, never '
      'a default', () {
    final c = VoiceEffectiveConfig.fromJson({
      'configuration': {'version': '28', 'name': ''},
      'llm': null,
      'tts': 'x',
      'isolation': {'enabled': 'yes', 'runtime': 'active'},
      'resolved_at': 'not a time',
    })!;
    expect(c.configuration!.version, isNull);
    expect(c.configuration!.name, isNull);
    expect(c.llm, isNull);
    expect(c.tts, isNull);
    expect(c.stt, isNull);
    expect(c.isolation!.enabled, isNull);
    expect(c.isolation!.runtimeState, isNull);
    expect(c.resolvedAt, isNull);
    expect(VoiceEffectiveConfig.fromJson(null), isNull);
    expect(VoiceEffectiveConfig.fromJson('x'), isNull);
  });

  test('the production response of 2026-11-25 (profile_name, microsecond '
      'timestamps)', () {
    final c = VoiceEffectiveConfig.fromJson(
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
    expect(c.configuration!.name, 'Platform default');
    expect(c.configuration!.profileCode, 'platform-default');
    expect(c.stt!.model, 'deepgram/nova-3');
    expect(
      c.isolation!.runtimeAt,
      DateTime.utc(2026, 11, 25, 20, 58, 35, 563, 222),
    );
    expect(c.resolvedAt!.isUtc, isTrue);
  });
}
