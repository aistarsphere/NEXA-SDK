// Settings → voice call configuration: only server values, "Unknown" for
// anything missing, cleared for a new call.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_core/testing.dart';
import 'package:nexa_example/assistant/voice_config_section.dart';
import 'package:nexa_sdk/nexa_sdk.dart';

final class _AllowAll implements NexaPermissionHandler {
  const _AllowAll();
  @override
  Future<bool> request(NexaPermission permission) async => true;
}

void main() {
  testWidgets('shows the server values, Unknown for missing ones, the read '
      'time in UTC; empty before any call', (tester) async {
    final provisioner = MockVoiceProvisioner()
      ..grantConfig = const VoiceEffectiveConfig(
        configuration: VoiceConfigProfile(
          name: 'Platform default',
          version: 28,
        ),
        llm: VoiceModelChoice(
          provider: 'openrouter',
          model: 'anthropic/claude-haiku-5.5',
        ),
        tts: VoiceModelChoice(provider: 'openrouter', voice: 'Leda'),
        isolation: VoiceIsolationConfig(mode: 'hush'),
      );
    final client = await Nexa.initialize(
      config: NexaConfig(
        applicationId: 'app_test',
        gatewayBaseUri: Uri.parse('http://localhost'),
        environment: NexaEnvironment.development,
      ),
      auth: MockAuthProvider(),
      overrides: NexaOverrides(
        chatTransport: MockChatTransport(
          tokenDelay: Duration.zero,
          thinkDelay: Duration.zero,
        ),
        voiceTransport: MockRealtimeVoiceTransport(),
        voiceProvisioner: provisioner,
        permissionHandler: const _AllowAll(),
      ),
      voiceOptions: const NexaVoiceOptions(
        configRereadDelay: Duration(hours: 1),
      ),
    );
    addTearDown(client.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: VoiceConfigSection(voice: client.voice)),
      ),
    );
    expect(find.byKey(const Key('settings_voice_config_none')), findsOneWidget);

    await tester.runAsync(client.voice.start);
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(find.byKey(const Key('settings_voice_config')), findsOneWidget);
    expect(find.text('vs_mock_1'), findsOneWidget);
    expect(find.text('Platform default · version 28'), findsOneWidget);
    expect(
      find.text('openrouter · anthropic/claude-haiku-5.5'),
      findsOneWidget,
    );
    expect(find.text('Leda'), findsOneWidget);
    expect(find.text('openrouter · Unknown'), findsOneWidget, reason: 'TTS');
    expect(find.text('Unknown'), findsOneWidget, reason: 'speech recognition');
    expect(find.text('hush · Unknown'), findsOneWidget, reason: 'isolation');
    expect(find.textContaining(' UTC'), findsOneWidget);
    await tester.runAsync(client.voice.end);
  });
}
