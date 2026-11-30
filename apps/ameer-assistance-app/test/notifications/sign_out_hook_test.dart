// The app's sign-out hook (notifications: unregister the push token) runs
// after the SDK sign-out and before AMEER logout, with the last access
// token, and a failing hook never blocks the sign-out.
import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/ameer/ameer_api.dart';
import 'package:nexa_example/ameer/ameer_session_controller.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../ameer/fakes.dart';

const _stored = AmeerTokens(
  accessToken: 'acc_0',
  refreshToken: 'amr_0',
  user: AmeerUser(id: 'usr_1'),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<String> events;

  AmeerSessionController controller(Future<void> Function(String? token) hook) {
    final store = RecordingStore(events: events)..tokens = _stored;
    final c = AmeerSessionController(
      retryDelays: const [],
      api:
          (FakeAmeer(events: events)
                ..on(
                  '/v1/me/star-sphere/session-token',
                  (_) => json(200, grantBody()),
                )
                ..on('/v1/me', (_) => json(200, {'id': 'usr_1'}))
                ..on('/v1/auth/logout', (_) => json(204, {})))
              .api(),
      store: store,
      google: FakeGoogle(events: events),
      createClient: FakeClientFactory(events: events).call,
      wipeLocalData: () async => events.add('local.wipe'),
      onSigningOut: hook,
      beforeDispose: () async {},
    );
    addTearDown(() async {
      if (StarSphere.isInitialized) await StarSphere.instance.dispose();
    });
    return c;
  }

  setUp(() => events = []);

  test('hook runs before AMEER logout with the last access token', () async {
    final c = controller((token) async => events.add('app.signOut:$token'));
    await c.start();
    await c.authorized((t) async => expect(t, 'acc_0'));
    await c.signOut();
    expect(events, [
      'sdk.signOut',
      'local.wipe',
      'app.signOut:acc_0',
      'ameer.logout',
      'google.signOut',
      'storage.clear',
    ]);
  });

  test('signingOut is true while the hook runs, false after', () async {
    late AmeerSessionController c;
    final seen = <bool>[];
    c = controller((_) async {
      seen.add(c.signingOut);
      // A notify while signing out must not look like a ready session.
      expect(c.phase == AmeerPhase.ready && !c.signingOut, isFalse);
    });
    await c.start();
    expect(c.signingOut, isFalse);
    await c.signOut();
    expect(seen, [true]);
    expect(c.signingOut, isFalse);
  });

  test('a failing hook does not stop the sign-out', () async {
    final c = controller((_) async => throw StateError('push down'));
    await c.start();
    await c.signOut();
    expect(events, containsAllInOrder(['ameer.logout', 'storage.clear']));
    expect(c.phase, AmeerPhase.signedOut);
    expect(
      () => c.authorized((t) async => t),
      throwsA(anything),
      reason: 'no session after sign-out',
    );
  });
}
