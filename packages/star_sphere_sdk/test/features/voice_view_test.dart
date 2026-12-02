import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

import '../helpers.dart';

final class _Grant implements NexaPermissionHandler {
  @override
  Future<bool> request(NexaPermission permission) async => true;
}

void main() {
  late StarSphereClient client;
  late MockRealtimeVoiceTransport transport;

  setUp(() async {
    transport = MockRealtimeVoiceTransport();
    client = await StarSphere.initialize(
      config: testConfig().copyWith(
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
          grantedCapabilities: const {
            NexaCapability.textChat,
            NexaCapability.liveVoice,
          },
        ),
        voiceTransport: transport,
        voiceProvisioner: MockVoiceProvisioner(),
        permissionHandler: _Grant(),
      ),
    );
  });

  tearDown(() => client.dispose());

  Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('a running tool shows "Working on it" with its title, then '
      'the normal state again', (tester) async {
    await tester.pumpWidget(host(client.voiceView()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('nexa_voice_start')));
    await tester.pumpAndSettle();
    expect(find.text('Listening'), findsOneWidget);

    transport.emit(
      const RealtimeToolEvent('tool_call_requested', {
        'tool_call_id': 'tc_1',
        'tool': StarSphereTools.webSearch,
        'side': 'server',
        'status': 'running',
      }),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final label = tester.widget<Text>(
      find.byKey(const Key('nexa_voice_state_label')),
    );
    expect(label.data, startsWith('Working on it'));

    transport.emit(
      const RealtimeToolEvent('tool_call_completed', {
        'tool_call_id': 'tc_1',
        'tool': StarSphereTools.webSearch,
        'side': 'server',
        'status': 'succeeded',
      }),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Listening'), findsOneWidget);

    await client.voice.end();
    await tester.pumpAndSettle();
  });

  testWidgets('coming back from a reconnect is announced once', (tester) async {
    await tester.pumpWidget(host(client.voiceView()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('nexa_voice_start')));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Reconnected'), findsNothing);

    await transport.simulateDrop(reconnect: false);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Reconnecting…'), findsOneWidget);
    expect(find.bySemanticsLabel('Reconnected'), findsNothing);

    transport.emit(const RealtimeConnected());
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.bySemanticsLabel('Reconnected'), findsOneWidget);

    // The notice goes away by itself.
    await tester.pump(const Duration(seconds: 5));
    expect(find.bySemanticsLabel('Reconnected'), findsNothing);

    await client.voice.end();
    await tester.pumpAndSettle();
  });

  testWidgets('embedded capsule: start → listening → turn → mute → end', (
    tester,
  ) async {
    var ended = 0;
    await tester.pumpWidget(host(client.voiceView(onEnded: () => ended++)));
    await tester.pumpAndSettle();
    expect(find.text('Ready'), findsOneWidget);
    await tester.tap(find.byKey(const Key('nexa_voice_start')));
    await tester.pumpAndSettle();
    expect(find.text('Listening'), findsOneWidget);
    expect(find.byKey(const Key('nexa_voice_mute')), findsOneWidget);

    await transport.scriptedTurn(userText: 'hi', assistantText: 'Hello!');
    await tester.pumpAndSettle();
    expect(find.text('hi'), findsOneWidget);
    expect(find.text('Hello!'), findsOneWidget);

    await tester.tap(find.byKey(const Key('nexa_voice_mute')));
    await tester.pumpAndSettle();
    expect(find.text('Muted'), findsOneWidget);
    // Mute sends silence; the track stays published (owner 2026-11-26).
    expect(transport.isMicrophoneSilenced, isTrue);

    await tester.tap(find.byKey(const Key('nexa_voice_end')));
    await tester.pumpAndSettle();
    expect(find.text('Call ended'), findsOneWidget);
    expect(ended, 1);
    expect(find.byKey(const Key('nexa_voice_start')), findsOneWidget);
  });

  testWidgets('Arabic + dark theme at runtime inside the capsule', (
    tester,
  ) async {
    // NexaThemeMode applies to the built-in theme; with the default
    // (host) source the host's MaterialApp decides light/dark.
    client.setThemeSource(NexaThemeSource.builtIn);
    await tester.pumpWidget(host(client.voiceView()));
    await tester.pumpAndSettle();
    client
      ..setLanguage('ar')
      ..setThemeMode(NexaThemeMode.dark);
    await tester.pumpAndSettle();
    expect(find.text('جاهز'), findsOneWidget);
    final ctx = tester.element(find.byType(NexaVoiceCapsule));
    expect(Directionality.of(ctx), TextDirection.rtl);
    expect(Theme.of(ctx).brightness, Brightness.dark);
  });

  testWidgets('autoStart begins the call; unmounting keeps the controller', (
    tester,
  ) async {
    await tester.pumpWidget(host(client.voiceView(autoStart: true)));
    await tester.pumpAndSettle();
    expect(client.voice.state.value.phase, VoiceState.listening);
    await tester.pumpWidget(host(const SizedBox()));
    await tester.pumpAndSettle();
    expect(
      client.voice.state.value.phase,
      VoiceState.listening,
      reason: 'the host decides when to end',
    );
    await client.voice.end();
    await tester.pumpAndSettle();
    expect(client.voice.state.value.phase, VoiceState.ended);
  });

  testWidgets('a failed reply shows a short note, the call stays; speaking '
      'again clears it', (tester) async {
    await tester.pumpWidget(host(client.voiceView()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('nexa_voice_start')));
    await tester.pumpAndSettle();
    expect(find.text('Listening'), findsOneWidget);

    transport.emit(
      const RealtimeAgentError(
        code: 'llm_error',
        component: 'llm',
        retryable: false,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nexa_voice_agent_issue')), findsOneWidget);
    expect(client.voice.state.value.isActive, isTrue);
    expect(find.text('Listening'), findsOneWidget);

    transport.emit(const RealtimeUserSpeechStarted());
    // The speaking orb animates continuously: pump frames, do not settle.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(const Key('nexa_voice_agent_issue')), findsNothing);
    await client.voice.end();
    await tester.pumpAndSettle();
  });
}
