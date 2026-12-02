import 'dart:collection';
import 'dart:convert';

import 'package:star_sphere_core/src/labeeb/contract_tool_call.dart';
import 'package:star_sphere_core/src/logging/nexa_diagnostics.dart';
import 'package:star_sphere_core/src/logging/nexa_logger.dart';
import 'package:star_sphere_core/src/transport/realtime_voice_transport.dart';
import 'package:star_sphere_core/src/voice/voice_events_v1.dart';
import 'package:star_sphere_core/src/voice/voice_grant.dart';

/// Transport-independent processing of agent events for one voice session
/// (contract `nexa.voice.v1` §5 and §8):
///
/// * every data packet and every `resume` RPC entry is verified by
///   [VoiceEventVerifier] before anything else;
/// * [VoiceReplayGuard] applies each `seq` once, drops older ones silently,
///   and on a gap asks the transport for a `resume` (nothing is applied past
///   a gap);
/// * the handshake of a connection completes on the first successful
///   `resume` answer or on a verified `agent_ready` / `session_state`
///   (matrix §A: a late joiner may only get the snapshot), and then emits
///   [RealtimeConnected] once for that connection;
/// * `assistant_text` caption chunks are folded per turn in `index` order
///   (per reply with `response_ids`);
/// * with `agent_ready.capabilities.response_ids == true` (read once per
///   call) every reply has its own `response_id`: events of a cancelled or
///   finished reply are dropped before mapping, a replacement reply of an
///   interrupted turn is applied, and "at most once" checks are per reply
///   (Flutter response-id handoff §4). Without the capability nothing of
///   this runs: the v1 per-turn rules apply unchanged.
///
/// The guard survives rejoins of the same session (call
/// [beginConnection] for every new room connection).
final class VoiceEventPipeline {
  VoiceEventPipeline({
    required VoiceGrant grant,
    required void Function(RealtimeVoiceEvent event) emit,
    required void Function() requestResume,
    NexaLogger logger = const NoopNexaLogger(),
    NexaDiagnostics diagnostics = const NoopNexaDiagnostics(),
  }) : verifier = VoiceEventVerifier.forGrant(grant),
       _emit = emit,
       _requestResume = requestResume,
       _logger = logger,
       _diagnostics = diagnostics;

  final VoiceEventVerifier verifier;
  final VoiceReplayGuard guard = VoiceReplayGuard();
  final void Function(RealtimeVoiceEvent) _emit;
  final void Function() _requestResume;
  final NexaLogger _logger;
  final NexaDiagnostics _diagnostics;

  bool _connected = false;
  final Map<String, Map<int, String>> _captions = {};

  /// Replies already over (ended or interrupted), newest last, bounded.
  /// A late event of one of them must not update the current reply.
  final List<String> _closedTurns = [];
  static const _closedTurnsKept = 32;

  /// `capabilities.response_ids` of this call: null until `agent_ready` (or,
  /// when it was missed, the first snapshot carrying capabilities) said.
  bool? _responseIds;

  /// Replies cancelled by `interrupted` / ended by `assistant_turn_ended`,
  /// and replies whose audio already started (handoff §4 rules 1, 2, 4).
  final _RecentIds _cancelled = _RecentIds();
  final _RecentIds _finished = _RecentIds();
  final _RecentIds _audioStarted = _RecentIds();

  /// Open tool calls per reply, keyed (turn_id, response_id, tool_call_id).
  final LinkedHashSet<(String?, String, String)> _openTools = LinkedHashSet();

  /// Whether the agent of this call publishes reply identities. False until
  /// it said so (and for the whole call when it did not).
  bool get responseIdsEnabled => _responseIds ?? false;

  /// Reply events that only make sense while their reply is running.
  static const _replyScoped = {
    'assistant_thinking',
    'assistant_audio_started',
    'assistant_text',
    'model_busy',
    'model_available',
  };

  /// Highest applied `seq` (the `last_seq` cursor for `resume`).
  int get lastApplied => guard.lastApplied;

  /// Whether the handshake of the current connection has completed.
  bool get isConnected => _connected;

  /// Starts a new room connection (initial join or rejoin).
  void beginConnection() => _connected = false;

  /// Handles one data packet received on `events.topic`.
  void onPacket(String text) => _accept(verifier.verifyText(text));

  /// Handles the JSON string returned by the `resume` RPC. Returns `true`
  /// when the server reported `has_more` (call again with [lastApplied]).
  bool onResumeResponse(String response) {
    final Object? decoded;
    try {
      decoded = jsonDecode(response);
    } on FormatException {
      _emit(const RealtimeEventRejected('resume: not json'));
      return false;
    }
    if (decoded is! Map<String, Object?>) {
      _emit(const RealtimeEventRejected('resume: not an object'));
      return false;
    }
    final caps = decoded['capabilities'];
    // Before the replayed events: they are filtered with it. The resume
    // answer is not named by the handoff (§2): it may only turn the
    // capability on, never fix it off for the call.
    if (caps is Map && caps['response_ids'] == true) _latchCapabilities(caps);
    final events = decoded['events'];
    if (events is List) {
      for (final entry in events) {
        if (entry is String) {
          _accept(verifier.verifyText(entry));
        } else {
          _accept(verifier.verify(entry));
        }
      }
    }
    final lastSeq = decoded['last_seq'];
    if (decoded['covers'] == false && lastSeq is int) {
      // Replay buffer no longer reaches back: rely on `state`.
      for (final e in guard.skipTo(lastSeq)) {
        _apply(e);
      }
    }
    final state = decoded['state'];
    if (state is String) {
      _emit(
        RealtimeSessionSnapshot(
          state: state,
          lastSeq: lastSeq is int ? lastSeq : null,
          capabilities: caps is Map ? Map<String, Object?>.from(caps) : null,
        ),
      );
    }
    _markConnected();
    return decoded['has_more'] == true;
  }

  void _accept(VoiceEventVerdict verdict) {
    switch (verdict) {
      case VoiceEventRejected():
        _logger.log(NexaLogLevel.warning, 'voice event rejected: $verdict');
        _diagnostics.record('voice.event_rejected', {
          'reason': verdict.toString(),
        });
        _emit(RealtimeEventRejected(verdict.toString()));
      case VoiceEventAuthentic(:final event):
        final result = guard.accept(event);
        switch (result.verdict) {
          case VoiceReplayVerdict.duplicate:
            return; // dropped silently (spec step 7)
          case VoiceReplayVerdict.gap:
            _diagnostics.record('voice.event_gap', {
              'seq': event.seq,
              'last_applied': guard.lastApplied,
            });
            _requestResume();
          case VoiceReplayVerdict.apply:
            result.ready.forEach(_apply);
        }
    }
  }

  void _apply(VoiceEventV1 event) {
    if (_diagnostics.enabled) _recordAgentEvent(event);
    if (event.type == 'agent_ready') {
      final caps = event['capabilities'];
      _latchCapabilities(caps is Map ? caps : const <String, Object?>{});
    } else if (event.type == 'session_state') {
      _latchCapabilities(event['capabilities']);
    }
    final turn = event.turnId;
    final rid = event['response_id'];
    final reply = _responseIds == true && rid is String && rid.isNotEmpty
        ? rid
        : null;
    if (reply != null) {
      // Handoff §4 rules 2–4: the reply's own state decides, not the turn's
      // (a replacement reply of an interrupted turn is applied).
      if (!_acceptReply(event, reply)) return;
    } else if (turn != null &&
        _replyScoped.contains(event.type) &&
        _closedTurns.contains(turn)) {
      // Contract §4 says the server never sends these; drop them anyway so
      // a delayed or cancelled reply cannot move the current one.
      _diagnostics.record('voice.stale_turn_event', {'type': event.type});
      return;
    }
    if (turn != null &&
        (event.type == 'assistant_turn_ended' || event.type == 'interrupted')) {
      _closeTurn(turn);
    }
    if (event.type == 'agent_ready' || event.type == 'session_state') {
      _markConnected();
    }
    if (event.type == 'assistant_text') {
      _foldCaption(event, reply);
      return;
    }
    if (event.type == 'assistant_turn_ended') {
      _captions.remove(reply ?? event.turnId);
    }
    final mapped = realtimeEventFromV1(event);
    if (mapped == null) return;
    _emit(reply == null ? mapped : _withReply(mapped, reply, turn));
  }

  /// Read once per call (handoff §2): from `agent_ready`, or from the first
  /// snapshot carrying `capabilities` when `agent_ready` was missed.
  void _latchCapabilities(Object? caps) {
    if (_responseIds != null || caps is! Map) return;
    _responseIds = caps['response_ids'] == true;
    _diagnostics.record('voice.response_ids', {'enabled': _responseIds});
  }

  /// Rules 1–2 and the per-reply "at most once" checks. Returns false when
  /// the event must be dropped.
  bool _acceptReply(VoiceEventV1 event, String reply) {
    final type = event.type;
    if (_cancelled.contains(reply) || _finished.contains(reply)) {
      if (type == 'assistant_turn_ended' && !_finished.contains(reply)) {
        // The closing `assistant_turn_ended(interrupted)` that follows
        // `interrupted(R)`: R is finished; nothing else to apply (v1 maps
        // it to nothing either).
        _finished.add(reply);
        _captions.remove(reply);
        return false;
      }
      _diagnostics.record('voice.stale_reply_event', {'type': type});
      return false;
    }
    switch (type) {
      case 'interrupted':
        _cancelled.add(reply);
      case 'assistant_turn_ended':
        _finished.add(reply);
        _openTools.removeWhere((k) => k.$2 == reply);
      case 'assistant_audio_started':
        if (!_audioStarted.add(reply)) {
          _diagnostics.record('voice.stale_reply_event', {'type': type});
          return false;
        }
      case _ when voiceToolEventTypes.contains(type):
        final id = event['tool_call_id'];
        if (id is String && id.isNotEmpty) {
          final key = (event.turnId, reply, id);
          final over =
              type == 'tool_call_completed' ||
              type == 'tool_call_failed' ||
              NexaToolCallStatus.fromWire(event['status']).terminal;
          if (over) {
            _openTools.remove(key);
          } else if (type.startsWith('tool_call_')) {
            _openTools.add(key);
            if (_openTools.length > _RecentIds.kept) {
              _openTools.remove(_openTools.first);
            }
          }
        }
    }
    return true;
  }

  RealtimeVoiceEvent _withReply(
    RealtimeVoiceEvent e,
    String reply,
    String? turn,
  ) => switch (e) {
    RealtimeAssistantThinking() => RealtimeAssistantThinking(responseId: reply),
    RealtimeAssistantSpeakingStarted() => RealtimeAssistantSpeakingStarted(
      responseId: reply,
    ),
    RealtimeAssistantSpeakingEnded() => RealtimeAssistantSpeakingEnded(
      responseId: reply,
    ),
    RealtimeInterrupted() => RealtimeInterrupted(
      responseId: reply,
      turnId: turn,
      pendingToolCallIds: _takeOpenTools(turn, reply),
    ),
    _ => e,
  };

  /// Handoff §4 rule 5: only the cancelled reply's open cards.
  List<String> _takeOpenTools(String? turn, String reply) {
    final mine = [
      for (final k in _openTools)
        if (k.$2 == reply && (turn == null || k.$1 == null || k.$1 == turn))
          k.$3,
    ];
    _openTools.removeWhere((k) => k.$2 == reply);
    return mine;
  }

  void _closeTurn(String turn) {
    if (_closedTurns.contains(turn)) return;
    _closedTurns.add(turn);
    if (_closedTurns.length > _closedTurnsKept) _closedTurns.removeAt(0);
  }

  void _foldCaption(VoiceEventV1 event, String? reply) {
    final key = reply ?? event.turnId ?? '';
    final chunks = _captions.putIfAbsent(key, () => {});
    final index = event['index'];
    chunks[index is int ? index : chunks.length] = event['text']! as String;
    final ordered = chunks.keys.toList()..sort();
    _emit(
      RealtimeAssistantTranscript(
        text: [for (final i in ordered) chunks[i]].join(),
        isFinal: event['final'] == true,
        responseId: reply,
      ),
    );
  }

  /// Scalar, non-content fields worth keeping for QA. Backend timing fields
  /// are kept as sent (any `*_ms` number); nothing is derived here.
  static const _safeFields = {
    'is_final',
    'final',
    'index',
    'reason',
    'state',
    'last_seq',
    'code',
    'component',
    'retryable',
    'recoverable',
    'fatal',
    'weak',
    'quota_kind',
    'cancel_id',
    'by_turn_id',
    'audio_started',
    'language',
    'response_id',
    'tool_call_id',
  };

  void _recordAgentEvent(VoiceEventV1 event) {
    final data = <String, Object?>{
      'type': event.type,
      'seq': event.seq,
      'turn_id': event.turnId,
      'occurred_at': event.occurredAt,
    };
    event.fields.forEach((key, value) {
      final scalar =
          value == null || value is num || value is bool || value is String;
      if (!scalar) return;
      if (_safeFields.contains(key) || (key.endsWith('_ms') && value is num)) {
        data[key] = value;
      }
    });
    final text = event['text'];
    if (text is String) {
      data['text_len'] = text.length;
      if (_diagnostics.captureContent) data['text'] = text;
    }
    _diagnostics.record('voice.agent_event', data);
  }

  void _markConnected() {
    if (_connected) return;
    _connected = true;
    _emit(const RealtimeConnected());
  }
}

/// Recent reply ids, oldest dropped first (ids are never reused).
final class _RecentIds {
  static const kept = 200;
  final LinkedHashSet<String> _ids = LinkedHashSet();

  bool contains(String id) => _ids.contains(id);

  /// False when [id] was already there.
  bool add(String id) {
    if (!_ids.add(id)) return false;
    if (_ids.length > kept) _ids.remove(_ids.first);
    return true;
  }
}
