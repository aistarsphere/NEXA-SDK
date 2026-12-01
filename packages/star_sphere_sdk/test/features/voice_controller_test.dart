import 'dart:async';
// Voice controller behaviour for contract nexa.voice.v1 (backend handoff
// 1.0.0), with the labelled mocks (no LiveKit, no gateway). The pure
// VoiceSessionMachine decides phases; these tests verify the lifecycle rules
// of voice-contract-v1.md §3, §7, §8 and session-lifecycle.md.
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/src/session/session_manager.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

final class _Permissions implements NexaPermissionHandler {
  bool grant = true;
  bool grantBluetooth = true;
  int calls = 0;
  final asked = <NexaPermission>[];
  @override
  Future<bool> request(NexaPermission permission) async {
    asked.add(permission);
    if (permission == NexaPermission.bluetooth) return grantBluetooth;
    calls++;
    return grant;
  }
}

final class _AudioPlatform implements NexaCallAudioPlatform {
  final facts = <String, Object?>{
    'platform': 'android',
    'mode': 'in_communication',
    'route': 'speaker',
    'phoneCall': false,
    'bluetoothPresent': false,
    'bluetoothPermissionNeeded': false,
  };
  int reasserts = 0;
  @override
  Future<bool> acquireFocus() async {
    focusAcquired++;
    facts['focus'] = 'held';
    return true;
  }

  @override
  Future<void> releaseFocus() async => focusReleased++;
  int focusAcquired = 0;
  int focusReleased = 0;
  @override
  Future<Map<String, Object?>?> state() async => Map.of(facts);
  @override
  Future<String?> reassertCommunicationMode() async {
    reasserts++;
    return 'in_communication';
  }
}

VoiceSessionStatus ended(String id, String reason, {String agent = 'ended'}) =>
    VoiceSessionStatus(
      voiceSessionId: id,
      status: 'ended',
      agentState: agent,
      endReason: reason,
    );

void main() {
  late MockRealtimeVoiceTransport transport;
  late MockVoiceProvisioner provisioner;
  late _Permissions permissions;
  late StarSphereClient client;

  setUp(() {
    transport = MockRealtimeVoiceTransport();
    provisioner = MockVoiceProvisioner();
    permissions = _Permissions();
  });

  tearDown(() => client.dispose());

  Future<NexaVoiceController> voice({
    NexaVoiceOptions options = const NexaVoiceOptions(),
    String lang = 'en',
    NexaCallAudio? callAudio,
  }) async {
    client = await StarSphere.initialize(
      config: testConfig(lang: lang),
      auth: MockAuthProvider(),
      overrides: NexaOverrides(
        chatTransport: fastMock(),
        voiceTransport: transport,
        voiceProvisioner: provisioner,
        permissionHandler: permissions,
        callAudio: callAudio,
      ),
      voiceOptions: options,
    );
    return client.voice;
  }

  Future<void> phase(NexaVoiceController v, VoiceState s) => waitFor(
    () => v.state.value.phase == s,
    reason: 'phase ${s.name} (now ${v.state.value.phase.name})',
  );

  group('provisioning (POST /v1/sdk/voice/sessions)', () {
    test(
      'permission → create → join → handshake → listening, mic on',
      () async {
        final v = await voice(lang: 'ar');
        final phases = <VoiceState>[];
        final sub = v.events.listen((e) {
          if (e is NexaVoicePhaseChanged) phases.add(e.to);
        });
        await v.start();
        await phase(v, VoiceState.listening);
        await sub.cancel();
        expect(permissions.calls, 1);
        expect(provisioner.created, 1);
        expect(provisioner.languageTags.single, 'ar');
        expect(transport.grants.single.voiceSessionId, 'vs_mock_1');
        expect(
          transport.grants.single.participantIdentity,
          'nexa-user-vs_mock_1',
        );
        expect(v.state.value.agentIdentity, 'nexa-agent-vs_mock_1');
        expect(transport.isMicrophoneEnabled, isTrue);
        expect(phases, [VoiceState.connecting, VoiceState.listening]);
        expect(v.state.value.error, isNull);
      },
    );

    test('interaction renderers are negotiated for the call\'s tool '
        'session and its grant is announced (§9.1)', () async {
      final v = await voice();
      expect(
        provisioner.lastRequestedCapabilities,
        isEmpty,
        reason: 'nothing requested before a call',
      );
      v.requestedCapabilitiesProvider = () => const [
        'interactions',
        'interactions.cards/1',
      ];
      provisioner.toolsGrant = const VoiceToolsGrant(
        enabled: true,
        sessionId: 'ses_tools',
        grantedCapabilities: ['toolCalling', 'interactions'],
      );
      final sessions = <NexaVoiceToolSession>[];
      final sub = v.toolSessions.listen(sessions.add);
      await v.start();
      await phase(v, VoiceState.listening);
      await sub.cancel();
      expect(provisioner.lastRequestedCapabilities, [
        'interactions',
        'interactions.cards/1',
      ]);
      expect(sessions.single.toolsSessionId, 'ses_tools');
      expect(sessions.single.grantedCapabilities, {
        'toolCalling',
        'interactions',
      });
    });

    test('Draft 9 renderer tokens are negotiated for the call exactly like '
        'the Draft 8 ones, and the call\'s own grant is announced', () async {
      final v = await voice();
      v.requestedCapabilitiesProvider = () =>
          StarSphereInteractionsConfig.draft9.requestedTokens;
      provisioner.toolsGrant = const VoiceToolsGrant(
        enabled: true,
        sessionId: 'ses_tools',
        grantedCapabilities: [
          'toolCalling',
          'interactions',
          'interactions.cards/1',
          'interactions.detail/1',
          'interactions.receipt/1',
        ],
      );
      final sessions = <NexaVoiceToolSession>[];
      final sub = v.toolSessions.listen(sessions.add);
      await v.start();
      await phase(v, VoiceState.listening);
      await sub.cancel();
      expect(
        provisioner.lastRequestedCapabilities,
        StarSphereInteractionsConfig.draft9.requestedTokens,
      );
      expect(
        provisioner.lastRequestedCapabilities,
        containsAll([
          'interactions.values/1',
          'interactions.cards/2',
          'interactions.form/2',
          'interactions.detail/1',
          'interactions.receipt/1',
        ]),
      );
      expect(
        provisioner.lastRequestedCapabilities.length,
        lessThanOrEqualTo(16),
      );
      // What rendering decisions for the call read: the tokens granted to
      // ITS tool session, not the chat's.
      expect(sessions.single.grantedCapabilities, {
        'toolCalling',
        'interactions',
        'interactions.cards/1',
        'interactions.detail/1',
        'interactions.receipt/1',
      });
    });

    test(
      'a call without granted renderers announces no tool session',
      () async {
        final v = await voice();
        provisioner.toolsGrant = const VoiceToolsGrant(
          enabled: true,
          sessionId: 'ses_tools',
        );
        final sessions = <NexaVoiceToolSession>[];
        final sub = v.toolSessions.listen(sessions.add);
        await v.start();
        await phase(v, VoiceState.listening);
        await sub.cancel();
        expect(
          provisioner.lastRequestedCapabilities,
          isEmpty,
          reason: 'the host did not opt in to interactions',
        );
        expect(sessions, isEmpty);
      },
    );

    test(
      'voice does not require a chat session; passes it when one is active',
      () async {
        final v = await voice();
        await v.start();
        await phase(v, VoiceState.listening);
        expect(provisioner.chatSessionIds.single, isNull);
        await v.end();
        await phase(v, VoiceState.ended);
        final chat = await client.startSession();
        await v.start();
        await phase(v, VoiceState.listening);
        expect(provisioner.chatSessionIds.last, chat.sessionId);
      },
    );

    test('microphone denied: terminal, nothing created', () async {
      permissions.grant = false;
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.microphoneDenied);
      expect(v.state.value.error, isA<PermissionDeniedException>());
      expect(provisioner.created, 0);
      permissions.grant = true;
      await v.start();
      await phase(v, VoiceState.listening);
    });

    test(
      '503 voice_unavailable: disconnected, nothing to clean up, retry waits Retry-After',
      () async {
        provisioner.failCreateWith = const ServerException(
          statusCode: 503,
          serverCode: 'voice_unavailable',
          message: 'No voice capacity',
          retryable: true,
          retryAfter: Duration(milliseconds: 400),
        );
        final v = await voice();
        await v.start();
        await phase(v, VoiceState.disconnected);
        final error = v.state.value.error! as ServerException;
        expect(error.serverCode, 'voice_unavailable');
        expect(provisioner.ended, isEmpty, reason: 'no id was issued');
        expect(transport.grants, isEmpty);
        provisioner.failCreateWith = null;
        final retryAt = DateTime.now();
        await v.start();
        await phase(v, VoiceState.listening);
        expect(
          DateTime.now().difference(retryAt),
          greaterThanOrEqualTo(const Duration(milliseconds: 300)),
          reason: 'never faster than Retry-After',
        );
        expect(provisioner.created, 1);
      },
    );

    test(
      '402 quota_exceeded at creation: quotaExceeded, nothing created',
      () async {
        provisioner.failCreateWith = const QuotaExceededException(
          quotaKind: 'voice_seconds',
        );
        final v = await voice();
        await v.start();
        await phase(v, VoiceState.quotaExceeded);
        expect(
          (v.state.value.error! as QuotaExceededException).quotaKind,
          'voice_seconds',
        );
        expect(provisioner.ended, isEmpty);
      },
    );

    test('403 capability_not_granted from the server is surfaced', () async {
      provisioner.failCreateWith = const CapabilityNotGrantedException(
        'liveVoice',
      );
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.disconnected);
      expect(v.state.value.error, isA<CapabilityNotGrantedException>());
    });

    test('room join failure after create: DELETE is still sent', () async {
      transport = MockRealtimeVoiceTransport(
        failConnectWith: const NetworkException(
          NexaErrorCode.networkUnreachable,
          'no route',
        ),
      );
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.disconnected);
      expect(provisioner.ended, ['vs_mock_1']);
    });

    test('startMuted joins with the mic off', () async {
      final v = await voice(options: const NexaVoiceOptions(startMuted: true));
      await v.start();
      await phase(v, VoiceState.muted);
      expect(transport.isMicrophoneEnabled, isFalse);
    });
  });

  group('barge-in', () {
    test(
      'the interruption is flagged only after the agent confirms it',
      () async {
        final v = await voice();
        await v.start();
        await phase(v, VoiceState.listening);
        transport
          ..emit(const RealtimeAssistantThinking())
          ..emit(const RealtimeAssistantSpeakingStarted());
        await phase(v, VoiceState.aiSpeaking);

        transport.emit(const RealtimeUserSpeechStarted());
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(
          v.state.value.phase,
          VoiceState.aiSpeaking,
          reason: 'still speaking until the server confirms',
        );
        expect(v.state.value.interruptConfirmed, isFalse);

        transport.emit(const RealtimeInterrupted());
        await phase(v, VoiceState.userSpeaking);
        expect(v.state.value.interruptConfirmed, isTrue);

        // The turn goes on: the flag does not outlive the user's speech.
        transport.emit(const RealtimeUserSpeechEnded());
        await phase(v, VoiceState.transcribing);
        expect(v.state.value.interruptConfirmed, isFalse);
      },
    );

    test(
      'speech while the assistant is quiet is not an interruption',
      () async {
        final v = await voice();
        await v.start();
        await phase(v, VoiceState.listening);
        transport.emit(const RealtimeUserSpeechStarted());
        await phase(v, VoiceState.userSpeaking);
        expect(v.state.value.interruptConfirmed, isFalse);
      },
    );
  });

  group('conversation', () {
    test('a call started before the chat joins a conversation first '
        '(tools need one)', () async {
      final v = await voice();
      var created = 0;
      client.injector<SessionManager>()
        ..conversationId = null
        ..conversationProvider = () async {
          created++;
          return 'conv_cold';
        };
      await v.start();
      await phase(v, VoiceState.listening);
      expect(provisioner.conversationIds.last, 'conv_cold');
      expect(created, 1);
    });

    test('a scripted turn drives states and transcript', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      final phases = <VoiceState>[];
      final sub = v.events.listen((e) {
        if (e is NexaVoicePhaseChanged) phases.add(e.to);
      });
      await transport.scriptedTurn(
        userText: 'شكد الساعة',
        assistantText: 'Sure.',
      );
      await phase(v, VoiceState.listening);
      await sub.cancel();
      expect(phases, [
        VoiceState.userSpeaking,
        VoiceState.transcribing,
        VoiceState.thinking,
        VoiceState.aiSpeaking,
        VoiceState.listening,
      ]);
      final t = v.state.value.transcript;
      expect(t.map((e) => e.text), ['شكد الساعة', 'Sure.']);
      expect(t.first.isFinal, isTrue);
    });

    test('voice_identity from the grant is exposed on the state', () async {
      provisioner.voiceIdentity = const VoiceIdentity(
        applied: true,
        voiceId: 'vp_1',
      );
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      expect(v.state.value.voiceIdentity!.voiceId, 'vp_1');
    });

    test(
      'a new voice: the call ends (DELETE) and restarts in the same conversation',
      () async {
        final v = await voice();
        client.injector<SessionManager>().conversationId = 'conv_1';
        await v.start();
        await phase(v, VoiceState.listening);
        provisioner.voiceIdentity = const VoiceIdentity(
          applied: true,
          voiceId: 'vp_new',
        );
        final restart = v.restartForNewVoice();
        await waitFor(() => v.state.value.switchingVoice);
        await restart;
        await phase(v, VoiceState.listening);
        expect(provisioner.ended, ['vs_mock_1']);
        expect(provisioner.created, 2);
        expect(provisioner.conversationIds, ['conv_1', 'conv_1']);
        expect(v.state.value.switchingVoice, isFalse);
        expect(v.state.value.voiceIdentity!.voiceId, 'vp_new');
      },
    );

    test('voice.profile.activate during a call triggers the restart', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      client.toolCalls.ingest(
        ConversationEvent.tryParse({
          'type': 'tool_call_completed',
          'event_id': 'evt_1',
          'session_id': 'ses_1',
          'sequence': 1,
          'occurred_at': '2026-10-29T10:00:00.000Z',
          'tool_call_id': 'tc_act',
          'tool': 'voice.profile.activate',
          'side': 'server',
          'arguments': {'voice_id': 'vp_1'},
          'status': 'succeeded',
          'result': <String, Object?>{},
        })!,
      );
      await waitFor(() => provisioner.created == 2);
      await phase(v, VoiceState.listening);
      expect(provisioner.ended, ['vs_mock_1']);
    });

    test('restart is off when the host disables it', () async {
      final v = await voice(
        options: const NexaVoiceOptions(restartOnVoiceActivation: false),
      );
      await v.start();
      await phase(v, VoiceState.listening);
      client.toolCalls.ingest(
        ConversationEvent.tryParse({
          'type': 'tool_call_completed',
          'event_id': 'evt_1',
          'session_id': 'ses_1',
          'sequence': 1,
          'occurred_at': '2026-10-29T10:00:00.000Z',
          'tool_call_id': 'tc_act',
          'tool': 'voice.profile.activate',
          'side': 'server',
          'arguments': {'voice_id': 'vp_1'},
          'status': 'succeeded',
          'result': <String, Object?>{},
        })!,
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(provisioner.created, 1);
      expect(provisioner.ended, isEmpty);
    });

    test(
      'final turns are reported with ids production accepts; failures stay quiet',
      () async {
        final v = await voice();
        client.injector<SessionManager>().conversationId = 'conv_1';
        final ids = <String>[];
        // A typed reporter (`Future<bool>`, like `reportVoiceTurns`) that
        // fails: the controller must swallow it, not throw unhandled.
        v.turnReporter = (cid, vsid, role, text, turnId) {
          ids.add(turnId);
          return Future<bool>.error(
            const ServerException(statusCode: 422, message: 'invalid'),
          );
        };
        await v.start();
        await phase(v, VoiceState.listening);
        await transport.scriptedTurn(userText: 'hello', assistantText: 'Hi.');
        await phase(v, VoiceState.listening);
        expect(ids, ['vs_mock_1_1', 'vs_mock_1_2']);
        for (final id in ids) {
          expect(id, matches(RegExp(r'^[A-Za-z0-9._-]{1,64}$')));
        }
      },
    );

    test(
      'barge-in: local only, nothing sent to the server; agent confirms',
      () async {
        final v = await voice();
        await v.start();
        await phase(v, VoiceState.listening);
        transport.emit(const RealtimeAssistantSpeakingStarted());
        await phase(v, VoiceState.aiSpeaking);
        transport.emit(const RealtimeUserSpeechStarted());
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(v.state.value.phase, VoiceState.aiSpeaking);
        transport.emit(const RealtimeInterrupted());
        await phase(v, VoiceState.userSpeaking);
        // the interrupted turn's turn_ended is filtered by the pipeline; even
        // if one arrived, userSpeaking ignores it.
        transport.emit(const RealtimeAssistantSpeakingEnded());
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(v.state.value.phase, VoiceState.userSpeaking);
      },
    );

    test(
      'session_state snapshots reconcile without impossible states',
      () async {
        final v = await voice();
        await v.start();
        await phase(v, VoiceState.listening);
        transport.emit(const RealtimeSessionSnapshot(state: 'ai_speaking'));
        await phase(v, VoiceState.aiSpeaking);
        transport.emit(const RealtimeSessionSnapshot(state: 'listening'));
        await phase(v, VoiceState.listening);
        transport.emit(const RealtimeSessionSnapshot(state: 'barge_in'));
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(v.state.value.phase, VoiceState.listening, reason: 'ignored');
      },
    );

    test('model busy / available, rejected events counted but inert', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      transport.emit(const RealtimeModelBusy());
      await phase(v, VoiceState.modelBusy);
      transport.emit(const RealtimeModelAvailable());
      await phase(v, VoiceState.listening);
      transport.emit(const RealtimeEventRejected('badSignature'));
      await waitFor(() => v.state.value.rejectedEvents == 1);
      expect(v.state.value.phase, VoiceState.listening);
    });

    test('only a fatal agent error fails the call (with DELETE)', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      transport.emit(
        const RealtimeAgentError(code: 'stt_failed', retryable: true),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(
        v.state.value.phase,
        VoiceState.listening,
        reason: 'retryable: the call continues',
      );
      transport.emit(
        const RealtimeAgentError(
          code: 'pipeline_dead',
          retryable: false,
          fatal: true,
        ),
      );
      await phase(v, VoiceState.disconnected);
      expect(provisioner.ended, ['vs_mock_1']);
      expect(v.state.value.error, isA<ServerException>());
    });
  });

  // Contract nexa.voice.v1 §3: `error` is non-terminal (the agent drops the
  // reply and listens again); only `session_ended`, a lost room or the
  // server's status end a call. Field case 2026-11-24: an OpenRouter 429
  // arrived as `llm_error retryable=false` and the app hung up 0.3 s later.
  group('agent errors keep the call (recoverable per reply)', () {
    Future<NexaVoiceController> thinking() async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      transport
        ..emit(const RealtimeUserSpeechStarted())
        ..emit(const RealtimeUserSpeechEnded())
        ..emit(const RealtimeTranscript(text: 'nearest cafe', isFinal: true));
      await phase(v, VoiceState.thinking);
      return v;
    }

    Future<void> nextReplyPlays(NexaVoiceController v) async {
      transport
        ..emit(const RealtimeUserSpeechStarted())
        ..emit(const RealtimeUserSpeechEnded())
        ..emit(const RealtimeTranscript(text: 'again', isFinal: true))
        ..emit(const RealtimeAssistantThinking())
        ..emit(const RealtimeAssistantSpeakingStarted());
      await phase(v, VoiceState.aiSpeaking);
      transport.emit(const RealtimeAssistantSpeakingEnded());
      await phase(v, VoiceState.listening);
    }

    test('LLM 429 (llm_error, not retried by the agent): still connected, '
        'mic on, listening, a short notice; the next turn proceeds in the '
        'same call', () async {
      final v = await thinking();
      final issues = <NexaVoiceAgentIssueOccurred>[];
      final sub = v.events.listen((e) {
        if (e is NexaVoiceAgentIssueOccurred) issues.add(e);
      });
      transport
        ..emit(
          const RealtimeAgentError(
            code: 'llm_error',
            component: 'llm',
            retryable: false,
          ),
        )
        ..emit(const RealtimeAssistantSpeakingEnded()); // turn_ended(failed)
      await phase(v, VoiceState.listening);
      await waitFor(() => provisioner.statusCalls > 0);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(v.state.value.isActive, isTrue);
      expect(v.state.value.error, isNull, reason: 'not a failed call');
      expect(v.state.value.agentIssue?.code, 'llm_error');
      expect(transport.isConnected, isTrue);
      expect(transport.isMicrophoneEnabled, isTrue);
      expect(provisioner.ended, isEmpty, reason: 'no DELETE');
      expect(issues, hasLength(1));

      await nextReplyPlays(v);
      expect(provisioner.created, 1, reason: 'same call, no new session');
      expect(v.state.value.agentIssue, isNull, reason: 'cleared by speech');
      await sub.cancel();
    });

    test('recoverable TTS failure while speaking stops playback, listens '
        'again', () async {
      final v = await thinking();
      transport.emit(const RealtimeAssistantSpeakingStarted());
      await phase(v, VoiceState.aiSpeaking);
      transport.emit(
        const RealtimeAgentError(
          code: 'tts_error',
          component: 'tts',
          retryable: true,
        ),
      );
      await phase(v, VoiceState.listening);
      expect(v.state.value.isActive, isTrue);
      expect(provisioner.ended, isEmpty);
      expect(provisioner.statusCalls, 0, reason: 'retryable: no check');
      await nextReplyPlays(v);
    });

    test(
      'provider timeout while transcribing (pipeline_error) → listening',
      () async {
        final v = await voice();
        await v.start();
        await phase(v, VoiceState.listening);
        transport
          ..emit(const RealtimeUserSpeechStarted())
          ..emit(const RealtimeUserSpeechEnded());
        await phase(v, VoiceState.transcribing);
        transport.emit(
          const RealtimeAgentError(
            code: 'pipeline_error',
            component: 'pipeline',
            retryable: false,
          ),
        );
        await phase(v, VoiceState.listening);
        expect(provisioner.ended, isEmpty);
        await nextReplyPlays(v);
      },
    );

    test('an agent error while muted keeps the user muted', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      await v.toggleMute();
      await phase(v, VoiceState.muted);
      transport.emit(
        const RealtimeAgentError(code: 'llm_error', retryable: false),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(v.state.value.phase, VoiceState.muted);
      expect(v.state.value.isActive, isTrue);
    });

    test('when the server says the call is over after the error, the call '
        'ends with the server reason (no reconnect)', () async {
      final v = await thinking();
      provisioner.serverStatus = (id) =>
          ended(id, 'server_ended', agent: 'left');
      transport.emit(
        const RealtimeAgentError(code: 'llm_error', retryable: false),
      );
      await phase(v, VoiceState.ended);
      expect(v.state.value.endReason, 'server:server_ended');
      expect(provisioner.created, 1);
    });

    test('rapid consecutive errors: the third in a row ends the call once '
        '(no loop); a reply in between resets the count', () async {
      final v = await thinking();
      const e = RealtimeAgentError(code: 'llm_error', retryable: false);
      transport
        ..emit(e)
        ..emit(e);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(v.state.value.isActive, isTrue);
      await nextReplyPlays(v); // a reply reached the user: count resets
      transport
        ..emit(e)
        ..emit(e);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(v.state.value.isActive, isTrue, reason: '2 in a row only');
      transport.emit(e);
      await phase(v, VoiceState.disconnected);
      expect(v.state.value.error, isA<ServerException>());
      expect(provisioner.ended, ['vs_mock_1']);
      // More errors after the end change nothing.
      transport
        ..emit(e)
        ..emit(e);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(provisioner.created, 1);
      expect(provisioner.ended, ['vs_mock_1']);
    });

    test('fatal: a transport failure (auth) ends the call once', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      transport.emit(
        const RealtimeFailed(AuthenticationException('token revoked')),
      );
      await phase(v, VoiceState.disconnected);
      expect(v.state.value.error, isA<AuthenticationException>());
      expect(provisioner.ended, ['vs_mock_1']);
    });

    test(
      'fatal: session_ended(revoked) ends the call with its reason',
      () async {
        final v = await voice();
        await v.start();
        await phase(v, VoiceState.listening);
        transport.emit(const RealtimeSessionEnding('revoked'));
        await phase(v, VoiceState.ended);
        expect(v.state.value.endReason, 'server:revoked');
        expect(provisioner.refreshed, 0, reason: 'never refreshed (§7)');
      },
    );

    test('a new call started while the failed one is still closing waits '
        'for it and connects (never stuck in reconnecting)', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      // Phone timing: the old room's echo lands while the new POST is in
      // flight.
      provisioner
        ..endDelay = const Duration(milliseconds: 50)
        ..createDelay = const Duration(milliseconds: 200);
      transport.emit(const RealtimeFailed(TransportException('ice failed')));
      await phase(v, VoiceState.disconnected);
      // Field case: a second call screen started a call ~80 ms later, while
      // the old DELETE was in flight; the old room's "disconnected: client"
      // turned it into `reconnecting` and the new grant was dropped.
      unawaited(v.start());
      // LiveKit delivers the old room's "disconnected: client" after the
      // DELETE returned (phone log order), while the new POST is in flight.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      transport.emit(
        const RealtimeDisconnected(willReconnect: false, reason: 'client'),
      );
      await phase(v, VoiceState.listening);
      expect(provisioner.ended, ['vs_mock_1']);
      expect(provisioner.created, 2);
      expect(transport.grants.last.voiceSessionId, 'vs_mock_2');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(v.state.value.phase, VoiceState.listening);
      expect(transport.isConnected, isTrue);
      expect(provisioner.ended, ['vs_mock_1'], reason: 'new call kept');
    });
  });

  group('recoverable agent errors keep the call (voice-stability §3)', () {
    test(
      'the AMEER case: pipeline_error retryable:false after a TTS refusal '
      'keeps the call, no DELETE, a passing notice instead of an error',
      () async {
        final v = await voice(
          options: const NexaVoiceOptions(
            agentNoticeDuration: Duration(milliseconds: 150),
          ),
        );
        final issues = <NexaVoiceAgentIssueOccurred>[];
        final sub = v.events.listen((e) {
          if (e is NexaVoiceAgentIssueOccurred) issues.add(e);
        });
        await v.start();
        await phase(v, VoiceState.listening);
        transport
          ..emit(const RealtimeUserSpeechStarted())
          ..emit(const RealtimeUserSpeechEnded())
          ..emit(const RealtimeAssistantThinking())
          ..emit(const RealtimeAssistantSpeakingStarted());
        await phase(v, VoiceState.aiSpeaking);
        // What the worker sends today: error, then turn_ended{failed}.
        transport
          ..emit(
            const RealtimeAgentError(
              code: 'pipeline_error',
              component: 'pipeline',
              retryable: false,
            ),
          )
          ..emit(const RealtimeAssistantSpeakingEnded());
        await phase(v, VoiceState.listening);
        await waitFor(() => issues.isNotEmpty, reason: 'agent issue event');
        expect(v.state.value.isActive, isTrue);
        expect(v.state.value.error, isNull, reason: 'no error banner / retry');
        expect(v.state.value.agentIssue?.code, 'pipeline_error');
        expect(issues.single.issue.code, 'pipeline_error');
        expect(provisioner.ended, isEmpty, reason: 'no DELETE');
        expect(
          transport.isMicrophoneEnabled,
          isTrue,
          reason: 'still listening',
        );
        await waitFor(
          () => v.state.value.agentIssue == null,
          reason: 'the note passes',
        );
        expect(v.state.value.isActive, isTrue);
        await sub.cancel();
      },
    );

    test('recoverable:true (tts_failed / insufficient credits) keeps the '
        'call; the notice clears when the assistant speaks again', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      transport.emit(
        const RealtimeAgentError(
          code: 'provider_insufficient_credits',
          component: 'tts',
          retryable: true,
          recoverable: true,
        ),
      );
      await waitFor(
        () => v.state.value.agentIssue != null,
        reason: 'agent issue',
      );
      expect(v.state.value.phase, VoiceState.listening);
      transport
        ..emit(const RealtimeAssistantThinking())
        ..emit(const RealtimeAssistantSpeakingStarted());
      await phase(v, VoiceState.aiSpeaking);
      expect(v.state.value.agentIssue, isNull);
      expect(provisioner.ended, isEmpty);
    });

    test('fatal but marked recoverable keeps the call', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      transport.emit(
        const RealtimeAgentError(
          code: 'odd',
          retryable: false,
          recoverable: true,
          fatal: true,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(v.state.value.isActive, isTrue);
      expect(provisioner.ended, isEmpty);
    });

    test('after a recoverable error the user can still hang up: DELETE and '
        'cleanup', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      transport.emit(
        const RealtimeAgentError(code: 'pipeline_error', retryable: false),
      );
      await waitFor(
        () => v.state.value.agentIssue != null,
        reason: 'agent issue',
      );
      await v.end();
      await phase(v, VoiceState.ended);
      await waitFor(() => provisioner.ended.isNotEmpty, reason: 'DELETE');
      expect(provisioner.ended, ['vs_mock_1']);
      expect(v.state.value.endReason, 'user');
      expect(v.state.value.agentIssue, isNull);
      expect(transport.isMicrophoneEnabled, isFalse);
    });
  });

  group('effective configuration (GET …/config)', () {
    // From main (ef198bc), ported to the Star Sphere API: a reading after the
    // call ended works; the next call starts from nothing.
    test('kept after the call ends, read again after the end on demand, '
        'cleared when a new call starts', () async {
      const first = VoiceEffectiveConfig(
        llm: VoiceModelRef(provider: 'openrouter', model: 'm1'),
      );
      provisioner
        ..effectiveConfigOnCreate = first
        ..serverEffectiveConfig = (id) => VoiceEffectiveConfig(
          voiceSessionId: id,
          llm: const VoiceModelRef(provider: 'openrouter', model: 'm1'),
          isolation: const VoiceIsolationConfig(
            mode: 'hush',
            runtime: VoiceIsolationRuntime(
              state: VoiceIsolationRuntimeState.active,
            ),
          ),
        );
      final v = await voice(
        options: const NexaVoiceOptions(
          effectiveConfigFollowUp: Duration(milliseconds: 50),
        ),
      );
      await v.start();
      await phase(v, VoiceState.listening);
      expect(v.effectiveConfig.value.voiceSessionId, 'vs_mock_1');
      expect(v.effectiveConfig.value.config?.llm.model, 'm1');
      await waitFor(
        () => provisioner.effectiveConfigCalls.length == 2,
        reason: 'read after connect and the follow-up',
      );
      expect(
        v.effectiveConfig.value.config?.isolation.runtime.state,
        VoiceIsolationRuntimeState.active,
      );

      await v.end();
      await phase(v, VoiceState.ended);
      expect(v.effectiveConfig.value.config, isNotNull, reason: 'still shown');
      await v.refreshEffectiveConfig(); // works after the call ended
      expect(provisioner.effectiveConfigCalls, hasLength(3));
      expect(
        v.effectiveConfig.value.status,
        NexaEffectiveConfigStatus.available,
      );

      provisioner.effectiveConfigOnCreate = null; // e.g. an older gateway
      await v.start();
      expect(
        v.effectiveConfig.value.config,
        isNull,
        reason: 'cleared at start',
      );
      await phase(v, VoiceState.listening);
      await waitFor(
        () => v.effectiveConfig.value.voiceSessionId == 'vs_mock_2',
      );
    });
  });

  // Owner 2026-11-26: Mute only stops the user's voice reaching the server.
  // It cancels nothing and signals nothing: the track stays published and
  // sends silence, so the agent closes the sentence as usual and its reply
  // is still generated and played.
  group('mute is silence only', () {
    test('mute right after a question: no listening signal, track still '
        'published (silent), the reply comes and plays while muted', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      transport
        ..emit(const RealtimeUserSpeechStarted())
        ..emit(const RealtimeUserSpeechEnded());
      await phase(v, VoiceState.transcribing);
      final micCalls = transport.microphoneCalls.length;
      await v.toggleMute();
      await phase(v, VoiceState.muted);
      await waitFor(() => transport.isMicrophoneSilenced, reason: 'silent');
      expect(transport.isMicrophoneEnabled, isTrue, reason: 'still published');
      expect(
        transport.microphoneCalls.length,
        micCalls,
        reason: 'no unpublish',
      );
      expect(transport.signals, isEmpty, reason: 'nothing sent to the agent');

      transport
        ..emit(const RealtimeTranscript(text: 'what time is it', isFinal: true))
        ..emit(const RealtimeAssistantThinking())
        ..emit(const RealtimeAssistantSpeakingStarted())
        ..emit(
          const RealtimeAssistantTranscript(text: 'It is noon.', isFinal: true),
        )
        ..emit(const RealtimeAssistantSpeakingEnded());
      await waitFor(
        () => v.state.value.transcript.any(
          (t) => t.speaker == VoiceSpeaker.assistant && t.text == 'It is noon.',
        ),
        reason: 'the reply arrives while muted',
      );
      expect(v.state.value.phase, VoiceState.muted);
      expect(v.state.value.isActive, isTrue);
      expect(provisioner.ended, isEmpty);

      await v.toggleMute();
      await phase(v, VoiceState.listening);
      expect(transport.isMicrophoneSilenced, isFalse);
      expect(transport.signals, isEmpty);
    });

    test('mute while the reply is playing does not stop it', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      transport
        ..emit(const RealtimeAssistantThinking())
        ..emit(const RealtimeAssistantSpeakingStarted());
      await phase(v, VoiceState.aiSpeaking);
      await v.toggleMute();
      await phase(v, VoiceState.muted);
      expect(transport.interrupts, 0, reason: 'no interruption');
      expect(transport.signals, isEmpty);
      expect(transport.isMicrophoneEnabled, isTrue);
    });

    test(
      'mute while the user is speaking only silences the microphone',
      () async {
        final v = await voice();
        await v.start();
        await phase(v, VoiceState.listening);
        transport.emit(const RealtimeUserSpeechStarted());
        await phase(v, VoiceState.userSpeaking);
        await v.toggleMute();
        await waitFor(() => transport.isMicrophoneSilenced, reason: 'silent');
        expect(transport.isMicrophoneEnabled, isTrue);
        expect(transport.signals, isEmpty);
      },
    );

    test('a new call starts unmuted even after a muted one', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      await v.toggleMute();
      await waitFor(() => transport.isMicrophoneSilenced);
      await v.end();
      await phase(v, VoiceState.ended);
      await v.start();
      await phase(v, VoiceState.listening);
      expect(transport.isMicrophoneSilenced, isFalse);
      expect(v.state.value.muted, isFalse);
    });

    test('ten toggles in a burst: last intent wins', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      for (var i = 0; i < 10; i++) {
        unawaited(v.toggleMute());
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(v.state.value.muted, isFalse, reason: 'ten toggles end unmuted');
      expect(transport.isMicrophoneEnabled, isTrue);
      expect(transport.isMicrophoneSilenced, isFalse);
    });
  });

  group('agent state follows the server (T6)', () {
    test('speech during a reply that the server does not confirm (echo, '
        'noise) keeps the reply speaking; the turn ends normally', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      transport
        ..emit(const RealtimeAssistantThinking())
        ..emit(const RealtimeAssistantSpeakingStarted());
      await phase(v, VoiceState.aiSpeaking);
      transport
        ..emit(const RealtimeUserSpeechStarted())
        ..emit(const RealtimeUserSpeechEnded());
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(v.state.value.phase, VoiceState.aiSpeaking);
      transport.emit(const RealtimeAssistantSpeakingEnded());
      await phase(v, VoiceState.listening);
      expect(v.stats.value.interruptions, 0);
      expect(v.stats.value.speechStarts, 1);
    });

    Future<NexaVoiceController> speakingWith(NexaVoiceOptions o) async {
      final v = await voice(options: o);
      await v.start();
      await phase(v, VoiceState.listening);
      transport
        ..emit(const RealtimeAssistantThinking())
        ..emit(const RealtimeAssistantSpeakingStarted());
      await phase(v, VoiceState.aiSpeaking);
      return v;
    }

    test(
      'safety: agent audio stopped and no event arrives -> listening',
      () async {
        final v = await speakingWith(
          const NexaVoiceOptions(
            speakingSilenceTimeout: Duration(milliseconds: 150),
          ),
        );
        transport
          ..emit(const RealtimeAudioLevels(local: 0, agent: 0.6))
          ..emit(const RealtimeUserSpeechStarted()) // echo: not confirmed
          ..emit(const RealtimeAudioLevels(local: 0, agent: 0));
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(v.state.value.phase, VoiceState.aiSpeaking, reason: 'not yet');
        await phase(v, VoiceState.listening);
      },
    );

    test('safety: never fires while the agent is audible or before any '
        'agent audio was heard', () async {
      final v = await speakingWith(
        const NexaVoiceOptions(
          speakingSilenceTimeout: Duration(milliseconds: 100),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(
        v.state.value.phase,
        VoiceState.aiSpeaking,
        reason: 'no level update yet',
      );
      transport.emit(const RealtimeAudioLevels(local: 0, agent: 0.5));
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(v.state.value.phase, VoiceState.aiSpeaking, reason: 'audible');
    });

    test('safety: a server event restarts the timer', () async {
      final v = await speakingWith(
        const NexaVoiceOptions(
          speakingSilenceTimeout: Duration(milliseconds: 200),
        ),
      );
      transport
        ..emit(const RealtimeAudioLevels(local: 0, agent: 0.6))
        ..emit(const RealtimeAudioLevels(local: 0, agent: 0));
      await Future<void>.delayed(const Duration(milliseconds: 120));
      transport.emit(const RealtimeUserSpeechStarted());
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(
        v.state.value.phase,
        VoiceState.aiSpeaking,
        reason: '240 ms total, but only 120 ms since the last event',
      );
      await phase(v, VoiceState.listening);
    });

    test('flag off: speech during a reply shows bargeIn at once (earlier '
        'behaviour)', () async {
      final v = await speakingWith(
        const NexaVoiceOptions(waitForInterruptConfirmation: false),
      );
      transport.emit(const RealtimeUserSpeechStarted());
      await phase(v, VoiceState.bargeIn);
    });

    test('a new turn without an interrupted event leaves speaking', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      transport
        ..emit(const RealtimeAssistantThinking())
        ..emit(const RealtimeAssistantSpeakingStarted());
      await phase(v, VoiceState.aiSpeaking);
      transport.emit(const RealtimeAssistantThinking());
      await phase(v, VoiceState.thinking);
    });
  });

  group('call audio: phone calls and Bluetooth (T4, routing)', () {
    late _AudioPlatform platform;
    late List<bool> speaker;

    NexaCallAudio audio() => NexaCallAudio(
      platform: platform,
      setSpeaker: (on) async => speaker.add(on),
      readProcessing: () async => const {},
      pollInterval: const Duration(hours: 1),
    );

    setUp(() {
      platform = _AudioPlatform();
      speaker = [];
    });

    test('a call starts on the loudspeaker; no Bluetooth prompt without a '
        'headset', () async {
      final v = await voice(callAudio: audio());
      await v.start();
      await phase(v, VoiceState.listening);
      expect(speaker.first, isTrue);
      expect(v.callAudio!.state.value.active, isTrue);
      expect(permissions.asked, [NexaPermission.microphone]);
    });

    test('Bluetooth headset present without permission: asked once, a '
        'refusal keeps the call going', () async {
      platform.facts
        ..['bluetoothPresent'] = true
        ..['bluetoothPermissionNeeded'] = true;
      permissions.grantBluetooth = false;
      final v = await voice(callAudio: audio());
      await v.start();
      await phase(v, VoiceState.listening);
      expect(permissions.asked, [
        NexaPermission.microphone,
        NexaPermission.bluetooth,
      ]);
      expect(transport.isMicrophoneEnabled, isTrue);
      // A route change later in the same call does not ask again.
      platform.facts['route'] = 'earpiece';
      await v.callAudio!.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        permissions.asked.where((p) => p == NexaPermission.bluetooth),
        hasLength(1),
      );
    });

    test('a headset connected mid-call asks then', () async {
      final v = await voice(callAudio: audio());
      await v.start();
      await phase(v, VoiceState.listening);
      platform.facts
        ..['route'] = 'bluetooth'
        ..['bluetoothPresent'] = true
        ..['bluetoothPermissionNeeded'] = true;
      await v.callAudio!.refresh();
      await waitFor(
        () => permissions.asked.contains(NexaPermission.bluetooth),
        reason: 'asked when the headset appeared',
      );
    });

    test('a phone call turns the microphone off; afterwards the mode is '
        'reasserted and the mic comes back', () async {
      final v = await voice(callAudio: audio());
      await v.start();
      await phase(v, VoiceState.listening);
      platform.facts
        ..['phoneCall'] = true
        ..['mode'] = 'in_call';
      await v.callAudio!.refresh();
      await waitFor(() => !transport.isMicrophoneEnabled, reason: 'held');
      expect(v.state.value.phoneCallHold, isTrue);
      expect(v.state.value.muted, isFalse, reason: 'not a user mute');

      platform.facts
        ..['phoneCall'] = false
        ..['mode'] = 'normal';
      await v.callAudio!.refresh();
      await waitFor(() => transport.isMicrophoneEnabled, reason: 'back');
      expect(v.state.value.phoneCallHold, isFalse);
      expect(platform.reasserts, 1);
    });

    test('a call muted before the phone call stays muted after it', () async {
      final v = await voice(callAudio: audio());
      await v.start();
      await phase(v, VoiceState.listening);
      await v.toggleMute();
      await phase(v, VoiceState.muted);
      platform.facts['phoneCall'] = true;
      await v.callAudio!.refresh();
      await waitFor(() => v.state.value.phoneCallHold, reason: 'held');
      platform.facts['phoneCall'] = false;
      await v.callAudio!.refresh();
      await waitFor(() => !v.state.value.phoneCallHold, reason: 'released');
      await waitFor(() => transport.isMicrophoneEnabled, reason: 'republished');
      // Back for the agent, but still silent: the user is muted.
      expect(transport.isMicrophoneSilenced, isTrue);
      expect(v.state.value.muted, isTrue);
    });

    test(
      'unmute during a phone call keeps the mic off until it ends',
      () async {
        final v = await voice(callAudio: audio());
        await v.start();
        await phase(v, VoiceState.listening);
        await v.toggleMute();
        await phase(v, VoiceState.muted);
        platform.facts['phoneCall'] = true;
        await v.callAudio!.refresh();
        await waitFor(() => v.state.value.phoneCallHold, reason: 'held');
        await v.toggleMute();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(transport.isMicrophoneEnabled, isFalse);
        platform.facts['phoneCall'] = false;
        await v.callAudio!.refresh();
        await waitFor(() => transport.isMicrophoneEnabled, reason: 'after');
      },
    );

    test('the earpiece choice survives a full rejoin', () async {
      final v = await voice(callAudio: audio());
      await v.start();
      await phase(v, VoiceState.listening);
      await v.callAudio!.setSpeakerPreferred(false);
      transport.simulateRoomDeleted();
      await waitFor(() => transport.grants.length == 2, reason: 'rejoined');
      await phase(v, VoiceState.listening);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(v.callAudio!.state.value.active, isTrue);
      expect(v.callAudio!.state.value.speakerPreferred, isFalse);
      expect(speaker.last, isFalse);
    });

    test('a call ended by the server stops call audio and the hold', () async {
      final v = await voice(callAudio: audio());
      await v.start();
      await phase(v, VoiceState.listening);
      platform.facts['phoneCall'] = true;
      await v.callAudio!.refresh();
      await waitFor(() => v.state.value.phoneCallHold, reason: 'held');
      transport.emit(const RealtimeSessionEnding('server_ended'));
      await waitFor(
        () => !v.state.value.isActive,
        reason: 'ended by the server',
      );
      await waitFor(
        () => !v.callAudio!.state.value.active,
        reason: 'call audio off',
      );
      expect(v.state.value.phoneCallHold, isFalse);
    });

    test('holdOnPhoneCall off leaves phone calls to the OS', () async {
      final v = await voice(
        callAudio: audio(),
        options: const NexaVoiceOptions(holdOnPhoneCall: false),
      );
      await v.start();
      await phase(v, VoiceState.listening);
      platform.facts['phoneCall'] = true;
      await v.callAudio!.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(v.state.value.phoneCallHold, isFalse);
      expect(transport.isMicrophoneEnabled, isTrue);
    });

    test('polling without a change does not notify listeners', () async {
      final v = await voice(callAudio: audio());
      await v.start();
      await phase(v, VoiceState.listening);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      var notified = 0;
      void count() => notified++;
      v.callAudio!.state.addListener(count);
      await v.callAudio!.refresh();
      await v.callAudio!.refresh();
      v.callAudio!.state.removeListener(count);
      expect(notified, 0);
    });

    test('Android: another app takes audio focus for a while (WhatsApp '
        'call): mic off, "paused", then back', () async {
      final v = await voice(callAudio: audio());
      await v.start();
      await phase(v, VoiceState.listening);
      await waitFor(() => platform.focusAcquired == 1, reason: 'observer');
      transport.emit(
        const RealtimeAgentReady(
          capabilities: {
            'client_signals': {'listening_control': true},
          },
        ),
      );
      platform.facts['focus'] = 'lost_transient';
      await v.callAudio!.refresh();
      await waitFor(() => !transport.isMicrophoneEnabled, reason: 'held');
      expect(v.state.value.hold, NexaVoiceHold.otherApp);
      expect(v.state.value.muted, isFalse);
      platform.facts['focus'] = 'held';
      await v.callAudio!.refresh();
      await waitFor(() => transport.isMicrophoneEnabled, reason: 'back');
      expect(v.state.value.hold, isNull);
      // Only the agreed reasons: another app's call reads as a phone call.
      await waitFor(
        () => transport.signals.length >= 2,
        reason: 'listening signals',
        timeout: const Duration(seconds: 3),
      );
      expect(transport.signals.map((s) => s.$2['reason']), [
        'phone_call',
        'phone_call_ended',
      ]);
    });

    test('Android: permanent focus loss waits for the user; Resume takes '
        'the audio back', () async {
      final v = await voice(callAudio: audio());
      await v.start();
      await phase(v, VoiceState.listening);
      await waitFor(() => platform.focusAcquired == 1, reason: 'observer');
      platform.facts['focus'] = 'lost';
      await v.callAudio!.refresh();
      await waitFor(
        () => v.state.value.hold == NexaVoiceHold.otherApp,
        reason: 'held',
      );
      await v.resumeAudio();
      await waitFor(() => transport.isMicrophoneEnabled, reason: 'resumed');
      expect(platform.focusAcquired, 2);
      expect(v.state.value.hold, isNull);
    });

    test('focus changes while the room connects are not another app', () async {
      final a = audio();
      await a.beginCall();
      a.connecting();
      platform.facts['focus'] = 'lost';
      await a.refresh();
      expect(a.state.value.hold, isNull);
      await a.endCall();
      expect(platform.focusReleased, 1);
      await a.dispose();
    });

    test('ending the call stops call audio', () async {
      final v = await voice(callAudio: audio());
      await v.start();
      await phase(v, VoiceState.listening);
      await v.end();
      await phase(v, VoiceState.ended);
      await waitFor(() => !v.callAudio!.state.value.active, reason: 'inactive');
    });
  });

  group('mute and network', () {
    test('mute/unmute only silence the published track', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      await v.toggleMute();
      await phase(v, VoiceState.muted);
      expect(transport.isMicrophoneEnabled, isTrue);
      await v.toggleMute();
      await phase(v, VoiceState.listening);
      expect(transport.microphoneCalls, [true], reason: 'never unpublished');
      expect(transport.silenceCalls, [true, false]);
    });

    test(
      'engine-level reconnect: reconnecting → listening, mic back on',
      () async {
        final v = await voice();
        await v.start();
        await phase(v, VoiceState.listening);
        await transport.simulateDrop();
        await phase(v, VoiceState.listening);
        expect(transport.microphoneCalls.last, isTrue);
        expect(provisioner.refreshed, 0, reason: 'same connection, no rejoin');
      },
    );

    test(
      'room lost while active: GET → refresh token → rejoin same identity',
      () async {
        final v = await voice();
        await v.start();
        await phase(v, VoiceState.listening);
        transport.simulateRoomDeleted();
        await waitFor(() => transport.grants.length == 2, reason: 'rejoined');
        await phase(v, VoiceState.listening);
        expect(provisioner.statusCalls, 1);
        expect(provisioner.refreshed, 1);
        expect(
          transport.grants.last.participantIdentity,
          transport.grants.first.participantIdentity,
        );
        expect(
          transport.grants.last.participantToken,
          isNot(transport.grants.first.participantToken),
        );
        expect(provisioner.ended, isEmpty, reason: 'call continues');
      },
    );

    test('a muted call stays muted through an engine reconnect', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      await v.toggleMute();
      await phase(v, VoiceState.muted);
      await transport.simulateDrop();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(v.state.value.muted, isTrue);
      expect(transport.isMicrophoneEnabled, isFalse);
    });

    test('a muted call stays muted through a full rejoin', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      await v.toggleMute();
      await phase(v, VoiceState.muted);
      transport.simulateRoomDeleted();
      await waitFor(() => transport.grants.length == 2, reason: 'rejoined');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(v.state.value.muted, isTrue);
      expect(transport.isMicrophoneEnabled, isFalse);
      await v.toggleMute();
      await waitFor(() => transport.isMicrophoneEnabled, reason: 'unmuted');
    });

    test('stats count server speech starts and interruptions', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      transport
        ..emit(const RealtimeAssistantThinking())
        ..emit(const RealtimeAssistantSpeakingStarted());
      await phase(v, VoiceState.aiSpeaking);
      transport
        ..emit(const RealtimeUserSpeechStarted())
        ..emit(const RealtimeInterrupted());
      await waitFor(() => v.stats.value.interruptions == 1, reason: 'counted');
      expect(v.stats.value.speechStarts, 1);
      expect(v.stats.value.unmuteMs, isNotNull, reason: 'capture start');
    });

    test('refresh refused (410 / budget) → session treated as over', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      provisioner.failRefreshWith = const VoiceSessionOverException(
        'voice_session_ended',
      );
      var calls = 0;
      provisioner.serverStatus = (id) => calls++ == 0
          ? VoiceSessionStatus(
              voiceSessionId: id,
              status: 'active',
              agentState: 'joined',
            )
          : ended(id, 'revoked');
      transport.simulateRoomDeleted();
      await phase(v, VoiceState.ended);
      expect(v.state.value.endReason, 'server:revoked');
      expect(provisioner.ended, ['vs_mock_1']);
    });

    test(
      'gateway unreachable during recovery: disconnected with network error',
      () async {
        final v = await voice();
        await v.start();
        await phase(v, VoiceState.listening);
        provisioner.failStatusWith = const ContractViolationException('boom');
        transport.simulateRoomDeleted();
        await phase(v, VoiceState.disconnected);
        expect(v.state.value.error, isA<NetworkException>());
      },
    );
  });

  group('server-side termination (no event; disconnect + GET)', () {
    Future<NexaVoiceController> inCall() async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      return v;
    }

    test(
      'agent_lost → disconnected with "voice unavailable", DELETE sent',
      () async {
        final v = await inCall();
        provisioner.serverStatus = (id) =>
            ended(id, 'agent_lost', agent: 'unavailable');
        transport.simulateRoomDeleted();
        await phase(v, VoiceState.disconnected);
        final error = v.state.value.error! as ServerException;
        expect(error.serverCode, 'agent_lost');
        expect(error.retryable, isTrue);
        expect(v.state.value.endReason, 'agent_lost');
        expect(provisioner.ended, ['vs_mock_1'], reason: 'idempotent DELETE');
        expect(provisioner.refreshed, 0, reason: 'ended: never refresh');
      },
    );

    test(
      'revoked / user_ended elsewhere / room_closed → ended with reason',
      () async {
        for (final reason in [
          'revoked',
          'user_ended',
          'room_closed',
          'join_timeout',
          'something_new',
        ]) {
          transport = MockRealtimeVoiceTransport();
          provisioner = MockVoiceProvisioner()
            ..serverStatus = (id) => ended(id, reason);
          final v = await inCall();
          transport.simulateRoomDeleted();
          await phase(v, VoiceState.ended);
          expect(v.state.value.endReason, 'server:$reason');
          expect(provisioner.refreshed, 0);
          await client.dispose();
        }
        client = await StarSphere.initialize(
          config: testConfig(),
          auth: MockAuthProvider(),
        );
      },
    );

    test('quota_exceeded discovered via GET → quotaExceeded', () async {
      final v = await inCall();
      provisioner.serverStatus = (id) => ended(id, 'quota_exceeded');
      transport.simulateRoomDeleted();
      await phase(v, VoiceState.quotaExceeded);
      expect(v.state.value.error, isA<QuotaExceededException>());
    });

    test(
      'agent never answers resume → GET still active → DELETE + unavailable',
      () async {
        final v = await inCall();
        transport.emit(const RealtimeAgentUnresponsive());
        await phase(v, VoiceState.disconnected);
        expect(
          (v.state.value.error! as ServerException).serverCode,
          'agent_lost',
        );
        expect(provisioner.ended, ['vs_mock_1']);
      },
    );
  });

  group('quota, expiry, end, cleanup', () {
    test(
      'quota in call: quota_exceeded + session_ended → DELETE (REST still active)',
      () async {
        final v = await voice();
        await v.start();
        await phase(v, VoiceState.listening);
        transport
          ..emit(const RealtimeQuotaExceeded('voice_seconds'))
          ..emit(const RealtimeSessionEnding('quota_exceeded'));
        await phase(v, VoiceState.quotaExceeded);
        await waitFor(() => provisioner.ended.isNotEmpty);
        expect(provisioner.ended, ['vs_mock_1']);
        expect(transport.isConnected, isFalse);
      },
    );

    test('session_ended with another reason → ended + DELETE', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      transport.emit(const RealtimeSessionEnding('idle_timeout'));
      await phase(v, VoiceState.ended);
      expect(v.state.value.endReason, 'server:idle_timeout');
      await waitFor(() => provisioner.ended.isNotEmpty);
    });

    test('the 60 s join token is NOT the session lifetime', () async {
      provisioner = MockVoiceProvisioner(
        tokenLifetime: const Duration(milliseconds: 50),
      );
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(v.state.value.phase, VoiceState.listening);
    });

    test(
      'client backstop after max_seconds: GET decides, else expired',
      () async {
        provisioner = MockVoiceProvisioner(maxSeconds: 0);
        final v = await voice();
        await v.start();
        await phase(v, VoiceState.listening);
        await waitFor(
          () => v.state.value.phase == VoiceState.ended,
          timeout: const Duration(seconds: 20),
        );
        expect(v.state.value.endReason, 'expired');
        expect(v.state.value.error, isA<SessionExpiredException>());
        expect(provisioner.ended, ['vs_mock_1']);
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );

    test('user end: DELETE before leaving the room; restart works', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      await v.end();
      await phase(v, VoiceState.ended);
      await waitFor(() => provisioner.ended.isNotEmpty);
      expect(provisioner.ended, ['vs_mock_1']);
      expect(transport.isConnected, isFalse);
      expect(v.state.value.endReason, 'user');
      await v.start();
      await phase(v, VoiceState.listening);
      expect(provisioner.created, 2);
      expect(v.state.value.transcript, isEmpty);
    });

    test('user end: the microphone sends silence while the DELETE runs '
        '(nothing said after "end" leaves the device); the next call is '
        'not silenced', () async {
      provisioner.endDelay = const Duration(milliseconds: 200);
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      expect(transport.isMicrophoneSilenced, isFalse);
      await v.end();
      await waitFor(() => provisioner.ended.isNotEmpty);
      expect(transport.isConnected, isTrue, reason: 'DELETE still running');
      expect(transport.isMicrophoneSilenced, isTrue);
      await waitFor(() => !transport.isConnected);
      await v.start();
      await phase(v, VoiceState.listening);
      expect(transport.isMicrophoneSilenced, isFalse);
      expect(v.state.value.muted, isFalse);
    });

    test(
      'end while creating: the late grant is released with DELETE',
      () async {
        transport = MockRealtimeVoiceTransport(
          connectDelay: const Duration(milliseconds: 50),
        );
        final v = await voice();
        await v.start();
        await waitFor(() => v.state.value.phase == VoiceState.connecting);
        await v.end();
        await phase(v, VoiceState.ended);
        await waitFor(() => provisioner.ended.isNotEmpty);
      },
    );

    test('dispose ends an active call with DELETE', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      await client.dispose();
      expect(provisioner.ended, ['vs_mock_1']);
      expect(transport.isConnected, isFalse);
      expect(() => v.start(), throwsA(isA<NotInitializedException>()));
      client = await StarSphere.initialize(
        config: testConfig(),
        auth: MockAuthProvider(),
      );
    });
  });

  // Flutter response-id handoff §5/§7, as the pipeline maps the sequence
  // with capabilities.response_ids (see voice_event_pipeline_test.dart).
  group('a replacement reply of an interrupted turn (response ids)', () {
    test('R2\'s thinking, audio and turn end are applied and the call ends '
        'listening; only R1\'s open card is handed on', () async {
      final v = await voice();
      final cancelled = <NexaVoiceReplyCancelled>[];
      final sub = v.cancelledReplies.listen(cancelled.add);
      addTearDown(sub.cancel);
      await v.start();
      await phase(v, VoiceState.listening);
      transport
        ..emit(const RealtimeUserSpeechStarted())
        ..emit(const RealtimeUserSpeechEnded())
        ..emit(const RealtimeTranscript(text: 'x', isFinal: true))
        ..emit(const RealtimeAssistantThinking(responseId: 'speech_r1'))
        ..emit(
          const RealtimeInterrupted(
            responseId: 'speech_r1',
            turnId: 'turn_7',
            pendingToolCallIds: ['tc_1'],
          ),
        )
        ..emit(const RealtimeAssistantThinking(responseId: 'speech_r2'));
      await phase(v, VoiceState.thinking);
      transport.emit(
        const RealtimeAssistantSpeakingStarted(responseId: 'speech_r2'),
      );
      await phase(v, VoiceState.aiSpeaking);
      transport
        ..emit(
          const RealtimeAssistantTranscript(
            text: 'ok',
            isFinal: true,
            responseId: 'speech_r2',
          ),
        )
        ..emit(const RealtimeAssistantSpeakingEnded(responseId: 'speech_r2'));
      await phase(v, VoiceState.listening);
      final c = cancelled.single;
      expect((c.responseId, c.turnId), ('speech_r1', 'turn_7'));
      expect(c.toolCallIds, ['tc_1']);
    });

    test('R1 cancelled while speaking (no user speech): R2 still moves the '
        'call thinking → speaking → listening', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      transport
        ..emit(const RealtimeUserSpeechStarted())
        ..emit(const RealtimeUserSpeechEnded())
        ..emit(const RealtimeTranscript(text: 'x', isFinal: true))
        ..emit(const RealtimeAssistantThinking(responseId: 'speech_r1'))
        ..emit(const RealtimeAssistantSpeakingStarted(responseId: 'speech_r1'));
      await phase(v, VoiceState.aiSpeaking);
      transport.emit(
        const RealtimeInterrupted(responseId: 'speech_r1', turnId: 'turn_7'),
      );
      await phase(v, VoiceState.userSpeaking);
      transport.emit(const RealtimeAssistantThinking(responseId: 'speech_r2'));
      await phase(v, VoiceState.thinking);
      transport.emit(
        const RealtimeAssistantSpeakingStarted(responseId: 'speech_r2'),
      );
      await phase(v, VoiceState.aiSpeaking);
      transport.emit(
        const RealtimeAssistantSpeakingEnded(responseId: 'speech_r2'),
      );
      await phase(v, VoiceState.listening);
    });

    test('a real barge-in (user still speaking) is not cut short by a reply '
        'event', () async {
      final v = await voice();
      await v.start();
      await phase(v, VoiceState.listening);
      transport
        ..emit(const RealtimeAssistantThinking(responseId: 'speech_r1'))
        ..emit(const RealtimeAssistantSpeakingStarted(responseId: 'speech_r1'))
        ..emit(const RealtimeUserSpeechStarted())
        ..emit(
          const RealtimeInterrupted(responseId: 'speech_r1', turnId: 'turn_7'),
        );
      await phase(v, VoiceState.userSpeaking);
      transport.emit(const RealtimeAssistantThinking(responseId: 'speech_r2'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(v.state.value.phase, VoiceState.userSpeaking);
    });

    test('a v1 interruption (no response_id) hands nothing on', () async {
      final v = await voice();
      final cancelled = <NexaVoiceReplyCancelled>[];
      final sub = v.cancelledReplies.listen(cancelled.add);
      addTearDown(sub.cancel);
      await v.start();
      await phase(v, VoiceState.listening);
      transport
        ..emit(const RealtimeAssistantThinking())
        ..emit(const RealtimeInterrupted());
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(cancelled, isEmpty);
    });
  });
}
