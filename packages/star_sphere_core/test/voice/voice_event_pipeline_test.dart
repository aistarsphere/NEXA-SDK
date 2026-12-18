import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pinenacl/ed25519.dart' as nacl;
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:test/test.dart';

const handoff = '../../docs/contracts/voice-v1/handoff-1.0.0-4cd5247';

/// Signs events with the backend's PUBLISHED TEST seed (protects nothing),
/// exactly as event-verification.md describes.
final class TestSigner {
  TestSigner(this.voiceSessionId) {
    final vectors =
        jsonDecode(
              File(
                '$handoff/fixtures/verification/test_vectors.json',
              ).readAsStringSync(),
            )
            as Map<String, Object?>;
    final seed = VoiceGrant.decodeBase64Url(
      vectors['test_seed_base64url']! as String,
    );
    _key = nacl.SigningKey.fromSeed(seed);
    publicKeyB64 = vectors['public_key_base64url']! as String;
  }

  final String voiceSessionId;
  late final nacl.SigningKey _key;
  late final String publicKeyB64;

  Uint8List get publicKey => Uint8List.fromList(_key.verifyKey.asTypedList);

  String envelope(
    int seq,
    String type, [
    Map<String, Object?> extra = const {},
  ]) {
    final e = jsonEncode({
      'v': voiceContractV1,
      'type': type,
      'seq': seq,
      'event_id': 'vev_$seq',
      'voice_session_id': voiceSessionId,
      'occurred_at': '2026-10-24T12:00:00.000Z',
      ...extra,
    });
    final message = Uint8List.fromList([
      ...utf8.encode('$voiceContractV1\u0000'),
      ...utf8.encode(e),
    ]);
    final sig = _key.sign(message).signature.asTypedList;
    final hex = sig.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return jsonEncode({'e': e, 'sig': hex, 'alg': 'ed25519'});
  }
}

void main() {
  late TestSigner signer;
  late List<RealtimeVoiceEvent> out;
  late int resumeRequests;
  late VoiceEventPipeline pipeline;

  setUp(() {
    signer = TestSigner('vs_PIPE');
    out = [];
    resumeRequests = 0;
    pipeline = VoiceEventPipeline(
      grant: VoiceGrant(
        voiceSessionId: 'vs_PIPE',
        liveKitUrl: Uri.parse('wss://lk'),
        roomName: 'nexa-vs_PIPE',
        participantIdentity: 'nexa-user-vs_PIPE',
        participantToken: 't',
        tokenExpiresAt: DateTime.now().add(const Duration(seconds: 60)),
        eventAlgorithm: VoiceEventAlgorithm.ed25519,
        eventKey: signer.publicKey,
        maxSeconds: 60,
      ),
      emit: out.add,
      requestResume: () => resumeRequests++,
    )..beginConnection();
  });

  test('the published test seed derives the published public key', () {
    expect(
      base64Url.encode(signer.publicKey).replaceAll('=', ''),
      signer.publicKeyB64,
    );
  });

  test(
    'agent_ready completes the handshake once, then events map in order',
    () {
      pipeline
        ..onPacket(signer.envelope(1, 'agent_ready', {'state': 'listening'}))
        ..onPacket(signer.envelope(2, 'session_state', {'state': 'listening'}))
        ..onPacket(
          signer.envelope(3, 'user_speech_started', {'turn_id': 'turn_1'}),
        );
      expect(out.map((e) => e.runtimeType), [
        RealtimeConnected,
        RealtimeAgentReady,
        RealtimeSessionSnapshot,
        RealtimeUserSpeechStarted,
      ]);
      expect(pipeline.isConnected, isTrue);
      expect(pipeline.lastApplied, 3);
    },
  );

  group('tool and UI events (labeeb.sdk/1 on the same sealed topic)', () {
    // Regression: the validator only knew speech/session events, so a real
    // agent's ui_presented / tool_call_* events were rejected as unknownType
    // and the voice call never showed a form.
    const toolTypes = [
      'tool_call_requested',
      'tool_call_updated',
      'tool_call_progress',
      'tool_call_completed',
      'tool_call_failed',
      'asset_created',
      'ui_presented',
    ];

    for (final type in toolTypes) {
      test('$type reaches the app as a RealtimeToolEvent', () {
        pipeline
          ..onPacket(signer.envelope(1, 'agent_ready'))
          ..onPacket(
            signer.envelope(2, type, {
              'tool_call_id': 'tc_1',
              'tool': 'app.theme.list_palettes',
              'status': 'running',
            }),
          );
        final tool = out.whereType<RealtimeToolEvent>().single;
        expect(tool.type, type);
        expect(tool.fields['tool_call_id'], 'tc_1');
        expect(pipeline.lastApplied, 2);
      });
    }

    test(
      'a ui_presented document arrives whole, with its nested components',
      () {
        pipeline
          ..onPacket(signer.envelope(1, 'agent_ready'))
          ..onPacket(
            signer.envelope(2, 'ui_presented', {
              'tool_call_id': 'tc_7',
              'ui': {
                'schema': 'nexa.ui/1',
                'id': 'ui_theme',
                'category': 'themes_appearance',
                'root': {
                  'id': 'pal',
                  'type': 'palette',
                  'options': [
                    {'id': 'pal_green', 'label': 'Green', 'ordinal': 1},
                  ],
                },
              },
            }),
          );
        final ui =
            out.whereType<RealtimeToolEvent>().single.fields['ui']!
                as Map<String, Object?>;
        expect(ui['id'], 'ui_theme');
        expect((ui['root']! as Map)['options'], hasLength(1));
      },
    );

    test('a tool event may carry a turn_id but does not need one', () {
      pipeline
        ..onPacket(signer.envelope(1, 'agent_ready'))
        ..onPacket(
          signer.envelope(2, 'tool_call_requested', {'tool_call_id': 'a'}),
        )
        ..onPacket(
          signer.envelope(3, 'tool_call_completed', {
            'tool_call_id': 'a',
            'turn_id': 'turn_9',
          }),
        );
      expect(out.whereType<RealtimeToolEvent>(), hasLength(2));
    });

    test('tool events keep their place in the gapless sequence', () {
      pipeline
        ..onPacket(signer.envelope(1, 'agent_ready'))
        ..onPacket(signer.envelope(3, 'ui_presented', {'tool_call_id': 'a'}));
      expect(
        resumeRequests,
        1,
        reason: 'a gap before a tool event is repaired',
      );
      pipeline.onPacket(
        signer.envelope(2, 'session_state', {'state': 'listening'}),
      );
      expect(out.whereType<RealtimeToolEvent>(), hasLength(1));
      expect(pipeline.lastApplied, 3);
    });

    test('a forged tool event is still rejected', () {
      pipeline.onPacket(signer.envelope(1, 'agent_ready'));
      final forged =
          jsonDecode(signer.envelope(2, 'ui_presented', {'tool_call_id': 'a'}))
              as Map<String, Object?>;
      forged['sig'] = '00' * 64;
      pipeline.onPacket(jsonEncode(forged));
      expect(out.whereType<RealtimeToolEvent>(), isEmpty);
    });

    test('an unknown type is still rejected', () {
      pipeline
        ..onPacket(signer.envelope(1, 'agent_ready'))
        ..onPacket(signer.envelope(2, 'agent_mood'));
      expect(out.whereType<RealtimeToolEvent>(), isEmpty);
    });
  });

  test(
    'duplicates are dropped silently; a gap requests resume and holds events',
    () {
      pipeline
        ..onPacket(signer.envelope(1, 'agent_ready'))
        ..onPacket(signer.envelope(1, 'agent_ready'))
        ..onPacket(
          signer.envelope(3, 'user_speech_ended', {'turn_id': 'turn_1'}),
        );
      expect(resumeRequests, 1);
      expect(pipeline.lastApplied, 1);
      expect(
        out.whereType<RealtimeUserSpeechEnded>(),
        isEmpty,
        reason: 'nothing past a gap',
      );
      pipeline.onPacket(
        signer.envelope(2, 'user_speech_started', {'turn_id': 'turn_1'}),
      );
      expect(pipeline.lastApplied, 3);
      expect(out.skip(2).map((e) => e.runtimeType), [
        RealtimeUserSpeechStarted,
        RealtimeUserSpeechEnded,
      ]);
    },
  );

  test(
    'resume answer: verifies entries, completes handshake, reports has_more',
    () {
      final more = pipeline.onResumeResponse(
        jsonEncode({
          'state': 'thinking',
          'last_seq': 2,
          'covers': true,
          'has_more': true,
          'events': [
            signer.envelope(1, 'agent_ready'),
            signer.envelope(2, 'assistant_thinking', {'turn_id': 'turn_1'}),
          ],
        }),
      );
      expect(more, isTrue);
      expect(pipeline.lastApplied, 2);
      expect(out.whereType<RealtimeConnected>().length, 1);
      expect(out.whereType<RealtimeAssistantThinking>().length, 1);
      expect(
        (out.whereType<RealtimeSessionSnapshot>().single).state,
        'thinking',
      );
    },
  );

  test('session_state and the resume answer carry capabilities', () {
    const caps = {
      'client_signals': {
        'listening_control': 'nexa.voice.listening',
        'client_info': 'nexa.voice.client_info',
      },
    };
    pipeline
      ..onPacket(signer.envelope(1, 'agent_ready'))
      ..onPacket(
        signer.envelope(2, 'session_state', {
          'state': 'listening',
          'capabilities': caps,
        }),
      );
    pipeline.onResumeResponse(
      jsonEncode({
        'state': 'listening',
        'last_seq': 2,
        'covers': true,
        'has_more': false,
        'capabilities': caps,
        'events': <String>[],
      }),
    );
    final snapshots = out.whereType<RealtimeSessionSnapshot>().toList();
    expect(snapshots, hasLength(2));
    for (final s in snapshots) {
      expect(s.capabilities, caps);
    }
  });

  test('covers:false jumps the cursor to last_seq and relies on state', () {
    pipeline.onPacket(signer.envelope(1, 'agent_ready'));
    pipeline.onPacket(
      signer.envelope(400, 'network_quality', {
        'weak': true,
        'quality': 'poor',
      }),
    );
    expect(pipeline.lastApplied, 1);
    pipeline.onResumeResponse(
      jsonEncode({
        'state': 'listening',
        'last_seq': 399,
        'covers': false,
        'has_more': false,
        'events': <String>[],
      }),
    );
    expect(
      pipeline.lastApplied,
      400,
      reason: 'held 400 released after the jump',
    );
    expect(out.whereType<RealtimeNetworkQuality>().single.weak, isTrue);
  });

  test(
    'forged / wrong-session / unknown-type packets are rejected and never applied',
    () {
      final other = TestSigner('vs_OTHER');
      pipeline
        ..onPacket('}{')
        ..onPacket(other.envelope(1, 'agent_ready'))
        ..onPacket(signer.envelope(1, 'agent_mood'));
      final forged = jsonDecode(signer.envelope(1, 'agent_ready')) as Map;
      forged['e'] = (forged['e'] as String).replaceAll(
        'agent_ready',
        'session_ended',
      );
      pipeline.onPacket(jsonEncode(forged));
      expect(out.whereType<RealtimeEventRejected>().length, 4);
      expect(out.whereType<RealtimeConnected>(), isEmpty);
      expect(pipeline.lastApplied, 0);
    },
  );

  test(
    'assistant_text chunks fold per turn in index order; turn end resets',
    () {
      pipeline
        ..onPacket(signer.envelope(1, 'agent_ready'))
        ..onPacket(
          signer.envelope(2, 'assistant_text', {
            'turn_id': 'turn_1',
            'text': 'world',
            'index': 1,
            'final': false,
          }),
        )
        ..onPacket(
          signer.envelope(3, 'assistant_text', {
            'turn_id': 'turn_1',
            'text': 'Hello ',
            'index': 0,
            'final': true,
          }),
        )
        ..onPacket(
          signer.envelope(4, 'assistant_turn_ended', {
            'turn_id': 'turn_1',
            'reason': 'completed',
          }),
        )
        ..onPacket(
          signer.envelope(5, 'assistant_text', {
            'turn_id': 'turn_2',
            'text': 'Next',
            'index': 0,
            'final': true,
          }),
        );
      final captions = out.whereType<RealtimeAssistantTranscript>().toList();
      expect(captions.map((c) => c.text), ['world', 'Hello world', 'Next']);
      expect(captions[1].isFinal, isTrue);
    },
  );

  test('a rejoin re-handshakes but keeps the seq cursor', () {
    pipeline.onPacket(signer.envelope(1, 'agent_ready'));
    pipeline.beginConnection();
    expect(pipeline.isConnected, isFalse);
    pipeline.onPacket(signer.envelope(1, 'agent_ready')); // old seq: dropped
    expect(out.whereType<RealtimeConnected>().length, 1);
    pipeline.onPacket(
      signer.envelope(2, 'session_state', {'state': 'listening'}),
    );
    expect(out.whereType<RealtimeConnected>().length, 2);
  });

  group('late events of a reply that is over (response ids)', () {
    test('after interrupted, a delayed audio_started / text of the cancelled '
        'reply is dropped; the new reply is applied', () {
      pipeline
        ..onPacket(signer.envelope(1, 'agent_ready'))
        ..onPacket(signer.envelope(2, 'assistant_thinking', {'turn_id': 't1'}))
        ..onPacket(
          signer.envelope(3, 'interrupted', {
            'turn_id': 't1',
            'cancel_id': 'c1',
            'by_turn_id': 't2',
            'audio_started': false,
          }),
        )
        // Late output of the cancelled reply t1 (contract §4 forbids it).
        ..onPacket(
          signer.envelope(4, 'assistant_audio_started', {'turn_id': 't1'}),
        )
        ..onPacket(
          signer.envelope(5, 'assistant_text', {
            'turn_id': 't1',
            'text': 'stale',
            'index': 0,
            'final': true,
          }),
        )
        ..onPacket(
          signer.envelope(6, 'assistant_turn_ended', {
            'turn_id': 't1',
            'reason': 'interrupted',
            'cancel_id': 'c1',
          }),
        )
        ..onPacket(signer.envelope(7, 'assistant_thinking', {'turn_id': 't2'}))
        ..onPacket(
          signer.envelope(8, 'assistant_audio_started', {'turn_id': 't2'}),
        );
      expect(out.map((e) => e.runtimeType), [
        RealtimeConnected,
        RealtimeAgentReady,
        RealtimeAssistantThinking,
        RealtimeInterrupted,
        RealtimeAssistantThinking,
        RealtimeAssistantSpeakingStarted,
      ]);
      expect(out.whereType<RealtimeAssistantTranscript>(), isEmpty);
      expect(pipeline.lastApplied, 8, reason: 'still applied in sequence');
    });

    test('after a failed reply, its late audio does not start playback', () {
      pipeline
        ..onPacket(signer.envelope(1, 'agent_ready'))
        ..onPacket(signer.envelope(2, 'assistant_thinking', {'turn_id': 't1'}))
        ..onPacket(
          signer.envelope(3, 'error', {
            'code': 'llm_error',
            'component': 'llm',
            'retryable': false,
          }),
        )
        ..onPacket(
          signer.envelope(4, 'assistant_turn_ended', {
            'turn_id': 't1',
            'reason': 'failed',
          }),
        )
        ..onPacket(
          signer.envelope(5, 'assistant_audio_started', {'turn_id': 't1'}),
        );
      expect(out.whereType<RealtimeAssistantSpeakingStarted>(), isEmpty);
      final error = out.whereType<RealtimeAgentError>().single;
      expect(error.code, 'llm_error');
      expect(error.retryable, isFalse);
    });
  });

  // Flutter response-id handoff (docs/handoff/flutter-response-ids.md) §5
  // and §7: a replacement reply of an interrupted turn.
  group('reply identity (capabilities.response_ids)', () {
    const turn = 'turn_7';
    const r1 = 'speech_r1';
    const r2 = 'speech_r2';

    /// §5 seq 21–34. [ids]: whether reply-side events carry `response_id`.
    Map<int, (String, Map<String, Object?>)> sequence({required bool ids}) {
      Map<String, Object?> reply(
        String r, [
        Map<String, Object?> f = const {},
      ]) => {'turn_id': turn, if (ids) 'response_id': r, ...f};
      return {
        21: ('user_speech_started', {'turn_id': turn}),
        22: ('user_speech_ended', {'turn_id': turn}),
        23: ('transcript', {'turn_id': turn, 'is_final': true, 'text': 'x'}),
        24: ('assistant_thinking', reply(r1)),
        25: (
          'tool_call_requested',
          reply(r1, {'tool_call_id': 'tc_1', 'status': 'running'}),
        ),
        26: (
          'interrupted',
          reply(r1, {
            'cancel_id': 'cx_1',
            'by_turn_id': null,
            'audio_started': false,
          }),
        ),
        27: (
          'assistant_turn_ended',
          reply(r1, {'reason': 'interrupted', 'cancel_id': 'cx_1'}),
        ),
        28: ('assistant_thinking', reply(r2)),
        29: (
          'tool_call_requested',
          reply(r2, {'tool_call_id': 'tc_2', 'status': 'running'}),
        ),
        30: (
          'tool_call_completed',
          reply(r2, {'tool_call_id': 'tc_2', 'status': 'succeeded'}),
        ),
        31: (
          'ui_presented',
          reply(r2, {
            'tool_call_id': 'tc_2',
            'ui': {'kind': 'card'},
          }),
        ),
        32: ('assistant_audio_started', reply(r2)),
        33: (
          'assistant_text',
          reply(r2, {'text': 'ok', 'index': 0, 'final': true}),
        ),
        34: ('assistant_turn_ended', reply(r2, {'reason': 'completed'})),
      };
    }

    void feed(
      Map<int, (String, Map<String, Object?>)> events, {
      required bool capability,
      int from = 21,
      int to = 34,
    }) {
      pipeline.onPacket(
        signer.envelope(20, 'agent_ready', {
          'capabilities': {if (capability) 'response_ids': true},
        }),
      );
      for (var seq = from; seq <= to; seq++) {
        final (type, fields) = events[seq]!;
        pipeline.onPacket(signer.envelope(seq, type, fields));
      }
    }

    setUp(() {
      // agent_ready is seq 20 here: start the cursor at 19.
      pipeline.guard.skipTo(19);
    });

    List<Type> applied() => [
      for (final e in out)
        if (e is! RealtimeConnected && e is! RealtimeAgentReady) e.runtimeType,
    ];

    test('with the capability the replacement reply R2 is applied in full', () {
      feed(sequence(ids: true), capability: true);
      expect(pipeline.responseIdsEnabled, isTrue);
      expect(applied(), [
        RealtimeUserSpeechStarted,
        RealtimeUserSpeechEnded,
        RealtimeTranscript,
        RealtimeAssistantThinking, // 24 R1
        RealtimeToolEvent, // 25 tc_1
        RealtimeInterrupted, // 26 R1 (27 is recorded, not mapped)
        RealtimeAssistantThinking, // 28 R2
        RealtimeToolEvent, // 29 tc_2
        RealtimeToolEvent, // 30
        RealtimeToolEvent, // 31 ui_presented
        RealtimeAssistantSpeakingStarted, // 32
        RealtimeAssistantTranscript, // 33
        RealtimeAssistantSpeakingEnded, // 34
      ]);
      final interrupted = out.whereType<RealtimeInterrupted>().single;
      expect(interrupted.responseId, r1);
      expect(interrupted.turnId, turn);
      expect(interrupted.pendingToolCallIds, ['tc_1'], reason: 'R1 only');
      expect(
        out.whereType<RealtimeAssistantThinking>().map((e) => e.responseId),
        [r1, r2],
      );
      expect(
        out.whereType<RealtimeAssistantSpeakingStarted>().single.responseId,
        r2,
      );
      final caption = out.whereType<RealtimeAssistantTranscript>().single;
      expect(
        (caption.text, caption.isFinal, caption.responseId),
        ('ok', true, r2),
      );
      expect(
        out.whereType<RealtimeToolEvent>().map((e) => e.fields['tool_call_id']),
        ['tc_1', 'tc_2', 'tc_2', 'tc_2'],
      );
      expect(pipeline.lastApplied, 34);
    });

    test('without the capability a v1 server publishes 21–27: all applied, '
        'exactly as before (no response ids anywhere)', () {
      feed(sequence(ids: false), capability: false, to: 27);
      expect(pipeline.responseIdsEnabled, isFalse);
      expect(applied(), [
        RealtimeUserSpeechStarted,
        RealtimeUserSpeechEnded,
        RealtimeTranscript,
        RealtimeAssistantThinking,
        RealtimeToolEvent,
        RealtimeInterrupted,
      ]);
      final interrupted = out.whereType<RealtimeInterrupted>().single;
      expect(interrupted.responseId, isNull);
      expect(interrupted.pendingToolCallIds, isEmpty);
      expect(
        out.whereType<RealtimeAssistantThinking>().first.responseId,
        isNull,
      );
    });

    test('without the capability, response ids on the wire are ignored: the '
        'v1 per-turn rules decide (characterization of 28–34)', () {
      // What a capability-less client does if a server published R2 anyway
      // (handoff §6.2): the v1 rule drops the reply-scoped events of the
      // interrupted turn (thinking, audio, text) but NOT tool/UI events,
      // and the turn end of R2 still maps to "speaking ended". This is
      // today's behaviour, unchanged; the server flag must only be enabled
      // after an SDK with the capability handling ships.
      feed(sequence(ids: true), capability: false);
      expect(applied().skip(6), [
        RealtimeToolEvent, // 29
        RealtimeToolEvent, // 30
        RealtimeToolEvent, // 31
        RealtimeAssistantSpeakingEnded, // 34
      ]);
      expect(out.whereType<RealtimeAssistantTranscript>(), isEmpty);
      expect(out.whereType<RealtimeAssistantSpeakingStarted>(), isEmpty);
    });

    test('an event carrying speech_r1 after seq 27 is dropped', () {
      final events = sequence(ids: true);
      feed(events, capability: true, to: 27);
      final before = out.length;
      pipeline
        ..onPacket(
          signer.envelope(28, 'assistant_audio_started', {
            'turn_id': turn,
            'response_id': r1,
          }),
        )
        ..onPacket(
          signer.envelope(29, 'assistant_text', {
            'turn_id': turn,
            'response_id': r1,
            'text': 'late',
            'index': 0,
            'final': true,
          }),
        )
        ..onPacket(
          signer.envelope(30, 'tool_call_completed', {
            'turn_id': turn,
            'response_id': r1,
            'tool_call_id': 'tc_1',
          }),
        )
        ..onPacket(
          signer.envelope(31, 'error', {
            'code': 'tts_error',
            'component': 'tts',
            'response_id': r1,
          }),
        );
      expect(out.length, before, reason: 'all dropped before mapping');
      expect(pipeline.lastApplied, 31, reason: 'still consumed in sequence');
    });

    test('a second assistant_audio_started for speech_r2 is dropped', () {
      feed(sequence(ids: true), capability: true, to: 32);
      pipeline.onPacket(
        signer.envelope(33, 'assistant_audio_started', {
          'turn_id': turn,
          'response_id': r2,
        }),
      );
      expect(out.whereType<RealtimeAssistantSpeakingStarted>().length, 1);
    });

    test('interrupted(speech_r2, cx_2) + turn_ended after seq 32 cancels R2 '
        'only', () {
      final events = sequence(ids: true);
      feed(events, capability: true, to: 32);
      pipeline
        // An open card of R2 (tc_3), so the cancel has something to re-read.
        ..onPacket(
          signer.envelope(33, 'tool_call_requested', {
            'turn_id': turn,
            'response_id': r2,
            'tool_call_id': 'tc_3',
            'status': 'awaiting_approval',
          }),
        )
        ..onPacket(
          signer.envelope(34, 'interrupted', {
            'turn_id': turn,
            'response_id': r2,
            'cancel_id': 'cx_2',
            'by_turn_id': 'turn_8',
            'audio_started': true,
          }),
        )
        ..onPacket(
          signer.envelope(35, 'assistant_turn_ended', {
            'turn_id': turn,
            'response_id': r2,
            'reason': 'interrupted',
            'cancel_id': 'cx_2',
          }),
        )
        ..onPacket(
          signer.envelope(36, 'assistant_text', {
            'turn_id': turn,
            'response_id': r2,
            'text': 'late',
            'index': 1,
            'final': true,
          }),
        )
        // The next turn's reply is unaffected.
        ..onPacket(
          signer.envelope(37, 'assistant_thinking', {
            'turn_id': 'turn_8',
            'response_id': 'speech_r3',
          }),
        );
      final cancels = out.whereType<RealtimeInterrupted>().toList();
      expect(cancels.map((e) => e.responseId), [r1, r2]);
      expect(cancels.last.pendingToolCallIds, ['tc_3'], reason: 'R2 only');
      expect(out.whereType<RealtimeAssistantSpeakingEnded>(), isEmpty);
      expect(out.whereType<RealtimeAssistantTranscript>(), isEmpty);
      expect(out.last, isA<RealtimeAssistantThinking>());
      expect((out.last as RealtimeAssistantThinking).responseId, 'speech_r3');
    });

    test('a reply-side event without response_id after interrupted keeps the '
        'v1 rule (ignored)', () {
      feed(sequence(ids: true), capability: true, to: 27);
      final before = out.length;
      pipeline.onPacket(
        signer.envelope(28, 'assistant_audio_started', {'turn_id': turn}),
      );
      expect(out.length, before);
    });

    test('agent_ready missed: the first session_state with capabilities '
        'decides, once', () {
      pipeline.guard.skipTo(29);
      pipeline
        ..onPacket(
          signer.envelope(30, 'session_state', {
            'state': 'listening',
            'capabilities': {'response_ids': true},
          }),
        )
        ..onPacket(
          signer.envelope(31, 'session_state', {
            'state': 'listening',
            'capabilities': {'response_ids': false}, // cannot change
          }),
        );
      expect(pipeline.responseIdsEnabled, isTrue);
    });

    test('a call stays open in its reply through progress events (no status '
        'field) until the reply is cancelled', () {
      feed(sequence(ids: true), capability: true, to: 24);
      pipeline
        ..onPacket(
          signer.envelope(25, 'tool_call_requested', {
            'turn_id': turn,
            'response_id': r1,
            'tool_call_id': 'tc_1',
            'status': 'running',
          }),
        )
        ..onPacket(
          signer.envelope(26, 'tool_call_progress', {
            'turn_id': turn,
            'response_id': r1,
            'tool_call_id': 'tc_1',
            'state': 'waiting',
          }),
        )
        ..onPacket(
          signer.envelope(27, 'interrupted', {
            'turn_id': turn,
            'response_id': r1,
            'cancel_id': 'cx_1',
          }),
        );
      expect(out.whereType<RealtimeInterrupted>().single.pendingToolCallIds, [
        'tc_1',
      ]);
    });

    test('a resume answer without response_ids does not fix the capability '
        'off; agent_ready still decides', () {
      pipeline.onResumeResponse(
        jsonEncode({
          'state': 'listening',
          'last_seq': 19,
          'covers': true,
          'capabilities': {'client_signals': <String, Object?>{}},
          'events': <Object?>[],
        }),
      );
      expect(pipeline.responseIdsEnabled, isFalse);
      pipeline.onPacket(
        signer.envelope(20, 'agent_ready', {
          'capabilities': {'response_ids': true},
        }),
      );
      expect(pipeline.responseIdsEnabled, isTrue);
    });

    test('the resume answer\'s capabilities apply to its replayed events', () {
      pipeline.guard.skipTo(29);
      pipeline.onResumeResponse(
        jsonEncode({
          'state': 'thinking',
          'last_seq': 32,
          'covers': true,
          'capabilities': {'response_ids': true},
          'events': [
            signer.envelope(30, 'interrupted', {
              'turn_id': turn,
              'response_id': r1,
              'cancel_id': 'cx_1',
            }),
            signer.envelope(31, 'assistant_thinking', {
              'turn_id': turn,
              'response_id': r2,
            }),
            signer.envelope(32, 'assistant_thinking', {
              'turn_id': turn,
              'response_id': r1,
            }),
          ],
        }),
      );
      expect(
        out.whereType<RealtimeAssistantThinking>().map((e) => e.responseId),
        [r2],
      );
    });
  });
}
