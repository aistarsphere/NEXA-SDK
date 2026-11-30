// The debug-build call audio panel (manual test sheet T1–T6).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/dev/call_audio_debug.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

final class _Allow implements NexaPermissionHandler {
  const _Allow();
  @override
  Future<bool> request(NexaPermission permission) async => true;
}

final class _Platform implements NexaCallAudioPlatform {
  @override
  Future<Map<String, Object?>?> state() async => {
    'platform': 'android',
    'mode': 'in_communication',
    'route': 'earpiece',
    'phoneCall': false,
    'bluetoothPresent': false,
    'bluetoothPermissionNeeded': false,
    'capture': {
      'source': 'voice_communication',
      'silenced': 'false',
      'recorders': 1,
      'client_fx': 'aec,ns',
      'device_fx': 'none',
      'vol': 4,
      'vol_max': 7,
    },
  };
  @override
  Future<String?> reassertCommunicationMode() async => 'in_communication';
  @override
  Future<bool> acquireFocus() async => true;
  @override
  Future<void> releaseFocus() async {}
}

void main() {
  testWidgets('hidden outside a call; during a call shows mode, route, '
      'mute and the server counters', (tester) async {
    final transport = MockRealtimeVoiceTransport();
    final client = await StarSphere.initialize(
      config: StarSphereConfig(
        applicationId: 'app_test',
        gatewayBaseUri: Uri.parse('http://localhost'),
        environment: NexaEnvironment.development,
        requestedCapabilities: const {
          NexaCapability.textChat,
          NexaCapability.liveVoice,
        },
      ),
      auth: MockAuthProvider(),
      overrides: NexaOverrides(
        chatTransport: MockChatTransport(
          tokenDelay: Duration.zero,
          thinkDelay: Duration.zero,
        ),
        voiceTransport: transport,
        voiceProvisioner: MockVoiceProvisioner(),
        permissionHandler: const _Allow(),
        callAudio: NexaCallAudio(
          platform: _Platform(),
          setSpeaker: (_) async {},
          readProcessing: () async => {
            'aec': 'platform',
            'ns': 'platform',
            'agc': 'software',
            'aec_req': 'auto',
            'aec_sw': '00',
            'aec_pf': '111',
          },
          pollInterval: const Duration(hours: 1),
        ),
      ),
    );
    addTearDown(client.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: CallAudioDebugOverlay(
          voice: client.voice,
          child: const Scaffold(body: SizedBox.expand()),
        ),
      ),
    );
    expect(find.byKey(const Key('call_audio_debug')), findsNothing);

    await tester.runAsync(() async {
      await client.voice.start();
      for (
        var i = 0;
        i < 100 && client.voice.state.value.phase != VoiceState.listening;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await client.voice.callAudio!.afterConnect();
      transport.emit(const RealtimeInterrupted());
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump();
    expect(find.byKey(const Key('call_audio_debug')), findsOneWidget);
    expect(find.text('mode (actual): in_communication'), findsOneWidget);
    expect(find.text('route: earpiece'), findsOneWidget);
    expect(
      find.text('AEC / NS / AGC: platform / platform / software'),
      findsOneWidget,
    );
    expect(find.text('AEC req·sw·pf: auto·00·111'), findsOneWidget);
    expect(
      find.text('capture source: voice_communication · recorders 1'),
      findsOneWidget,
    );
    expect(find.text('effects client / device: aec,ns / none'), findsOneWidget);
    expect(find.text('call volume: 4 / 7'), findsOneWidget);
    expect(find.text('processing choice: policy (default)'), findsOneWidget);
    // The A/B switch cycles the development override.
    addTearDown(() => NexaAudioProcessingPolicy.devOverride.value = null);
    expect(
      find.byKey(const Key('call_audio_debug_switch_aec')),
      findsOneWidget,
    );
    cycleAudioProcessingOverride(); // the switch's action
    await tester.pump();
    await tester.pump();
    expect(find.text('processing choice: software'), findsOneWidget);
    cycleAudioProcessingOverride(); // platform
    cycleAudioProcessingOverride(); // automatic
    cycleAudioProcessingOverride(); // off (control run)
    cycleAudioProcessingOverride(); // back to the policy
    expect(NexaAudioProcessingPolicy.devOverride.value, isNull);
    expect(find.text('muted (user): false'), findsOneWidget);
    expect(find.text('interruptions (server): 1'), findsOneWidget);

    await tester.tap(find.byKey(const Key('call_audio_debug')));
    await tester.pump();
    expect(find.text('audio debug'), findsOneWidget);
    await tester.runAsync(() => client.voice.end());
  });
}
