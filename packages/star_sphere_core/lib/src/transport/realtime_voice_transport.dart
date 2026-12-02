import 'package:star_sphere_core/src/voice/voice_grant.dart';

/// Events emitted by a realtime voice transport.
///
/// With the LiveKit-based design the transport does **not** move audio
/// frames through Dart: capture and playback happen inside the WebRTC
/// engine. The transport therefore reports *what is happening* (connection,
/// who is speaking, transcripts, agent signals) and the voice controller
/// feeds these into `VoiceSessionMachine`.
///
/// Agent-originated events (`RealtimeAgent*`, transcripts, thinking,
/// interrupted, model busy, quota) arrive as signed data packets and are
/// only surfaced after `VoiceEventVerifier` accepted them. Rejected packets
/// surface as [RealtimeEventRejected] for diagnostics and never change state.
sealed class RealtimeVoiceEvent {
  const RealtimeVoiceEvent();
}

/// Room joined **and** the agent handshake succeeded (contract v1 §8: the
/// `resume` RPC answered, or a verified `agent_ready` / `session_state`
/// arrived). Emitted again after every successful rejoin.
final class RealtimeConnected extends RealtimeVoiceEvent {
  const RealtimeConnected();
}

/// Verified `agent_ready`: the agent pipeline is up for this session.
final class RealtimeAgentReady extends RealtimeVoiceEvent {
  const RealtimeAgentReady({this.capabilities = const {}});

  /// The event's `capabilities` object (contract §5). `client_signals`
  /// in it says which client→agent signals this agent accepts.
  final Map<String, Object?> capabilities;
}

/// Outcome of [RealtimeVoiceTransport.sendSignal].
enum RealtimeSignalResult {
  sent,

  /// The agent has no such method: stop sending it this session.
  unsupported,

  /// Not connected, timed out, rate limited or refused; may be retried.
  failed,
}

/// Verified `session_state` snapshot (pushed on every (re)join) or the
/// `state` of a `resume` RPC answer. [state] is a server state string
/// (`listening`, `user_speaking`, `thinking`, `ai_speaking`, ...).
final class RealtimeSessionSnapshot extends RealtimeVoiceEvent {
  const RealtimeSessionSnapshot({
    required this.state,
    this.lastSeq,
    this.capabilities,
  });
  final String state;
  final int? lastSeq;

  /// The agent's `capabilities`, repeated in every snapshot and `resume`
  /// answer so a client that missed `agent_ready` still learns them. Null
  /// when the server did not include them.
  final Map<String, Object?>? capabilities;
}

/// Verified agent `error{code, component, retryable, recoverable?, fatal?}`.
///
/// Voice-stability contract §3: the agent keeps the session after a
/// recoverable error (e.g. a TTS provider refused one sentence). Only an
/// error marked `fatal: true` (and not recoverable/retryable) ends the call
/// on the client; see [endsCall].
final class RealtimeAgentError extends RealtimeVoiceEvent {
  const RealtimeAgentError({
    required this.code,
    required this.retryable,
    this.component,
    this.recoverable = false,
    this.fatal = false,
  });
  final String code;
  final String? component;
  final bool retryable;

  /// The agent kept the session (`recoverable: true`).
  final bool recoverable;

  /// The agent says the session cannot continue (`fatal: true`).
  final bool fatal;

  /// Whether the client should end the call. `retryable: false` alone is
  /// not enough: workers before the contract sent it for per-turn failures
  /// (`pipeline_error` after a TTS refusal) and kept the session.
  bool get endsCall => fatal && !recoverable && !retryable;
}

/// The `resume` handshake kept failing for the whole handshake window
/// (~25 s): the agent is gone. The controller asks the gateway (`GET`).
final class RealtimeAgentUnresponsive extends RealtimeVoiceEvent {
  const RealtimeAgentUnresponsive();
}

/// The engine lost the connection and is retrying on its own.
final class RealtimeReconnecting extends RealtimeVoiceEvent {
  const RealtimeReconnecting();
}

/// The assistant participant joined the room.
final class RealtimeAgentJoined extends RealtimeVoiceEvent {
  const RealtimeAgentJoined(this.identity);
  final String identity;
}

/// A remote audio track from the assistant was subscribed (true) or
/// unsubscribed (false). This is the engine-level proof that agent audio is
/// being received and played; it is independent of agent-signed events.
final class RealtimeAgentAudioTrack extends RealtimeVoiceEvent {
  const RealtimeAgentAudioTrack({required this.subscribed});
  final bool subscribed;
}

/// The assistant's audio became audible on this device's playout path
/// ([playing] true) or went silent (false), measured from the received
/// track's decoded audio energy (WebRTC accumulates it as the audio is
/// pulled for playout), with a resolution of a few hundred ms. Raw edges:
/// the consumer applies its own hysteresis.
final class RealtimeAgentPlayback extends RealtimeVoiceEvent {
  const RealtimeAgentPlayback({required this.playing});
  final bool playing;
}

/// The assistant participant left the room.
final class RealtimeAgentLeft extends RealtimeVoiceEvent {
  const RealtimeAgentLeft(this.identity);
  final String identity;
}

/// Speaking levels from the media server's active-speaker updates, each
/// 0..1 (0 when that side is not speaking). Coarse (a few per second) but
/// real: for visualisation only.
final class RealtimeAudioLevels extends RealtimeVoiceEvent {
  const RealtimeAudioLevels({required this.local, required this.agent});
  final double local;
  final double agent;
}

/// Local participant started speaking (engine audio-level detection or
/// server VAD relayed by the agent).
final class RealtimeUserSpeechStarted extends RealtimeVoiceEvent {
  const RealtimeUserSpeechStarted();
}

/// Local participant stopped speaking.
final class RealtimeUserSpeechEnded extends RealtimeVoiceEvent {
  const RealtimeUserSpeechEnded();
}

/// Partial or final transcript of the user's speech.
final class RealtimeTranscript extends RealtimeVoiceEvent {
  const RealtimeTranscript({required this.text, required this.isFinal});
  final String text;
  final bool isFinal;
}

/// Partial or final caption of the assistant's speech.
final class RealtimeAssistantTranscript extends RealtimeVoiceEvent {
  const RealtimeAssistantTranscript({
    required this.text,
    required this.isFinal,
    this.responseId,
  });
  final String text;
  final bool isFinal;

  /// The reply this caption belongs to (`response_id`); set only when the
  /// agent advertises `capabilities.response_ids`.
  final String? responseId;
}

/// Assistant is generating a reply (no audio yet).
final class RealtimeAssistantThinking extends RealtimeVoiceEvent {
  const RealtimeAssistantThinking({this.responseId});

  /// See [RealtimeAssistantTranscript.responseId].
  final String? responseId;
}

/// Assistant audio is now audible (remote track active / agent signal).
final class RealtimeAssistantSpeakingStarted extends RealtimeVoiceEvent {
  const RealtimeAssistantSpeakingStarted({this.responseId});

  /// The reply whose audio starts (`response_id`); set only when the agent
  /// advertises `capabilities.response_ids`.
  final String? responseId;
}

/// Assistant finished speaking the current turn.
final class RealtimeAssistantSpeakingEnded extends RealtimeVoiceEvent {
  const RealtimeAssistantSpeakingEnded({this.responseId});

  /// See [RealtimeAssistantTranscript.responseId].
  final String? responseId;
}

/// Server acknowledged a barge-in; playback must stop immediately.
final class RealtimeInterrupted extends RealtimeVoiceEvent {
  const RealtimeInterrupted({
    this.responseId,
    this.turnId,
    this.pendingToolCallIds = const [],
  });

  /// The cancelled reply (`response_id`); set only when the agent advertises
  /// `capabilities.response_ids`. Null: the v1 per-turn interruption.
  final String? responseId;

  /// `turn_id` of the cancelled reply (with [responseId] only).
  final String? turnId;

  /// Tool calls of the cancelled reply (keyed by turn, reply and
  /// `tool_call_id`) that were still open: only these are re-read. Empty
  /// without [responseId].
  final List<String> pendingToolCallIds;
}

/// Model/queue is saturated; the UI shows "model busy".
final class RealtimeModelBusy extends RealtimeVoiceEvent {
  const RealtimeModelBusy({this.estimatedWait});
  final Duration? estimatedWait;
}

/// Model available again after [RealtimeModelBusy].
final class RealtimeModelAvailable extends RealtimeVoiceEvent {
  const RealtimeModelAvailable();
}

/// Quota exhausted; the gateway will close the session.
final class RealtimeQuotaExceeded extends RealtimeVoiceEvent {
  const RealtimeQuotaExceeded(this.quotaKind);
  final String quotaKind;
}

/// Gateway announced the session is ending (max duration, agent shutdown).
final class RealtimeSessionEnding extends RealtimeVoiceEvent {
  const RealtimeSessionEnding(this.reason);
  final String reason;
}

/// Network quality changed. [weak] true means degraded.
final class RealtimeNetworkQuality extends RealtimeVoiceEvent {
  const RealtimeNetworkQuality({required this.weak, this.rttMs});
  final bool weak;
  final int? rttMs;
}

/// Transport disconnected. [willReconnect] signals the engine will retry.
final class RealtimeDisconnected extends RealtimeVoiceEvent {
  const RealtimeDisconnected({required this.willReconnect, this.reason});
  final bool willReconnect;
  final String? reason;
}

/// A data packet was dropped by the verifier (bad signature, replay, stale,
/// wrong session). Diagnostic only; never changes voice state.
final class RealtimeEventRejected extends RealtimeVoiceEvent {
  const RealtimeEventRejected(this.reason);
  final String reason;
}

/// labeeb.sdk/1 tool lifecycle inside a call (`tool_call_*`,
/// `asset_created`, `ui_presented`): same fields as the chat SSE events.
/// Device tools are answered over HTTPS with `tools.session_id`.
final class RealtimeToolEvent extends RealtimeVoiceEvent {
  const RealtimeToolEvent(this.type, this.fields);
  final String type;
  final Map<String, Object?> fields;
}

/// Unrecoverable failure.
final class RealtimeFailed extends RealtimeVoiceEvent {
  const RealtimeFailed(this.error);
  final Object error;
}

/// Transport-independent realtime voice contract.
///
/// Implementations:
/// * `LiveKitVoiceTransport` (package `nexa_realtime`) - real WebRTC room via
///   the official LiveKit Flutter SDK.
/// * `MockRealtimeVoiceTransport` (nexa_core/testing) - in-memory, scripted.
///
/// The transport never provisions credentials itself: it receives a
/// [VoiceGrant] produced by the gateway through `VoiceProvisioner`.
/// Calling [connect] again with a refreshed grant (same identity) rejoins
/// and resumes from the last applied event `seq`.
abstract interface class RealtimeVoiceTransport {
  /// Joins the room described by [grant]. Completes once connected.
  Future<void> connect(VoiceGrant grant);

  /// Transport and (verified) agent events.
  Stream<RealtimeVoiceEvent> get events;

  /// Enables or disables publishing the microphone track. Disabling is the
  /// mute implementation; the track stays published but silent-muted.
  Future<void> setMicrophoneEnabled({required bool enabled});

  /// Whether the microphone track is currently enabled.
  bool get isMicrophoneEnabled;

  /// The user's mute: the published microphone sends silence instead of
  /// the user's voice. Nothing is unpublished and nothing is signalled, so
  /// the agent sees ordinary silence: a finished sentence is still
  /// answered and the reply plays. Applies to the track published later
  /// too.
  Future<void> setMicrophoneSilenced({required bool silenced});

  /// Whether the microphone sends silence (see [setMicrophoneSilenced]).
  bool get isMicrophoneSilenced;

  /// Local barge-in only. Contract v1 has **no** interrupt command: the
  /// agent detects barge-in from the microphone and confirms with
  /// `interrupted`. Implementations must not send anything to the server.
  Future<void> interrupt();

  /// Sends one client→agent signal (listening control, client info) as an
  /// RPC to the agent: the only client→agent path contract §4 allows (no
  /// data packets, no metadata updates). Only for methods the agent
  /// advertised in `agent_ready.capabilities.client_signals`. No content.
  Future<RealtimeSignalResult> sendSignal(
    String method,
    Map<String, Object?> payload,
  );

  /// Leaves the room. Safe to call when not connected.
  Future<void> disconnect();

  /// Releases engine resources. The transport is unusable afterwards.
  Future<void> dispose();
}

/// Whether the microphone's audio is actually leaving the device: the
/// publisher (microphone) peer connection's state and the audio packets it
/// has sent. "Track published" alone does not mean this.
final class MicrophoneFlow {
  const MicrophoneFlow({
    required this.publisherState,
    required this.packetsSent,
    this.bytesSent,
  });

  /// `connected`, `connecting`, `failed`, … or null when there is no
  /// publisher connection yet.
  final String? publisherState;

  /// Outbound audio RTP packets sent so far.
  final int packetsSent;
  final int? bytesSent;

  bool get publisherConnected => publisherState == 'connected';

  /// The publisher is connected and audio packets went out.
  bool get flowing => publisherConnected && packetsSent > 0;
}

/// Optional transport capability (checked with `is`): report
/// [MicrophoneFlow]. A transport without it is not gated on media.
abstract interface class RealtimeMicrophoneFlowSource {
  /// Null when not connected or the stats are unavailable.
  Future<MicrophoneFlow?> microphoneFlow();
}
