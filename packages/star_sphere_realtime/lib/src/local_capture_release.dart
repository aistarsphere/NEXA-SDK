import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Closes microphone capture that LiveKit's engine opened outside a call.
///
/// `LocalAudioTrack.startCapture` (livekit_client 2.13) calls the native
/// `startLocalRecording`. On Android that is the WebRTC audio device
/// module's `prewarmRecording`, which starts an `AudioRecord` without
/// setting either "started" flag. WebRTC's own stop only runs after its own
/// start, so a capture prewarmed for a track that never sent (a publish
/// aborted by the end of the call), or prewarmed again after WebRTC
/// stopped, stays open until `requestStopRecording` (`stopLocalRecording`)
/// is called. livekit_client calls that only from its pre-connect buffer.
///
/// [release] sends that stop after the SDK leaves a room. On Android it is
/// conditional in the engine: recording WebRTC itself started is not
/// stopped. Not sent on iOS, where the stop is unconditional and the
/// engine's audio session handling is verified as is.
class LocalCaptureRelease {
  const LocalCaptureRelease({TargetPlatform? platform}) : _platform = platform;

  final TargetPlatform? _platform;

  /// LiveKit's plugin channel (`livekit_client` `Native.channel`).
  static const channel = MethodChannel('livekit_client');

  Future<void> release() async {
    if (kIsWeb) return;
    if ((_platform ?? defaultTargetPlatform) != TargetPlatform.android) return;
    try {
      await channel.invokeMethod<void>(
        'stopLocalRecording',
        <String, Object?>{},
      );
    } on Object {
      // No plugin (tests) or no audio device module yet: nothing records.
    }
  }
}
