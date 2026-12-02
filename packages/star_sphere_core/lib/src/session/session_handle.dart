import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:star_sphere_core/src/config/nexa_capability.dart';
import 'package:star_sphere_core/src/ids/ids.dart';

part 'session_handle.freezed.dart';

/// Server-granted description of an active session.
@freezed
abstract class SessionHandle with _$SessionHandle {
  const SessionHandle._();

  const factory SessionHandle({
    required SessionId sessionId,
    required DateTime expiresAt,

    /// Capabilities the gateway actually granted (policy-filtered).
    required Set<NexaCapability> grantedCapabilities,

    /// Sequence to resume from when reconnecting (0 for a new session).
    @Default(0) int lastSequence,

    /// labeeb.sdk/1: the server-owned conversation this session joined.
    String? conversationId,

    /// Every `granted_capabilities` string as sent, including tokens
    /// without a [NexaCapability] (e.g. `interactions`,
    /// `interactions.proposal/1`).
    @Default(<String>{}) Set<String> grantedCapabilityTokens,
  }) = _SessionHandle;

  /// Whether [capability] was granted.
  bool has(NexaCapability capability) =>
      grantedCapabilities.contains(capability);

  /// Whether the raw capability [token] was granted.
  bool grants(String token) => grantedCapabilityTokens.contains(token);
}
