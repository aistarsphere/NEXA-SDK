import 'dart:async';

// End order of the voice-v1 contract (session-lifecycle §cleanup; QA-04,
// formerly the REL-04 repro): the microphone track is silenced before the
// server `DELETE` is sent, and the room is left only after it answered.
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

/// The mock provisioner, with an `end` that answers only when released.
final class _SlowEnd implements VoiceProvisioner {
  final inner = MockVoiceProvisioner();
  final release = Completer<void>();
  bool endRequested = false;

  /// Called at the moment the `DELETE` is sent.
  void Function()? onEndRequested;

  @override
  Future<VoiceGrant> create({
    required String languageTag,
    SessionId? chatSessionId,
    String? conversationId,
    List<String> clientTools = const [],
    List<String> requestedCapabilities = const [],
    String? invitationId,
  }) => inner.create(
    languageTag: languageTag,
    chatSessionId: chatSessionId,
    conversationId: conversationId,
    clientTools: clientTools,
    requestedCapabilities: requestedCapabilities,
  );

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
  Future<VoiceSessionStatus?> end(String voiceSessionId) async {
    endRequested = true;
    onEndRequested?.call();
    await release.future;
    return inner.end(voiceSessionId);
  }
}

final class _Allow implements NexaPermissionHandler {
  @override
  Future<bool> request(NexaPermission permission) async => true;
}

void main() {
  test('user end: the track is silenced before the DELETE is sent, the room '
      'is left after it answered', () async {
    final transport = MockRealtimeVoiceTransport();
    final provisioner = _SlowEnd();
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
    final v = client.voice;
    await v.start();
    await waitFor(
      () => v.state.value.phase == VoiceState.listening,
      reason: 'listening',
    );
    expect(transport.isMicrophoneEnabled, isTrue);
    expect(transport.isMicrophoneSilenced, isFalse);

    // What the transport looked like when the DELETE left the device.
    bool? silencedAtDelete;
    bool? connectedAtDelete;
    provisioner.onEndRequested = () {
      silencedAtDelete = transport.isMicrophoneSilenced;
      connectedAtDelete = transport.isConnected;
    };
    final ending = v.end();
    await waitFor(() => provisioner.endRequested, reason: 'DELETE sent');
    expect(silencedAtDelete, isTrue, reason: 'silence first, then DELETE');
    expect(connectedAtDelete, isTrue, reason: 'DELETE before the room leave');
    // The server has not answered yet: the room is still held (contract
    // order), but nothing the user says leaves the device.
    expect(transport.isConnected, isTrue);
    expect(transport.isMicrophoneSilenced, isTrue);

    provisioner.release.complete();
    await ending;
    await waitFor(() => !transport.isConnected, reason: 'room left');
    expect(transport.isMicrophoneEnabled, isFalse);
  });

  group('LiveKit ROOM_DELETED', () {
    late MockRealtimeVoiceTransport transport;
    late _SlowEnd provisioner;
    late NexaVoiceController v;
    late List<NexaVoiceEvent> events;

    setUp(() async {
      transport = MockRealtimeVoiceTransport();
      provisioner = _SlowEnd();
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
      await v.start();
      await waitFor(
        () => v.state.value.phase == VoiceState.listening,
        reason: 'listening',
      );
    });

    test(
      'after the user hangs up, the room deletion (during the DELETE and '
      'after the teardown) ends the call cleanly: no error, no recovery',
      () async {
        final ending = v.end();
        await waitFor(() => provisioner.endRequested, reason: 'DELETE sent');
        // The server deletes the room as a result of the DELETE.
        transport.simulateRoomDeleted();
        await Future<void>.delayed(const Duration(milliseconds: 30));
        provisioner.release.complete();
        await ending;
        // A late copy after the room was left.
        transport.emit(
          const RealtimeDisconnected(
            willReconnect: false,
            reason: 'roomDeleted',
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));

        expect(v.state.value.phase, VoiceState.ended);
        expect(v.state.value.endReason, 'user');
        expect(v.state.value.error, isNull);
        expect(events.whereType<NexaVoiceErrorOccurred>(), isEmpty);
        expect(events.whereType<NexaVoiceEnded>().map((e) => e.reason), [
          'user',
        ]);
        expect(provisioner.inner.statusCalls, 0, reason: 'no recovery GET');
        expect(provisioner.inner.refreshed, 0);
        expect(transport.grants, hasLength(1), reason: 'no rejoin');
      },
    );

    test('a ROOM_DELETED the user did not cause still recovers as before '
        '(GET → refresh → rejoin)', () async {
      provisioner.release.complete(); // not used: no DELETE on this path
      transport.simulateRoomDeleted();
      await waitFor(() => transport.grants.length == 2, reason: 'rejoined');
      await waitFor(
        () => v.state.value.phase == VoiceState.listening,
        reason: 'listening again',
      );
      expect(provisioner.inner.statusCalls, 1);
      expect(provisioner.inner.refreshed, 1);
      expect(provisioner.endRequested, isFalse, reason: 'call continues');
      expect(v.state.value.error, isNull);
    });
  });
}
