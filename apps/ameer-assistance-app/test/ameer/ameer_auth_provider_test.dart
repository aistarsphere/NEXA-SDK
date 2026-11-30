// AmeerAuthProvider + AmeerAuthSession: mint, 401 → refresh once → retry,
// signed-out answers, transient errors, rotation persisted, one shared
// refresh for concurrent callers.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/ameer/ameer_api.dart';
import 'package:nexa_example/ameer/ameer_auth_provider.dart';
import 'package:nexa_example/ameer/ameer_auth_session.dart';
import 'package:nexa_example/ameer/ameer_session_store.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'fakes.dart';

const _mint = '/v1/me/star-sphere/session-token';
const _refresh = '/v1/auth/refresh';

void main() {
  late FakeAmeer ameer;
  late RecordingStore store;
  late AmeerAuthSession session;
  late AmeerAuthProvider provider;
  var now = DateTime.utc(2026, 11, 28, 12);

  setUp(() {
    now = DateTime.utc(2026, 11, 28, 12);
    ameer = FakeAmeer();
    const initial = AmeerTokens(accessToken: 'acc_0', refreshToken: 'amr_0');
    store = RecordingStore(tokens: initial);
    session = AmeerAuthSession(
      api: ameer.api(),
      store: store,
      tokens: initial,
      now: () => now,
      delay: (_) async {},
    );
    provider = AmeerAuthProvider(session, locale: () => 'ar');
  });

  Future<Object> thrown(Future<Object?> f) async {
    try {
      await f;
    } on Object catch (e) {
      return e;
    }
    fail('expected an exception');
  }

  test(
    '200: prefetch returns the grant; its credential is used first',
    () async {
      ameer.on(_mint, (_) => json(200, grantBody(token: 'nxs_first')));
      final grant = await provider.prefetch();
      expect(grant.applicationId, 'app_ameer');
      expect(grant.baseUrl.host, 'star.test');
      final c = await provider.fetchSessionCredential();
      expect(c.token, 'nxs_first');
      expect(c.scopes, contains('voice:session'));
      expect(ameer.count(_mint), 1, reason: 'prefetched credential reused');
      expect(ameer.requests.single.body, {'locale': 'ar'});
      // The next renewal mints again.
      ameer.on(_mint, (_) => json(200, grantBody(token: 'nxs_2')));
      expect((await provider.fetchSessionCredential()).token, isNotEmpty);
      expect(ameer.count(_mint), 2);
    },
  );

  test('401 → refresh ok → retry; the rotated pair is persisted', () async {
    ameer
      ..on(_mint, (_) => err(401, 'not_authenticated'))
      ..on(_mint, (_) => json(200, grantBody(token: 'nxs_after')));
    ameer.on(_refresh, (_) => json(200, tokensBody('acc_1', 'amr_1')));
    final c = await provider.fetchSessionCredential();
    expect(c.token, 'nxs_after');
    expect(ameer.bearers(_mint), ['acc_0', 'acc_1']);
    expect(ameer.requests.firstWhere((r) => r.path == _refresh).body, {
      'refresh_token': 'amr_0',
    });
    expect(store.tokens!.accessToken, 'acc_1');
    expect(store.tokens!.refreshToken, 'amr_1');
    expect(session.tokens.refreshToken, 'amr_1');
  });

  test('401 → refresh 401 → signed out', () async {
    ameer
      ..on(_mint, (_) => err(401, 'session_expired'))
      ..on(_refresh, (_) => err(401, 'session_expired'));
    final e = await thrown(provider.fetchSessionCredential());
    expect(e, isA<StarSphereSignedOutException>());
    expect(session.signedOut, isTrue);
    // No further calls once signed out.
    final before = ameer.requests.length;
    expect(
      await thrown(provider.fetchSessionCredential()),
      isA<StarSphereSignedOutException>(),
    );
    expect(ameer.requests.length, before);
  });

  test('401 → refresh ok → still 401 → signed out', () async {
    ameer
      ..on(_mint, (_) => err(401, 'not_authenticated'))
      ..on(_refresh, (_) => json(200, tokensBody('acc_1', 'amr_1')));
    final e = await thrown(provider.fetchSessionCredential());
    expect(e, isA<StarSphereSignedOutException>());
    expect(ameer.count(_refresh), 1, reason: 'refresh once');
  });

  test('refresh 403 account_disabled → signed out', () async {
    ameer
      ..on(_mint, (_) => err(401, 'not_authenticated'))
      ..on(_refresh, (_) => err(403, 'account_disabled'));
    final e = await thrown(provider.fetchSessionCredential());
    expect((e as StarSphereSignedOutException).reason, 'account_disabled');
    expect(provider.signedOutReason, 'account_disabled');
  });

  for (final code in ['account_disabled', 'subject_blocked']) {
    test('token route 403 $code → signed out, no retry', () async {
      ameer.on(_mint, (_) => err(403, code));
      final e = await thrown(provider.fetchSessionCredential());
      expect((e as StarSphereSignedOutException).reason, code);
      expect(ameer.count(_mint), 1);
      expect(ameer.count(_refresh), 0);
    });
  }

  for (final (status, code) in [
    (429, 'rate_limited'),
    (500, 'internal'),
    (503, 'star_sphere_unavailable'),
    (503, 'not_configured'),
  ]) {
    test('token route $status $code → transient, not signed out', () async {
      ameer.on(_mint, (_) => err(status, code));
      final e = await thrown(provider.fetchSessionCredential());
      expect(e, isNot(isA<StarSphereSignedOutException>()));
      expect((e as AmeerApiException).status, status);
      expect(session.signedOut, isFalse);
      expect(store.tokens, isNotNull);
    });
  }

  for (final (status, code) in [(429, 'rate_limited'), (503, 'unavailable')]) {
    test(
      'refresh $status → transient; retried later with the SAME token',
      () async {
        ameer
          ..on(_mint, (_) => err(401, 'not_authenticated'))
          ..on(_mint, (_) => err(401, 'not_authenticated'))
          ..on(_mint, (_) => json(200, grantBody()));
        ameer
          ..on(
            _refresh,
            (_) => err(status, code, headers: {'retry-after': '5'}),
          )
          ..on(_refresh, (_) => json(200, tokensBody('acc_1', 'amr_1')));
        final e = await thrown(provider.fetchSessionCredential());
        expect(e, isNot(isA<StarSphereSignedOutException>()));
        expect(session.signedOut, isFalse);
        now = now.add(const Duration(seconds: 6));
        await provider.fetchSessionCredential();
        expect(
          [
            for (final r in ameer.requests)
              if (r.path == _refresh) r.body['refresh_token'],
          ],
          ['amr_0', 'amr_0'],
        );
        expect(store.tokens!.refreshToken, 'amr_1');
      },
    );
  }

  test('after 429 refresh fails fast until Retry-After has passed', () async {
    ameer
      ..on(_mint, (_) => err(401, 'not_authenticated'))
      ..on(
        _refresh,
        (_) => err(429, 'rate_limited', headers: {'retry-after': '30'}),
      );
    await thrown(provider.fetchSessionCredential());
    final e = await thrown(provider.fetchSessionCredential());
    expect((e as AmeerApiException).code, 'rate_limited');
    expect(ameer.count(_refresh), 1, reason: 'no request inside Retry-After');
  });

  test('refresh without a response is re-sent with the same token', () async {
    ameer
      ..on(_mint, (_) => err(401, 'not_authenticated'))
      ..on(_mint, (_) => json(200, grantBody(token: 'nxs_ok')));
    ameer
      ..on(_refresh, (_) => throw const SocketException('lost'))
      ..on(_refresh, (_) => json(200, tokensBody('acc_1', 'amr_1')));
    final c = await provider.fetchSessionCredential();
    expect(c.token, 'nxs_ok');
    expect(
      [
        for (final r in ameer.requests)
          if (r.path == _refresh) r.body['refresh_token'],
      ],
      ['amr_0', 'amr_0'],
    );
  });

  test('refresh network failure exhausted → transient, session kept', () async {
    ameer
      ..on(_mint, (_) => err(401, 'not_authenticated'))
      ..on(_refresh, (_) => throw const SocketException('down'));
    final e = await thrown(provider.fetchSessionCredential());
    expect((e as AmeerApiException).isNetwork, isTrue);
    expect(ameer.count(_refresh), 3, reason: '1 + 2 retries, same token');
    expect(session.signedOut, isFalse);
    expect(store.tokens!.refreshToken, 'amr_0');
  });

  test('concurrent callers share one refresh', () async {
    final gate = Completer<void>();
    ameer.on(
      _mint,
      (r) => r.headers['Authorization'] == 'Bearer acc_0'
          ? err(401, 'not_authenticated')
          : json(200, grantBody()),
    );
    ameer.on(_refresh, (_) async {
      await gate.future;
      return json(200, tokensBody('acc_1', 'amr_1'));
    });
    final calls = [
      for (var i = 0; i < 3; i++) provider.fetchSessionCredential(),
      session.authorized(session.api.me).then((_) => null, onError: (_) {}),
    ];
    await Future<void>.delayed(Duration.zero);
    gate.complete();
    await Future.wait(calls);
    expect(ameer.count(_refresh), 1);
    expect(store.writes, 1);
  });

  test(
    'a late 401 for an already-replaced token retries, no 2nd refresh',
    () async {
      ameer.on(_refresh, (_) => json(200, tokensBody('acc_1', 'amr_1')));
      final slow401 = Completer<void>();
      final used = <String>[];
      // A: its 401 (for acc_0) arrives only after B has rotated the pair.
      final a = session.authorized((access) async {
        used.add('A:$access');
        if (access == 'acc_0') {
          await slow401.future;
          throw const AmeerApiException(status: 401, code: 'not_authenticated');
        }
        return access;
      });
      // B: immediate 401 → refresh → retry with acc_1.
      final b = await session.authorized((access) async {
        used.add('B:$access');
        if (access == 'acc_0') {
          throw const AmeerApiException(status: 401, code: 'not_authenticated');
        }
        return access;
      });
      expect(b, 'acc_1');
      slow401.complete();
      expect(await a, 'acc_1');
      expect(
        ameer.count(_refresh),
        1,
        reason: 'reuse would revoke the session',
      );
      expect(used, ['A:acc_0', 'B:acc_0', 'B:acc_1', 'A:acc_1']);
    },
  );

  group('a spent refresh token is never sent again', () {
    List<Object?> refreshTokensSent() => [
      for (final r in ameer.requests)
        if (r.path == _refresh) r.body['refresh_token'],
    ];

    test('two expiries: each refresh uses the newest token; the spent one '
        'is gone from memory and storage before the retry', () async {
      ameer.on(
        _mint,
        (r) => switch (r.headers['Authorization']) {
          'Bearer acc_0' || 'Bearer acc_1' => err(401, 'session_expired'),
          _ => json(200, grantBody()),
        },
      );
      ameer
        ..on(_refresh, (_) => json(200, tokensBody('acc_1', 'amr_1')))
        ..on(_refresh, (_) => json(200, tokensBody('acc_2', 'amr_2')));
      final storedAtCall = <String?>[];
      final session2 = session;
      // Retry sees the new pair already persisted.
      await session2.authorized((access) async {
        storedAtCall.add(store.tokens!.refreshToken);
        if (access == 'acc_0') {
          throw const AmeerApiException(status: 401, code: 'session_expired');
        }
        return access;
      });
      expect(storedAtCall, ['amr_0', 'amr_1'], reason: 'retry after persist');
      expect(store.tokens!.refreshToken, 'amr_1');
      expect(session.tokens.refreshToken, 'amr_1');
      // acc_1 later expires too.
      await provider.fetchSessionCredential();
      expect(refreshTokensSent(), ['amr_0', 'amr_1']);
      expect(store.tokens!.refreshToken, 'amr_2');
      expect(
        store.tokens!.toJson().values,
        isNot(contains(anyOf('amr_0', 'amr_1'))),
      );
    });

    test('storage write fails after a refresh: the spent pair is deleted '
        'from storage (a restart signs in, never replays it)', () async {
      final failing = _FailingWriteStore(
        const AmeerTokens(accessToken: 'acc_0', refreshToken: 'amr_0'),
      );
      final s2 = AmeerAuthSession(
        api: ameer.api(),
        store: failing,
        tokens: failing.tokens!,
        delay: (_) async {},
      );
      ameer
        ..on(_mint, (_) => err(401, 'session_expired'))
        ..on(_mint, (_) => json(200, grantBody()))
        ..on(_refresh, (_) => json(200, tokensBody('acc_1', 'amr_1')));
      await AmeerAuthProvider(s2).fetchSessionCredential();
      expect(failing.tokens, isNull, reason: 'amr_0 removed');
      expect(s2.tokens.refreshToken, 'amr_1');
    });

    test('network re-sends stop inside the 30 s replay window', () async {
      var t = DateTime.utc(2026, 11, 28, 12);
      final s2 = AmeerAuthSession(
        api: ameer.api(),
        store: store,
        tokens: store.tokens!,
        now: () => t,
        delay: (d) async => t = t.add(d),
        networkRetryDelays: const [
          Duration(seconds: 10),
          Duration(seconds: 10),
          Duration(seconds: 10),
          Duration(seconds: 10),
        ],
      );
      ameer
        ..on(_mint, (_) => err(401, 'session_expired'))
        ..on(_refresh, (_) {
          t = t.add(const Duration(seconds: 1));
          throw const SocketException('lost');
        });
      await thrown(AmeerAuthProvider(s2).fetchSessionCredential());
      // t=0 send, +10 s, +10 s; a 4th send would be past 25 s.
      expect(refreshTokensSent(), ['amr_0', 'amr_0', 'amr_0']);
    });
  });

  test('Bearer 403 account_disabled on /v1/me → signed out', () async {
    ameer.on('/v1/me', (_) => err(403, 'account_disabled'));
    final e = await thrown(session.authorized(session.api.me));
    expect(e, isA<AmeerSignedOutException>());
    expect((e as AmeerSignedOutException).blocked, isTrue);
  });
  test('sign-out during a refresh in flight: the rotated pair is never '
      'kept or stored (no silent restore)', () async {
    final release = Completer<void>();
    ameer
      ..on(_mint, (_) => err(401, 'not_authenticated'))
      ..on(_mint, (_) => json(200, grantBody(token: 'nxs_after')));
    ameer.on(_refresh, (_) async {
      await release.future;
      return json(200, tokensBody('acc_1', 'amr_1'));
    });
    final pending = thrown(provider.fetchSessionCredential());
    await Future<void>.delayed(const Duration(milliseconds: 10));
    session.close();
    await store.clear(); // the app's wipe
    release.complete();
    final e = await pending;
    expect(e, isA<StarSphereSignedOutException>());
    expect(store.tokens, isNull, reason: 'storage stays wiped');
    expect(session.tokens.accessToken, 'acc_0', reason: 'new pair dropped');
    expect(ameer.count(_mint), 1, reason: 'no mint after sign-out');
    await expectLater(
      session.authorized((a) async => a),
      throwsA(isA<AmeerSignedOutException>()),
    );
  });
}

final class _FailingWriteStore extends InMemoryAmeerSessionStore {
  _FailingWriteStore(super.tokens);
  @override
  Future<void> write(AmeerTokens t) async => throw StateError('keychain');
}
