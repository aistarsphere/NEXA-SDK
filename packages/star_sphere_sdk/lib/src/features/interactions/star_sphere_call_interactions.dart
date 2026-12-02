import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_active_interaction.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_interaction_controller.dart';

/// interaction/v1 during a voice call (contract §9.1).
///
/// A call's tools run in their own tool session (`tools.session_id`). When
/// the voice-create answer granted `interactions`, that session's reviews,
/// forms and cards arrive on ITS event stream
/// (`GET /v1/sdk/sessions/{tools.session_id}/events/stream`), not on the
/// voice channel, and are answered on that session. This follows the stream
/// for the length of the call and feeds a [controller] of its own, so the
/// chat's interactions stay bound to the chat session.
///
/// Cards in a call are display-only (`answerable: []`); reviews follow the
/// chat rules (a tap is final).
final class StarSphereCallInteractions {
  StarSphereCallInteractions({
    required ChatTransport transport,
    required this.controller,
    NexaDiagnostics diagnostics = const NoopNexaDiagnostics(),
    this.retryDelay = const Duration(seconds: 2),
    this.maxRetryDelay = const Duration(seconds: 15),
    this.maxRetries = 5,
  }) : _transport = transport,
       _diagnostics = diagnostics;

  final ChatTransport _transport;
  final NexaDiagnostics _diagnostics;

  /// The call's interactions (empty outside a call or without a grant).
  final StarSphereInteractionController controller;

  /// The tool session's stream is followed (true), or it failed and is
  /// being followed again after a network failure (false): the call's
  /// interactions cannot be answered meanwhile and are re-read when it is
  /// back. A routine close or interruption of the stream is not "offline".
  ValueListenable<bool> get online => _online;
  final ValueNotifier<bool> _online = ValueNotifier(true);

  /// The call's single active interaction (the voice surface).
  late final StarSphereActiveInteractionController active =
      StarSphereActiveInteractionController(controller, online: _online);

  /// Delay before following the stream again after it closed (× attempt,
  /// at most [maxRetryDelay]).
  final Duration retryDelay;
  final Duration maxRetryDelay;

  /// Non-retryable failures in a row before the call stops following (an
  /// interrupted stream — idle close, network — is always followed again
  /// while the call lasts).
  final int maxRetries;

  String? _sessionId;
  int _after = 0;
  int _failures = 0;
  int _attempts = 0;
  StreamSubscription<ConversationEvent>? _sub;
  Timer? _retry;

  /// The tool session followed now (null outside a call).
  String? get sessionId => _sessionId;

  /// A call's tool session was granted [granted]: bind and follow it. Without
  /// `interactions` nothing is followed (the call keeps the fallback card).
  Future<void> begin(String toolsSessionId, Set<String> granted) async {
    await end();
    final on = granted.contains(InteractionCapabilities.base);
    _diagnostics.record('voice.interactions_session', {
      'granted': on,
      'renderers': granted
          .where((t) => t.startsWith('${InteractionCapabilities.base}.'))
          .length,
    });
    if (!on) return;
    // Answers follow this stream's connection (also before the voice
    // surface first built [active]).
    controller.bindOnline(_online);
    _sessionId = toolsSessionId;
    _after = 0;
    _failures = 0;
    _attempts = 0;
    // Binding sets the session at once; the open interactions are restored
    // while the stream is already followed.
    final attached = controller.attachSession(
      toolsSessionId,
      grantedTokens: granted,
    );
    _follow();
    await attached;
  }

  void _follow() {
    final sid = _sessionId;
    if (sid == null) return;
    final Stream<ConversationEvent> events;
    try {
      events = _transport.events(SessionId(sid), afterSequence: _after);
    } on Object catch (e) {
      _again(sid, e);
      return;
    }
    _online.value = true;
    _sub = events.listen(
      (e) {
        if (_sessionId != sid || e.sequence <= _after) return;
        _after = e.sequence;
        _failures = 0;
        _attempts = 0;
        controller.ingest(e);
        // The tool session is over: nothing more will come.
        if (e is SessionEndedEvent) _stopFollowing(sid);
      },
      onError: (Object e) => _again(sid, e),
      onDone: () => _again(sid, null),
      cancelOnError: true,
    );
  }

  void _stopFollowing(String sid) {
    if (_sessionId != sid) return;
    _retry?.cancel();
    _retry = null;
    unawaited(_sub?.cancel());
    _sub = null;
  }

  /// Follow again after the stream closed ([error] null) or failed. A
  /// retryable interruption is always followed again; other failures stop
  /// after [maxRetries] in a row.
  void _again(String sid, Object? error) {
    _sub = null;
    if (_sessionId != sid) return;
    // The network is gone (not a routine idle interruption, which arrives
    // as a retryable TransportException or a plain close).
    if (error is NetworkException &&
        error.code != NexaErrorCode.networkTimeout) {
      _online.value = false;
    }
    final transient =
        error == null || (error is NexaException && error.retryable);
    if (!transient) {
      if (_failures >= maxRetries) {
        _diagnostics.record('voice.interactions_stream_stopped', {
          'failures': _failures,
        });
        return;
      }
      _failures++;
    }
    _attempts++;
    final wait = retryDelay * _attempts;
    _retry = Timer(wait > maxRetryDelay ? maxRetryDelay : wait, () {
      if (_sessionId == sid) _follow();
    });
  }

  /// The call ended (or restarts): stop following; its interactions end
  /// with the tool session (contract §10).
  Future<void> end() async {
    final sid = _sessionId;
    _sessionId = null;
    _retry?.cancel();
    _retry = null;
    await _sub?.cancel();
    _sub = null;
    if (sid != null) controller.sessionEnded(sid);
  }

  Future<void> dispose() async {
    await end();
    active.dispose();
    controller.dispose();
    _online.dispose();
  }
}
