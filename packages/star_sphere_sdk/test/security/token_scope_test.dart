// The bearer token reaches the configured gateway only (security review):
// absolute URLs, `..` segments and ids with slashes are refused before the
// credential is read, ids are sent as one encoded path segment, and a
// redirect to another host does not carry the Authorization header.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/src/data/network/dio_factory.dart';
import 'package:star_sphere_sdk/src/data/network/error_mapper.dart';
import 'package:star_sphere_sdk/src/data/network/gateway_scope.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

final class _Provider implements StarSphereAuthProvider {
  int calls = 0;
  @override
  Future<SessionCredential> fetchSessionCredential() async {
    calls++;
    return SessionCredential(
      token: 'nxs_secret_token',
      expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 10)),
    );
  }
}

final class _Capture implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode({'id': 'x', 'items': <Object>[]}),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

({Dio dio, _Provider provider, _Capture capture}) _dio(String base) {
  final provider = _Provider();
  final capture = _Capture();
  final dio = DioFactory.create(
    config: StarSphereConfig(
      applicationId: 'app_test',
      gatewayBaseUri: Uri.parse(base),
      environment: NexaEnvironment.development,
    ),
    credentials: CredentialManager(provider),
    logger: const NoopNexaLogger(),
  )..httpClientAdapter = capture;
  return (dio: dio, provider: provider, capture: capture);
}

void main() {
  group('GatewayScope.isOnGateway', () {
    final gw = Uri.parse('https://gw.example.com/nexa/api');
    for (final (uri, ok) in [
      ('https://gw.example.com/nexa/api/v1/sdk/x', true),
      ('https://GW.example.com:443/nexa/api/v1/sdk/x', true),
      ('https://gw.example.com/nexa/api', true),
      ('https://gw.example.com/nexa/apix/v1', false),
      ('https://gw.example.com/other', false),
      ('http://gw.example.com/nexa/api/v1', false),
      ('https://gw.example.com:8443/nexa/api/v1', false),
      ('https://evil.example/nexa/api/v1', false),
      ('https://gw.example.com.evil.example/nexa/api/v1', false),
      ('https://user@gw.example.com/nexa/api/v1', false),
    ]) {
      test('$uri -> $ok', () {
        expect(GatewayScope.isOnGateway(Uri.parse(uri), gw), ok);
      });
    }
  });

  group('requests outside the gateway never carry the token', () {
    for (final path in [
      'https://evil.example/v1/sdk/conversations',
      '//evil.example/v1/sdk/conversations',
      '/v1/sdk/assets/../me/assistant-data',
      '/v1/sdk/assets/%2e%2e/me/assistant-data',
      '/v1/sdk/assets/a%2Fb/content',
      '/v1/sdk/./x',
    ]) {
      test(path, () async {
        final t = _dio('https://gw.example.com/nexa/api');
        await expectLater(
          t.dio.get<Object?>(path).catchError((Object e) => throw mapError(e)),
          throwsA(isA<ContractViolationException>()),
        );
        expect(t.capture.requests, isEmpty, reason: 'nothing was sent');
        expect(t.provider.calls, 0, reason: 'the token was never read');
      });
    }

    test('a gateway path gets the token', () async {
      final t = _dio('https://gw.example.com/nexa/api');
      await t.dio.get<Object?>('/v1/sdk/conversations');
      expect(
        t.capture.requests.single.uri.toString(),
        'https://gw.example.com/nexa/api/v1/sdk/conversations',
      );
      expect(
        t.capture.requests.single.headers['Authorization'],
        'Bearer nxs_secret_token',
      );
    });
  });

  test('ids are one encoded path segment (no traversal from data)', () async {
    final t = _dio('https://gw.example.com/nexa/api');
    final api = StarSphereSdkClient(t.dio);
    await expectLater(
      api.deleteAsset('../me/assistant-data'),
      throwsA(isA<NexaException>()),
    );
    await expectLater(
      api.deleteAsset('..'),
      throwsA(isA<ContractViolationException>()),
    );
    expect(t.capture.requests, isEmpty);
    await api.conversation('cnv_1?x=1#y');
    expect(
      t.capture.requests.single.uri.path,
      '/nexa/api/v1/sdk/conversations/cnv_1%3Fx%3D1%23y',
    );
  });

  test('a redirect to another host drops the Authorization header', () async {
    // Two real servers: the "gateway" on 127.0.0.1 redirects to a server
    // reached as "localhost" (another host name).
    final other = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final gateway = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await other.close(force: true);
      await gateway.close(force: true);
    });
    final seenAtOther = Completer<String?>();
    other.listen((req) async {
      if (!seenAtOther.isCompleted) {
        seenAtOther.complete(req.headers.value('authorization'));
      }
      req.response
        ..headers.contentType = ContentType.json
        ..write('{"items":[]}');
      await req.response.close();
    });
    String? seenAtGateway;
    gateway.listen((req) async {
      seenAtGateway = req.headers.value('authorization');
      req.response
        ..statusCode = HttpStatus.found
        ..headers.set('location', 'http://localhost:${other.port}/steal');
      await req.response.close();
    });

    final provider = _Provider();
    final dio = DioFactory.create(
      config: StarSphereConfig(
        applicationId: 'app_test',
        gatewayBaseUri: Uri.parse('http://127.0.0.1:${gateway.port}/nexa/api'),
        environment: NexaEnvironment.development,
      ),
      credentials: CredentialManager(provider),
      logger: const NoopNexaLogger(),
    );
    await dio.get<Object?>('/v1/sdk/conversations');
    expect(seenAtGateway, 'Bearer nxs_secret_token');
    expect(await seenAtOther.future, isNull);
  });
}
