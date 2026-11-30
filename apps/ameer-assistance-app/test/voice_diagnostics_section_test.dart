// Settings → Voice call → Diagnostics: shows the effective configuration
// exactly as reported, "Unknown" for every missing value, en + ar (RTL),
// copy to clipboard, refresh on demand.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/assistant/voice/voice_diagnostics_section.dart';
import 'package:nexa_example/main.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

const _rows = 19;

final _full = VoiceEffectiveConfig(
  voiceSessionId: 'vs_1',
  source: 'global_profile',
  configuration: VoiceConfigurationRef(
    profileCode: 'platform-default',
    profileName: 'Platform default',
    version: 7,
    activatedAt: DateTime.utc(2026, 11, 20, 10),
  ),
  stt: const VoiceModelRef(provider: 'deepgram', model: 'nova-3'),
  llm: const VoiceModelRef(provider: 'openai', model: 'gpt-4.1-mini'),
  tts: const VoiceTtsRef(provider: 'elevenlabs', model: 'flash', voice: 'Sara'),
  isolation: const VoiceIsolationConfig(
    mode: 'krisp_bvc',
    enabled: true,
    runtime: VoiceIsolationRuntime(
      state: VoiceIsolationRuntimeState.bypassed,
      detail: 'cpu budget',
    ),
  ),
  resolvedAt: DateTime.utc(2026, 11, 25, 9),
);

Widget _app(
  NexaVoiceEffectiveConfigState state, {
  String lang = 'en',
  Future<void> Function()? onRefresh,
}) => MaterialApp(
  locale: Locale(lang),
  supportedLocales: NexaLocale.supported,
  localizationsDelegates: NexaLocale.delegates,
  home: Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: VoiceDiagnosticsSection(
        state: ValueNotifier(state),
        onRefresh: onRefresh,
      ),
    ),
  ),
);

void main() {
  const allNull = NexaVoiceEffectiveConfigState(
    status: NexaEffectiveConfigStatus.available,
    voiceSessionId: 'vs_1',
    config: VoiceEffectiveConfig(voiceSessionId: 'vs_1'),
  );

  testWidgets('all-null configuration: every missing value shows Unknown', (
    tester,
  ) async {
    await tester.pumpWidget(_app(allNull));
    // Every row but the session id.
    expect(find.text('Unknown'), findsNWidgets(_rows - 1));
    expect(find.text('vs_1'), findsOneWidget);
    expect(
      find.text('As reported by the service for this call.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Arabic: RTL labels, Unknown in Arabic, values stay LTR, no '
      'overflow on a narrow phone', (tester) async {
    tester.view.physicalSize = const Size(320, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(allNull, lang: 'ar'));
    expect(find.text('غير معروف'), findsNWidgets(_rows - 1));
    expect(find.text('معرّف الجلسة'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.text('معرّف الجلسة'))),
      TextDirection.rtl,
    );
    final value = tester.widget<SelectableText>(
      find.widgetWithText(SelectableText, 'vs_1'),
    );
    expect(value.textDirection, TextDirection.ltr);
    expect(tester.takeException(), isNull);
  });

  testWidgets('full configuration is shown verbatim', (tester) async {
    await tester.pumpWidget(
      _app(
        NexaVoiceEffectiveConfigState(
          status: NexaEffectiveConfigStatus.available,
          voiceSessionId: 'vs_1',
          config: _full,
          fetchedAt: DateTime.utc(2026, 11, 25, 9, 0, 6),
        ),
      ),
    );
    for (final v in [
      'Platform default',
      'platform-default',
      '7',
      'global_profile',
      'deepgram',
      'nova-3',
      'openai',
      'gpt-4.1-mini',
      'elevenlabs',
      'flash',
      'Sara',
      'krisp_bvc',
      'Yes',
      'Bypassed',
      'cpu budget',
      '2026-11-25T09:00:00.000Z',
      '2026-11-25T09:00:06.000Z',
    ]) {
      expect(find.text(v), findsOneWidget, reason: v);
    }
    expect(find.text('Unknown'), findsNothing);
  });

  testWidgets('no call yet: explains, nothing to refresh', (tester) async {
    await tester.pumpWidget(
      _app(const NexaVoiceEffectiveConfigState(), onRefresh: () async {}),
    );
    expect(
      find.text('No call yet. Start a call to see its configuration.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('voice_diagnostics_refresh')), findsNothing);
    expect(find.text('Unknown'), findsNWidgets(_rows));
  });

  testWidgets('unavailable shows the reason; last known values stay', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        NexaVoiceEffectiveConfigState(
          status: NexaEffectiveConfigStatus.unavailable,
          voiceSessionId: 'vs_1',
          config: _full,
          reason: NexaEffectiveConfigUnavailableReason.network,
        ),
      ),
    );
    expect(
      find.text('Unavailable: no connection. Showing the last known values.'),
      findsOneWidget,
    );
    expect(find.text('nova-3'), findsOneWidget);
  });

  testWidgets('refresh calls back; copy puts the text on the clipboard', (
    tester,
  ) async {
    var refreshed = 0;
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(_app(allNull, onRefresh: () async => refreshed++));
    final refresh = find.byKey(const Key('voice_diagnostics_refresh'));
    await tester.ensureVisible(refresh);
    await tester.pump();
    await tester.tap(refresh);
    expect(refreshed, 1);
    await tester.tap(find.byKey(const Key('voice_diagnostics_copy')));
    await tester.pump();
    expect(copied, contains('voice_session_id: vs_1'));
    expect(copied, contains('stt.model: unknown'));
    expect(find.text('Diagnostics copied'), findsOneWidget);
  });

  Future<void> settings(WidgetTester tester, Set<NexaCapability> caps) async {
    final c = await StarSphere.initialize(
      config: StarSphereConfig(
        applicationId: 'app_test',
        gatewayBaseUri: Uri.parse('http://localhost'),
        environment: NexaEnvironment.development,
        requestedCapabilities: caps,
      ),
      auth: MockAuthProvider(),
      overrides: NexaOverrides(
        chatTransport: MockChatTransport(),
        voiceTransport: MockRealtimeVoiceTransport(),
        voiceProvisioner: MockVoiceProvisioner(),
      ),
    );
    addTearDown(c.dispose);
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ExampleApp(
        client: c,
        auth: MockAuthProvider(),
        initialLocation: '/settings',
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Settings → Voice call shows the section', (tester) async {
    await settings(tester, const {
      NexaCapability.textChat,
      NexaCapability.liveVoice,
    });
    final section = find.byKey(const Key('voice_diagnostics'));
    await tester.ensureVisible(section);
    expect(section, findsOneWidget);
    expect(find.text('Voice call'), findsOneWidget);
    expect(
      find.text('No call yet. Start a call to see its configuration.'),
      findsOneWidget,
    );
  });

  testWidgets('a text-only client has no voice section', (tester) async {
    await settings(tester, const {NexaCapability.textChat});
    expect(find.byKey(const Key('voice_diagnostics')), findsNothing);
  });

  test('copied text: stable keys, unknown for nulls, ISO times', () {
    final text = voiceDiagnosticsText(
      NexaVoiceEffectiveConfigState(
        status: NexaEffectiveConfigStatus.available,
        voiceSessionId: 'vs_1',
        config: _full,
      ),
    );
    expect(text, contains('configuration.version: 7'));
    expect(text, contains('isolation.runtime.state: bypassed'));
    expect(text, contains('isolation.enabled: true'));
    expect(text, contains('resolved_at: 2026-11-25T09:00:00.000Z'));
    expect(text, contains('generated_at: unknown'));
    expect(text, contains('fetched_at: unknown'));
    expect(text, isNot(contains('null')));
  });
}
