// The Android in-call foreground service bridge: a call holds the service,
// its failures and the "End call" action. Channels are mocked (no device).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/assistant/device_assistant.dart';
import 'package:nexa_example/host_auth_provider.dart';
import 'package:nexa_example/main.dart';
import 'package:star_sphere_assistant/star_sphere_assistant.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

void main() {
  const methods = MethodChannel('nexa_assistant/methods');
  const events = EventChannel('nexa_assistant/events');
  late List<String> calls;
  late Map<String, Object?> replies;
  late void Function(Map<String, Object?>) push;

  Future<(StarSphereClient, DeviceAssistant)> setUpApp(
    WidgetTester tester,
  ) async {
    calls = [];
    replies = {};
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(methods, (call) async {
      calls.add(call.method);
      return replies[call.method];
    });
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(
        onListen: (_, sink) {
          push = sink.success;
        },
      ),
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(methods, null);
      messenger.setMockStreamHandler(events, null);
    });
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
        voiceTransport: MockRealtimeVoiceTransport(),
        voiceProvisioner: MockVoiceProvisioner(),
        permissionHandler: const _AllowAll(),
      ),
    );
    addTearDown(client.dispose);
    final device = DeviceAssistant(
      client: client,
      plugin: NexaAssistant(supported: true),
    );
    addTearDown(device.dispose);
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    return (client, device);
  }

  Widget app(StarSphereClient client, DeviceAssistant device) => ExampleApp(
    client: client,
    auth: HostAuthProvider(
      hostBackendUri: Uri.parse('http://localhost:1'),
      applicationId: 'app_test',
    ),
    device: device,
  );

  /// Starts a call the way the user does: the composer's voice button.
  Future<void> startCall(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('nexa_composer_voice')));
    await tester.pump();
  }

  /// Live voice animates continuously: pump frames instead of settling.
  Future<void> frames(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('a call holds the call service and releases it at the end', (
    tester,
  ) async {
    final (client, device) = await setUpApp(tester);
    replies['callStarted'] = {'ok': true};
    await tester.pumpWidget(app(client, device));
    await device.start();
    await tester.pumpAndSettle();

    await startCall(tester);
    await frames(tester);
    expect(calls.where((c) => c == 'callStarted'), hasLength(1));
    expect(device.callServiceHeld.value, isTrue);

    await tester.tap(find.byKey(const Key('live_voice_close')));
    await frames(tester);
    expect(calls.where((c) => c == 'callEnded'), hasLength(1));
    expect(device.callServiceHeld.value, isFalse);
  });

  testWidgets('the call is held in the background only by the call service', (
    tester,
  ) async {
    final (client, device) = await setUpApp(tester);
    replies['callStarted'] = {'ok': false, 'reason': 'fgs_blocked'};
    await tester.pumpWidget(app(client, device));
    await device.start();
    await tester.pumpAndSettle();
    final held = client.voice.keepAliveInBackground!;
    expect(held(), isFalse);

    // Events of the removed assistant panel no longer hold anything.
    push({'type': 'surface', 'surface': 'panel', 'reason': 'assist'});
    await frames(tester);
    expect(held(), isFalse);

    device.callServiceHeld.value = true;
    expect(held(), isTrue);
  });

  testWidgets('a blocked call service leaves the call running unheld', (
    tester,
  ) async {
    final (client, device) = await setUpApp(tester);
    replies['callStarted'] = {'ok': false, 'reason': 'fgs_blocked'};
    await tester.pumpWidget(app(client, device));
    await device.start();
    await tester.pumpAndSettle();

    await startCall(tester);
    await frames(tester);
    expect(find.byKey(const Key('live_voice_view')), findsOneWidget);
    expect(device.callServiceHeld.value, isFalse);
  });

  testWidgets('VOICE-02: a call service that failed to start is not held', (
    tester,
  ) async {
    final (client, device) = await setUpApp(tester);
    replies['callStarted'] = {'ok': true};
    await tester.pumpWidget(app(client, device));
    await device.start();
    await tester.pumpAndSettle();
    await startCall(tester);
    await frames(tester);
    expect(device.callServiceHeld.value, isTrue);
    final held = client.voice.keepAliveInBackground!;
    expect(held(), isTrue);

    // The start intent was accepted, then startForeground failed inside
    // the service: it stopped itself and says so.
    push({'type': 'call', 'event': 'start_failed', 'reason': 'start_failed'});
    await frames(tester);
    expect(device.callServiceHeld.value, isFalse);
    expect(held(), isFalse, reason: 'the 25 s background end applies again');
    expect(client.voice.state.value.isActive, isTrue, reason: 'call goes on');
    await client.voice.end();
    await frames(tester);
  });

  testWidgets('VOICE-03: without the microphone permission the call service '
      'waits and is started on a later state change', (tester) async {
    final (client, device) = await setUpApp(tester);
    replies['callStarted'] = {'ok': false, 'reason': 'permission_denied'};
    await tester.pumpWidget(app(client, device));
    await device.start();
    await tester.pumpAndSettle();
    await startCall(tester);
    await frames(tester);
    expect(client.voice.state.value.isActive, isTrue);
    expect(device.callServiceHeld.value, isFalse);
    final before = calls.where((c) => c == 'callStarted').length;

    // The permission is granted now; the next change of the call's state
    // asks again.
    replies['callStarted'] = {'ok': true};
    await client.voice.toggleMute();
    await frames(tester);
    expect(calls.where((c) => c == 'callStarted').length, before + 1);
    expect(device.callServiceHeld.value, isTrue);

    // Held: later state changes do not ask again.
    await client.voice.toggleMute();
    await frames(tester);
    expect(calls.where((c) => c == 'callStarted').length, before + 1);
    await client.voice.end();
    await frames(tester);
    expect(device.callServiceHeld.value, isFalse);
  });

  testWidgets('VOICE-03: a refusal for another reason is not asked again', (
    tester,
  ) async {
    final (client, device) = await setUpApp(tester);
    replies['callStarted'] = {'ok': false, 'reason': 'fgs_blocked'};
    await tester.pumpWidget(app(client, device));
    await device.start();
    await tester.pumpAndSettle();
    await startCall(tester);
    await frames(tester);
    await client.voice.toggleMute();
    await frames(tester);
    expect(calls.where((c) => c == 'callStarted'), hasLength(1));
    await client.voice.end();
    await frames(tester);
  });

  testWidgets('End call in the notification ends the call', (tester) async {
    final (client, device) = await setUpApp(tester);
    replies['callStarted'] = {'ok': true};
    await tester.pumpWidget(app(client, device));
    await device.start();
    await tester.pumpAndSettle();
    await startCall(tester);
    await frames(tester);
    expect(client.voice.state.value.isActive, isTrue);

    push({'type': 'call', 'event': 'end_requested', 'reason': 'notification'});
    await frames(tester);
    expect(client.voice.state.value.isActive, isFalse);
  });
}

final class _AllowAll implements NexaPermissionHandler {
  const _AllowAll();
  @override
  Future<bool> request(NexaPermission permission) async => true;
}
