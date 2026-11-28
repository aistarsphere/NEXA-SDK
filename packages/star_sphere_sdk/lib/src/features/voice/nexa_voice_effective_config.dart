import 'package:flutter/foundation.dart';
import 'package:star_sphere_core/star_sphere_core.dart';

/// Where [NexaVoiceEffectiveConfigState] stands.
enum NexaEffectiveConfigStatus {
  /// No voice session yet (or a new call is starting and nothing is known).
  none,

  /// A voice session exists; its configuration is being read.
  loading,

  /// [NexaVoiceEffectiveConfigState.config] holds the server's answer.
  available,

  /// The latest read failed; see [NexaVoiceEffectiveConfigState.reason].
  unavailable,
}

/// Why the effective configuration is unavailable.
enum NexaEffectiveConfigUnavailableReason {
  /// `404`: the session is not the caller's, or the gateway has no such
  /// route (older gateway).
  notFound,

  /// `401` / `403`: the SDK token was refused.
  unauthorized,

  /// The gateway could not be reached or timed out.
  network,

  /// The response was not a usable configuration object.
  invalidResponse,

  /// Any other server or client failure.
  other;

  static NexaEffectiveConfigUnavailableReason of(NexaException e) =>
      switch (e) {
        ServerException(statusCode: 404) => notFound,
        AuthenticationException() ||
        CapabilityNotGrantedException() => unauthorized,
        NetworkException() => network,
        ContractViolationException() || TransportException() => invalidResponse,
        _ => other,
      };
}

/// Read-only diagnostics: the configuration the current (or last) voice
/// session runs with, as reported by the gateway. See
/// `NexaVoiceController.effectiveConfig`.
///
/// [config] only ever holds a value received for [voiceSessionId]; it is
/// cleared when a new call starts, so nothing from a previous call is ever
/// shown for the next one. Nothing here is filled in locally.
@immutable
final class NexaVoiceEffectiveConfigState {
  const NexaVoiceEffectiveConfigState({
    this.status = NexaEffectiveConfigStatus.none,
    this.voiceSessionId,
    this.config,
    this.fetchedAt,
    this.reason,
    this.error,
    this.refreshing = false,
  });

  final NexaEffectiveConfigStatus status;

  /// The voice session this state describes.
  final String? voiceSessionId;

  /// The last configuration received for [voiceSessionId] (kept after a
  /// later read fails: [status] then says `unavailable`).
  final VoiceEffectiveConfig? config;

  /// Device time when [config] was received.
  final DateTime? fetchedAt;

  /// Set when [status] is `unavailable`.
  final NexaEffectiveConfigUnavailableReason? reason;

  /// The failure behind [reason].
  final NexaException? error;

  /// A read is in flight.
  final bool refreshing;

  NexaVoiceEffectiveConfigState copyWith({
    NexaEffectiveConfigStatus? status,
    VoiceEffectiveConfig? config,
    DateTime? fetchedAt,
    NexaEffectiveConfigUnavailableReason? reason,
    NexaException? error,
    bool? refreshing,
    bool clearFailure = false,
  }) => NexaVoiceEffectiveConfigState(
    status: status ?? this.status,
    voiceSessionId: voiceSessionId,
    config: config ?? this.config,
    fetchedAt: fetchedAt ?? this.fetchedAt,
    reason: clearFailure ? null : (reason ?? this.reason),
    error: clearFailure ? null : (error ?? this.error),
    refreshing: refreshing ?? this.refreshing,
  );

  @override
  bool operator ==(Object other) =>
      other is NexaVoiceEffectiveConfigState &&
      other.status == status &&
      other.voiceSessionId == voiceSessionId &&
      other.config == config &&
      other.fetchedAt == fetchedAt &&
      other.reason == reason &&
      other.error == error &&
      other.refreshing == refreshing;

  @override
  int get hashCode => Object.hash(
    status,
    voiceSessionId,
    config,
    fetchedAt,
    reason,
    error,
    refreshing,
  );

  @override
  String toString() =>
      'NexaVoiceEffectiveConfigState(${status.name}, $voiceSessionId, '
      'reason: ${reason?.name}, refreshing: $refreshing, $config)';
}
