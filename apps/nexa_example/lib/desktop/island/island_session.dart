import 'dart:async';
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:nexa_example/desktop/island/island_model.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// Why an island session finished.
enum IslandEndReason { callEnded, userEnded, idleTimeout, dismissed }

/// One island conversation on the client's existing voice controller (no
/// separate pipeline): the call it starts is the same call the full app
/// shows. Everything it exposes comes from real voice events: phase,
/// levels, transcript and tool activity. OS-neutral.
class IslandSession extends ChangeNotifier {
  IslandSession({
    required this.voice,
    required this.onFinished,
    this.tools,
    this.idleTimeout = const Duration(seconds: 60),
  });

  final NexaVoiceController voice;
  final StarSphereToolCallController? tools;
  final Duration? idleTimeout;

  /// Called once when the session is over (the host collapses the island).
  final void Function(IslandEndReason reason) onFinished;

  bool _woke = false;
  bool _expanded = true;
  bool _wasActive = false;
  bool _finished = false;
  bool _running = false;
  DateTime _since = DateTime.now();
  IslandNotch? _notch;
  NexaVoiceIdleTimeout? _idle;

  /// 0..1 level of whoever matters now (user while listening, assistant
  /// while speaking); from the media server's real levels.
  final ValueNotifier<double> level = ValueNotifier(0);

  bool get running => _running;
  bool get expanded => _expanded;
  IslandNotch? get notch => _notch;

  set notch(IslandNotch? value) {
    _notch = value;
    notifyListeners();
  }

  NexaVoiceState get _state => voice.state.value;

  /// The call could not start or was lost (shown, not collapsed): an
  /// error, a denied microphone or an exhausted quota.
  bool get failed {
    final s = _state;
    if (s.isActive || s.phase == VoiceState.ended) return false;
    return s.error != null ||
        s.phase == VoiceState.microphoneDenied ||
        s.phase == VoiceState.quotaExceeded;
  }

  IslandPhase get phase =>
      islandPhaseFor(_state.phase, woke: _woke, failed: failed);

  bool get muted => _state.muted;

  /// The newest transcript line (user or assistant), if any.
  VoiceTranscriptEntry? get caption =>
      _state.transcript.isEmpty ? null : _state.transcript.last;

  /// The newest tool activity of this session (existing tool-call cards).
  String? get previewToolCallId {
    final t = tools;
    if (t == null) return null;
    final mine = t.activities.where((a) => !a.firstSeen.isBefore(_since));
    return mine.isEmpty ? null : mine.last.call.id;
  }

  IslandDetail get detail => islandDetailFor(
    phase: phase,
    expanded: _expanded,
    hasCaption: caption != null,
    hasPreview: previewToolCallId != null,
  );

  Size get size => islandSizeFor(detail, notch: _notch);

  /// Starts (or joins) the call. [woke]: opened by the wake phrase.
  void begin({required bool woke}) {
    if (_running) {
      _expanded = true;
      // A wake while the island shows a failed call is a retry; a wake
      // during a live call only joins it.
      if (!_state.isActive) {
        _woke = woke;
        _idle?.touch();
        unawaited(voice.start());
      }
      notifyListeners();
      return;
    }
    _running = true;
    _finished = false;
    _woke = woke;
    _expanded = true;
    _since = DateTime.now().subtract(const Duration(seconds: 1));
    voice.state.addListener(_onState);
    voice.levels.addListener(_onLevels);
    tools?.addListener(notifyListeners);
    _wasActive = _state.isActive;
    if (!_wasActive) unawaited(voice.start());
    final timeout = idleTimeout;
    if (timeout != null) {
      _idle = NexaVoiceIdleTimeout(
        voice: voice,
        tools: tools,
        timeout: timeout,
        onTimeout: () => unawaited(end(IslandEndReason.idleTimeout)),
      )..start();
    }
    notifyListeners();
  }

  void toggleExpanded() {
    _expanded = !_expanded;
    notifyListeners();
  }

  Future<void> toggleMute() => voice.toggleMute();

  Future<void> retry() => voice.start();

  /// Ends the call (user, idle) and finishes the session.
  Future<void> end(IslandEndReason reason) async {
    if (_finished) return;
    if (_state.isActive) await voice.end();
    _finish(reason);
  }

  /// Leaves the call running (it continues in the full app).
  void detach() {
    _stopListening();
    _running = false;
  }

  void _onState() {
    final s = _state;
    // The wake bloom lasts until the call reports a live phase.
    if (_woke &&
        s.phase != VoiceState.idle &&
        s.phase != VoiceState.connecting) {
      _woke = false;
    }
    if (failed) _woke = false;
    final active = s.isActive;
    if (_wasActive && !active && !failed) {
      _wasActive = false;
      _finish(IslandEndReason.callEnded);
      return;
    }
    _wasActive = active;
    _onLevels();
    notifyListeners();
  }

  void _onLevels() {
    final l = voice.levels.value;
    level.value = _state.phase == VoiceState.aiSpeaking ? l.agent : l.local;
  }

  void _finish(IslandEndReason reason) {
    if (_finished) return;
    _finished = true;
    _stopListening();
    _running = false;
    level.value = 0;
    notifyListeners();
    onFinished(reason);
  }

  void _stopListening() {
    _idle?.dispose();
    _idle = null;
    voice.state.removeListener(_onState);
    voice.levels.removeListener(_onLevels);
    tools?.removeListener(notifyListeners);
  }

  @override
  void dispose() {
    _stopListening();
    level.dispose();
    super.dispose();
  }
}
