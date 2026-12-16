// Incoming AI calls as one SDK feature: Answer opens the call screen and the
// call answers the invitation once; the lock state reaches the call; an
// answer whose call never starts is ended. Channels mocked, no device.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_assistant/star_sphere_assistant.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

final class _Allow implements NexaPermissionHandler {
  @override
  Future<bool> request(NexaPermission permission) async => true;
}

Future<void> waitFor(bool Function() ok, String reason) async {
  final end = DateTime.now().add(const Duration(seconds: 10));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('timed out: $reason');
    // Plain tests draw no frames: run the post-frame callbacks by hand.
    WidgetsBinding.instance
      ..handleBeginFrame(null)
      ..handleDrawFrame();
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const methods = MethodChannel('nexa_assistant/methods');
  const events = EventChannel('nexa_assistant/events');
  late List<MethodCall> calls;
  late Map<String, Object?> replies;
  late void Function(Map<String, Object?>) push;
  late MockVoiceProvisioner provisioner;
  late StarSphereClient client;

  setUp(() async {
    // The app is in front (an answer opens only then).
    WidgetsBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    calls = [];
    replies = {};
    provisioner = MockVoiceProvisioner();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(methods, (call) async {
      calls.add(call);
      return replies[call.method];
    });
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(onListen: (_, sink) => push = sink.success),
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(methods, null);
      messenger.setMockStreamHandler(events, null);
    });
    client = await StarSphere.initialize(
      config: StarSphereConfig(
        applicationId: 'app_test',
        gatewayBaseUri: Uri.parse('http://localhost:1'),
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
        voiceProvisioner: provisioner,
        permissionHandler: _Allow(),
      ),
    );
    addTearDown(client.dispose);
  });

  StarSphereIncomingCallsFeature feature({Duration? timeout}) {
    final f = StarSphereIncomingCallsFeature(
      client: client,
      assistant: NexaAssistant(incomingCallsSupported: true, supported: false),
      answerStartTimeout: timeout ?? const Duration(seconds: 45),
    );
    addTearDown(f.dispose);
    return f;
  }

  test('Answer: the call screen opens and its call answers the invitation, '
      'once; a later call is ordinary', () async {
    final opened = <String?>[];
    final f = feature()
      ..openCall = (conversationId) {
        opened.add(conversationId);
        unawaited(client.voice.start()); // the call screen starts the call
      };
    replies['device.locked'] = true;
    await f.start();
    push({
      'type': 'incoming_call',
      'event': 'answered',
      'call_id': 'call_A',
      'conversation_id': 'conv_1',
    });
    await waitFor(
      () => client.voice.state.value.phase == VoiceState.listening,
      'call live',
    );
    expect(opened, ['conv_1']);
    expect(provisioner.invitationIds, ['call_A']);
    expect(client.voice.deviceLocked, isTrue);

    await client.voice.end();
    await waitFor(() => !client.voice.state.value.isActive, 'ended');
    // The answered call is reported over to the native side.
    await waitFor(
      () => calls.any((c) => c.method == 'incomingCalls.ended'),
      'native ended',
    );
    await client.voice.start();
    await waitFor(
      () => client.voice.state.value.phase == VoiceState.listening,
      'second call',
    );
    expect(provisioner.invitationIds, ['call_A', null]);
    await client.voice.end();
  });

  test('an answer while a call runs shows that call, no invitation', () async {
    final opened = <String?>[];
    final f = feature()..openCall = opened.add;
    await f.start();
    await client.voice.start();
    await waitFor(() => client.voice.state.value.isActive, 'call live');
    push({
      'type': 'incoming_call',
      'event': 'answered',
      'call_id': 'call_B',
      'conversation_id': 'conv_2',
    });
    await waitFor(() => opened.isNotEmpty, 'opened');
    expect(client.voice.incomingInvitation, isNull);
    await client.voice.end();
  });

  test('an answered call that never starts is ended', () async {
    final f = feature(timeout: const Duration(milliseconds: 100))
      ..openCall = (_) {}; // the screen never starts the call
    await f.start();
    push({'type': 'incoming_call', 'event': 'answered', 'call_id': 'call_C'});
    await waitFor(
      () => calls.any(
        (c) =>
            c.method == 'incomingCalls.ended' &&
            (c.arguments as Map)['callId'] == 'call_C',
      ),
      'guard ended it',
    );
  });

  test('an answer before the app set openCall waits for it', () async {
    final f = feature();
    replies['incomingCalls.takeAnswered'] = {
      'type': 'incoming_call',
      'event': 'answered',
      'call_id': 'call_D',
      'conversation_id': 'conv_4',
    };
    await f.start();
    final opened = <String?>[];
    f.openCall = opened.add;
    await waitFor(() => opened.isNotEmpty, 'opened after set');
    expect(opened, ['conv_4']);
  });
}
