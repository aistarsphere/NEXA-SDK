import 'package:flutter/foundation.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// Voice messages in the chat (`chat.voice_messages`). The microphone is
/// shown only when the host requested `NexaCapability.voiceMessages` (in
/// `StarSphereConfig.requestedCapabilities`), the session was granted it
/// and the chat belongs to a server conversation; otherwise the composer
/// is the text composer.
@immutable
final class StarSphereVoiceMessageOptions {
  const StarSphereVoiceMessageOptions({
    this.style,
    this.recorder,
    this.playback,
    this.onOpenSettings,
  });

  /// Sizes, colours and limits (`maxVoiceDuration`, `maxVoiceBytes`;
  /// defaults 60 s / 10 MB, the platform's defaults).
  final NexaVoiceMessageStyle? style;

  /// Replaces the device recorder (tests, previews).
  final NexaVoiceRecorderPort Function()? recorder;

  /// Replaces the player (tests, previews).
  ///
  /// A player given here is not covered by the SDK's live-call gate, which
  /// is part of `StarSphereVoicePlaybackController` (no start or resume
  /// during a call, pause when one starts). The chat view still pauses it
  /// when a call starts and turns Play off on voice messages during the
  /// call; anything else that calls its `toggle` during a call is the
  /// host's to refuse.
  final NexaVoicePlayback Function()? playback;

  /// Opens the OS settings after a microphone denial (default: the device
  /// actions' settings opener, when configured).
  final VoidCallback? onOpenSettings;

  /// The client-side limits these options imply.
  VoiceRecordingLimits get limits {
    final s = style ?? const NexaVoiceMessageStyle();
    return VoiceRecordingLimits(
      maxDuration: s.maxVoiceDuration,
      maxBytes: s.maxVoiceBytes,
    );
  }
}
