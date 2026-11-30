// AmeerApi: request shape and error decoding (no network).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexa_example/ameer/ameer_api.dart';

import 'fakes.dart';

void main() {
  AmeerApi apiWith(MockClientHandler h) => AmeerApi(
    baseUri: Uri.parse('https://ameer.test/base/'),
    client: MockClient(h),
    now: () => DateTime.utc(2026, 11, 28, 12),
  );

  Future<AmeerApiException> failure(Future<Object?> f) async {
    try {
      await f;
    } on AmeerApiException catch (e) {
      return e;
    }
    fail('expected AmeerApiException');
  }

  test('sign-in posts the id token and parses the session', () async {
    late http.Request seen;
    final api = apiWith((r) async {
      seen = r;
      return json(200, tokensBody('acc', 'amr_1'));
    });
    final t = await api.signInWithGoogle('gid');
    expect(seen.method, 'POST');
    expect(seen.url.toString(), 'https://ameer.test/base/v1/auth/google');
    expect(seen.body, '{"id_token":"gid"}');
    expect(seen.headers['Authorization'], isNull);
    expect(t.accessToken, 'acc');
    expect(t.refreshToken, 'amr_1');
    expect(t.user!.displayName, 'Test User');
    expect(t.toString(), isNot(contains('acc')));
  });

  test('Bearer routes send the access token; logout accepts 204', () async {
    final seen = <http.Request>[];
    final api = apiWith((r) async {
      seen.add(r);
      return r.url.path.endsWith('logout')
          ? http.Response('', 204)
          : json(200, grantBody());
    });
    await api.logout('acc');
    final g = await api.starSphereSessionToken('acc', locale: 'ar');
    expect(seen.map((r) => r.headers['Authorization']), [
      'Bearer acc',
      'Bearer acc',
    ]);
    expect(seen.first.body, '{}');
    expect(seen.last.body, '{"locale":"ar"}');
    expect(g.applicationId, 'app_ameer');
    expect(g.baseUrl, Uri.parse('https://star.test/nexa/api'));
    expect(g.scopes, contains('voice:session'));
  });

  test('error body: code, retryable and Retry-After seconds', () async {
    final api = apiWith(
      (_) async => err(429, 'rate_limited', headers: {'retry-after': '7'}),
    );
    final e = await failure(api.refresh('amr_1'));
    expect(e.status, 429);
    expect(e.code, 'rate_limited');
    expect(e.retryable, isTrue);
    expect(e.retryAfter, const Duration(seconds: 7));
    expect(e.toString(), isNot(contains('amr_1')));
  });

  test('Retry-After as an HTTP date', () async {
    final api = apiWith(
      (_) async => err(
        503,
        'google_unavailable',
        headers: {'retry-after': 'Sat, 28 Nov 2026 12:00:30 GMT'},
      ),
    );
    final e = await failure(api.signInWithGoogle('gid'));
    expect(e.retryAfter, const Duration(seconds: 30));
  });

  test('assistant unavailable codes on the token route', () async {
    for (final code in ['star_sphere_unavailable', 'not_configured']) {
      final api = apiWith((_) async => err(503, code));
      final e = await failure(api.starSphereSessionToken('acc'));
      expect(e.assistantUnavailable, isTrue, reason: code);
    }
    final api = apiWith((_) async => err(403, 'subject_blocked'));
    expect(
      (await failure(api.starSphereSessionToken('a'))).code,
      'subject_blocked',
    );
  });

  test('a non-JSON error page keeps the status', () async {
    final api = apiWith((_) async => http.Response('<html>bad gw</html>', 502));
    final e = await failure(api.me('acc'));
    expect(e.status, 502);
    expect(e.code, 'http_502');
    expect(e.retryable, isTrue);
  });

  test('no response is a network error (transient)', () async {
    final api = apiWith((_) async => throw const SocketException('down'));
    final e = await failure(api.refresh('amr_1'));
    expect(e.isNetwork, isTrue);
    expect(e.status, isNull);
    final api2 = apiWith((_) async => throw http.ClientException('reset'));
    expect((await failure(api2.me('a'))).isNetwork, isTrue);
  });

  test('a timeout is a network error', () async {
    final api = AmeerApi(
      baseUri: Uri.parse('https://ameer.test'),
      client: MockClient(
        (_) => Future.delayed(
          const Duration(seconds: 1),
          () => http.Response('{}', 200),
        ),
      ),
      timeout: const Duration(milliseconds: 10),
    );
    expect((await failure(api.me('a'))).isNetwork, isTrue);
  });

  test('a 200 without the documented shape is invalid_response', () async {
    final api = apiWith((_) async => json(200, {'unexpected': true}));
    final e = await failure(api.starSphereSessionToken('a'));
    expect(e.code, 'invalid_response');
    expect(e.retryable, isTrue);
  });
}
