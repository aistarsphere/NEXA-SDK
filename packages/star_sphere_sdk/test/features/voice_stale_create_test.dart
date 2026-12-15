import 'dart:async';

// VOICE-01: a call ended while `create` is still in flight and started
// again must not adopt the first `create`. The stale answer is released
// (`DELETE`) and never joined.
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

/// The mock provisioner, with a `create` that answers only when released
/// (one gate per call, in call order).
final class _GatedCreate implements VoiceProvisioner {
  final inner = MockVoiceProvisioner();
  final gates = <Completer<void>>[];

  /// When set, the n-th `create` (0-based) throws this once released.
  final failures = <int, Object>{};

  @override
  Future<VoiceGrant> create({
    required String languageTag,
    SessionId? chatSessionId,
    String? conversationId,
    List<String> clientTools = const [],
    List<String> requestedCapabilities = const [],
    String? invitationId,
  }) async {
    final n = gates.length;
    final gate = Completer<void>();
    gates.add(gate);
    // The id is taken in call order; only the answer is held back.
    final grant = await inner.create(
      languageTag: languageTag,
      chatSessionId: chatSessionId,
      conversationId: conversationId,
      clientTools: clientTools,
      requestedCapabilities: requestedCapabilities,
    );
    await gate.future;
    final failure = failures[n];
    if (failure != null) throw failure;
    return grant;
  }

  @override
  Future<VoiceGrant> refreshToken(VoiceGrant grant) =>
      inner.refreshToken(grant);

  @override
  Future<VoiceSessionStatus> status(String voiceSessionId) =>
      inner.status(voiceSessionId);

  @override
  Future<VoiceEffectiveConfig> effectiveConfig(String voiceSessionId) =>
      inner.effectiveConfig(voiceSessionId);

  @override
  Future<VoiceSessionStatus?> end(String voiceSessionId) =>
      inner.end(voiceSessionId);
}

final class _Allow implements NexaPermissionHandler {
  @override
  Future<bool> request(NexaPermission permission) async => true;
}

void main() {
  late MockRealtimeVoiceTransport transport;
  late _GatedCreate provisioner;
  late NexaVoiceController v;
  late List<NexaVoiceEvent> events;

  setUp(() async {
    transport = MockRealtimeVoiceTransport();
    provisioner = _GatedCreate();
    final client = await StarSphere.initialize(
      config: testConfig(),
      auth: MockAuthProvider(),
      overrides: NexaOverrides(
        chatTransport: fastMock(),
        voiceTransport: transport,
        voiceProvisioner: provisioner,
        permissionHandler: _Allow(),
      ),
    );
    addTearDown(client.dispose);
    v = client.voice;
    events = [];
    final sub = v.events.listen(events.add);
    addTearDown(sub.cancel);
  });

  /// start → (create 1 in flight) → end → start → (create 2 in flight).
  Future<void> endAndRestartDuringCreate() async {
    await v.start();
    await waitFor(() => provisioner.gates.length == 1, reason: 'create 1');
    await v.end();
    await v.start();
    await waitFor(() => provisioner.gates.length == 2, reason: 'create 2');
    expect(v.state.value.phase, VoiceState.connecting);
  }

  test('the first create answers while the second is in flight: it is '
      'deleted, never joined; the second call connects', () async {
    await endAndRestartDuringCreate();

    provisioner.gates[0].complete();
    await waitFor(
      () => provisioner.inner.ended.isNotEmpty,
      reason: 'DELETE of the stale session',
    );
    expect(provisioner.inner.ended, ['vs_mock_1']);
    expect(transport.grants, isEmpty, reason: 'the stale grant is not joined');
    expect(v.state.value.phase, VoiceState.connecting);

    provisioner.gates[1].complete();
    await waitFor(
      () => v.state.value.phase == VoiceState.listening,
      reason: 'listening',
    );
    expect(transport.grants.map((g) => g.voiceSessionId), ['vs_mock_2']);
    expect(provisioner.inner.ended, ['vs_mock_1'], reason: 'new call kept');
    expect(v.state.value.error, isNull);
    expect(events.whereType<NexaVoiceErrorOccurred>(), isEmpty);
  });

  test('the first create answers after the second call is listening: it is '
      'deleted and the running call is untouched', () async {
    await endAndRestartDuringCreate();

    provisioner.gates[1].complete();
    await waitFor(
      () => v.state.value.phase == VoiceState.listening,
      reason: 'listening',
    );
    expect(transport.grants.map((g) => g.voiceSessionId), ['vs_mock_2']);

    provisioner.gates[0].complete();
    await waitFor(
      () => provisioner.inner.ended.isNotEmpty,
      reason: 'DELETE of the stale session',
    );
    await settle();
    expect(provisioner.inner.ended, ['vs_mock_1']);
    expect(transport.grants, hasLength(1), reason: 'one room join');
    expect(transport.isConnected, isTrue);
    expect(v.state.value.phase, VoiceState.listening);
    expect(v.state.value.error, isNull);
  });

  test('a stale create that fails does not fail the new call', () async {
    provisioner.failures[0] = const ServerException(
      statusCode: 503,
      message: 'Mock: unavailable',
      serverCode: 'voice_unavailable',
      retryAfter: Duration(minutes: 1),
    );
    await endAndRestartDuringCreate();

    provisioner.gates[0].complete();
    await settle();
    expect(v.state.value.phase, VoiceState.connecting);
    expect(v.state.value.error, isNull);

    provisioner.gates[1].complete();
    await waitFor(
      () => v.state.value.phase == VoiceState.listening,
      reason: 'listening',
    );
    expect(events.whereType<NexaVoiceErrorOccurred>(), isEmpty);
    expect(provisioner.inner.ended, isEmpty, reason: 'nothing to release');

    // The stale failure's Retry-After does not delay a later call either.
    await v.end();
    await v.start();
    await waitFor(() => provisioner.gates.length == 3, reason: 'create 3');
  });
}
