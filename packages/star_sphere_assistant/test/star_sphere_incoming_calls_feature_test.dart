// Incoming AI calls as one SDK feature: Answer opens the call screen and the
// call answers the invitation once; the lock state reaches the call; an
// answer whose call never starts is ended. Channels mocked, no device.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

  /// A native event, delivered in real time, then a frame.
  Future<void> deliver(WidgetTester tester, Map<String, Object?> event) async {
    push(event);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump();
  }

  StarSphereIncomingCallsFeature feature({Duration? timeout}) {
    final f = StarSphereIncomingCallsFeature(
      client: client,
      assistant: NexaAssistant(incomingCallsSupported: true, supported: false),
      answerStartTimeout: timeout ?? const Duration(seconds: 45),
    );
    addTearDown(f.dispose);
    return f;
  }

  test('Answer starts the call at once (it answers the invitation, once); '
      'the call screen opens and joins it; a later call is ordinary', () async {
    final opened = <String?>[];
    final f = feature()..openCall = opened.add;
    replies['callScreen.state'] = {
      'type': 'device',
      'event': 'lock',
      'locked': true,
      'over_lock': false,
    };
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
    await waitFor(() => opened.isNotEmpty, 'screen opened');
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

  test('the call starts with the app in the background (iOS: the user '
      'stays on the system call screen)', () async {
    WidgetsBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.paused,
    );
    final opened = <String?>[];
    final f = feature()..openCall = opened.add;
    await f.start();
    push({
      'type': 'incoming_call',
      'event': 'answered',
      'call_id': 'call_BG',
      'conversation_id': 'conv_bg',
    });
    await waitFor(
      () => client.voice.state.value.phase == VoiceState.listening,
      'call live in the background',
    );
    expect(provisioner.invitationIds, ['call_BG']);
    expect(opened, isEmpty, reason: 'the screen waits for the app');
    // The user opens the app (iOS: from the call screen's app button).
    for (final s in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      WidgetsBinding.instance.handleAppLifecycleStateChanged(s);
    }
    await waitFor(() => opened.isNotEmpty, 'screen joins at resume');
    expect(opened, ['conv_bg']);
    expect(provisioner.invitationIds, ['call_BG'], reason: 'one call only');
    await client.voice.end();
  });

  test('an answered call whose start fails is ended', () async {
    provisioner.failCreateWith = Exception('no voice');
    final f = feature(timeout: const Duration(milliseconds: 100))
      ..openCall = (_) {};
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

  testWidgets('over the lock screen only the call controls show; the app '
      'comes back at the unlock', (tester) async {
    final f = feature()..openCall = (_) {};
    await tester.runAsync(f.start);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: NexaLocalizations.localizationsDelegates,
        supportedLocales: NexaLocalizations.supportedLocales,
        builder: (context, child) =>
            StarSphereLockedCallGate(calls: f, child: child!),
        home: const Scaffold(body: Text('private chat')),
      ),
    );
    expect(find.text('private chat'), findsOneWidget);

    replies['callScreen.state'] = {
      'type': 'device',
      'event': 'lock',
      'locked': true,
      'over_lock': true,
    };
    await deliver(tester, {
      'type': 'incoming_call',
      'event': 'answered',
      'call_id': 'call_L',
      'conversation_id': 'conv_L',
      'over_lock': true,
    });
    expect(find.byKey(const Key('star_sphere_locked_call')), findsOneWidget);
    expect(find.text('private chat'), findsNothing);
    expect(client.voice.deviceLocked, isTrue);
    // Design "Locked call": the call's top bar with a "Locked" badge (no
    // way back to the chat) and the call's time.
    expect(
      find.byKey(const Key('star_sphere_call_top_bar_locked')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('star_sphere_call_top_bar_chat')),
      findsNothing,
    );
    expect(find.textContaining('Call · '), findsOneWidget);

    await tester.tap(find.byKey(const Key('star_sphere_locked_call_unlock')));
    expect(calls.map((c) => c.method), contains('callScreen.requestUnlock'));
    calls.clear();
    // The badge asks for the unlock too.
    await tester.tap(find.byKey(const Key('star_sphere_call_top_bar_locked')));
    expect(calls.map((c) => c.method), contains('callScreen.requestUnlock'));

    // Unlocked: the system reports it, the app is shown again.
    await deliver(tester, {
      'type': 'device',
      'event': 'lock',
      'locked': false,
      'over_lock': false,
    });
    expect(find.byKey(const Key('star_sphere_locked_call')), findsNothing);
    expect(find.text('private chat'), findsOneWidget);
    expect(client.voice.deviceLocked, isFalse);
    // The answer started the call: end it.
    await tester.runAsync(() => client.voice.end());
    await tester.pump(const Duration(seconds: 2));
  });

  Future<void> pumpGate(
    WidgetTester tester,
    StarSphereIncomingCallsFeature f,
  ) => tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: NexaLocalizations.localizationsDelegates,
      supportedLocales: NexaLocalizations.supportedLocales,
      builder: (context, child) =>
          StarSphereLockedCallGate(calls: f, child: child!),
      home: const Scaffold(body: Text('private chat')),
    ),
  );

  testWidgets('a ringing call shows the app\'s own ringing screen; Answer '
      'answers it natively and the screen goes', (tester) async {
    final f = feature()..openCall = (_) {};
    replies['incomingCalls.answer'] = true;
    await tester.runAsync(f.start);
    await pumpGate(tester, f);
    await deliver(tester, {
      'type': 'incoming_call',
      'event': 'ringing',
      'call_id': 'call_R',
      'conversation_id': 'conv_R',
      'caller_name': 'AMEER',
    });
    expect(find.byKey(const Key('star_sphere_ringing_call')), findsOneWidget);
    expect(find.text('AMEER'), findsOneWidget);
    expect(find.text('Incoming call'), findsOneWidget);
    expect(find.text('private chat'), findsNothing);

    await tester.tap(find.byKey(const Key('star_sphere_ringing_answer')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump();
    final answer = calls.lastWhere((c) => c.method == 'incomingCalls.answer');
    expect((answer.arguments as Map)['callId'], 'call_R');
    expect(find.byKey(const Key('star_sphere_ringing_call')), findsNothing);
  });

  testWidgets('Decline declines natively; a call already ringing when the app '
      'opens is shown; a cancel removes the screen', (tester) async {
    replies['incomingCalls.ringing'] = {
      'type': 'incoming_call',
      'event': 'ringing',
      'call_id': 'call_S',
      'caller_name': 'AMEER',
    };
    final f = feature()..openCall = (_) {};
    await tester.runAsync(f.start);
    await pumpGate(tester, f);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump();
    expect(find.byKey(const Key('star_sphere_ringing_call')), findsOneWidget);
    await tester.tap(find.byKey(const Key('star_sphere_ringing_decline')));
    await tester.pump();
    expect(calls.map((c) => c.method), contains('incomingCalls.decline'));
    expect(find.text('private chat'), findsOneWidget);

    await deliver(tester, {
      'type': 'incoming_call',
      'event': 'ringing',
      'call_id': 'call_T',
      'caller_name': 'AMEER',
    });
    expect(find.byKey(const Key('star_sphere_ringing_call')), findsOneWidget);
    await deliver(tester, {
      'type': 'incoming_call',
      'event': 'cancelled',
      'call_id': 'call_T',
    });
    expect(find.byKey(const Key('star_sphere_ringing_call')), findsNothing);
  });
}
