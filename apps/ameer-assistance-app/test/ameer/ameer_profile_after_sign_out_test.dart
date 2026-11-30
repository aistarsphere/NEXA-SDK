// AUTH-02: a late `/v1/me` answer never writes the session back after
// sign-out.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nexa_example/ameer/ameer_api.dart';
import 'package:nexa_example/ameer/ameer_auth_session.dart';
import 'package:nexa_example/ameer/ameer_session_controller.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'fakes.dart';

const _mint = '/v1/me/star-sphere/session-token';
const _stored = AmeerTokens(
  accessToken: 'acc_0',
  refreshToken: 'amr_0',
  user: AmeerUser(id: 'usr_1', displayName: 'Stored User'),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<String> events;
  late FakeAmeer ameer;
  late FakeGoogle google;
  late RecordingStore store;
  late FakeClientFactory factory;

  AmeerSessionController controller({
    AmeerTokens? stored,
    List<Duration> retryDelays = const [],
    AmeerClientFactory? createClient,
  }) {
    store.tokens = stored;
    final c = AmeerSessionController(
      retryDelays: retryDelays,
      api: ameer.api(),
      store: store,
      google: google,
      createClient: createClient ?? factory.call,
      wipeLocalData: () async => events.add('local.wipe'),
      beforeDispose: () async {},
    );
    addTearDown(() async {
      if (StarSphere.isInitialized) await StarSphere.instance.dispose();
    });
    return c;
  }

  setUp(() {
    events = [];
    ameer = FakeAmeer(events: events)
      ..on('/v1/auth/logout', (_) => json(204, {}));
    google = FakeGoogle(events: events);
    store = RecordingStore(events: events);
    factory = FakeClientFactory(events: events);
  });

  group('AUTH-02 a late /v1/me answer after sign-out', () {
    test('updateUser on a closed session writes nothing', () async {
      store.tokens = null;
      final session = AmeerAuthSession(
        api: ameer.api(),
        store: store,
        tokens: _stored,
      )..close();
      await session.updateUser(
        const AmeerUser(id: 'usr_1', email: 'me@example.com'),
      );
      expect(store.tokens, isNull, reason: 'nothing written after the wipe');
      expect(session.tokens.user!.email, isNull);
    });

    test('control: an open session stores the profile', () async {
      final session = AmeerAuthSession(
        api: ameer.api(),
        store: store,
        tokens: _stored,
      );
      await session.updateUser(
        const AmeerUser(id: 'usr_1', email: 'me@example.com'),
      );
      expect(store.tokens!.user!.email, 'me@example.com');
    });

    test('/v1/me answers while the sign-out is clearing the storage: the '
        'session is not stored again', () async {
      final me = Completer<http.Response>();
      ameer
        ..on(_mint, (_) => json(200, grantBody()))
        ..on('/v1/me', (_) => me.future);
      // The answer lands after the wipe, before the sign-out has finished.
      store.afterClear = () async {
        me.complete(
          json(200, {
            'id': 'usr_1',
            'display_name': 'From Me',
            'email': 'me@example.com',
          }),
        );
        await pumpEventQueue();
      };
      final c = controller(stored: _stored);
      await c.start();
      await pumpEventQueue();
      expect(ameer.count('/v1/me'), 1, reason: 'profile request on the wire');
      await c.signOut();
      await pumpEventQueue();
      expect(me.isCompleted, isTrue);
      expect(c.phase, AmeerPhase.signedOut);
      expect(store.tokens, isNull, reason: 'next launch finds no session');
      expect(c.user, isNull);
    });
  });
}
