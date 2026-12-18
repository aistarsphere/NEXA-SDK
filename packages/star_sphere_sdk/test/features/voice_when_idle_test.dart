// NexaVoiceController.whenIdle: completes after the call's teardown, and is
// immediate (bounded) when no call runs.
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

final class _AllowAll implements NexaPermissionHandler {
  const _AllowAll();
  @override
  Future<bool> request(NexaPermission permission) async => true;
}

void main() {
  testWidgets('whenIdle waits for the teardown after end()', (tester) async {
    final transport = MockRealtimeVoiceTransport();
    final provisioner = MockVoiceProvisioner();
    final client = await Nexa.initialize(
      config: testConfig(),
      auth: MockAuthProvider(),
      overrides: NexaOverrides(
        chatTransport: fastMock(),
        voiceTransport: transport,
        voiceProvisioner: provisioner,
        permissionHandler: const _AllowAll(),
      ),
    );
    addTearDown(client.dispose);

    var done = false;
    // No call: completes at once.
    await tester.runAsync(() => client.voice.whenIdle());

    await client.voice.start();
    await tester.pump(const Duration(milliseconds: 200));
    expect(client.voice.state.value.isActive, isTrue);

    await client.voice.end();
    final idle = client.voice.whenIdle().then((_) => done = true);
    for (var i = 0; i < 20 && !done; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await idle;
    expect(done, isTrue);
    expect(client.voice.state.value.isActive, isFalse);
    expect(transport.isConnected, isFalse);
  });
}
