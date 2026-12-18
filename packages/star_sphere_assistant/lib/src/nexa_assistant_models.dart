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

/// Where an incoming call is (native incoming calls, see
/// `NexaAssistant.incomingCalls`).
enum NexaIncomingCallState {
  ringing,
  answered,
  declined,
  missed,
  cancelled,

  /// An answered call was hung up from the system's call screen (iOS
  /// CallKit, a headset, a car): the host ends its voice call.
  ended,
}

/// A change of an incoming call: it rings, the user answered or declined
/// it, it expired unanswered (`missed`) or the caller withdrew it
/// (`cancelled`). Delivered on `NexaAssistant.incomingCalls`; like
/// [NexaCallServiceStartFailed] not an [NexaAssistantEvent].
final class NexaIncomingCall {
  const NexaIncomingCall({
    required this.callId,
    required this.state,
    this.conversationId,
    this.overLock = false,
    this.callerName,
  });

  static NexaIncomingCall? tryParse(Map<Object?, Object?>? m) {
    if (m == null || m['type'] != 'incoming_call') return null;
    final id = m['call_id'];
    final state = NexaIncomingCallState.values
        .where((s) => s.name == m['event'])
        .firstOrNull;
    if (id is! String || id.isEmpty || state == null) return null;
    return NexaIncomingCall(
      callId: id,
      state: state,
      conversationId: m['conversation_id'] as String?,
      overLock: m['over_lock'] == true,
      callerName: m['caller_name'] as String?,
    );
  }

  /// Ringing: the name the ringing screen shows (the app's default when the
  /// push named none). Display only; never logged.
  final String? callerName;

  /// Answered on a locked phone: the app is shown over the lock screen for
  /// this call (Android).
  final bool overLock;

  /// The invitation id the push carried.
  final String callId;
  final NexaIncomingCallState state;

  /// The conversation the call belongs to, when the push named one.
  final String? conversationId;

  @override
  bool operator ==(Object other) =>
      other is NexaIncomingCall &&
      other.callId == callId &&
      other.state == state &&
      other.conversationId == conversationId;

  @override
  int get hashCode => Object.hash(callId, state, conversationId);
}

/// Whether the phone is locked, and whether an answered call is shown over
/// the lock screen (Android). Delivered on `NexaAssistant.deviceLock`.
final class NexaDeviceLock {
  const NexaDeviceLock({required this.locked, required this.overLock});

  static NexaDeviceLock? tryParse(Map<Object?, Object?>? m) {
    if (m == null || m['type'] != 'device' || m['event'] != 'lock') {
      return null;
    }
    final locked = m['locked'];
    if (locked is! bool) return null;
    return NexaDeviceLock(locked: locked, overLock: m['over_lock'] == true);
  }

  final bool locked;
  final bool overLock;
}
