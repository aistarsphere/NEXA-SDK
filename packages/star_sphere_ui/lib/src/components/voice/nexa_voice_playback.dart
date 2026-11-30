import 'package:flutter/foundation.dart';

/// What a voice bubble or preview plays: a file on this device or an asset
/// to download first.
@immutable
final class NexaVoiceSource {
  const NexaVoiceSource({
    required this.id,
    this.localPath,
    this.assetId,
    this.duration = Duration.zero,
  });

  /// Stable id of the recording in the chat (its local id, else its asset
  /// id).
  final String id;
  final String? localPath;
  final String? assetId;

  /// Known length (the player's own once loaded).
  final Duration duration;

  @override
  bool operator ==(Object other) =>
      other is NexaVoiceSource &&
      other.id == id &&
      other.localPath == localPath &&
      other.assetId == assetId;

  @override
  int get hashCode => Object.hash(id, localPath, assetId);
}

/// Playback speeds, in the order the speed chip cycles them.
const nexaVoiceSpeeds = [1.0, 1.5, 2.0];

/// The single voice player of a chat.
@immutable
final class NexaVoicePlaybackState {
  const NexaVoicePlaybackState({
    this.activeId,
    this.playing = false,
    this.loading = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.speed = 1,
    this.unavailable = const {},
    this.failed = const {},
  });

  /// The recording loaded in the player (playing or paused).
  final String? activeId;
  final bool playing;

  /// Downloading / preparing [activeId].
  final bool loading;
  final Duration position;
  final Duration duration;

  /// 1, 1.5 or 2 (remembered per app).
  final double speed;

  /// Recordings the server no longer has (`404`, deleted).
  final Set<String> unavailable;

  /// Recordings that could not be played (other errors; may retry).
  final Set<String> failed;

  bool isActive(String id) => activeId == id;

  NexaVoicePlaybackState copyWith({
    String? activeId,
    bool clearActive = false,
    bool? playing,
    bool? loading,
    Duration? position,
    Duration? duration,
    double? speed,
    Set<String>? unavailable,
    Set<String>? failed,
  }) => NexaVoicePlaybackState(
    activeId: clearActive ? null : activeId ?? this.activeId,
    playing: playing ?? this.playing,
    loading: loading ?? this.loading,
    position: position ?? this.position,
    duration: duration ?? this.duration,
    speed: speed ?? this.speed,
    unavailable: unavailable ?? this.unavailable,
    failed: failed ?? this.failed,
  );
}

/// One player at a time across the chat (design `VoicePlaybackController`):
/// starting a recording pauses the one playing; a call or the loss of
/// audio focus pauses it. Implemented by the SDK.
abstract interface class NexaVoicePlayback
    implements ValueListenable<NexaVoicePlaybackState> {
  /// Plays [source] (pausing any other), or pauses / resumes it.
  Future<void> toggle(NexaVoiceSource source);

  /// Moves [source] to [fraction] (0..1) of its length, loading it first
  /// when it is not the active one (it stays paused then).
  Future<void> seek(NexaVoiceSource source, double fraction);

  /// 1× → 1.5× → 2× → 1×.
  Future<void> cycleSpeed();

  /// Pauses whatever plays.
  Future<void> pause();

  /// Stops and unloads [id] if it is the active one (e.g. deleted).
  Future<void> release(String id);

  /// Waveform peaks learned from the audio once it was downloaded (a
  /// history message without stored peaks), else null.
  List<double>? peaksFor(String id);
}
