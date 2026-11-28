import 'dart:async';

import 'package:star_sphere_core/star_sphere_core.dart';

/// Client→agent signals of a call: listening control (mute / phone call)
/// and client info (platform, device, route, mute state). Sent only when the
/// agent advertises them in `agent_ready.capabilities.client_signals`:
///
/// ```json
/// "client_signals": {
///   "listening_control": "nexa.voice.listening",
///   "client_info": "nexa.voice.client_info"
/// }
/// ```
///
/// A value of `true` means "accepted under the proposed default name"; a
/// string is the RPC method to call. Status: PROPOSED to the backend team
/// (docs/voice/client-signals-proposal.md), not yet part of the contract.
///
/// Every send is an RPC to the agent, which shares the server's RPC rate
/// limit (burst 20, then 2/s) with `resume`. So each signal keeps only its
/// newest value, has at most one request in flight and waits [minInterval]
/// between sends; an `unsupported` answer stops that signal for the session.
/// Payloads never carry audio or text.
final class NexaVoiceSignals {
  NexaVoiceSignals({
    required Future<RealtimeSignalResult> Function(
      String method,
      Map<String, Object?> payload,
    )
    send,
    NexaDiagnostics diagnostics = const NoopNexaDiagnostics(),
    this.minInterval = const Duration(milliseconds: 600),
  }) : _send = send,
       _diagnostics = diagnostics;

  static const defaultListeningMethod = 'nexa.voice.listening';
  static const defaultClientInfoMethod = 'nexa.voice.client_info';

  /// Voice-stability contract §3. Capability key `client_signals.client_event`
  /// (same convention as the other signals); payload version 1.
  static const defaultClientEventMethod = 'nexa.voice.client_event';
  static const clientEventVersion = 1;

  final Future<RealtimeSignalResult> Function(
    String method,
    Map<String, Object?> payload,
  )
  _send;
  final NexaDiagnostics _diagnostics;
  final Duration minInterval;

  _Signal? _listening;
  _Signal? _clientInfo;
  _EventSignal? _clientEvent;

  bool get listeningEnabled => _listening != null;
  bool get clientInfoEnabled => _clientInfo != null;
  bool get clientEventEnabled => _clientEvent != null;

  /// Reads `capabilities` of `agent_ready`.
  void configure(Map<String, Object?> capabilities) {
    final cs = capabilities['client_signals'];
    String? name(Object? v, String fallback) =>
        v is String && v.isNotEmpty ? v : (v == true ? fallback : null);
    final listening = cs is Map
        ? name(cs['listening_control'], defaultListeningMethod)
        : null;
    final info = cs is Map
        ? name(cs['client_info'], defaultClientInfoMethod)
        : null;
    final event = cs is Map
        ? name(cs['client_event'], defaultClientEventMethod)
        : null;
    _listening = listening == null ? null : _Signal(listening, this);
    _clientInfo = info == null ? null : _Signal(info, this);
    _clientEvent = event == null ? null : _EventSignal(event, this);
    _diagnostics.record('voice.signals', {
      'listening_control': listening,
      'client_info': info,
      'client_event': event,
    });
  }

  /// A call ended: nothing is sent until the next `agent_ready`.
  void reset() {
    _listening?.closed = true;
    _clientInfo?.closed = true;
    _clientEvent?.closed = true;
    _listening = null;
    _clientInfo = null;
    _clientEvent = null;
  }

  /// `nexa.voice.client_event` (contract §3): one of `playback`, `route`,
  /// `aec`, `net`. Sent only when advertised and only when the value differs
  /// from the last one sent for that [type] (keys listed in [volatileKeys],
  /// e.g. timestamps, do not count). Each type keeps only its newest pending
  /// value, so a burst never starves another type. A failed send of a
  /// [bestEffort] value is not retried (e.g. a network state that could not
  /// be delivered while the link was down).
  ///
  /// [queueKey] (default: [type]) is the unit of coalescing and dedupe;
  /// give two values of one type distinct keys when both must be sent.
  void clientEvent(
    String type,
    Map<String, Object?> fields, {
    String? queueKey,
    Set<String> volatileKeys = const {'at_ms'},
    bool bestEffort = false,
  }) => _clientEvent?.post(
    queueKey ?? type,
    type,
    fields,
    volatileKeys,
    bestEffort,
  );

  /// The microphone stopped (false) or resumed (true) sending; [reason] is
  /// `mute`, `unmute`, `phone_call` or `phone_call_ended`. The agent should
  /// stop listening and drop the cut-off utterance while false.
  void listening({required bool listening, required String reason}) =>
      _listening?.post({'listening': listening, 'reason': reason});

  void clientInfo(Map<String, Object?> info) => _clientInfo?.post(info);
}

final class _Signal {
  _Signal(this.method, this.owner);

  final String method;
  final NexaVoiceSignals owner;
  Map<String, Object?>? _pending;
  bool _busy = false;
  bool closed = false;
  bool _retried = false;
  DateTime? _lastSent;

  void post(Map<String, Object?> payload) {
    if (closed) return;
    _pending = payload;
    if (!_busy) unawaited(_drain());
  }

  Future<void> _drain() async {
    _busy = true;
    try {
      while (_pending != null && !closed) {
        final last = _lastSent;
        if (last != null) {
          final wait = owner.minInterval - DateTime.now().difference(last);
          if (wait > Duration.zero) await Future<void>.delayed(wait);
        }
        final payload = _pending!;
        _pending = null;
        if (closed) return;
        _lastSent = DateTime.now();
        final result = await owner._send(method, payload);
        owner._diagnostics.record('voice.signal', {
          'method': method,
          'result': result.name,
        });
        if (result == RealtimeSignalResult.unsupported) {
          closed = true;
          return;
        }
        // One retry of a failed value, unless a newer one replaced it.
        if (result == RealtimeSignalResult.failed && !_retried) {
          _retried = true;
          _pending ??= payload;
        } else {
          _retried = false;
        }
      }
    } finally {
      _busy = false;
    }
  }
}

/// `client_event`: one RPC method carrying several independent state
/// types. Pending values are kept per type (newest wins), sent oldest type
/// first (`playback` ahead of the others: the agent's half-duplex gate
/// waits for it), one request in flight, [NexaVoiceSignals.minInterval]
/// apart.
final class _EventSignal {
  _EventSignal(this.method, this.owner);

  static const _urgent = 'playback';

  final String method;
  final NexaVoiceSignals owner;
  final Map<String, _PendingEvent> _pending = {};
  final Map<String, String> _lastSent = {};
  bool _busy = false;
  bool closed = false;
  DateTime? _sentAt;

  static String _key(Map<String, Object?> fields, Set<String> volatileKeys) {
    final keys = fields.keys.where((k) => !volatileKeys.contains(k)).toList()
      ..sort();
    return [for (final k in keys) '$k=${fields[k]}'].join('&');
  }

  void post(
    String queue,
    String type,
    Map<String, Object?> fields,
    Set<String> volatileKeys,
    bool bestEffort,
  ) {
    if (closed) return;
    final key = _key(fields, volatileKeys);
    if (_lastSent[queue] == key) {
      // Back to the value the agent already has: drop a pending change.
      _pending.remove(queue);
      return;
    }
    _pending.remove(queue); // re-queue at the end with the newest value
    _pending[queue] = _PendingEvent(type, fields, key, bestEffort);
    if (!_busy) unawaited(_drain());
  }

  Future<void> _drain() async {
    _busy = true;
    try {
      while (_pending.isNotEmpty && !closed) {
        final last = _sentAt;
        if (last != null) {
          final wait = owner.minInterval - DateTime.now().difference(last);
          if (wait > Duration.zero) await Future<void>.delayed(wait);
        }
        if (closed || _pending.isEmpty) return;
        final queue = _pending.containsKey(_urgent)
            ? _urgent
            : _pending.keys.first;
        final event = _pending.remove(queue)!;
        // Posted while the same value was in flight.
        if (_lastSent[queue] == event.key) continue;
        _sentAt = DateTime.now();
        final result = await owner._send(method, {
          'v': NexaVoiceSignals.clientEventVersion,
          'type': event.type,
          ...event.fields,
        });
        owner._diagnostics.record('voice.signal', {
          'method': method,
          'type': event.type,
          'result': result.name,
        });
        switch (result) {
          case RealtimeSignalResult.unsupported:
            closed = true;
            return;
          case RealtimeSignalResult.sent:
            _lastSent[queue] = event.key;
          case RealtimeSignalResult.failed:
            // One retry unless best effort or a newer value replaced it.
            if (!event.bestEffort && !event.retried) {
              _pending.putIfAbsent(queue, () => event..retried = true);
            }
        }
      }
    } finally {
      _busy = false;
    }
  }
}

final class _PendingEvent {
  _PendingEvent(this.type, this.fields, this.key, this.bestEffort);
  final String type;
  final Map<String, Object?> fields;
  final String key;
  final bool bestEffort;
  bool retried = false;
}
