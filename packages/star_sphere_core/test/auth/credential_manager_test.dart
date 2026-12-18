import 'dart:async';

import 'package:clock/clock.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:test/test.dart';

final class _Counting implements StarSphereAuthProvider {
  _Counting(this.lifetime);
  final Duration lifetime;
  int calls = 0;
  final completers = <Completer<SessionCredential>>[];

  @override
  Future<SessionCredential> fetchSessionCredential() {
    calls++;
    final c = Completer<SessionCredential>();
    completers.add(c);
    return c.future;
  }

  void release() {
    for (final c in completers.where((c) => !c.isCompleted)) {
      c.complete(
        SessionCredential(
          token: 't$calls',
          expiresAt: clock.now().add(lifetime),
        ),
      );
    }
  }
}

void main() {
  rejectedTokenTests();
  group('CredentialManager', () {
    test('caches a valid credential', () async {
      final p = MockAuthProvider(lifetime: const Duration(minutes: 10));
      final m = CredentialManager(p);
      final a = await m.getValid();
      final b = await m.getValid();
      expect(identical(a, b), isTrue);
      expect(p.issuedCount, 1);
    });

    test('refreshes within the (adaptive) skew window', () async {
      final t0 = DateTime.utc(2026);
      final p = MockAuthProvider(lifetime: const Duration(seconds: 20));
      final m = CredentialManager(p, refreshSkew: const Duration(seconds: 30));
      await withClock(Clock.fixed(t0), () async {
        await m.getValid();
        await m.getValid();
        expect(
          p.issuedCount,
          1,
          reason: '30s skew shrinks to lifetime/4 = 5s for a 20s token',
        );
      });
      await withClock(
        Clock.fixed(t0.add(const Duration(seconds: 16))),
        () async {
          await m.getValid();
          expect(p.issuedCount, 2, reason: 'inside the last 5s');
        },
      );
    });

    test('collapses concurrent refreshes', () async {
      final p = _Counting(const Duration(minutes: 5));
      final m = CredentialManager(p);
      final f1 = m.getValid();
      final f2 = m.getValid();
      p.release();
      final r = await Future.wait([f1, f2]);
      expect(p.calls, 1);
      expect(identical(r[0], r[1]), isTrue);
    });

    test('wraps provider failures as AuthenticationException', () async {
      final m = CredentialManager(
        MockAuthProvider(failWith: StateError('nope')),
        transientRetryDelays: const [],
      );
      expect(
        m.getValid(),
        throwsA(
          isA<AuthenticationException>()
              .having((e) => e.retryable, 'retryable', isTrue)
              .having((e) => e.signedOut, 'signedOut', isFalse),
        ),
      );
    });

    test('rejects already-expired credentials', () async {
      final m = CredentialManager(
        MockAuthProvider(lifetime: const Duration(seconds: -1)),
      );
      expect(m.getValid(), throwsA(isA<AuthenticationException>()));
    });
  });

  group('adaptive refresh skew', () {
    test('short-lived credentials are not refreshed on every call', () async {
      final provider = MockAuthProvider(lifetime: const Duration(seconds: 4));
      final manager = CredentialManager(provider); // default skew 30 s
      final t0 = DateTime(2026, 1, 1, 12);
      await withClock(Clock.fixed(t0), () async {
        await manager.getValid();
        await manager.getValid();
        expect(provider.issuedCount, 1, reason: 'outside the last quarter');
      });
      await withClock(
        Clock.fixed(t0.add(const Duration(milliseconds: 3500))),
        () async {
          await manager.getValid();
          expect(provider.issuedCount, 2, reason: 'inside the last quarter');
        },
      );
    });
  });

  group('signed-out vs transient (host seam)', () {
    test(
      'signed-out: no retry, latched, state reported, resume re-arms',
      () async {
        final p = _Scripted([
          const StarSphereSignedOutException('session_expired'),
        ]);
        final m = CredentialManager(
          p,
          transientRetryDelays: const [Duration.zero],
        );
        final states = <StarSphereAuthState>[];
        m.states.listen(states.add);
        await expectLater(
          m.getValid(),
          throwsA(
            isA<AuthenticationException>()
                .having((e) => e.signedOut, 'signedOut', isTrue)
                .having((e) => e.retryable, 'retryable', isFalse),
          ),
        );
        expect(p.calls, 1, reason: 'never retried');
        expect(m.isSignedOut, isTrue);
        // Latched: renewals and forced refreshes do not reach the provider.
        await expectLater(
          m.getValid(),
          throwsA(isA<AuthenticationException>()),
        );
        await expectLater(
          m.forceRefresh(),
          throwsA(isA<AuthenticationException>()),
        );
        expect(p.calls, 1);
        m.resume();
        expect(m.state, StarSphereAuthState.unknown);
        final c = await m.getValid();
        expect(c.token, 'ok2');
        expect(m.state, StarSphereAuthState.authenticated);
        await Future<void>.delayed(Duration.zero);
        expect(states, [
          StarSphereAuthState.signedOut,
          StarSphereAuthState.unknown,
          StarSphereAuthState.authenticated,
        ]);
      },
    );

    test('transient: retried with back-off, then succeeds', () async {
      final p = _Scripted([StateError('503'), const SocketLike()]);
      final m = CredentialManager(
        p,
        transientRetryDelays: const [Duration.zero, Duration.zero],
      );
      final c = await m.getValid();
      expect(p.calls, 3);
      expect(c.token, 'ok3');
      expect(m.isSignedOut, isFalse);
    });

    test('transient: exhausted retries surface a retryable error', () async {
      final p = _Scripted([StateError('a'), StateError('b'), StateError('c')]);
      final m = CredentialManager(
        p,
        transientRetryDelays: const [Duration.zero, Duration.zero],
      );
      await expectLater(
        m.getValid(),
        throwsA(
          isA<AuthenticationException>().having(
            (e) => e.retryable,
            'retryable',
            isTrue,
          ),
        ),
      );
      expect(p.calls, 3);
      expect(m.state, StarSphereAuthState.unknown, reason: 'not signed out');
    });

    test('NexaException from the provider passes through', () async {
      final p = _Scripted([const QuotaExceededException(quotaKind: 'x')]);
      final m = CredentialManager(p, transientRetryDelays: const []);
      await expectLater(m.getValid(), throwsA(isA<QuotaExceededException>()));
    });

    test(
      'a fetch in flight during signOut never repopulates the cache',
      () async {
        final p = _Counting(const Duration(minutes: 5));
        final m = CredentialManager(p);
        final pending = m.getValid();
        m.signOut();
        p.release();
        await expectLater(
          pending,
          throwsA(
            isA<AuthenticationException>().having(
              (e) => e.signedOut,
              'signedOut',
              isTrue,
            ),
          ),
        );
        expect(m.current, isNull);
        // Signed in again: a new fetch, not the abandoned one.
        m.resume();
        final next = m.getValid();
        p.release();
        expect((await next).token, 't2');
        expect(p.calls, 2);
      },
    );
  });
}

/// Fails with each scripted error in turn, then issues `ok<n>`.
final class _Scripted implements StarSphereAuthProvider {
  _Scripted(this.failures);
  final List<Object> failures;
  int calls = 0;

  @override
  Future<SessionCredential> fetchSessionCredential() async {
    calls++;
    if (calls <= failures.length) throw failures[calls - 1];
    return SessionCredential(
      token: 'ok$calls',
      expiresAt: clock.now().add(const Duration(minutes: 15)),
    );
  }
}

final class SocketLike implements Exception {
  const SocketLike();
}

/// Always issues the same token (a fixed developer token).
final class _Static implements StarSphereAuthProvider {
  @override
  Future<SessionCredential> fetchSessionCredential() async => SessionCredential(
    token: 'fixed-dev-token',
    expiresAt: clock.now().add(const Duration(hours: 1)),
  );
}

void rejectedTokenTests() {
  group('CredentialManager · rejected tokens (401)', () {
    test('concurrent 401s of one token share one renewal', () async {
      final p = _Counting(const Duration(minutes: 10));
      final m = CredentialManager(p);
      final first = m.getValid();
      p.release();
      final t1 = (await first).token;
      final a = m.forceRefresh(rejectedToken: t1);
      final b = m.forceRefresh(rejectedToken: t1);
      final c = m.forceRefresh(rejectedToken: t1);
      p.release();
      final r = await Future.wait([a, b, c]);
      expect(p.calls, 2, reason: 'one initial fetch + one renewal');
      expect(r.map((x) => x.token).toSet(), {'t2'});
    });

    test('a stale 401 after the renewal reuses the new token', () async {
      final p = _Counting(const Duration(minutes: 10));
      final m = CredentialManager(p);
      final f = m.getValid();
      p.release();
      final t1 = (await f).token;
      final renew = m.forceRefresh(rejectedToken: t1);
      p.release();
      expect((await renew).token, 't2');
      // A request that went out with t1 before the renewal comes back 401.
      final late = await m.forceRefresh(rejectedToken: t1);
      expect(late.token, 't2');
      expect(p.calls, 2, reason: 'no extra renewal');
    });

    test(
      'renewal handing back the rejected token fails, never cached',
      () async {
        final p = _Static();
        final m = CredentialManager(p, transientRetryDelays: const []);
        final t = (await m.getValid()).token;
        await expectLater(
          m.forceRefresh(rejectedToken: t),
          throwsA(
            isA<AuthenticationException>()
                .having((e) => e.retryable, 'retryable', isFalse)
                .having((e) => e.signedOut, 'signedOut', isFalse),
          ),
        );
        expect(m.current, isNull);
        expect(m.wasRejected(t), isTrue);
        // Every later request fails locally instead of re-sending it.
        await expectLater(
          m.getValid(),
          throwsA(isA<AuthenticationException>()),
        );
      },
    );

    test('an expired token is renewed before use', () async {
      final p = _Counting(const Duration(minutes: 10));
      final m = CredentialManager(p);
      final start = clock.now();
      final f = m.getValid();
      p.release();
      await f;
      await withClock(
        Clock.fixed(start.add(const Duration(minutes: 11))),
        () async {
          final g = m.getValid();
          p.release();
          expect((await g).token, 't2');
        },
      );
    });
  });
}
