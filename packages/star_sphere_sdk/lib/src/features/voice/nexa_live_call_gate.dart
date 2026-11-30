import 'package:flutter/foundation.dart';

/// Whether a live call is active in this process.
///
/// Audio focus is one per process: a second player started during a call
/// (`audioplayers` asks for it) can take the microphone from the call. The
/// SDK's own players (voice messages, a tool's audio preview) therefore do
/// not start while this is true. Set only by the voice controller.
abstract final class StarSphereLiveCallGate {
  static final Set<Object> _calls = Set.identity();
  static final ValueNotifier<bool> _active = ValueNotifier(false);

  /// True while at least one voice controller has an active call.
  static ValueListenable<bool> get active => _active;

  /// [owner] (a voice controller) has / no longer has an active call.
  static void mark(Object owner, {required bool active}) {
    if (active) {
      _calls.add(owner);
    } else {
      _calls.remove(owner);
    }
    _active.value = _calls.isNotEmpty;
  }
}
