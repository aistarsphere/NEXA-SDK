import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:star_sphere_assistant/src/nexa_assistant.dart';
import 'package:star_sphere_assistant/src/nexa_assistant_models.dart';

/// Connects a live call to the Android in-call service, so a host writes
/// the wiring once:
///
/// * the service is asked for when the call becomes live and released when
///   it ends;
/// * an end asked for outside the app (`NexaCallEndRequested`: the
///   notification's "End call", or the task swiped away) ends the call
///   **first** and only then releases the service. The service stays up
///   for that confirmation (bounded on both sides), so the process is
///   still there to tell the platform that the call is over.
///
/// The call is given as callbacks (this package does not depend on the
/// SDK). With the Star Sphere SDK:
///
/// ```dart
/// final service = NexaCallServiceBinding(
///   assistant: NexaAssistant(),
///   call: client.voice.state,
///   isCallActive: () => client.voice.state.value.isActive,
///   endCall: (reason) async {
///     await client.voice.end(reason: reason);
///     await client.voice.whenIdle();
///   },
///   title: () => 'Call in progress',
///   endLabel: () => 'End call',
/// );
/// client.voice.keepAliveInBackground = () => service.holding;
/// ```
///
/// On other platforms it calls nothing and [holding] stays false.
final class NexaCallServiceBinding {
  NexaCallServiceBinding({
    required NexaAssistant assistant,
    required Listenable call,
    required bool Function() isCallActive,
    required Future<void> Function(String reason) endCall,
    required String Function() title,
    required String Function() endLabel,
    this.endTimeout = const Duration(seconds: 3),
  }) : _assistant = assistant,
       _call = call,
       _isCallActive = isCallActive,
       _endCall = endCall,
       _title = title,
       _endLabel = endLabel {
    _call.addListener(_onCall);
    // A missing plugin (tests, an unsupported build) is not an error here.
    _events = _assistant.events.listen(_onEvent, onError: (Object _) {});
    _failures = _assistant.callServiceFailures.listen(
      (_) => _holding = false,
      onError: (Object _) {},
    );
    _onCall();
  }

  final NexaAssistant _assistant;
  final Listenable _call;
  final bool Function() _isCallActive;
  final Future<void> Function(String reason) _endCall;
  final String Function() _title;
  final String Function() _endLabel;

  /// How long an end asked for outside the app may take before the service
  /// is released anyway (the service itself waits a little longer).
  final Duration endTimeout;

  late final StreamSubscription<NexaAssistantEvent> _events;
  late final StreamSubscription<NexaCallServiceStartFailed> _failures;
  bool _disposed = false;
  bool _asked = false;
  bool _holding = false;
  bool _busy = false;
  bool _again = false;
  bool _ending = false;
  bool _released = false;
  NexaCallServiceStart? _lastStart;

  /// The service holds the call in the background now. Give it to the
  /// SDK: `voice.keepAliveInBackground = () => binding.holding`.
  bool get holding => _holding;

  /// The answer to the last request for the service (why it does not
  /// hold: `not_foreground`, `permission_denied`, `fgs_blocked`,
  /// `unsupported`); null before the first call.
  NexaCallServiceStart? get lastStart => _lastStart;

  void _onCall() => unawaited(sync());

  /// Brings the service in line with the call: asks for it while a call is
  /// live and it does not hold, releases it when no call is live. Runs by
  /// itself when [call] changes; call it after something that lets a
  /// refused start succeed (the microphone permission was granted, the app
  /// came back to the foreground).
  Future<void> sync() async {
    // An end asked for outside the app releases the service itself, once.
    if (_disposed || _ending) return;
    if (_busy) {
      // The call changed while the channel was busy: once more after it.
      _again = true;
      return;
    }
    _busy = true;
    try {
      final live = _isCallActive();
      if (live && !_holding && !_asked) {
        // One request per call by itself; [sync] asks again on demand.
        _asked = true;
        await _start();
      } else if (!live && (_asked || _holding)) {
        _asked = false;
        _holding = false;
        // Already released by an end asked for outside the app.
        final released = _released;
        _released = false;
        if (!released) await _assistant.callEnded();
      }
    } on Object {
      // The service is a convenience: the call goes on without it.
      _holding = false;
    } finally {
      _busy = false;
    }
    if (_again) {
      _again = false;
      await sync();
    }
  }

  Future<void> _start() async {
    final result = await _assistant.callStarted(
      title: _title(),
      endLabel: _endLabel(),
    );
    _lastStart = result;
    _holding = result.ok && !_disposed;
    // Refused: free to be asked again by [sync].
    if (!result.ok) _asked = false;
  }

  Future<void> _onEvent(NexaAssistantEvent event) async {
    if (_disposed) return;
    switch (event) {
      case NexaCallEndRequested(:final reason):
        if (_ending) return;
        _ending = true;
        try {
          await _endCall(reason).timeout(endTimeout);
        } on Object {
          // Too slow or failed: the service must not wait for ever.
        }
        if (_disposed) return;
        _asked = false;
        _holding = false;
        // The confirmation the service waits for.
        try {
          await _assistant.callEnded();
        } on Object {
          // Nothing left to release.
        } finally {
          _ending = false;
        }
        // A call that is still closing gets no new service; the next call
        // does ([sync] when this one is over).
        _asked = _isCallActive();
        _released = _asked;
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _call.removeListener(_onCall);
    unawaited(_events.cancel());
    unawaited(_failures.cancel());
  }
}
