// AUTH-01: a sign-out while a connect is in flight (the mint or the SDK
// start finishes afterwards) must stay signed out.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nexa_example/ameer/ameer_api.dart';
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

  group('AUTH-01 sign-out while a connect is in flight', () {
    test('the mint answers after the sign-out: stays signed out, no SDK '
        'client', () async {
      final gate = Completer<http.Response>();
      ameer.on(_mint, (_) => gate.future);
      final c = controller(stored: _stored);
      final starting = c.start();
      await pumpEventQueue();
      expect(ameer.count(_mint), 1, reason: 'mint on the wire');
      await c.signOut();
      expect(c.phase, AmeerPhase.signedOut);

      gate.complete(json(200, grantBody()));
      await starting;
      await pumpEventQueue();
      expect(c.phase, AmeerPhase.signedOut);
      expect(c.client, isNull);
      expect(c.auth, isNull);
      expect(factory.created, isEmpty);
      expect(StarSphere.isInitialized, isFalse);
      expect(store.tokens, isNull);
    });

    test('the mint fails after the sign-out: still the sign-in screen, not '
        'the retry screen', () async {
      final gate = Completer<http.Response>();
      ameer.on(_mint, (_) => gate.future);
      final c = controller(stored: _stored);
      final starting = c.start();
      await pumpEventQueue();
      await c.signOut();

      gate.complete(err(503, 'star_sphere_unavailable'));
      await starting;
      await pumpEventQueue();
      expect(c.phase, AmeerPhase.signedOut);
      expect(c.hasSession, isFalse);
    });

    test('the SDK starts after the sign-out: that client is disposed, stays '
        'signed out', () async {
      ameer.on(_mint, (_) => json(200, grantBody()));
      final gate = Completer<void>();
      var entered = false;
      final c = controller(
        stored: _stored,
        createClient: (auth, grant) async {
          entered = true;
          await gate.future;
          return factory.call(auth, grant);
        },
      );
      final starting = c.start();
      await pumpEventQueue();
      expect(entered, isTrue, reason: 'SDK start in progress');
      await c.signOut();
      expect(c.phase, AmeerPhase.signedOut);

      gate.complete();
      await starting;
      await pumpEventQueue();
      expect(c.phase, AmeerPhase.signedOut);
      expect(c.client, isNull);
      expect(c.auth, isNull);
      expect(factory.created, hasLength(1));
      expect(StarSphere.isInitialized, isFalse, reason: 'late client disposed');
      expect(
        () => factory.created.single.startSession(),
        throwsA(isA<NexaException>()),
      );
    });

    test('another account signs in before the old mint answers: the old '
        'grant is dropped and the new session connects', () async {
      final gate = Completer<http.Response>();
      ameer
        ..on(_mint, (_) => gate.future)
        ..on(_mint, (_) => json(200, grantBody(token: 'nxs_new')))
        ..on('/v1/auth/google', (_) => json(200, tokensBody('acc_g', 'amr_g')));
      final c = controller(stored: _stored);
      final starting = c.start();
      await pumpEventQueue();
      await c.signOut();
      final signingIn = c.signIn();
      await pumpEventQueue();
      expect(c.phase, AmeerPhase.signingIn);

      gate.complete(json(200, grantBody(token: 'nxs_old')));
      await Future.wait([starting, signingIn]);
      expect(c.phase, AmeerPhase.ready);
      expect(ameer.bearers(_mint), ['acc_0', 'acc_g']);
      expect(factory.created, hasLength(1));
      expect(factory.providers.single.session.tokens.refreshToken, 'amr_g');
      final credential = await factory.providers.single
          .fetchSessionCredential();
      expect(credential.token, 'nxs_new');
    });

    test('the old mint is refused (401, refresh 401) after another account '
        'signed in: the new account is not signed out', () async {
      final gate = Completer<http.Response>();
      ameer
        ..on(_mint, (_) => gate.future)
        ..on(_mint, (_) => json(200, grantBody(token: 'nxs_new')))
        ..on('/v1/auth/refresh', (_) => err(401, 'session_expired'))
        ..on('/v1/auth/google', (_) => json(200, tokensBody('acc_g', 'amr_g')));
      final c = controller(stored: _stored);
      final starting = c.start();
      await pumpEventQueue();
      await c.signOut();
      final signingIn = c.signIn();
      await pumpEventQueue();
      events.clear();

      gate.complete(err(401, 'not_authenticated'));
      await Future.wait([starting, signingIn]);
      await pumpEventQueue();
      expect(c.phase, AmeerPhase.ready);
      expect(store.tokens!.refreshToken, 'amr_g');
      expect(events, isNot(contains('storage.clear')));
      expect(events, isNot(contains('local.wipe')));
      expect(factory.providers.single.session.tokens.refreshToken, 'amr_g');
    });

    test('control: no sign-out, the connect ends ready', () async {
      ameer.on(_mint, (_) => json(200, grantBody()));
      final c = controller(stored: _stored);
      await c.start();
      expect(c.phase, AmeerPhase.ready);
      expect(c.client, same(factory.created.single));
    });
  });
}
