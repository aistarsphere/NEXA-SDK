import 'package:dio/dio.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/data/network/gateway_scope.dart';
import 'package:star_sphere_sdk/src/version.dart';
import 'package:uuid/uuid.dart';

/// Builds the SDK's [Dio] instance. One per `StarSphereClient`; never shared with
/// the host's own HTTP stack.
abstract final class DioFactory {
  static Dio create({
    required StarSphereConfig config,
    required CredentialManager credentials,
    required NexaLogger logger,
    NexaDiagnostics diagnostics = const NoopNexaDiagnostics(),
  }) {
    final dio = Dio(
      BaseOptions(
        baseUrl: config.gatewayBaseUri.toString(),
        connectTimeout: config.connectTimeout,
        receiveTimeout: config.receiveTimeout,
        headers: {
          'Accept': 'application/json',
          'X-Nexa-App-Id': config.applicationId,
          'X-Nexa-Sdk-Version': nexaSdkVersion,
        },
      ),
    );
    dio.interceptors.addAll([
      _RequestIdInterceptor(),
      // Before auth, so a 401 is recorded before the one refresh-and-retry.
      if (diagnostics.enabled) _DiagnosticsInterceptor(diagnostics),
      _AuthInterceptor(credentials, dio, logger, config.gatewayBaseUri),
      if (config.environment.allowsVerboseLogging) _LogInterceptor(logger),
    ]);
    return dio;
  }
}

final class _RequestIdInterceptor extends Interceptor {
  static const _uuid = Uuid();

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.headers.putIfAbsent('X-Request-Id', _uuid.v4);
    handler.next(options);
  }
}

/// Attaches the session credential and retries exactly once after a 401 with
/// a force-refreshed credential.
///
/// The token goes to the configured gateway only: a request whose path is
/// not a plain path under the gateway base (an absolute URL, `..`, an
/// encoded slash) is refused before the credential is read.
final class _AuthInterceptor extends Interceptor {
  _AuthInterceptor(this._credentials, this._dio, this._logger, this._gateway);

  final CredentialManager _credentials;
  final Dio _dio;
  final NexaLogger _logger;
  final Uri _gateway;
  static const _retriedKey = 'nexa.auth.retried';
  String? _lastSent;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (!GatewayScope.isSafePath(options.path) ||
        !GatewayScope.isOnGateway(options.uri, _gateway)) {
      handler.reject(
        DioException(
          requestOptions: options,
          error: const ContractViolationException(
            'Request refused: not a path under the gateway base.',
            path: 'request.path',
          ),
        ),
      );
      return;
    }
    try {
      final credential = await _credentials.getValid();
      options.headers['Authorization'] = 'Bearer ${credential.token}';
      final fp = credentialFingerprint(credential.token);
      if (fp != _lastSent) {
        // Which credential the requests carry (fingerprint only).
        _lastSent = fp;
        _logger.log(NexaLogLevel.info, 'auth: requests use credential fp=$fp');
      }
      handler.next(options);
    } on Object catch (error, stack) {
      handler.reject(
        DioException(requestOptions: options, error: error, stackTrace: stack),
      );
    }
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final alreadyRetried = err.requestOptions.extra[_retriedKey] == true;
    if (err.response?.statusCode != 401 || alreadyRetried) {
      handler.next(err);
      return;
    }
    final sent = err.requestOptions.headers['Authorization'];
    final sentToken = sent is String && sent.startsWith('Bearer ')
        ? sent.substring(7)
        : null;
    _logger.log(
      NexaLogLevel.info,
      'Gateway returned 401; refreshing credential once '
      '(sent fp=${sentToken == null ? '-' : credentialFingerprint(sentToken)}).',
    );
    try {
      // The refused token is never sent again; a renewal another request
      // already made (or is making) is reused instead of minting again.
      final fresh = await _credentials.forceRefresh(rejectedToken: sentToken);
      _logger.log(
        NexaLogLevel.info,
        'auth: refreshed credential fp=${credentialFingerprint(fresh.token)}',
      );
      final options = err.requestOptions
        ..headers['Authorization'] = 'Bearer ${fresh.token}'
        ..extra[_retriedKey] = true;
      final response = await _dio.fetch<Object?>(options);
      handler.resolve(response);
    } on DioException catch (retryError) {
      handler.next(retryError);
    } on Object catch (error, stack) {
      handler.next(
        DioException(
          requestOptions: err.requestOptions,
          error: error,
          stackTrace: stack,
        ),
      );
    }
  }
}

final class _LogInterceptor extends Interceptor {
  _LogInterceptor(this._logger);
  final NexaLogger _logger;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    _logger.log(NexaLogLevel.debug, '→ ${options.method} ${options.uri.path}');
    handler.next(options);
  }

  @override
  void onResponse(
    Response<Object?> response,
    ResponseInterceptorHandler handler,
  ) {
    _logger.log(
      NexaLogLevel.debug,
      '← ${response.statusCode} ${response.requestOptions.uri.path}',
    );
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    _logger.log(
      NexaLogLevel.warning,
      '✗ ${err.response?.statusCode ?? err.type.name} ${err.requestOptions.uri.path}',
    );
    handler.next(err);
  }
}

/// One `http.request` diagnostic per call: method, path (no query), status,
/// duration to response headers, our `X-Request-Id`, the server's request id
/// header and the gateway error code. Never headers or bodies.
final class _DiagnosticsInterceptor extends Interceptor {
  _DiagnosticsInterceptor(this._diagnostics);
  final NexaDiagnostics _diagnostics;
  static const _watchKey = 'nexa.diag.watch';

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.extra[_watchKey] = Stopwatch()..start();
    handler.next(options);
  }

  @override
  void onResponse(
    Response<Object?> response,
    ResponseInterceptorHandler handler,
  ) {
    _record(response.requestOptions, response, null);
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    _record(err.requestOptions, err.response, err);
    handler.next(err);
  }

  void _record(
    RequestOptions options,
    Response<Object?>? response,
    DioException? error,
  ) {
    final watch = options.extra[_watchKey];
    final path = options.uri.path;
    String? errorCode;
    final data = response?.data;
    if (data is Map && data['error'] is Map) {
      final code = (data['error'] as Map)['code'];
      if (code is String) errorCode = code;
    }
    _diagnostics.record('http.request', {
      'channel': path.contains('/voice/') ? 'voice' : 'chat',
      'method': options.method,
      'path': path,
      'status': response?.statusCode,
      'ms': watch is Stopwatch ? watch.elapsedMilliseconds : null,
      'stream': options.responseType == ResponseType.stream,
      'request_id': options.headers['X-Request-Id']?.toString(),
      'server_request_id':
          response?.headers.value('x-request-id') ??
          response?.headers.value('x-nexa-request-id'),
      'error_code': errorCode,
      'retry_after': response?.headers.value('retry-after'),
      if (error != null) 'dio_error': error.type.name,
      'auth_retry': options.extra[_AuthInterceptor._retriedKey] == true,
    });
  }
}
