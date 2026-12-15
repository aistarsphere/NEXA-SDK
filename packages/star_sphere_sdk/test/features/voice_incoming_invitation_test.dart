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

Future<StarSphereClient> _client(MockVoiceProvisioner provisioner) =>
    StarSphere.initialize(
      config: testConfig(),
      auth: MockAuthProvider(),
      overrides: NexaOverrides(
        chatTransport: fastMock(),
        voiceTransport: MockRealtimeVoiceTransport(),
        voiceProvisioner: provisioner,
        permissionHandler: _Allow(),
      ),
    );

Future<void> _listening(NexaVoiceController v) => waitFor(
  () => v.state.value.phase == VoiceState.listening,
  reason: 'listening',
);

Future<void> _ended(NexaVoiceController v) =>
    waitFor(() => !v.state.value.isActive, reason: 'ended');

void main() {
  test('the answered invitation goes to one start only', () async {
    final provisioner = MockVoiceProvisioner();
    final client = await _client(provisioner);
    addTearDown(client.dispose);
    final v = client.voice..incomingInvitation = 'inv_1';
    await v.start();
    await _listening(v);
    expect(v.incomingInvitation, isNull);
    await v.end();
    await _ended(v);
    await v.start();
    await _listening(v);
    expect(provisioner.invitationIds, ['inv_1', null]);
    await v.end();
  });

  test('an answer set while a call runs is dropped, not used later', () async {
    final provisioner = MockVoiceProvisioner();
    final client = await _client(provisioner);
    addTearDown(client.dispose);
    final v = client.voice;
    await v.start();
    await _listening(v);
    v.incomingInvitation = 'inv_late';
    await v.start(); // already in a call: nothing starts
    expect(v.incomingInvitation, isNull);
    await v.end();
    await _ended(v);
    await v.start();
    await _listening(v);
    expect(provisioner.invitationIds, [null, null]);
    await v.end();
  });

  test('410 invitation_ended: no call, no automatic retry', () async {
    final provisioner = MockVoiceProvisioner()
      ..failCreateWith = const ServerException(
        statusCode: 410,
        message: 'over',
        serverCode: 'invitation_ended',
      );
    final client = await _client(provisioner);
    addTearDown(client.dispose);
    final v = client.voice..incomingInvitation = 'inv_1';
    await v.start();
    await waitFor(() => v.state.value.error != null, reason: 'error');
    final error = v.state.value.error;
    expect(error, isA<ServerException>());
    expect((error! as ServerException).serverCode, 'invitation_ended');
    expect(v.state.value.isActive, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(provisioner.createAttempts, 1);
    expect(provisioner.invitationIds, ['inv_1']);
  });
}
