// Desktop: the window is told when a call runs, and a quit during a call
// closes the call's server session first. A fake window shell (no macOS).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/desktop/desktop_assistant.dart';
import 'package:nexa_example/desktop/desktop_shell.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

final class _AllowAll implements NexaPermissionHandler {
  const _AllowAll();
  @override
  Future<bool> request(NexaPermission permission) async => true;
}

final class FakeShell implements DesktopShell {
  final sessions = <bool>[];
  Future<void> Function()? quit;

  @override
  bool get supported => true;
  @override
  void setQuitHandler(Future<void> Function()? handler) => quit = handler;
  @override
  Future<void> voiceSession({required bool active}) async =>
      sessions.add(active);
  @override
  Future<bool> microphoneGranted({bool request = false}) async => true;
  @override
  Future<void> openPrivacySettings() async {}
}

void main() {
  late StarSphereClient client;
  late FakeShell shell;
  late DesktopAssistant desktop;
  late MockVoiceProvisioner provisioner;

  Future<void> init() async {
    client = await StarSphere.initialize(
      config: StarSphereConfig(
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
        voiceProvisioner: provisioner = MockVoiceProvisioner(),
        permissionHandler: const _AllowAll(),
      ),
    );
    addTearDown(client.dispose);
    shell = FakeShell();
    desktop = DesktopAssistant(client: client, shell: shell);
  }

  Future<void> frames(WidgetTester tester, [int n = 20]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('the window is told when a call starts and ends', (tester) async {
    await init();
    await tester.pumpWidget(const SizedBox());
    await desktop.start();
    expect(shell.sessions, isEmpty);

    unawaited(client.voice.start());
    await frames(tester);
    expect(client.voice.state.value.isActive, isTrue);
    expect(shell.sessions, [true]);

    await client.voice.end();
    await frames(tester);
    expect(shell.sessions, [true, false]);
    desktop.dispose();
    expect(shell.quit, isNull);
  });

  testWidgets('quitting during a call closes the server session first', (
    tester,
  ) async {
    await init();
    await tester.pumpWidget(const SizedBox());
    await desktop.start();
    unawaited(client.voice.start());
    await frames(tester);
    expect(client.voice.state.value.isActive, isTrue);
    expect(shell.quit, isNotNull);

    var done = false;
    unawaited(shell.quit!().then((_) => done = true));
    await frames(tester);
    expect(done, isTrue);
    expect(client.voice.state.value.isActive, isFalse);
    expect(provisioner.ended, hasLength(1)); // DELETE before the quit
    await tester.pump(const Duration(seconds: 1));
    desktop.dispose();
  });

  testWidgets('a quit without a call is not delayed', (tester) async {
    await init();
    await tester.pumpWidget(const SizedBox());
    await desktop.start();
    var done = false;
    unawaited(shell.quit!().then((_) => done = true));
    await frames(tester, 4);
    expect(done, isTrue);
    expect(provisioner.ended, isEmpty);
    desktop.dispose();
  });
}
