// The generic example's integration flow against the offline mocks: init,
// the host credential provider, headless chat, sign-out and user switch.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_example/account.dart';
import 'package:star_sphere_example/auth/demo_auth_provider.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';
import 'package:star_sphere_sdk/testing.dart';

Future<void> _until(bool Function() ok) async {
  final end = DateTime.now().add(const Duration(seconds: 10));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('timed out');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The SDK's on-device media store (wiped on sign-out) lives in the app
  // support directory.
  final support = Directory.systemTemp.createTempSync('example_support');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => support.path,
      );
  tearDownAll(() => support.deleteSync(recursive: true));

  test('chat, sign-out and switch to another user', () async {
    final account = HostAccount(user: 'alice');
    final client = await StarSphere.initialize(
      config: StarSphereConfig(
        applicationId: 'app_example',
        gatewayBaseUri: Uri.parse('https://gateway.invalid'),
        environment: NexaEnvironment.development,
      ),
      auth: DemoAuthProvider(account),
      overrides: NexaOverrides(
        chatTransport: MockChatTransport(
          tokenDelay: Duration.zero,
          thinkDelay: Duration.zero,
        ),
      ),
    );
    addTearDown(client.dispose);

    final chat = client.createChat();
    await _until(() => chat.state.canSend);
    expect(client.authState.value, StarSphereAuthState.authenticated);
    chat.send('hello');
    await _until(
      () => chat.state.conversation.messages.any(
        (m) =>
            m.role == MessageRole.assistant &&
            m.status == MessageStatus.completed,
      ),
    );
    await chat.close();

    await client.signOut();
    account.user = null;
    expect(client.authState.value, StarSphereAuthState.signedOut);
    expect(client.currentSession, isNull);

    account.user = 'bob';
    client.resumeAuthentication();
    final session = await client.startSession();
    expect(session.sessionId.value, isNotEmpty);
    expect(client.authState.value, StarSphereAuthState.authenticated);
  });
}
