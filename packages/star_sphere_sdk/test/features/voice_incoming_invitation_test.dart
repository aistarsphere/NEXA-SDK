// Incoming calls: the invitation the user answered is used by the next call
// start only (accept), once; later calls are ordinary.
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

final class _Allow implements NexaPermissionHandler {
  @override
  Future<bool> request(NexaPermission permission) async => true;
}

void main() {
  test('the answered invitation goes to one start only', () async {
    final provisioner = MockVoiceProvisioner();
    final client = await StarSphere.initialize(
      config: testConfig(),
      auth: MockAuthProvider(),
      overrides: NexaOverrides(
        chatTransport: fastMock(),
        voiceTransport: MockRealtimeVoiceTransport(),
        voiceProvisioner: provisioner,
        permissionHandler: _Allow(),
      ),
    );
    addTearDown(client.dispose);
    final v = client.voice..incomingInvitation = 'inv_1';
    await v.start();
    await waitFor(
      () => v.state.value.phase == VoiceState.listening,
      reason: 'listening',
    );
    expect(v.incomingInvitation, isNull);
    await v.end();
    await waitFor(() => !v.state.value.isActive, reason: 'ended');

    await v.start();
    await waitFor(
      () => v.state.value.phase == VoiceState.listening,
      reason: 'listening again',
    );
    expect(provisioner.invitationIds, ['inv_1', null]);
    await v.end();
  });
}
