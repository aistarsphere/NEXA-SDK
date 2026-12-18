// The example hosts the call the way the SDK expects: the overlay once
// above the navigator; leaving the call view keeps the call, and one call
// control (never two) is on every screen.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_example/account.dart';
import 'package:star_sphere_example/auth/demo_auth_provider.dart';
import 'package:star_sphere_example/main.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';
import 'package:star_sphere_sdk/testing.dart';

final class _Allow implements NexaPermissionHandler {
  @override
  Future<bool> request(NexaPermission permission) async => true;
}

Future<void> _settle(WidgetTester tester, [int frames = 20]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final support = Directory.systemTemp.createTempSync('example_call');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => support.path,
      );
  tearDownAll(() => support.deleteSync(recursive: true));

  const pill = Key('star_sphere_call_pill');

  testWidgets('a call started on the Voice tab goes on over every tab, '
      'with one control; the control opens the Voice tab again', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1242, 2688);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final account = HostAccount(user: 'alice');
    final provisioner = MockVoiceProvisioner();
    final transport = MockRealtimeVoiceTransport();
    final client = (await tester.runAsync(
      () => StarSphere.initialize(
        config: StarSphereConfig(
          applicationId: 'app_example',
          gatewayBaseUri: Uri.parse('https://gateway.invalid'),
          environment: NexaEnvironment.development,
          requestedCapabilities: const {
            NexaCapability.textChat,
            NexaCapability.liveVoice,
          },
        ),
        auth: DemoAuthProvider(account),
        voiceSessionStore: InMemoryVoiceSessionStore(),
        overrides: NexaOverrides(
          permissionHandler: _Allow(),
          chatTransport: MockChatTransport(
            tokenDelay: Duration.zero,
            thinkDelay: Duration.zero,
          ),
          voiceTransport: transport,
          voiceProvisioner: provisioner,
        ),
      ),
    ))!;

    await tester.pumpWidget(
      ExampleApp(client: client, account: account, demo: true),
    );
    await _settle(tester);
    expect(find.byKey(pill), findsNothing);

    // Start on the Voice tab: the call view is the control there.
    await tester.tap(find.text('Voice'));
    await _settle(tester, 6);
    unawaited(client.voice.start());
    await _settle(tester);
    expect(client.voice.state.value.phase, VoiceState.listening);
    expect(find.byKey(pill), findsNothing);

    // Leave the call view: the call goes on, the floating control shows,
    // clear of the bottom navigation bar.
    await tester.tap(find.text('Headless'));
    await _settle(tester);
    expect(client.voice.state.value.isActive, isTrue);
    expect(find.byKey(pill), findsOneWidget);
    expect(
      tester.getRect(find.byKey(pill)).bottom,
      lessThanOrEqualTo(tester.getRect(find.byType(NavigationBar)).top),
    );

    // The chat has its own pill: still exactly one control.
    await tester.tap(find.text('Chat'));
    await _settle(tester);
    expect(find.byKey(pill), findsOneWidget);

    // The floating control opens the call view (the Voice tab) again:
    // the same call, no second one.
    await tester.tap(find.text('History'));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('star_sphere_call_pill_state')));
    await _settle(tester);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      2,
    );
    expect(find.byKey(pill), findsNothing);
    expect(provisioner.createAttempts, 1);
    expect(transport.grants, hasLength(1));

    // Hang up from the floating control.
    await tester.tap(find.text('Headless'));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('star_sphere_call_pill_end')));
    await _settle(tester);
    expect(client.voice.state.value.isActive, isFalse);
    expect(provisioner.ended, hasLength(1));
    expect(find.byKey(pill), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(client.dispose);
  });
}
