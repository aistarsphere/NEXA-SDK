import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:star_sphere_sdk/star_sphere_sdk.dart' show VoiceState;

/// What AMEER's desktop island shows. Driven only by the real voice
/// session (the client's `NexaVoiceController` phase and levels); nothing
/// here runs on a timer. OS-neutral: macOS today, Windows later.
enum IslandPhase {
  /// The wake phrase was just accepted (before the call reports a phase).
  waking,

  /// Setting up or recovering the call.
  connecting,

  /// The microphone is open (also while the user speaks / barges in).
  listening,

  /// The assistant is working on the turn (transcribing, thinking, tools).
  thinking,

  /// The assistant is speaking (barge-in allowed).
  speaking,

  /// The call could not start or failed (shown with retry / close).
  error,

  /// The call is over: the island collapses back to standby.
  ended,
}

/// Maps a voice phase to the island phase. [woke]: a wake was accepted and
/// the call has not reported a live phase yet. [failed]: not active with
/// an error (call could not start or was lost).
IslandPhase islandPhaseFor(
  VoiceState phase, {
  bool woke = false,
  bool failed = false,
}) {
  if (failed) return IslandPhase.error;
  return switch (phase) {
    VoiceState.idle ||
    VoiceState.connecting => woke ? IslandPhase.waking : IslandPhase.connecting,
    VoiceState.reconnecting ||
    VoiceState.disconnected ||
    VoiceState.weakNetwork => IslandPhase.connecting,
    VoiceState.listening ||
    VoiceState.userSpeaking ||
    VoiceState.bargeIn ||
    VoiceState.muted => IslandPhase.listening,
    VoiceState.transcribing ||
    VoiceState.thinking ||
    VoiceState.modelBusy => IslandPhase.thinking,
    VoiceState.aiSpeaking => IslandPhase.speaking,
    VoiceState.microphoneDenied ||
    VoiceState.quotaExceeded => IslandPhase.error,
    VoiceState.ended => IslandPhase.ended,
  };
}

/// The physical notch the island hangs from (logical points), or none.
class IslandNotch {
  const IslandNotch(this.width, this.height);
  final double width;
  final double height;
}

/// How much the island shows.
enum IslandDetail {
  /// Live-activity strip: orb in the left ear, waveform in the right.
  compact,

  /// Orb, status, waveform and controls.
  medium,

  /// Medium plus a short transcript line.
  wide,

  /// A result preview card (bounded).
  card,
}

/// Upper bound for any island (never covers much of the screen).
const islandMaxSize = Size(420, 260);

/// Picks the detail level: the user's click collapses to [compact]; a
/// preview wins over a caption.
IslandDetail islandDetailFor({
  required IslandPhase phase,
  required bool expanded,
  bool hasCaption = false,
  bool hasPreview = false,
}) {
  if (!expanded || phase == IslandPhase.ended) return IslandDetail.compact;
  if (hasPreview) return IslandDetail.card;
  if (hasCaption) return IslandDetail.wide;
  return IslandDetail.medium;
}

/// The window size for [detail]. With a notch the island starts at the
/// top edge of the screen, so the notch height is added above the content
/// and the compact strip is the notch plus an ear on each side.
Size islandSizeFor(IslandDetail detail, {IslandNotch? notch}) {
  final top = notch?.height ?? 0;
  final base = notch?.width ?? 0;
  final s = switch (detail) {
    IslandDetail.compact =>
      notch == null ? const Size(220, 36) : Size(base + 2 * 64, notch.height),
    IslandDetail.medium => Size(math.max(340, base + 120), top + 76),
    IslandDetail.wide => Size(math.max(400, base + 160), top + 112),
    IslandDetail.card => Size(islandMaxSize.width, islandMaxSize.height),
  };
  return Size(
    math.min(s.width, islandMaxSize.width),
    math.min(s.height, islandMaxSize.height),
  );
}
