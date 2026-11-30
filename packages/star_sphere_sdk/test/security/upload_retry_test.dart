// AUTH-10: an upload answered 401 is retried once with the renewed token
// and the whole body again. The audit expected the retry to fail ("stream
// already listened to"); it does not: `Stream.fromIterable` can be listened
// to more than once and the chunk iterable is re-iterated. These tests pin
// that, so a change of the body type cannot break the retry unnoticed.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/src/data/network/dio_factory.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

final class _Provider implements StarSphereAuthProvider {
  int calls = 0;

  @override
  Future<SessionCredential> fetchSessionCredential() async {
    calls++;
    return SessionCredential(
      token: 'tok$calls',
      expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 10)),
    );
  }
}

typedef _Attempt = ({
  String token,
  List<int> body,
  Duration? sendTimeout,
  String path,
});

/// Drains every request body like a real adapter (so a consumed stream
/// fails here, as it does on the socket); 401 for tokens in [refused].
final class _Gateway implements HttpClientAdapter {
  _Gateway({this.refused = const {}, this.sendTimesOut = false});
  final Set<String> refused;
  final bool sendTimesOut;
  final attempts = <_Attempt>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = requestStream == null
        ? const <int>[]
        : await requestStream.expand((c) => c).toList();
    final token = '${options.headers['Authorization']}'.replaceFirst(
      'Bearer ',
      '',
    );
    attempts.add((
      token: token,
      body: body,
      sendTimeout: options.sendTimeout,
      path: options.path,
    ));
    if (sendTimesOut) {
      throw DioException.sendTimeout(
        timeout: options.sendTimeout ?? Duration.zero,
        requestOptions: options,
      );
    }
    final bad = refused.contains(token);
    return ResponseBody.fromString(
      jsonEncode(
        bad
            ? {
                'error': {'code': 'invalid_token', 'message': 'x'},
              }
            : {'id': 'ast_1', 'kind': 'file', 'mime': 'application/pdf'},
      ),
      bad ? 401 : 201,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

StarSphereSdkClient _api(_Provider provider, _Gateway gateway) =>
    StarSphereSdkClient(
      DioFactory.create(
        config: StarSphereConfig(
          applicationId: 'app_test',
          gatewayBaseUri: Uri.parse('https://gw.example.com/nexa/api'),
          environment: NexaEnvironment.development,
        ),
        credentials: CredentialManager(provider),
        logger: const NoopNexaLogger(),
      )..httpClientAdapter = gateway,
    );

void main() {
  // More than one 32 kB chunk.
  final bytes = Uint8List.fromList(List.generate(70000, (i) => i % 251));

  group('AUTH-10 upload retry after a 401', () {
    test('one renewal, one retry, the whole body sent again', () async {
      final provider = _Provider();
      final gateway = _Gateway(refused: {'tok1'});
      final progress = <double>[];
      final asset = await _api(provider, gateway).uploadAsset(
        'cnv_1',
        bytes,
        mime: 'application/pdf',
        onProgress: progress.add,
      );
      expect(asset.id, 'ast_1');
      expect(provider.calls, 2);
      expect([for (final a in gateway.attempts) a.token], ['tok1', 'tok2']);
      expect(gateway.attempts[0].body, bytes);
      expect(gateway.attempts[1].body, bytes);
      // The progress callback still reports the retry.
      expect(progress.last, 1.0);
    });

    test('the renewed token refused as well: no third attempt', () async {
      final provider = _Provider();
      final gateway = _Gateway(refused: {'tok1', 'tok2'});
      await expectLater(
        _api(
          provider,
          gateway,
        ).uploadAsset('cnv_1', bytes, mime: 'application/pdf'),
        throwsA(isA<AuthenticationException>()),
      );
      expect([for (final a in gateway.attempts) a.token], ['tok1', 'tok2']);
      expect(provider.calls, 2);
    });
  });
}
