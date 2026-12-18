import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_ui/src/components/agent_buddy/agent_buddy.dart';

/// The avatar's state during a call, from the call's phase AND from what
/// is actually heard: the agent's voice level makes it speak even when the
/// server's "speaking" phase is late, missed (the greeting at the start of
/// a call) or already over while the phone still plays the reply.
///
/// * greet: the first 2 s of a call, until the agent is heard;
/// * speak: the phase is "AI speaking" or the agent's level is above
///   [audibleAbove]; held [grace] after both stop, so word gaps do not
///   flicker;
/// * an interruption (the user speaks) goes to listen at once;
/// * think: transcribing, thinking, busy, connecting, reconnecting;
/// * listen: the rest.
///
/// [update] takes the phase silently (call it from build); level and timer
/// changes notify listeners.
class AgentBuddyMood extends ChangeNotifier {
  AgentBuddyMood({
    ValueListenable<double>? level,
    this.greet = true,
    this.audibleAbove = 0.035,
    this.grace = const Duration(milliseconds: 900),
    this.greetFor = const Duration(seconds: 2),
  }) {
    this.level = level;
  }

  /// Greets when the call starts (the call screen; not the small pill).
  final bool greet;

  /// The level (as given to [AgentBuddy], 0..1) above which the agent is
  /// heard.
  final double audibleAbove;

  final Duration grace;
  final Duration greetFor;

  ValueListenable<double>? _level;
  set level(ValueListenable<double>? value) {
    if (identical(value, _level)) return;
    _level?.removeListener(_onLevel);
    _level = value;
    _level?.addListener(_onLevel);
    _audible = (value?.value ?? 0) > audibleAbove;
  }

  VoiceState _phase = VoiceState.idle;
  bool _inCall = false;
  bool _greeting = false;
  bool _greetDone = false;
  bool _audible = false;
  bool _speakHeld = false;
  Timer? _greetTimer;
  Timer? _graceTimer;
  bool _disposed = false;
  late AgentBuddyState _last = value;

  bool get _interrupted =>
      _phase == VoiceState.bargeIn || _phase == VoiceState.userSpeaking;

  /// The state to show now.
  AgentBuddyState get value {
    if (_interrupted) return AgentBuddyState.listen;
    if (_speakHeld) return AgentBuddyState.speak;
    if (_greeting) return AgentBuddyState.greet;
    return switch (_phase) {
      VoiceState.transcribing ||
      VoiceState.thinking ||
      VoiceState.modelBusy ||
      VoiceState.connecting ||
      VoiceState.reconnecting => AgentBuddyState.think,
      _ => AgentBuddyState.listen,
    };
  }

  /// The call's phase; [inCall] starts the greeting once. No notification.
  void update(VoiceState phase, {required bool inCall}) {
    _phase = phase;
    _inCall = inCall;
    if (inCall && greet && !_greetDone && _greetTimer == null) {
      _greeting = true;
      _greetTimer = Timer(greetFor, () {
        _greeting = false;
        _greetDone = true;
        _changed();
      });
    }
    _settle();
    _last = value;
  }

  void _onLevel() {
    final audible = (_level?.value ?? 0) > audibleAbove;
    if (audible == _audible) return;
    _audible = audible;
    _settle();
    _changed();
  }

  /// Speaking now (phase or voice) holds speak; when both stop, speak ends
  /// after [grace] (at once on an interruption).
  void _settle() {
    final speaking =
        _inCall &&
        !_interrupted &&
        (_phase == VoiceState.aiSpeaking || _audible);
    if (speaking) {
      _graceTimer?.cancel();
      _graceTimer = null;
      _speakHeld = true;
      // The agent is heard: the greeting is its speech.
      _greeting = false;
      _greetDone = true;
      return;
    }
    if (!_speakHeld) return;
    if (_interrupted || !_inCall) {
      _graceTimer?.cancel();
      _graceTimer = null;
      _speakHeld = false;
      return;
    }
    _graceTimer ??= Timer(grace, () {
      _graceTimer = null;
      _speakHeld = false;
      _changed();
    });
  }

  void _changed() {
    if (_disposed) return;
    final now = value;
    if (now == _last) return;
    _last = now;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _level?.removeListener(_onLevel);
    _greetTimer?.cancel();
    _graceTimer?.cancel();
    super.dispose();
  }
}
