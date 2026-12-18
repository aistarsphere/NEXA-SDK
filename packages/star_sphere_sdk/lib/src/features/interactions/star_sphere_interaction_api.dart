import 'package:meta/meta.dart';
import 'package:star_sphere_core/star_sphere_core.dart';

/// The three interaction/v1 routes of `labeeb.sdk/1` (handoff §4).
/// Implemented by `StarSphereSdkClient`; tests use fakes.
///
/// Gateway refusals throw [StarSphereInteractionException]; a request that
/// timed out throws it with [StarSphereInteractionException.timedOut] (not
/// a failure: the outcome arrives as events). Other failures (network,
/// authentication) throw the SDK's `NexaException`s.
abstract interface class StarSphereInteractionApi {
  /// `GET /v1/sdk/sessions/{sid}/interactions?open=true`: the session's
  /// open interactions (`pending`, `presented`, `approved`, `executing`).
  Future<List<InteractionView>> openInteractions(String sessionId);

  /// `GET /v1/sdk/sessions/{sid}/interactions/{iid}`.
  Future<InteractionView> interaction(String sessionId, String interactionId);

  /// `POST /v1/sdk/sessions/{sid}/interactions/{iid}/answer`. Returns the
  /// answered interaction's view; for `edit`, the NEW interaction that
  /// supersedes it. `approve` waits for the provider (≤ 120 s), so the
  /// request allows [starSphereApproveReceiveTimeout].
  ///
  /// Draft 9: for `invoke` / `more` the returned view is the SOURCE
  /// interaction's, with [InteractionView.invoked] naming what was started;
  /// the resulting document arrives as its own `interaction_presented`.
  /// Refusals: 409 `not_invokable`, 409 `voice_session`, 429 `rate_limited`
  /// (with [StarSphereInteractionException.retryAfterSeconds]), and 422
  /// `invalid_values` with `issues` for `submit` as for `edit`.
  Future<InteractionView> answerInteraction(
    String sessionId,
    String interactionId,
    InteractionAnswer answer,
  );
}

/// Receive timeout of an `approve` answer (the provider has up to 120 s).
const Duration starSphereApproveReceiveTimeout = Duration(seconds: 135);

/// A refusal of an interaction route: the gateway's stable `error.code`
/// (switch on it, never on a message), whether a retry may succeed, and
/// the field issues of a 422 `invalid_values`.
@immutable
final class StarSphereInteractionException implements Exception {
  const StarSphereInteractionException({
    required this.code,
    this.status,
    this.retryable = false,
    this.issues = const [],
    this.retryAfterSeconds,
  });

  /// The request was sent but its answer timed out: the platform may
  /// still be working on it.
  const StarSphereInteractionException.timeout()
    : code = 'timeout',
      status = null,
      retryable = false,
      issues = const [],
      retryAfterSeconds = null;

  /// `stale_revision`, `interaction_not_answerable`, `interaction_expired`,
  /// `session_ended`, `invalid_values`, `assistant_busy`, `not_invokable`,
  /// `rate_limited`, `voice_session`, … (open set).
  final String code;

  /// HTTP status, null for a timeout.
  final int? status;
  final bool retryable;
  final List<InteractionIssue> issues;

  /// 429 `rate_limited`: `error.retry_after_seconds` (else the
  /// `Retry-After` header, in seconds). Never retry sooner; the SDK never
  /// retries by itself. Null when the gateway gave none.
  final int? retryAfterSeconds;

  /// [retryAfterSeconds] as a duration.
  Duration? get retryAfter =>
      retryAfterSeconds == null ? null : Duration(seconds: retryAfterSeconds!);

  bool get timedOut => code == 'timeout' && status == null;

  @override
  String toString() =>
      'StarSphereInteractionException($code, status: $status, '
      'issues: ${issues.length})';
}
