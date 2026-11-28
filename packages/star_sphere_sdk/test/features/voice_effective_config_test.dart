// Effective configuration diagnostics on NexaVoiceController (proposed
// gateway contract `GET /v1/sdk/voice/sessions/{id}/config` plus the additive
// `effective_config` of the create response), with the labelled mocks.
// Rules: create value first, GET after connect and once more after the
// follow-up delay, on demand; failures become `unavailable` and never touch
// the call; nothing from a previous call survives a new start.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

final class _Allow implements NexaPermissionHandler {
  @override
  Future<bool> request(NexaPermission permission) async => true;
}

VoiceEffectiveConfig cfg(
  String id, {
  String stt = 'nova-3',
  VoiceIsolationRuntimeState runtime = VoiceIsolationRuntimeState.unknown,
}) => VoiceEffectiveConfig(
  voiceSessionId: id,
  source: 'global_profile',
  configuration: const VoiceConfigurationRef(
    profileCode: 'platform-default',
    version: 7,
  ),
  stt: VoiceModelRef(provider: 'deepgram', model: stt),
  isolation: VoiceIsolationConfig(
    mode: 'krisp_bvc',
    enabled: true,
    runtime: VoiceIsolationRuntime(state: runtime),
  ),
  generatedAt: DateTime.utc(2026, 11, 25),
);

void main() {
  late MockRealtimeVoiceTransport transport;
  late MockVoiceProvisioner provisioner;
  late StarSphereClient client;

  setUp(() {
    transport = MockRealtimeVoiceTransport();
    provisioner = MockVoiceProvisioner();
  });

  tearDown(() => client.dispose());

  Future<NexaVoiceController> voice({
    Duration followUp = const Duration(milliseconds: 120),
  }) async {
    client = await StarSphere.initialize(
      config: testConfig(),
      auth: MockAuthProvider(),
      overrides: NexaOverrides(
        chatTransport: fastMock(),
        voiceTransport: transport,
        voiceProvisioner: provisioner,
        permissionHandler: _Allow(),
      ),
      voiceOptions: NexaVoiceOptions(effectiveConfigFollowUp: followUp),
    );
    return client.voice;
  }

  Future<void> listening(NexaVoiceController v) => waitFor(
    () => v.state.value.phase == VoiceState.listening,
    reason: 'listening (now ${v.state.value.phase.name})',
  );

  NexaEffectiveConfigStatus status(NexaVoiceController v) =>
      v.effectiveConfig.value.status;

  test('before any call: none, refresh is a no-op', () async {
    final v = await voice();
    expect(v.effectiveConfig.value, const NexaVoiceEffectiveConfigState());
    await v.refreshEffectiveConfig();
    expect(provisioner.effectiveConfigCalls, isEmpty);
  });

  test('create value first, then GET after connect and once more after the '
      'follow-up delay', () async {
    provisioner
      ..effectiveConfigOnCreate = cfg('vs_mock_1', stt: 'from-create')
      ..serverEffectiveConfig = (id) => cfg(
        id,
        runtime: provisioner.effectiveConfigCalls.length > 1
            ? VoiceIsolationRuntimeState.active
            : VoiceIsolationRuntimeState.unknown,
      );
    final seen = <NexaVoiceEffectiveConfigState>[];
    final v = await voice();
    v.effectiveConfig.addListener(() => seen.add(v.effectiveConfig.value));
    await v.start();
    await listening(v);
    // The create response's value was published before any GET.
    final fromCreate = seen.firstWhere(
      (s) => s.status == NexaEffectiveConfigStatus.available,
    );
    expect(fromCreate.config!.stt.model, 'from-create');
    expect(fromCreate.voiceSessionId, 'vs_mock_1');
    expect(fromCreate.fetchedAt, isNotNull);

    await waitFor(() => provisioner.effectiveConfigCalls.length == 2);
    await waitFor(
      () =>
          v.effectiveConfig.value.config?.isolation.runtime.state ==
          VoiceIsolationRuntimeState.active,
    );
    final s = v.effectiveConfig.value;
    expect(s.status, NexaEffectiveConfigStatus.available);
    expect(s.config!.stt.model, 'nova-3');
    expect(s.refreshing, isFalse);
    expect(s.reason, isNull);
    expect(provisioner.effectiveConfigCalls, ['vs_mock_1', 'vs_mock_1']);

    // No further automatic reads.
    await settle(300);
    expect(provisioner.effectiveConfigCalls, hasLength(2));
  });

  test('older gateway (no effective_config): loading, then the GET '
      'value', () async {
    final answer = Completer<VoiceEffectiveConfig>();
    provisioner.serverEffectiveConfig = (_) => answer.future;
    final v = await voice(followUp: Duration.zero);
    await v.start();
    await listening(v);
    await waitFor(() => provisioner.effectiveConfigCalls.length == 1);
    final s = v.effectiveConfig.value;
    expect(s.status, NexaEffectiveConfigStatus.loading);
    expect(s.voiceSessionId, 'vs_mock_1');
    expect(s.config, isNull);
    expect(s.refreshing, isTrue);
    answer.complete(cfg('vs_mock_1'));
    await waitFor(() => status(v) == NexaEffectiveConfigStatus.available);
    expect(v.effectiveConfig.value.config, cfg('vs_mock_1'));
    expect(v.effectiveConfig.value.fetchedAt, isNotNull);
    expect(v.effectiveConfig.value.refreshing, isFalse);
  });

  test('GET 404: unavailable (notFound); the call is unaffected', () async {
    // The mock answers 404 when nothing is scripted.
    final v = await voice();
    await v.start();
    await listening(v);
    await waitFor(() => status(v) == NexaEffectiveConfigStatus.unavailable);
    final s = v.effectiveConfig.value;
    expect(s.reason, NexaEffectiveConfigUnavailableReason.notFound);
    expect(s.error, isA<ServerException>());
    expect(s.config, isNull);
    expect(s.voiceSessionId, 'vs_mock_1');
    await settle(200); // the follow-up read fails the same way
    expect(v.state.value.phase, VoiceState.listening);
    expect(v.state.value.error, isNull);
    expect(provisioner.ended, isEmpty);
  });

  test('GET 401: unavailable (unauthorized)', () async {
    provisioner.failEffectiveConfigWith = const AuthenticationException(
      'Invalid session token.',
    );
    final v = await voice();
    await v.start();
    await listening(v);
    await waitFor(() => status(v) == NexaEffectiveConfigStatus.unavailable);
    expect(
      v.effectiveConfig.value.reason,
      NexaEffectiveConfigUnavailableReason.unauthorized,
    );
    expect(v.state.value.phase, VoiceState.listening);
  });

  test('network error: unavailable (network); the create value of the same '
      'session is kept', () async {
    provisioner
      ..effectiveConfigOnCreate = cfg('vs_mock_1')
      ..failEffectiveConfigWith = const NetworkException(
        NexaErrorCode.networkUnreachable,
        'down',
      );
    final v = await voice();
    await v.start();
    await listening(v);
    await waitFor(() => status(v) == NexaEffectiveConfigStatus.unavailable);
    final s = v.effectiveConfig.value;
    expect(s.reason, NexaEffectiveConfigUnavailableReason.network);
    expect(s.config, cfg('vs_mock_1'));
    expect(v.state.value.phase, VoiceState.listening);

    // Recovers on demand.
    provisioner
      ..failEffectiveConfigWith = null
      ..serverEffectiveConfig = (id) => cfg(id, stt: 'later');
    await v.refreshEffectiveConfig();
    expect(status(v), NexaEffectiveConfigStatus.available);
    expect(v.effectiveConfig.value.config!.stt.model, 'later');
    expect(v.effectiveConfig.value.reason, isNull);
  });

  test('a non-Nexa failure is contained too', () async {
    provisioner.failEffectiveConfigWith = StateError('boom');
    final v = await voice();
    await v.start();
    await listening(v);
    await waitFor(() => status(v) == NexaEffectiveConfigStatus.unavailable);
    expect(
      v.effectiveConfig.value.reason,
      NexaEffectiveConfigUnavailableReason.other,
    );
    expect(v.state.value.phase, VoiceState.listening);
  });

  test('the follow-up read stops when the call ends; the last value stays '
      'until the next call starts', () async {
    provisioner.serverEffectiveConfig = (id) => cfg(id);
    final v = await voice(followUp: const Duration(milliseconds: 400));
    await v.start();
    await listening(v);
    await waitFor(() => provisioner.effectiveConfigCalls.length == 1);
    await v.end();
    await waitFor(() => v.state.value.phase == VoiceState.ended);
    await settle(600);
    expect(provisioner.effectiveConfigCalls, hasLength(1));
    // Kept after the call for the settings screen.
    expect(v.effectiveConfig.value.voiceSessionId, 'vs_mock_1');
    expect(status(v), NexaEffectiveConfigStatus.available);
    // On demand still works after the call.
    await v.refreshEffectiveConfig();
    expect(provisioner.effectiveConfigCalls, hasLength(2));
  });

  test('a new call clears the previous one; a late answer for the old '
      'session is dropped', () async {
    final first = Completer<VoiceEffectiveConfig>();
    provisioner
      ..effectiveConfigOnCreate = cfg('vs_mock_1', stt: 'call-1')
      ..serverEffectiveConfig = (_) => first.future;
    final v = await voice(followUp: Duration.zero);
    await v.start();
    await listening(v);
    await waitFor(() => provisioner.effectiveConfigCalls.length == 1);
    expect(v.effectiveConfig.value.config!.stt.model, 'call-1');
    expect(v.effectiveConfig.value.refreshing, isTrue);
    await v.end();
    await waitFor(() => v.state.value.phase == VoiceState.ended);

    // Second call: the gateway sends no effective_config and the GET fails.
    provisioner
      ..effectiveConfigOnCreate = null
      ..failEffectiveConfigWith = const NetworkException(
        NexaErrorCode.networkUnreachable,
        'down',
      );
    final states = <NexaVoiceEffectiveConfigState>[];
    v.effectiveConfig.addListener(() => states.add(v.effectiveConfig.value));
    await v.start();
    // The previous call's value is gone at once.
    expect(v.effectiveConfig.value.config, isNull);
    await listening(v);
    await waitFor(() => status(v) == NexaEffectiveConfigStatus.unavailable);
    expect(v.effectiveConfig.value.voiceSessionId, 'vs_mock_2');

    // The first call's GET answers only now: ignored.
    first.complete(cfg('vs_mock_1', stt: 'late'));
    await settle(50);
    expect(v.effectiveConfig.value.voiceSessionId, 'vs_mock_2');
    expect(v.effectiveConfig.value.config, isNull);
    for (final s in states) {
      expect(s.config?.voiceSessionId, isNot('vs_mock_1'), reason: '$s');
    }
  });

  test('a rejoin does not read again (the snapshot is frozen)', () async {
    provisioner.serverEffectiveConfig = (id) => cfg(id);
    final v = await voice(followUp: Duration.zero);
    await v.start();
    await listening(v);
    await waitFor(() => provisioner.effectiveConfigCalls.length == 1);
    await transport.simulateDrop();
    await settle(100);
    expect(provisioner.effectiveConfigCalls, hasLength(1));
  });

  test('getEffectiveConfig is the raw GET: typed errors, no state '
      'change', () async {
    provisioner.serverEffectiveConfig = cfg;
    final v = await voice();
    expect(await v.getEffectiveConfig('vs_x'), cfg('vs_x'));
    expect(v.effectiveConfig.value.status, NexaEffectiveConfigStatus.none);
    provisioner.serverEffectiveConfig = null;
    await expectLater(
      v.getEffectiveConfig('vs_y'),
      throwsA(
        isA<ServerException>().having((e) => e.statusCode, 'status', 404),
      ),
    );
  });
}
