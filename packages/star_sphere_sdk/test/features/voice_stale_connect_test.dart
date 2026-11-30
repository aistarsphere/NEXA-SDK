// FX-11 (VOICE-01): the three steps of a call start that come after
// `create` (replacing the event subscription, the call-audio setup, the
// room join). A start that was ended and started again while one of them
// was in flight stops there: it never joins its room and never touches the
// new call.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

// ignore_for_file: close_sinks

/// The mock transport with a room join and an event-subscription cancel
/// that the test can hold back.
final class _GatedTransport
    implements RealtimeVoiceTransport, RealtimeMicrophoneFlowSource {
  final inner = MockRealtimeVoiceTransport();

  /// When true, each [connect] waits for its gate (in call order).
  bool holdConnect = false;
  final connectGates = <Completer<void>>[];
  int _disconnects = 0;

  /// When set, cancelling an [events] subscription waits for it.
  Completer<void>? cancelGate;
  int cancelsWaiting = 0;

  /// [events] subscriptions that were not cancelled.
  int listeners = 0;

  @override
  Future<void> connect(VoiceGrant grant) async {
    if (holdConnect) {
      final gate = Completer<void>();
      connectGates.add(gate);
      final before = _disconnects;
      await gate.future;
      // Like a real room: a join that was disconnected meanwhile returns
      // without a room.
      if (_disconnects != before) return;
    }
    await inner.connect(grant);
  }

  @override
  Stream<RealtimeVoiceEvent> get events {
    late final StreamController<RealtimeVoiceEvent> out;
    StreamSubscription<RealtimeVoiceEvent>? sub;
    out = StreamController<RealtimeVoiceEvent>(
      onListen: () {
        listeners++;
        sub = inner.events.listen(out.add);
      },
      onCancel: () async {
        listeners--;
        await sub?.cancel();
        final gate = cancelGate;
        if (gate != null) {
          cancelsWaiting++;
          await gate.future;
        }
      },
    );
    return out.stream;
  }

  @override
  Future<void> disconnect() {
    _disconnects++;
    return inner.disconnect();
  }

  @override
  Future<MicrophoneFlow?> microphoneFlow() => inner.microphoneFlow();
  @override
  Future<void> setMicrophoneEnabled({required bool enabled}) =>
      inner.setMicrophoneEnabled(enabled: enabled);
  @override
  bool get isMicrophoneEnabled => inner.isMicrophoneEnabled;
  @override
  Future<void> setMicrophoneSilenced({required bool silenced}) =>
      inner.setMicrophoneSilenced(silenced: silenced);
  @override
  bool get isMicrophoneSilenced => inner.isMicrophoneSilenced;
  @override
  Future<void> interrupt() => inner.interrupt();
  @override
  Future<RealtimeSignalResult> sendSignal(
    String method,
    Map<String, Object?> payload,
  ) => inner.sendSignal(method, payload);
  @override
  Future<void> dispose() => inner.dispose();
}

final class _AudioPlatform implements NexaCallAudioPlatform {
  @override
  Future<bool> acquireFocus() async => true;
  @override
  Future<void> releaseFocus() async {}
  @override
  Future<Map<String, Object?>?> state() async => const {
    'platform': 'android',
    'mode': 'in_communication',
    'route': 'speaker',
    'phoneCall': false,
    'bluetoothPresent': false,
    'bluetoothPermissionNeeded': false,
  };
  @override
  Future<String?> reassertCommunicationMode() async => 'in_communication';
}

final class _Allow implements NexaPermissionHandler {
  @override
  Future<bool> request(NexaPermission permission) async => true;
}

void main() {
  late _GatedTransport transport;
  late MockVoiceProvisioner provisioner;

  /// Held speaker requests of the call-audio setup (one gate per request
  /// while [holdSpeaker]).
  late List<Completer<void>> speakerGates;
  late bool holdSpeaker;

  Future<NexaVoiceController> voice({bool callAudio = false}) async {
    transport = _GatedTransport();
    provisioner = MockVoiceProvisioner();
    speakerGates = [];
    holdSpeaker = false;
    final client = await StarSphere.initialize(
      config: testConfig(),
      auth: MockAuthProvider(),
      overrides: NexaOverrides(
        chatTransport: fastMock(),
        voiceTransport: transport,
        voiceProvisioner: provisioner,
        permissionHandler: _Allow(),
        callAudio: callAudio
            ? NexaCallAudio(
                platform: _AudioPlatform(),
                setSpeaker: (_) async {
                  if (!holdSpeaker) return;
                  final gate = Completer<void>();
                  speakerGates.add(gate);
                  await gate.future;
                },
                readProcessing: () async => const {},
                pollInterval: const Duration(hours: 1),
              )
            : null,
      ),
    );
    addTearDown(client.dispose);
    return client.voice;
  }

  List<String> joined() =>
      transport.inner.grants.map((g) => g.voiceSessionId).toList();

  Future<void> listening(NexaVoiceController v) => waitFor(
    () => v.state.value.phase == VoiceState.listening,
    reason: 'listening',
  );

  test('ended and restarted while the old event subscription is being '
      'cancelled: the old start does not listen or join', () async {
    final v = await voice();
    await v.start();
    await listening(v);
    await v.end();
    expect(joined(), ['vs_mock_1']);

    // The second start stops at the cancel of the first call's
    // subscription.
    transport.cancelGate = Completer<void>();
    await v.start();
    await waitFor(() => transport.cancelsWaiting == 1, reason: 'cancel held');
    await v.end();
    await v.start();
    await settle();
    expect(joined(), ['vs_mock_1'], reason: 'nothing joined while held');

    transport.cancelGate!.complete();
    await listening(v);
    await settle();
    expect(joined(), ['vs_mock_1', 'vs_mock_3']);
    expect(
      transport.listeners,
      1,
      reason: 'room events reach the controller once',
    );
    expect(provisioner.ended, containsAll(['vs_mock_1', 'vs_mock_2']));
    expect(provisioner.ended, isNot(contains('vs_mock_3')));
    expect(v.state.value.error, isNull);
  });

  test('ended and restarted during the call-audio setup: the old start '
      'does not join', () async {
    final v = await voice(callAudio: true);
    holdSpeaker = true;
    await v.start();
    await waitFor(() => speakerGates.length == 1, reason: 'audio setup held');
    holdSpeaker = false;
    await v.end();
    await v.start();
    await listening(v);
    expect(joined(), ['vs_mock_2']);

    speakerGates.single.complete();
    await settle();
    expect(joined(), ['vs_mock_2'], reason: 'the stale grant is not joined');
    expect(v.state.value.phase, VoiceState.listening);
    expect(v.state.value.error, isNull);
    expect(provisioner.ended, ['vs_mock_1']);
  });

  test('ended and restarted during the room join: the old join does not '
      'start the new call\'s microphone', () async {
    final v = await voice();
    transport.holdConnect = true;
    await v.start();
    await waitFor(() => transport.connectGates.length == 1, reason: 'join 1');
    await v.end();
    await v.start();
    await waitFor(() => transport.connectGates.length == 2, reason: 'join 2');
    expect(v.state.value.phase, VoiceState.connecting);

    transport.connectGates[0].complete();
    await settle();
    expect(
      transport.inner.microphoneCalls,
      isEmpty,
      reason: 'the new call has no room yet',
    );
    expect(v.state.value.phase, VoiceState.connecting);

    transport.connectGates[1].complete();
    await listening(v);
    expect(joined(), ['vs_mock_2']);
    expect(provisioner.ended, ['vs_mock_1']);
    expect(v.state.value.error, isNull);
  });
}
