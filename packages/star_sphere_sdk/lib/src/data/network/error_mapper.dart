import 'dart:io';

import 'package:dio/dio.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/data/gateway/gateway_dtos.dart';

/// Maps transport failures to the public [NexaException] hierarchy. Widgets
/// and host code never see `DioException`.
NexaException mapError(Object error) {
  if (error is NexaException) return error;
  if (error is DioException) return _mapDio(error);
  if (error is SocketException) {
    return NetworkException(
      NexaErrorCode.networkUnreachable,
      'Network unreachable: ${error.message}',
      cause: error,
    );
  }
  if (error is HttpException) {
    // e.g. "Connection closed while receiving data" on a dropped stream.
    return NetworkException(
      NexaErrorCode.networkUnreachable,
      'Connection lost: ${error.message}',
      cause: error,
    );
  }
  return UnknownNexaException(error.toString(), cause: error);
}

NexaException _mapDio(DioException e) {
  // A NexaException raised inside an interceptor (e.g. the host's auth
  // provider reported the user signed out) keeps its type: never a
  // retryable transport error.
  final inner = e.error;
  if (inner is NexaException) return inner;
  switch (e.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.transformTimeout:
      return NetworkException(
        NexaErrorCode.networkTimeout,
        'Request timed out.',
        cause: e,
      );
    case DioExceptionType.connectionError:
      return NetworkException(
        NexaErrorCode.networkUnreachable,
        'Could not reach the gateway.',
        cause: e,
      );
    case DioExceptionType.cancel:
      return const CancelledException();
    case DioExceptionType.badCertificate:
      return TransportException(
        'TLS certificate rejected.',
        cause: e,
        retryable: false,
      );
    case DioExceptionType.badResponse:
      return _mapResponse(e);
    case DioExceptionType.unknown:
      if (inner is SocketException || inner is HttpException) {
        return mapError(inner!);
      }
      return TransportException('Transport failure: ${e.message}', cause: e);
  }
}

NexaException _mapResponse(DioException e) {
  final response = e.response;
  final status = response?.statusCode ?? 0;
  GatewayErrorDto? body;
  final data = response?.data;
  if (data is Map<String, Object?>) {
    final inner = data['error'];
    if (inner is Map<String, Object?>) {
      try {
        body = GatewayErrorDto.fromJson(inner);
      } on Object {
        body = null;
      }
    }
  }
  final message = body?.message ?? 'Gateway returned HTTP $status';
  switch (status) {
    case 401:
      return AuthenticationException(message, cause: e);
    case 403:
      return body?.code == 'capability_not_granted'
          ? CapabilityNotGrantedException(body?.quotaKind ?? 'unknown')
          : AuthenticationException(message, cause: e);
    case 410:
      return SessionExpiredException(message);
    case 402:
      return QuotaExceededException(quotaKind: body?.quotaKind ?? 'unknown');
    case 429:
      final retryAfter =
          body?.retryAfterSeconds ??
          int.tryParse(response?.headers.value('retry-after') ?? '');
      return RateLimitedException(
        retryAfter: retryAfter == null ? null : Duration(seconds: retryAfter),
        cause: e,
      );
    case 422:
      return ContractViolationException(message, cause: e);
    default:
      final retryAfter =
          body?.retryAfterSeconds ??
          int.tryParse(response?.headers.value('retry-after') ?? '');
      return ServerException(
        statusCode: status,
        message: message,
        serverCode: body?.code,
        retryAfter: retryAfter == null ? null : Duration(seconds: retryAfter),
        retryable: body?.retryable ?? status >= 500,
        cause: e,
      );
  }
}

/// The gateway's stable `error.code` behind [error] (any status), or null.
/// Contract rule: switch on `code`, never on `message`.
String? gatewayErrorCode(Object error) {
  if (error is ServerException && error.serverCode != null) {
    return error.serverCode;
  }
  final cause = error is NexaException ? error.cause : error;
  if (cause is DioException) {
    final data = cause.response?.data;
    if (data is Map && data['error'] is Map) {
      final code = (data['error'] as Map)['code'];
      if (code is String) return code;
    }
  }
  return null;
}

/// HTTP status behind [error], when it came from a response.
int? gatewayStatus(Object error) {
  if (error is ServerException) return error.statusCode;
  final cause = error is NexaException ? error.cause : error;
  return cause is DioException ? cause.response?.statusCode : null;
}

/// Gateway codes meaning "the server no longer knows an id this device
/// stored" (data reset, retention purge, deleted on another device). The
/// server is right to refuse; the client drops the id and starts afresh.
const staleStateErrorCodes = {
  'conversation_not_found',
  'session_not_found',
  'voice_session_not_found',
};

/// The stable `error.code` of [error] (from the JSON body, not the HTTP
/// status) is one of [staleStateErrorCodes].
bool isStaleStateError(Object error) =>
    staleStateErrorCodes.contains(gatewayErrorCode(error));

/// `conversation_not_found` (from the JSON error body).
bool isConversationNotFound(Object error) =>
    gatewayErrorCode(error) == 'conversation_not_found';

/// The last 6 characters of an id: enough to match server logs, not the id.
String idTail(String? id) =>
    id == null ? '-' : (id.length <= 6 ? id : id.substring(id.length - 6));
