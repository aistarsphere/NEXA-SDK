import 'package:meta/meta.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_realtime/star_sphere_realtime.dart'
    show NexaAudioProcessingPolicy;
import 'package:star_sphere_ui/star_sphere_ui.dart' show NexaVoiceHold;

/// Speaking levels during a call, each 0..1 (see [NexaVoiceController.levels]).
@immutable
final class NexaVoiceLevels {
  const NexaVoiceLevels({this.local = 0, this.agent = 0});
  static const silent = NexaVoiceLevels();

  /// The user's microphone.
  final double local;

  /// The assistant's voice.
  final double agent;
}

/// Audio-quality counters of the current call, for QA and the debug panel
/// (see [NexaVoiceController.stats]). Reset when a call starts. No content.
@immutable
final class NexaVoiceCallStats {
  const NexaVoiceCallStats({
    this.interruptions = 0,
    this.speechStarts = 0,
    this.unmuteMs,
    this.muteMs,
    this.listeningSignal,
    this.lastListeningSignal,
    this.snapshotCaps,
  });

  /// Server-confirmed interruptions (`interrupted`) of the assistant. In
  /// echo test T1 the user is silent, so every one is a self-interruption.
  final int interruptions;

  /// `user_speech_started` events from the server (the server heard
  /// "speech"; while the user is silent, that is echo or noise).
  final int speechStarts;

  /// How long the last microphone enable / disable took in the engine.
  final int? unmuteMs;
  final int? muteMs;

  /// The listening-control RPC method the agent announced, or null when it
  /// announced none (nothing is sent).
  final String? listeningSignal;

  /// The last listening-control send, e.g. `false (mute): sent`.
  final String? lastListeningSignal;

  /// Whether the last `session_state` / `resume` answer carried
  /// `capabilities.client_signals`: `present`, `missing`, or null if none
  /// was seen yet this call.
  final String? snapshotCaps;

  NexaVoiceCallStats copyWith({
    int? interruptions,
    int? speechStarts,
    int? unmuteMs,
    int? muteMs,
    String? listeningSignal,
    bool clearListeningSignal = false,
    String? lastListeningSignal,
    String? snapshotCaps,
  }) => NexaVoiceCallStats(
    interruptions: interruptions ?? this.interruptions,
    speechStarts: speechStarts ?? this.speechStarts,
    unmuteMs: unmuteMs ?? this.unmuteMs,
    muteMs: muteMs ?? this.muteMs,
    listeningSignal: clearListeningSignal
        ? null
        : (listeningSignal ?? this.listeningSignal),
    lastListeningSignal: lastListeningSignal ?? this.lastListeningSignal,
    snapshotCaps: snapshotCaps ?? this.snapshotCaps,
  );
}

/// Snapshot of the live voice session exposed to hosts and to the capsule.
@immutable
final class NexaVoiceState {
  const NexaVoiceState({
    this.phase = VoiceState.idle,
    this.muted = false,
    this.transcript = const [],
    this.agentIdentity,
    this.agentPresent = false,
    this.agentAudioActive = false,
    this.eventsVerified = true,
    this.rejectedEvents = 0,
    this.error,
    this.endReason,
    this.voiceIdentity,
    this.switchingVoice = false,
    this.interruptConfirmed = false,
    this.hold,
    this.agentIssue,
  });

  /// The voice of this call as the gateway reported it at start (null when
  /// not reported).
  final VoiceIdentity? voiceIdentity;

  /// Restarting the call so a newly activated voice applies.
  final bool switchingVoice;

  /// The agent confirmed (`interrupted`) that the user cut the assistant
  /// off. The UI says "Interrupted" only then; before that the user is
  /// merely heard (the interruption is the agent's decision).
  final bool interruptConfirmed;

  /// Machine state (see `VoiceState`).
  final VoiceState phase;

  /// Local microphone muted by the user.
  final bool muted;

  /// Live transcript, oldest first. Partial lines are replaced in place.
  final List<VoiceTranscriptEntry> transcript;

  final String? agentIdentity;
  final bool agentPresent;

  /// The platform holds the audio (a phone call, or on Android another app
  /// such as a WhatsApp call): the microphone is off until it ends, then
  /// the user's own mute choice applies again. Null when not held.
  final NexaVoiceHold? hold;

  /// The last recoverable agent `error` of this call, while it is current:
  /// the reply failed but the call goes on (show a short, non-blocking "say
  /// that again" note, never as [error]). Cleared when the user speaks, a
  /// reply plays, after [NexaVoiceOptions.agentNoticeDuration], or when a
  /// new call starts. Never set for a failed call: that is [error].
  final NexaVoiceAgentIssue? agentIssue;

  /// Whether any platform hold is active.
  bool get phoneCallHold => hold != null;

  /// True while a remote audio track from the assistant is subscribed, i.e.
  /// agent audio is actually being received and played by the engine.
  final bool agentAudioActive;

  /// Agent events are always signature-verified under contract v1; kept
  /// for diagnostics and API stability.
  final bool eventsVerified;

  /// Count of agent packets dropped by the verifier (diagnostics).
  final int rejectedEvents;

  /// Last error to surface, if any.
  final NexaException? error;

  /// Why the call ended, when it did: `user`, `quota_exceeded`, `expired`,
  /// `microphone_denied`, `failed`, `agent_lost` / `agent_unavailable`, or
  /// `server:<end_reason>` for other server-side ends (contract §7).
  final String? endReason;

  bool get isActive =>
      phase != VoiceState.idle &&
      phase != VoiceState.ended &&
      phase != VoiceState.disconnected &&
      !phase.isTerminal;

  NexaVoiceState copyWith({
    VoiceState? phase,
    bool? muted,
    List<VoiceTranscriptEntry>? transcript,
    String? agentIdentity,
    bool? agentPresent,
    bool? agentAudioActive,
    bool? eventsVerified,
    int? rejectedEvents,
    NexaException? error,
    bool clearError = false,
    String? endReason,
    bool clearEndReason = false,
    VoiceIdentity? voiceIdentity,
    bool clearVoiceIdentity = false,
    bool? switchingVoice,
    bool? interruptConfirmed,
    NexaVoiceHold? hold,
    bool clearHold = false,
    NexaVoiceAgentIssue? agentIssue,
    bool clearAgentIssue = false,
  }) => NexaVoiceState(
    phase: phase ?? this.phase,
    muted: muted ?? this.muted,
    transcript: transcript ?? this.transcript,
    agentIdentity: agentIdentity ?? this.agentIdentity,
    agentPresent: agentPresent ?? this.agentPresent,
    agentAudioActive: agentAudioActive ?? this.agentAudioActive,
    eventsVerified: eventsVerified ?? this.eventsVerified,
    rejectedEvents: rejectedEvents ?? this.rejectedEvents,
    error: clearError ? null : (error ?? this.error),
    endReason: clearEndReason ? null : (endReason ?? this.endReason),
    voiceIdentity: clearVoiceIdentity
        ? null
        : (voiceIdentity ?? this.voiceIdentity),
    switchingVoice: switchingVoice ?? this.switchingVoice,
    interruptConfirmed: interruptConfirmed ?? this.interruptConfirmed,
    hold: clearHold ? null : (hold ?? this.hold),
    agentIssue: clearAgentIssue ? null : (agentIssue ?? this.agentIssue),
  );
}

/// Typed events hosts can observe through `NexaVoiceController.events`.
sealed class NexaVoiceEvent {
  const NexaVoiceEvent(this.at);
  final DateTime at;
}

final class NexaVoicePhaseChanged extends NexaVoiceEvent {
  const NexaVoicePhaseChanged(super.at, {required this.from, required this.to});
  final VoiceState from;
  final VoiceState to;
}

final class NexaVoiceTranscriptUpdated extends NexaVoiceEvent {
  const NexaVoiceTranscriptUpdated(super.at, this.entry);
  final VoiceTranscriptEntry entry;
}

final class NexaVoiceAgentPresence extends NexaVoiceEvent {
  const NexaVoiceAgentPresence(
    super.at, {
    required this.identity,
    required this.present,
  });
  final String identity;
  final bool present;
}

final class NexaVoiceMuteChanged extends NexaVoiceEvent {
  const NexaVoiceMuteChanged(super.at, {required this.muted});
  final bool muted;
}

/// A reply failed on the agent (an `error` that is not an explicit `fatal`,
/// voice-stability contract §3); the call continues. Codes and component
/// only; never content.
@immutable
final class NexaVoiceAgentIssue {
  const NexaVoiceAgentIssue({
    required this.code,
    required this.retryable,
    required this.at,
    this.component,
    this.recoverable = false,
  });

  /// Generic code, e.g. `llm_error`, `tts_failed`, `pipeline_error` (never
  /// provider text).
  final String code;

  /// `stt`, `llm`, `tts` or `pipeline`.
  final String? component;

  /// The agent retries that request itself.
  final bool retryable;

  /// The agent marked the error `recoverable`.
  final bool recoverable;
  final DateTime at;
}

/// [NexaVoiceState.agentIssue] was set: a reply failed, the call goes on.
final class NexaVoiceAgentIssueOccurred extends NexaVoiceEvent {
  const NexaVoiceAgentIssueOccurred(super.at, this.issue);
  final NexaVoiceAgentIssue issue;
}

final class NexaVoiceErrorOccurred extends NexaVoiceEvent {
  const NexaVoiceErrorOccurred(super.at, this.error);
  final NexaException error;
}

/// An agent packet failed verification (replay, bad signature, stale...).
final class NexaVoiceEventRejected extends NexaVoiceEvent {
  const NexaVoiceEventRejected(super.at, this.reason);
  final String reason;
}

/// The call's tool session was granted interaction/v1 renderers
/// (`tools.granted_capabilities`, contract §9.1): its reviews and cards
/// arrive on that session's event stream, not on the voice channel.
@immutable
final class NexaVoiceToolSession {
  const NexaVoiceToolSession({
    required this.toolsSessionId,
    required this.grantedCapabilities,
  });

  /// `tools.session_id` (`ses_*`).
  final String toolsSessionId;
  final Set<String> grantedCapabilities;
}

final class NexaVoiceEnded extends NexaVoiceEvent {
  const NexaVoiceEnded(super.at, this.reason);
  final String reason;
}

/// Host-configurable voice settings (the permitted knobs; everything else is
/// decided by the gateway).
@immutable
final class NexaVoiceOptions {
  const NexaVoiceOptions({
    this.startMuted = false,
    this.keepTranscript = true,
    this.maxTranscriptEntries = 50,
    this.allowLegacyHmac = false,
    this.restartOnVoiceActivation = true,
    this.backgroundGrace = const Duration(seconds: 25),
    this.rememberedSessionEndTimeout = const Duration(seconds: 4),
    this.holdOnPhoneCall = true,
    this.earlyMicrophone = true,
    this.audioProcessing = const NexaAudioProcessingPolicy(),
    this.microphoneFlowTimeout = const Duration(seconds: 15),
    this.waitForInterruptConfirmation = true,
    this.speakingSilenceTimeout = const Duration(milliseconds: 2500),
    this.postCallReconcileDelays = const [
      Duration(milliseconds: 500),
      Duration(milliseconds: 2500),
    ],
    this.agentNoticeDuration = const Duration(seconds: 6),
    this.playbackStopHangover = const Duration(milliseconds: 400),
    this.effectiveConfigFollowUp = const Duration(seconds: 5),
  });

  /// The effective configuration (`NexaVoiceController.effectiveConfig`) is
  /// read once the call connects and once more this long afterwards, when
  /// the agent has usually reported its voice-isolation runtime state.
  /// [Duration.zero] skips the second read.
  final Duration effectiveConfigFollowUp;

  /// How long [NexaVoiceState.agentIssue] stays after a recoverable agent
  /// error (it also clears when the user or the assistant speaks again).
  final Duration agentNoticeDuration;

  /// `client_event` playback: the assistant's audio must stay silent this
  /// long before `stopped` is reported, so pauses between words do not
  /// flap the state (and spend the agent's RPC budget). Kept short: the
  /// agent's half-duplex gate reopens listening only after `stopped` plus
  /// its own tail.
  final Duration playbackStopHangover;

  /// After `voice.profile.activate` succeeds during a call, end it and
  /// start a new one in the same conversation so the new voice applies.
  final bool restartOnVoiceActivation;

  /// How long a call may stay in the background when nothing holds it alive
  /// (see `NexaVoiceController.keepAliveInBackground`) before it is ended
  /// deliberately. Shorter than the server's reconnect grace (30 s) so the
  /// server is not left to its idle timeout.
  final Duration backgroundGrace;

  /// How long a new call waits for the voice sessions an earlier process
  /// left open to be ended (`StarSphere.initialize(voiceSessionStore:)`)
  /// before it is created anyway.
  final Duration rememberedSessionEndTimeout;

  /// With [earlyMicrophone]: how long "connecting" waits, after the
  /// agent is ready, for the microphone's audio to actually leave the device
  /// (publisher connected, packets sent). Past it the call fails with a
  /// network error rather than show "listening" while nothing is sent.
  final Duration microphoneFlowTimeout;

  /// True (default): publish the microphone as soon as the room connects,
  /// in parallel with waiting for the agent, and show "listening" only once
  /// the agent is ready **and** the microphone's audio is flowing (when the
  /// transport can report it, see `RealtimeMicrophoneFlowSource`). False: the earlier
  /// order (listening on `agent_ready`, then publish), which lost the
  /// user's first ~2 s on slow devices.
  final bool earlyMicrophone;

  /// Turn the microphone off while a phone call holds the audio (detected
  /// from the platform audio mode on Android, CallKit on iOS) and back on
  /// afterwards. Off: phone calls are left to the OS.
  final bool holdOnPhoneCall;

  /// True (default): while the assistant speaks, the UI keeps "speaking"
  /// until the server confirms an interruption (`interrupted`); echo and
  /// noise do not look like one. False: speech shows "listening to you" at
  /// once (the earlier behaviour).
  final bool waitForInterruptConfirmation;

  /// Safety net for "speaking": when the assistant's audio has been silent
  /// this long and no server event arrived meanwhile, the call returns to
  /// "listening" (a lost `assistant_turn_ended` or `interrupted` must not
  /// leave the UI stuck). [Duration.zero] disables it.
  final Duration speakingSilenceTimeout;

  /// After a call ends the open chat refetches the conversation at each of
  /// these delays, so the spoken turns the gateway recorded show up (the
  /// last turn is persisted around the `DELETE`). Empty disables it.
  final List<Duration> postCallReconcileDelays;

  /// Which echo canceller / noise suppressor the call microphone uses. The
  /// default keeps the engine's automatic choice (the platform canceller
  /// where the device has one) and switches to WebRTC's software canceller
  /// only on devices listed as having a broken platform one. See
  /// `docs/voice/AUDIO_AEC_INVESTIGATION_2026-11-23.md`.
  final NexaAudioProcessingPolicy audioProcessing;

  /// Join with the microphone muted.
  final bool startMuted;

  /// Keep a transcript in [NexaVoiceState.transcript].
  final bool keepTranscript;

  final int maxTranscriptEntries;

  /// Accept the backend's legacy `events.alg: "hmac-sha256"` mode. Off by
  /// default: the contract default is Ed25519 and the operator must enable
  /// legacy mode explicitly (security decision D2).
  final bool allowLegacyHmac;
}
