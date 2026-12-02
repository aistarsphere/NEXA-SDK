import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';
import 'package:star_sphere_sdk/src/data/gateway/gateway_dtos.dart';

part 'nexa_gateway_api.g.dart';

/// Typed client for the session routes of the gateway's SDK surface
/// (`/v1/sdk/sessions/...`: create, events, messages, cancel, end).
///
/// These routes are part of the live contract `labeeb.sdk/1`
/// (`docs/contracts/labeeb-sdk-1/contract-1.0.0.json`; what was checked
/// against a production gateway is listed in `INTEGRATION-MATRIX.md` next
/// to it). They were first written down as the 0.2.0 proposal
/// (`docs/contracts/nexa-gateway-api.proposed.yaml`). Two routes of that
/// proposal are RESERVED in the live contract and must not be relied on:
/// `tool-actions` always answers 409 and `permissions` is accepted and
/// discarded; the tool lifecycle uses `/tool-calls/...`
/// (`StarSphereSdkClient`). The GPU Manager is never called from here: it
/// sits behind the gateway.
@RestApi()
abstract class NexaGatewayApi {
  factory NexaGatewayApi(Dio dio, {String? baseUrl}) = _NexaGatewayApi;

  @POST('/v1/sdk/sessions')
  Future<SessionDto> createSession(@Body() CreateSessionRequestDto body);

  /// Long-poll for events after [after]. The server holds the request up to
  /// [waitMs] when nothing is pending. (SSE is the preferred upgrade path.)
  @GET('/v1/sdk/sessions/{sessionId}/events')
  Future<EventPageDto> pollEvents(
    @Path('sessionId') String sessionId,
    @Query('after') int after,
    @Query('wait_ms') int waitMs,
  );

  @POST('/v1/sdk/sessions/{sessionId}/messages')
  Future<void> postMessage(
    @Path('sessionId') String sessionId,
    @Body() MessageRequestDto body,
    @Header('Idempotency-Key') String idempotencyKey,
  );

  @POST('/v1/sdk/sessions/{sessionId}/tool-actions')
  Future<void> postToolAction(
    @Path('sessionId') String sessionId,
    @Body() Map<String, Object?> action,
  );

  @POST('/v1/sdk/sessions/{sessionId}/permissions/{requestId}')
  Future<void> reportPermission(
    @Path('sessionId') String sessionId,
    @Path('requestId') String requestId,
    @Body() PermissionResultDto body,
  );

  @POST('/v1/sdk/sessions/{sessionId}/messages/{messageId}/cancel')
  Future<void> cancelMessage(
    @Path('sessionId') String sessionId,
    @Path('messageId') String messageId,
  );

  @DELETE('/v1/sdk/sessions/{sessionId}')
  Future<void> endSession(@Path('sessionId') String sessionId);
}
