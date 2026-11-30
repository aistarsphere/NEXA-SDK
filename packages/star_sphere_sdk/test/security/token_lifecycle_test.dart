// Star Sphere token lifecycle at the request level (incident 2026-11-30,
// `invalid_token` on voice create): a refused token is renewed once and the
// request retried once; concurrent chat + voice 401s share one renewal; a
// renewal that hands back the refused token is never sent again; an expired
// token is renewed before the request leaves.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/src/data/network/dio_factory.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// Issues `tok<n>`, or always the same token when [fixed].
final class _Provider implements StarSphereAuthProvider {
  _Provider({this.fixed = false, this.lifetime = const Duration(minutes: 10)});
  final bool fixed;
  final Duration lifetime;
  int calls = 0;
  Completer<void>? gate;

  @override
  Future<SessionCredential> fetchSessionCredential() async {
    calls++;
    await gate?.future;
    return SessionCredential(
      token: fixed ? 'fixed-dev-token' : 'tok$calls',
      expiresAt: DateTime.now().toUtc().add(lifetime),
    );
  }
}

/// Answers 401 for tokens in [refused], 200 otherwise; records what was sent.
final class _Gateway implements HttpClientAdapter {
  _Gateway(this.refused);
  final Set<String> refused;
  final sent = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final auth = options.headers['Authorization'] as String? ?? '';
    final token = auth.replaceFirst('Bearer ', '');
    sent.add(token);
    final bad = refused.contains(token);
    return ResponseBody.fromString(
      jsonEncode(
        bad
            ? {
                'error': {'code': 'invalid_token', 'message': 'x'},
              }
            : {'ok': true},
      ),
      bad ? 401 : 200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Dio _dio(CredentialManager credentials, _Gateway gateway) => DioFactory.create(
  config: StarSphereConfig(
    applicationId: 'app_test',
    gatewayBaseUri: Uri.parse('https://gw.example.com/nexa/api'),
    environment: NexaEnvironment.development,
  ),
  credentials: credentials,
  logger: const NoopNexaLogger(),
)..httpClientAdapter = gateway;

void main() {
  test('invalid token: renewed once, request retried once', () async {
    final provider = _Provider();
    final credentials = CredentialManager(provider);
    final gateway = _Gateway({'tok1'});
    final dio = _dio(credentials, gateway);
    final r = await dio.post<Object?>('/v1/sdk/voice/sessions');
    expect(r.statusCode, 200);
    expect(gateway.sent, ['tok1', 'tok2']);
    expect(provider.calls, 2);
  });

  test('concurrent chat + voice 401s share one renewal', () async {
    final provider = _Provider();
    final credentials = CredentialManager(provider);
    final gateway = _Gateway({'tok1'});
    final dio = _dio(credentials, gateway);
    await credentials.getValid(); // tok1 cached
    provider.gate = Completer<void>();
    final calls = [
      dio.post<Object?>('/v1/sdk/sessions'),
      dio.post<Object?>('/v1/sdk/voice/sessions'),
      dio.post<Object?>('/v1/sdk/conversations'),
    ];
    await Future<void>.delayed(const Duration(milliseconds: 20));
    provider.gate!.complete();
    final rs = await Future.wait(calls);
    expect(rs.every((r) => r.statusCode == 200), isTrue);
    expect(provider.calls, 2, reason: 'initial + exactly one renewal');
    expect(gateway.sent.where((t) => t == 'tok1').length, 3);
    expect(gateway.sent.where((t) => t == 'tok2').length, 3);
  });

  test('a renewal that returns the refused token stops: no repeated sends '
      'of an invalid credential', () async {
    final provider = _Provider(fixed: true);
    final credentials = CredentialManager(
      provider,
      transientRetryDelays: const [],
    );
    final gateway = _Gateway({'fixed-dev-token'});
    final dio = _dio(credentials, gateway);
    await expectLater(
      dio.post<Object?>('/v1/sdk/voice/sessions'),
      throwsA(isA<DioException>()),
    );
    expect(gateway.sent, ['fixed-dev-token'], reason: 'sent once, not retried');
    // Later chat / voice requests fail locally; the gateway sees nothing.
    for (final path in ['/v1/sdk/sessions', '/v1/sdk/voice/sessions']) {
      await expectLater(
        dio.post<Object?>(path),
        throwsA(isA<DioException>()),
      );
    }
    expect(gateway.sent, hasLength(1));
  });

  test('an expired token is renewed before the request is sent', () async {
    final provider = _Provider(lifetime: const Duration(seconds: 2));
    final credentials = CredentialManager(provider);
    final gateway = _Gateway(const {});
    final dio = _dio(credentials, gateway);
    await dio.get<Object?>('/v1/sdk/tools');
    await Future<void>.delayed(const Duration(milliseconds: 2100));
    await dio.get<Object?>('/v1/sdk/tools');
    expect(gateway.sent, ['tok1', 'tok2']);
  });
}
