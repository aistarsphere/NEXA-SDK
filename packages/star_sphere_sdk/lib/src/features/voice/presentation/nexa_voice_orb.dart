import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

// The call screen's orb and the call colours, for hosts and the SDK's other
// call screens (the ringing screen).
export 'package:star_sphere_ui/star_sphere_ui.dart'
    show StarSphereCallColors, StarSphereCallOrb, StarSphereOrbLook;

/// What the orb shows. Each mode follows a real state of the assistant.
enum NexaOrbMode {
  /// Not in a call.
  idle,

  /// The host just opened the assistant by its own trigger (a short bloom
  /// before the call connects). The SDK itself never listens for one.
  wake,

  /// Setting up the call.
  connecting,

  /// In the call, the microphone is open.
  listening,

  /// The user is speaking.
  userSpeaking,

  /// Transcribing or thinking.
  understanding,

  /// A tool is running or waiting for approval.
  tool,

  /// The assistant is speaking.
  speaking,
  muted,
  reconnecting,
  error,
}

/// Maps a voice phase (plus tool activity and a failed start) to an orb
/// mode.
NexaOrbMode nexaOrbModeFor(
  VoiceState phase, {
  bool toolActive = false,
  bool failed = false,
}) {
  if (failed) return NexaOrbMode.error;
  if (toolActive &&
      phase != VoiceState.aiSpeaking &&
      phase != VoiceState.userSpeaking) {
    return NexaOrbMode.tool;
  }
  return switch (phase) {
    VoiceState.idle || VoiceState.ended => NexaOrbMode.idle,
    VoiceState.connecting => NexaOrbMode.connecting,
    VoiceState.listening => NexaOrbMode.listening,
    VoiceState.userSpeaking || VoiceState.bargeIn => NexaOrbMode.userSpeaking,
    VoiceState.transcribing ||
    VoiceState.thinking ||
    VoiceState.modelBusy => NexaOrbMode.understanding,
    VoiceState.aiSpeaking => NexaOrbMode.speaking,
    VoiceState.muted => NexaOrbMode.muted,
    VoiceState.weakNetwork ||
    VoiceState.reconnecting ||
    VoiceState.disconnected => NexaOrbMode.reconnecting,
    VoiceState.microphoneDenied ||
    VoiceState.quotaExceeded => NexaOrbMode.error,
  };
}

/// The assistant's presence outside the call screen (the ringing screen,
/// the compact panel): the call screen's orb (`StarSphereCallOrb`, design
/// "Voice states and the orb") in the look of [mode].
///
/// * Every colour comes from the skin: the user's accent, with the status
///   colours for a weak network and errors.
/// * Each look is distinct by shape (filled disc, open ring, dashed ring,
///   turning arc, crossed microphone), so the still frame drawn with
///   reduced motion (or [animate] false) still reads.
class NexaVoiceOrb extends StatelessWidget {
  const NexaVoiceOrb({
    required this.mode,
    this.level,
    this.size = 96,
    this.animate = true,
    this.semanticLabel,
    super.key,
  });

  final NexaOrbMode mode;

  /// 0..1 speaking level of the side that matters in [mode]. Kept for
  /// callers; the board's orb moves by its own clock while someone speaks.
  final ValueListenable<double>? level;
  final double size;
  final bool animate;
  final String? semanticLabel;

  /// The call screen's look for [mode].
  static StarSphereOrbLook lookOf(NexaOrbMode mode) => switch (mode) {
    NexaOrbMode.idle => StarSphereOrbLook.idle,
    NexaOrbMode.wake => StarSphereOrbLook.wake,
    NexaOrbMode.connecting => StarSphereOrbLook.connecting,
    NexaOrbMode.listening => StarSphereOrbLook.listening,
    NexaOrbMode.userSpeaking => StarSphereOrbLook.userSpeaking,
    NexaOrbMode.understanding => StarSphereOrbLook.thinking,
    NexaOrbMode.tool => StarSphereOrbLook.tool,
    NexaOrbMode.speaking => StarSphereOrbLook.speaking,
    NexaOrbMode.muted => StarSphereOrbLook.muted,
    NexaOrbMode.reconnecting => StarSphereOrbLook.weak,
    NexaOrbMode.error => StarSphereOrbLook.error,
  };

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabel,
      image: true,
      child: RepaintBoundary(
        child: SizedBox.square(
          dimension: size,
          child: StarSphereCallOrb(
            look: lookOf(mode),
            size: size,
            animate: animate,
          ),
        ),
      ),
    );
  }
}
