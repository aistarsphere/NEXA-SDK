// AUTH-14 (a): no automatic retry for answers that cannot get better
// (400/404/422, not retryable); the session is kept.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/ameer/ameer_api.dart';
import 'package:nexa_example/ameer/ameer_session_controller.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'fakes.dart';

const _mint = '/v1/me/star-sphere/session-token';
const _refresh = '/v1/auth/refresh';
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

  group('AUTH-14 automatic retry', () {
    const delays = [Duration(seconds: 10), Duration(seconds: 30)];

    for (final status in [400, 404, 422]) {
      testWidgets('mint $status (not retryable): no automatic retry; "Try '
          'again" still works', (tester) async {
        ameer
          ..on(_mint, (_) => err(status, 'bad_request'))
          ..on(_mint, (_) => err(status, 'bad_request'))
          ..on(_mint, (_) => err(503, 'not_configured'))
          ..on(_mint, (_) => err(503, 'not_configured'));
        final c = controller(stored: _stored, retryDelays: delays);
        unawaited(c.start());
        await tester.pump();
        expect(c.phase, AmeerPhase.unavailable);
        expect(c.issue, AmeerIssue.temporarilyUnavailable);
        expect(c.hasSession, isTrue);
        expect(store.tokens, isNotNull, reason: 'never a sign-out');
        expect(ameer.count(_mint), 1);

        await tester.pump(const Duration(hours: 1));
        expect(ameer.count(_mint), 1, reason: 'no retry loop');
        expect(c.phase, AmeerPhase.unavailable);

        // "Try again" on the retry screen.
        unawaited(c.retry());
        await tester.pump();
        expect(ameer.count(_mint), 2);
        await tester.pump(const Duration(hours: 1));
        expect(ameer.count(_mint), 2);

        // A retryable answer brings the back-off back.
        unawaited(c.retry());
        await tester.pump();
        expect(ameer.count(_mint), 3);
        expect(c.issue, AmeerIssue.assistantUnavailable);
        await tester.pump(const Duration(seconds: 11));
        expect(ameer.count(_mint), 4, reason: 'back-off resumed');
        expect(events, isNot(contains('storage.clear')));
        c.dispose();
      });
    }

    testWidgets('refresh 400 (not retryable): no automatic retry, session '
        'kept', (tester) async {
      ameer
        ..on(_mint, (_) => err(401, 'not_authenticated'))
        ..on(_refresh, (_) => err(400, 'invalid_request'));
      final c = controller(stored: _stored, retryDelays: delays);
      unawaited(c.start());
      await tester.pump();
      expect(c.phase, AmeerPhase.unavailable);
      expect(ameer.count(_refresh), 1);
      await tester.pump(const Duration(hours: 1));
      expect(ameer.count(_refresh), 1);
      expect(ameer.count(_mint), 1);
      expect(store.tokens, isNotNull);
      expect(events, isNot(contains('storage.clear')));
      c.dispose();
    });

    testWidgets('a 4xx that says retryable still retries', (tester) async {
      ameer.on(
        _mint,
        (_) => json(404, {
          'error': {'code': 'not_found', 'message': 'm', 'retryable': true},
        }),
      );
      final c = controller(stored: _stored, retryDelays: delays);
      unawaited(c.start());
      await tester.pump();
      expect(ameer.count(_mint), 1);
      await tester.pump(const Duration(seconds: 11));
      expect(ameer.count(_mint), 2);
      c.dispose();
    });

    for (final (status, code) in [
      (503, 'not_configured'),
      (500, 'internal'),
      (429, 'rate_limited'),
      (410, 'gone'),
    ]) {
      testWidgets('control: mint $status keeps the automatic retry', (
        tester,
      ) async {
        ameer.on(_mint, (_) => err(status, code));
        final c = controller(stored: _stored, retryDelays: delays);
        unawaited(c.start());
        await tester.pump();
        expect(c.phase, AmeerPhase.unavailable);
        expect(ameer.count(_mint), 1);
        await tester.pump(const Duration(seconds: 11));
        expect(ameer.count(_mint), 2);
        c.dispose();
      });
    }

    testWidgets('control: no network keeps the automatic retry', (
      tester,
    ) async {
      ameer.on(_mint, (_) => throw const SocketException('offline'));
      final c = controller(stored: _stored, retryDelays: delays);
      unawaited(c.start());
      await tester.pump();
      expect(c.phase, AmeerPhase.unavailable);
      expect(ameer.count(_mint), 1);
      await tester.pump(const Duration(seconds: 11));
      expect(ameer.count(_mint), 2);
      c.dispose();
    });

    testWidgets('control: a failing SDK start keeps the automatic retry', (
      tester,
    ) async {
      ameer.on(_mint, (_) => json(200, grantBody()));
      var calls = 0;
      final c = controller(
        stored: _stored,
        retryDelays: delays,
        createClient: (_, _) async {
          calls++;
          throw StateError('no SDK');
        },
      );
      unawaited(c.start());
      await tester.pump();
      expect(c.phase, AmeerPhase.unavailable);
      expect(calls, 1);
      await tester.pump(const Duration(seconds: 11));
      expect(calls, 2);
      c.dispose();
    });
  });
}
