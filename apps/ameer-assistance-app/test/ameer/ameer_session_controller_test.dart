// AmeerSessionController: startup, sign-in outcomes, sign-out order, the
// SDK reporting signed out, and account switch (dispose + re-initialise).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/ameer/ameer_api.dart';
import 'package:nexa_example/ameer/ameer_auth_provider.dart';
import 'package:nexa_example/ameer/ameer_session_controller.dart';
import 'package:nexa_example/ameer/google_id_tokens.dart';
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
  late int wipes;

  AmeerSessionController controller({
    AmeerTokens? stored,
    List<Duration> retryDelays = const [],
  }) {
    store.tokens = stored;
    final c = AmeerSessionController(
      retryDelays: retryDelays,
      api: ameer.api(),
      store: store,
      google: google,
      createClient: factory.call,
      wipeLocalData: () async {
        wipes++;
        events.add('local.wipe');
      },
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
      ..on(_mint, (_) => json(200, grantBody()))
      ..on(
        '/v1/me',
        (_) => json(200, {
          'id': 'usr_1',
          'display_name': 'From Me',
          'email': 'me@example.com',
          'picture': null,
          'locale': 'ar-IQ',
          'tz': 'Asia/Baghdad',
        }),
      )
      ..on('/v1/auth/logout', (_) => json(204, {}));
    google = FakeGoogle(events: events);
    store = RecordingStore(events: events);
    factory = FakeClientFactory(events: events);
    wipes = 0;
  });

  group('startup', () {
    test('stored session: no Google call, prefetch, SDK initialised', () async {
      final c = controller(stored: _stored);
      await c.start();
      expect(c.phase, AmeerPhase.ready);
      expect(google.signInCalls, 0);
      expect(ameer.count('/v1/auth/google'), 0);
      expect(ameer.bearers(_mint), ['acc_0']);
      expect(factory.created, hasLength(1));
      expect(factory.grants.single.applicationId, 'app_ameer');
      expect(
        factory.grants.single.baseUrl.toString(),
        'https://star.test/nexa/api',
      );
      expect(c.client, same(factory.created.single));
      expect(c.user!.displayName, 'Stored User');
      await pumpEventQueue();
      expect(c.user!.displayName, 'From Me', reason: '/v1/me refresh');
      expect(store.tokens!.user!.email, 'me@example.com');
    });

    test('no session: the sign-in screen, nothing initialised', () async {
      final c = controller();
      await c.start();
      expect(c.phase, AmeerPhase.signedOut);
      expect(c.issue, isNull);
      expect(google.signInCalls, 0);
      expect(factory.created, isEmpty);
      expect(ameer.requests, isEmpty);
    });

    test('transient network failure: retry state, still signed in', () async {
      ameer = FakeAmeer(events: events)
        ..on(_mint, (_) => throw const SocketException('offline'))
        ..on(_mint, (_) => json(200, grantBody()));
      final c = controller(stored: _stored);
      await c.start();
      expect(c.phase, AmeerPhase.unavailable);
      expect(c.issue, AmeerIssue.temporarilyUnavailable);
      expect(c.hasSession, isTrue);
      expect(store.tokens, isNotNull, reason: 'never signed out by network');
      expect(events, isNot(contains('storage.clear')));

      await c.retry();
      expect(c.phase, AmeerPhase.ready);
      expect(google.signInCalls, 0);
    });

    test('refresh 5xx at startup is transient too', () async {
      ameer = FakeAmeer(events: events)
        ..on(_mint, (_) => err(401, 'not_authenticated'))
        ..on('/v1/auth/refresh', (_) => err(502, 'bad_gateway'));
      final c = controller(stored: _stored);
      await c.start();
      expect(c.phase, AmeerPhase.unavailable);
      expect(store.tokens, isNotNull);
    });

    test('unreadable secure storage: retry state, not signed out', () async {
      store.readError = StateError('keychain locked');
      final c = controller(stored: _stored);
      store.readError = StateError('keychain locked');
      await c.start();
      expect(c.phase, AmeerPhase.unavailable);
      expect(events, isNot(contains('storage.clear')));
    });

    test('assistant unavailable (503): signed in, retry state', () async {
      ameer = FakeAmeer(events: events)
        ..on(_mint, (_) => err(503, 'star_sphere_unavailable'));
      final c = controller(stored: _stored);
      await c.start();
      expect(c.phase, AmeerPhase.unavailable);
      expect(c.issue, AmeerIssue.assistantUnavailable);
      expect(store.tokens, isNotNull);
    });

    test('expired session (refresh 401): signed out everywhere', () async {
      ameer = FakeAmeer(events: events)
        ..on(_mint, (_) => err(401, 'session_expired'))
        ..on('/v1/auth/refresh', (_) => err(401, 'session_expired'))
        ..on('/v1/auth/logout', (_) => json(204, {}));
      final c = controller(stored: _stored);
      await c.start();
      expect(c.phase, AmeerPhase.signedOut);
      expect(c.issue, isNull);
      expect(store.tokens, isNull);
      expect(events, [
        'local.wipe',
        'ameer.logout',
        'google.signOut',
        'storage.clear',
      ]);
    });

    test('subject_blocked at startup: signed out, account disabled', () async {
      ameer = FakeAmeer(events: events)
        ..on(_mint, (_) => err(403, 'subject_blocked'))
        ..on('/v1/auth/logout', (_) => json(204, {}));
      final c = controller(stored: _stored);
      await c.start();
      expect(c.phase, AmeerPhase.signedOut);
      expect(c.issue, AmeerIssue.accountDisabled);
      expect(store.tokens, isNull);
    });
  });

  group('sign-in', () {
    test('Google ID token → /v1/auth/google → stored → ready', () async {
      ameer.on(
        '/v1/auth/google',
        (_) => json(200, tokensBody('acc_g', 'amr_g')),
      );
      final c = controller();
      await c.start();
      await c.signIn();
      expect(c.phase, AmeerPhase.ready);
      expect(ameer.requests.first.path, '/v1/auth/google');
      expect(ameer.requests.first.body, {'id_token': 'google-id-token'});
      // The Google token goes to /v1/auth/google only.
      for (final r in ameer.requests.skip(1)) {
        expect(r.body.values, isNot(contains('google-id-token')));
        expect(r.bearer, isNot('google-id-token'));
      }
      expect(store.tokens!.refreshToken, 'amr_g');
      expect(ameer.bearers(_mint), ['acc_g']);
    });

    final cases = <(String, void Function(FakeAmeer, FakeGoogle), AmeerIssue)>[
      (
        'cancelled',
        (_, g) =>
            g.next = () =>
                throw const GoogleSignInFailed(GoogleSignInFailure.cancelled),
        AmeerIssue.cancelled,
      ),
      (
        'Google configuration error',
        (_, g) => g.next = () => throw const GoogleSignInFailed(
          GoogleSignInFailure.configuration,
          'clientConfigurationError',
        ),
        AmeerIssue.signInFailed,
      ),
      (
        '401 invalid_id_token',
        (a, _) => a.on('/v1/auth/google', (_) => err(401, 'invalid_id_token')),
        AmeerIssue.signInFailed,
      ),
      (
        '403 account_disabled',
        (a, _) => a.on('/v1/auth/google', (_) => err(403, 'account_disabled')),
        AmeerIssue.accountDisabled,
      ),
      (
        '429 rate_limited',
        (a, _) => a.on('/v1/auth/google', (_) => err(429, 'rate_limited')),
        AmeerIssue.temporarilyUnavailable,
      ),
      (
        '503 google_unavailable',
        (a, _) =>
            a.on('/v1/auth/google', (_) => err(503, 'google_unavailable')),
        AmeerIssue.temporarilyUnavailable,
      ),
      (
        'no network',
        (a, _) => a.on(
          '/v1/auth/google',
          (_) => throw const SocketException('offline'),
        ),
        AmeerIssue.temporarilyUnavailable,
      ),
    ];
    for (final (name, arrange, issue) in cases) {
      test('$name → signed out with ${issue.name}', () async {
        arrange(ameer, google);
        final c = controller();
        await c.start();
        await c.signIn();
        expect(c.phase, AmeerPhase.signedOut);
        expect(c.issue, issue);
        expect(store.tokens, isNull);
        expect(factory.created, isEmpty);
      });
    }

    test(
      'signed in, assistant unavailable → retry state, session kept',
      () async {
        ameer = FakeAmeer(events: events)
          ..on(
            '/v1/auth/google',
            (_) => json(200, tokensBody('acc_g', 'amr_g')),
          )
          ..on(_mint, (_) => err(503, 'not_configured'));
        final c = controller();
        await c.start();
        await c.signIn();
        expect(c.phase, AmeerPhase.unavailable);
        expect(c.issue, AmeerIssue.assistantUnavailable);
        expect(store.tokens!.refreshToken, 'amr_g');
      },
    );
  });

  group('sign-out', () {
    test('order: SDK, then AMEER logout, then Google, then storage', () async {
      final c = controller(stored: _stored);
      await c.start();
      final client = c.client!;
      await c.signOut();
      expect(events, [
        'sdk.signOut',
        'local.wipe',
        'ameer.logout',
        'google.signOut',
        'storage.clear',
      ]);
      expect(ameer.bearers('/v1/auth/logout'), ['acc_0']);
      expect(c.phase, AmeerPhase.signedOut);
      expect(c.client, isNull);
      expect(store.tokens, isNull);
      expect(StarSphere.isInitialized, isFalse, reason: 'client disposed');
      expect(() => client.startSession(), throwsA(isA<NexaException>()));
    });

    test(
      'a failing AMEER logout still signs out of Google and storage',
      () async {
        ameer = FakeAmeer(events: events)
          ..on(_mint, (_) => json(200, grantBody()))
          ..on('/v1/auth/logout', (_) => throw const SocketException('down'));
        final c = controller(stored: _stored);
        await c.start();
        await c.signOut();
        expect(events, [
          'sdk.signOut',
          'local.wipe',
          'ameer.logout',
          'google.signOut',
          'storage.clear',
        ]);
        expect(c.phase, AmeerPhase.signedOut);
      },
    );

    test('concurrent sign-outs share one run (one logout)', () async {
      final c = controller(stored: _stored);
      await c.start();
      await Future.wait([c.signOut(), c.signOut()]);
      expect(ameer.count('/v1/auth/logout'), 1);
    });

    test('from the retry state (no client): local SDK data wiped', () async {
      ameer = FakeAmeer(events: events)
        ..on(_mint, (_) => err(503, 'star_sphere_unavailable'))
        ..on('/v1/auth/logout', (_) => json(204, {}));
      final c = controller(stored: _stored);
      await c.start();
      await c.signOut();
      expect(wipes, 1);
      expect(events, [
        'local.wipe',
        'ameer.logout',
        'google.signOut',
        'storage.clear',
      ]);
    });

    test('SDK authState signedOut (subject blocked mid-session) → signed out '
        'everywhere, account disabled', () async {
      ameer = FakeAmeer(events: events)
        ..on(
          _mint,
          (_) => json(200, grantBody(ttl: const Duration(seconds: 5))),
        )
        ..on(_mint, (_) => err(403, 'subject_blocked'))
        ..on('/v1/auth/logout', (_) => json(204, {}));
      final c = controller(stored: _stored);
      await c.start();
      final client = c.client!;
      // The SDK renews the credential (as before a request or after a
      // gateway 401); AMEER now answers 403 subject_blocked.
      await expectLater(
        // ignore: invalid_use_of_internal_member
        client.injector<CredentialManager>().forceRefresh(),
        throwsA(isA<NexaException>()),
      );
      for (var i = 0; i < 20 && c.phase != AmeerPhase.signedOut; i++) {
        await pumpEventQueue();
      }
      expect(c.phase, AmeerPhase.signedOut);
      expect(c.issue, AmeerIssue.accountDisabled);
      expect(events, [
        'sdk.signOut',
        'local.wipe',
        'ameer.logout',
        'google.signOut',
        'storage.clear',
      ]);
      expect(StarSphere.isInitialized, isFalse);
    });
  });

  group('mid-session lifecycle', () {
    test('AMEER refresh revoked mid-session (mint 401 → refresh 401) → '
        'automatic sign-out everywhere, back to the sign-in', () async {
      ameer = FakeAmeer(events: events)
        ..on(
          _mint,
          (_) => json(200, grantBody(ttl: const Duration(seconds: 5))),
        )
        ..on(_mint, (_) => err(401, 'not_authenticated'))
        ..on('/v1/auth/refresh', (_) => err(401, 'refresh_revoked'))
        ..on('/v1/auth/logout', (_) => json(204, {}));
      final c = controller(stored: _stored);
      await c.start();
      final client = c.client!;
      await expectLater(
        // ignore: invalid_use_of_internal_member
        client.injector<CredentialManager>().forceRefresh(),
        throwsA(isA<NexaException>()),
      );
      for (var i = 0; i < 20 && c.phase != AmeerPhase.signedOut; i++) {
        await pumpEventQueue();
      }
      expect(c.phase, AmeerPhase.signedOut);
      expect(c.issue, isNull, reason: 'an ordinary expired session');
      expect(events, contains('storage.clear'));
      expect(events, contains('sdk.signOut'));
      expect(c.client, isNull);
      expect(StarSphere.isInitialized, isFalse);
    });

    test('a rejected Star Sphere token while AMEER is valid renews quietly '
        '(no sign-out)', () async {
      ameer = FakeAmeer(events: events)
        ..on(_mint, (_) => json(200, grantBody(token: 'nxs_a')))
        ..on(_mint, (_) => json(200, grantBody(token: 'nxs_b')));
      final c = controller(stored: _stored);
      await c.start();
      // ignore: invalid_use_of_internal_member
      final creds = c.client!.injector<CredentialManager>();
      final first = await creds.getValid();
      final fresh = await creds.forceRefresh(rejectedToken: first.token);
      expect(fresh.token, isNot(first.token));
      await pumpEventQueue();
      expect(c.phase, AmeerPhase.ready);
      expect(events, isNot(contains('storage.clear')));
    });
  });

  group('503 not_configured (signed in, SDK not initialised yet)', () {
    test('stays signed in, no SDK client, no dev fallback; automatic retry '
        'with back-off initialises the SDK once AMEER can mint', () async {
      ameer = FakeAmeer(events: events)
        ..on(_mint, (_) => err(503, 'not_configured'))
        ..on(_mint, (_) => err(503, 'not_configured'))
        ..on(_mint, (_) => json(200, grantBody()));
      final c = controller(
        stored: _stored,
        retryDelays: const [
          Duration(milliseconds: 10),
          Duration(milliseconds: 20),
        ],
      );
      await c.start();
      expect(c.phase, AmeerPhase.unavailable);
      expect(c.issue, AmeerIssue.assistantUnavailable);
      expect(c.client, isNull);
      expect(StarSphere.isInitialized, isFalse);
      expect(c.hasSession, isTrue);
      expect(c.user, isNotNull, reason: 'account still shown');
      for (var i = 0; i < 50 && c.phase != AmeerPhase.ready; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(c.phase, AmeerPhase.ready);
      expect(ameer.count(_mint), 3);
      expect(google.signInCalls, 0);
      expect(events, isNot(contains('storage.clear')));
    });

    test('sign-out still works from that state; retries stop', () async {
      ameer = FakeAmeer(events: events)
        ..on(_mint, (_) => err(503, 'not_configured'))
        ..on('/v1/auth/logout', (_) => json(204, {}));
      final c = controller(
        stored: _stored,
        retryDelays: const [Duration(milliseconds: 5)],
      );
      await c.start();
      await c.signOut();
      expect(c.phase, AmeerPhase.signedOut);
      expect(events, [
        'local.wipe',
        'ameer.logout',
        'google.signOut',
        'storage.clear',
      ]);
      final before = ameer.count(_mint);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(ameer.count(_mint), before);
    });

    test('debug discard access token: 401 → one refresh → retry; rotated '
        'pair persisted', () async {
      ameer = FakeAmeer(events: events)
        ..on(_mint, (_) => err(503, 'not_configured'))
        ..on(
          '/v1/me',
          (r) => r.headers['Authorization'] == 'Bearer invalid'
              ? err(401, 'not_authenticated')
              : json(200, {'id': 'usr_1', 'display_name': 'X'}),
        )
        ..on(
          '/v1/auth/refresh',
          (_) => json(200, tokensBody('acc_1', 'amr_1')),
        );
      final c = controller(stored: _stored);
      await c.start();
      await pumpEventQueue();
      await c.debugDiscardAccessToken();
      expect(ameer.count('/v1/auth/refresh'), 1);
      expect(ameer.bearers('/v1/me'), containsAllInOrder(['invalid', 'acc_1']));
      expect(store.tokens!.accessToken, 'acc_1');
      expect(store.tokens!.refreshToken, 'amr_1');
      expect(c.phase, AmeerPhase.unavailable);
      expect(ameer.bearers(_mint).last, 'acc_1');
    });
  });

  test(
    'account switch: dispose and re-initialise with a new provider',
    () async {
      ameer
        ..on('/v1/auth/google', (_) => json(200, tokensBody('acc_a', 'amr_a')))
        ..on('/v1/auth/google', (_) => json(200, tokensBody('acc_b', 'amr_b')));
      final c = controller();
      await c.start();
      await c.signIn();
      final clientA = c.client!;
      await c.signOut();
      await c.signIn();
      final clientB = c.client!;
      expect(c.phase, AmeerPhase.ready);
      expect(factory.created, [clientA, clientB]);
      expect(clientB, isNot(same(clientA)));
      expect(factory.providers[1], isNot(same(factory.providers[0])));
      expect(ameer.bearers(_mint), ['acc_a', 'acc_b']);
      expect(ameer.bearers('/v1/auth/logout'), ['acc_a']);
      expect(store.tokens!.refreshToken, 'amr_b');
      expect(StarSphere.instance, same(clientB));
    },
  );

  group('application identity', () {
    test('a renewed grant for another application re-creates the client; '
        'the user stays signed in', () async {
      ameer = FakeAmeer(events: events)
        ..on(_mint, (_) => json(200, grantBody()))
        ..on(_mint, (_) => json(200, grantBody(applicationId: 'app_new')))
        ..on('/v1/me', (_) => json(200, {'id': 'usr_1'}))
        ..on('/v1/auth/logout', (_) => json(204, {}));
      final c = controller(stored: _stored);
      await c.start();
      expect(c.phase, AmeerPhase.ready);
      final first = factory.providers.single;
      // The prefetched credential, then a renewal naming another app.
      await first.fetchSessionCredential();
      await expectLater(
        first.fetchSessionCredential(),
        throwsA(isA<AmeerIdentityChangedException>()),
      );
      await pumpEventQueue();
      expect(factory.created, hasLength(2));
      expect(factory.grants.last.applicationId, 'app_new');
      expect(c.client, same(factory.created.last));
      expect(c.phase, AmeerPhase.ready);
      expect(store.tokens, isNotNull);
      expect(events, isNot(contains('ameer.logout')));
      expect(events, isNot(contains('storage.clear')));
    });

    test('the same application: renewals pass through', () async {
      final c = controller(stored: _stored);
      await c.start();
      final p = factory.providers.single;
      await p.fetchSessionCredential();
      final renewed = await p.fetchSessionCredential();
      expect(renewed.token, 'nxs_1');
      expect(factory.created, hasLength(1));
      expect(c.phase, AmeerPhase.ready);
    });
  });
}
