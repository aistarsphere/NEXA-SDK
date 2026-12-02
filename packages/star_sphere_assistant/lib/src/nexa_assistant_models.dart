/// Events from the device.
sealed class NexaAssistantEvent {
  const NexaAssistantEvent();

  static NexaAssistantEvent? fromMap(Map<Object?, Object?> m) =>
      switch (m['type']) {
        'call' when m['event'] == 'end_requested' => NexaCallEndRequested(
          reason: m['reason'] as String? ?? 'notification',
        ),
        _ => null,
      };
}

/// The user asked to end the call outside the app: the "End call" action
/// of the call notification (`notification`) or the app was swiped away
/// (`task_removed`). The host ends the call.
final class NexaCallEndRequested extends NexaAssistantEvent {
  const NexaCallEndRequested({required this.reason});
  final String reason;
}

/// The in-call foreground service was asked for and accepted
/// (`NexaCallServiceStart.ok`), but Android then refused to put it in the
/// foreground and it stopped itself: nothing holds the call in the
/// background. The call itself goes on.
///
/// Delivered on `NexaAssistant.callServiceFailures`; deliberately not an
/// [NexaAssistantEvent] (a new subtype would break exhaustive switches).
final class NexaCallServiceStartFailed {
  const NexaCallServiceStartFailed({required this.reason});

  static NexaCallServiceStartFailed? tryParse(Map<Object?, Object?> m) =>
      m['type'] == 'call' && m['event'] == 'start_failed'
      ? NexaCallServiceStartFailed(
          reason: m['reason'] as String? ?? 'start_failed',
        )
      : null;

  final String reason;
}

/// Result of asking for the in-call foreground service.
final class NexaCallServiceStart {
  const NexaCallServiceStart({required this.ok, this.reason});

  factory NexaCallServiceStart.fromMap(Map<Object?, Object?> m) =>
      NexaCallServiceStart(ok: m['ok'] == true, reason: m['reason'] as String?);

  /// The service holds the microphone while the app is in the background.
  final bool ok;

  /// Why not: `unsupported`, `not_foreground` (Android 14+ only allows the
  /// start while the app is on screen), `permission_denied` (the microphone
  /// permission is not granted yet) or `fgs_blocked`.
  final String? reason;
}
