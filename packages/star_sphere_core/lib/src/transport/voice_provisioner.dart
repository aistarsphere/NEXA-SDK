import 'package:star_sphere_core/src/ids/ids.dart';
import 'package:star_sphere_core/src/voice/voice_effective_config.dart';
import 'package:star_sphere_core/src/voice/voice_grant.dart';

/// The SDK calls of the NEXA voice API (contract `nexa.voice.v1` §3,
/// backend handoff 1.0.0). Implemented by `GatewayVoiceProvisioner`
/// (nexa_sdk). The SDK never talks to LiveKit's server API or holds API keys.
abstract interface class VoiceProvisioner {
  /// `POST /v1/sdk/voice/sessions`. Returns only after the agent joined
  /// the room. Throws a `NexaException`; notably `ServerException` with
  /// `serverCode: 'voice_unavailable'` and a `retryAfter` when no agent
  /// could be provided (nothing was created).
  Future<VoiceGrant> create({
    required String languageTag,
    SessionId? chatSessionId,

    /// labeeb.sdk/1: the shared conversation; with [clientTools] it also
    /// requests tools (`tools: true`).
    String? conversationId,
    List<String> clientTools = const [],

    /// interaction/v1 §9.1: renderer tokens for the call's tool session
    /// (`interactions`, `interactions.proposal/1`, …), sent only with tools.
    /// Empty: nothing is requested (the call keeps the fallback card).
    List<String> requestedCapabilities = const [],

    /// Incoming calls (proposed `incoming-call-v1` §3): the invitation the
    /// user answered. The call is then created by
    /// `POST /v1/sdk/voice/invitations/{id}/accept` (same body, same grant),
    /// so the agent knows why it called. A gateway without that route
    /// (`404`/`405`) gets an ordinary create instead. `410
    /// invitation_ended` (cancelled, expired, answered elsewhere) is thrown.
    String? invitationId,
  });

  /// `POST /v1/sdk/voice/sessions/{id}/token`: fresh join token for the
  /// same identity. Throws `VoiceSessionOverException` when the session is
  /// over (`410 voice_session_ended`) or the refresh budget is used up
  /// (`429 rate_limited`, `retryable: false`).
  Future<VoiceGrant> refreshToken(VoiceGrant grant);

  /// `GET /v1/sdk/voice/sessions/{id}`: authoritative status. Call it after
  /// any disconnect before choosing between "ended" and "reconnect".
  Future<VoiceSessionStatus> status(String voiceSessionId);

  /// `GET /v1/sdk/voice/sessions/{id}/config`: the configuration the
  /// session runs with (frozen server snapshot; read-only diagnostics).
  /// Proposed gateway contract. Throws a `NexaException`: a session that is
  /// not the caller's answers `404` (`ServerException`, `statusCode: 404`),
  /// a gateway without the route too.
  Future<VoiceEffectiveConfig> effectiveConfig(String voiceSessionId);

  /// `DELETE /v1/sdk/voice/sessions/{id}` (idempotent). Must be called on
  /// every exit path. Returns the final status, or null when the call could
  /// not be made (network); never throws.
  Future<VoiceSessionStatus?> end(String voiceSessionId);
}

/// The voice session cannot be resumed: refresh answered `410` or the
/// refresh budget is exhausted. The caller should read [status] (or `GET`)
/// and stop.
final class VoiceSessionOverException implements Exception {
  const VoiceSessionOverException(this.code, [this.message]);

  /// `voice_session_ended` or `rate_limited`.
  final String code;
  final String? message;

  @override
  String toString() => 'VoiceSessionOverException($code)';
}
