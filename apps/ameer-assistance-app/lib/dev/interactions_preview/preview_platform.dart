// DEVELOPMENT ONLY: a local stand-in for the platform's interaction routes.
// It makes no network calls; it is reached only from the Interactions
// preview (Settings developer section, ExampleConfig.devTools).
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:nexa_example/dev/interactions_preview/preview_samples.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// A refusal the next matching answer gets (one shot), to exercise the
/// SDK's handling of each platform outcome.
enum PreviewFault {
  /// Answers normally.
  none('Normal'),

  /// Any answer: the platform re-priced meanwhile (a new revision
  /// supersedes the shown one, reason `stale`), the answer gets 409
  /// `stale_revision`. Its events lag: the SDK's refresh finds the new
  /// revision.
  staleRevision('stale_revision (409)'),

  /// `edit` only: 422 `invalid_values` with an issue on the form's first
  /// field.
  invalidValues('invalid_values (422, edit)'),

  /// Any answer: 410 `interaction_expired`.
  expired('interaction_expired (410)'),

  /// `select` only: 409 `assistant_busy` (retryable).
  assistantBusy('assistant_busy (409, select)'),

  /// `approve` only: the platform records the approval, the request times
  /// out, the outcome arrives as events.
  approveTimeout('approve timeout');

  const PreviewFault(this.label);

  final String label;

  bool appliesTo(InteractionAction action) => switch (this) {
    none => false,
    staleRevision || expired => true,
    invalidValues => action == InteractionAction.edit,
    assistantBusy => action == InteractionAction.select,
    approveTimeout => action == InteractionAction.approve,
  };
}

/// One answer the preview platform received (the body as it would be
/// sent; never logged).
typedef PreviewAnswer = ({String interactionId, Map<String, Object?> body});

/// Simulates the platform behind [StarSphereInteractionApi] for one local
/// session: presents SAMPLE documents as `interaction_presented` events,
/// answers like the gateway (approve → approved → executing → succeeded
/// via `interaction_updated`; edit → a superseding revision with a new
/// `payload_version` and the sample's canned re-priced document; reject;
/// cancel; select) and refuses on demand ([fault]).
///
/// Events go to [emit] (bind it to the controller's `ingest`).
final class PreviewInteractionPlatform implements StarSphereInteractionApi {
  PreviewInteractionPlatform({
    this.sessionId = 'ses_preview_local',
    this.latency = const Duration(milliseconds: 600),
    this.step = const Duration(milliseconds: 1200),
  });

  /// The local session the preview attaches the controller to.
  final String sessionId;

  /// Delay of each answer (the request "in flight").
  final Duration latency;

  /// Delay between the lifecycle events after an approval.
  final Duration step;

  /// Receives the platform's events (`interaction_presented`/`_updated`).
  void Function(ConversationEvent event)? emit;

  /// The refusal for the next matching answer; reset to `none` once used.
  final ValueNotifier<PreviewFault> fault = ValueNotifier(PreviewFault.none);

  /// Every answer received, in order.
  final List<PreviewAnswer> answers = [];

  /// Developer log lines (ids, actions, codes; never values).
  final ValueNotifier<List<String>> log = ValueNotifier(const []);

  final Map<String, Map<String, Object?>> _views = {};
  final Map<String, PreviewSample> _sampleOf = {};
  final Set<Timer> _timers = {};
  int _sequence = 0;
  int _ids = 0;
  int _versions = 0;
  int _toolCalls = 0;
  bool _disposed = false;

  /// The platform's current view of [interactionId] (tests).
  InteractionView? viewOf(String interactionId) {
    final v = _views[interactionId];
    return v == null ? null : InteractionView.tryParse(v);
  }

  /// Presents [sample] (a proposal or cards document) as a new interaction
  /// of a new tool call. Returns its interaction id.
  String present(PreviewSample sample) {
    final id = _nextId();
    _sampleOf[id] = sample;
    _views[id] = _viewJson(
      id: id,
      toolCallId: 'tc_preview_${++_toolCalls}',
      revision: 1,
      sample: sample,
      document: sample.document,
    );
    _note('present $id (${sample.id})');
    _emit('interaction_presented', _views[id]!);
    return id;
  }

  /// Forgets every interaction (the page resets the controller with it).
  void clear() {
    _cancelTimers();
    _views.clear();
    _sampleOf.clear();
    answers.clear();
    log.value = const [];
  }

  void dispose() {
    _disposed = true;
    _cancelTimers();
    fault.dispose();
    log.dispose();
  }

  // -------------------------------------------------------------- routes

  @override
  Future<List<InteractionView>> openInteractions(String sessionId) async => [
    for (final v in _views.values)
      if (InteractionState.fromWire(v['state']).isOpen)
        ?InteractionView.tryParse(v),
  ];

  @override
  Future<InteractionView> interaction(
    String sessionId,
    String interactionId,
  ) async {
    final v = _views[interactionId];
    if (v == null) {
      throw const StarSphereInteractionException(
        code: 'interaction_not_found',
        status: 404,
      );
    }
    _note('GET $interactionId → ${v['state']}');
    return InteractionView.tryParse(v)!;
  }

  @override
  Future<InteractionView> answerInteraction(
    String sessionId,
    String interactionId,
    InteractionAnswer answer,
  ) async {
    answers.add((interactionId: interactionId, body: answer.toJson()));
    final action = answer.action;
    _note('POST answer ${action.name} $interactionId r${answer.revision}');
    await _wait(latency);
    final v = _views[interactionId];
    if (v == null) {
      throw _refuse('interaction_not_found', 404);
    }

    final f = fault.value;
    if (f.appliesTo(action)) {
      fault.value = PreviewFault.none;
      switch (f) {
        case PreviewFault.staleRevision:
          _supersede(interactionId, reason: 'stale', announce: false);
          throw _refuse('stale_revision', 409);
        case PreviewFault.invalidValues:
          final form = viewOf(interactionId)?.proposal?.form;
          final field = form == null || form.fields.isEmpty
              ? 'unknown'
              : form.fields.first.id;
          throw _refuse(
            'invalid_values',
            422,
            issues: [InteractionIssue(field: field, code: 'out_of_range')],
          );
        case PreviewFault.expired:
          _update(interactionId, {'state': 'expired', 'reason': 'expired'});
          throw _refuse('interaction_expired', 410);
        case PreviewFault.assistantBusy:
          throw _refuse('assistant_busy', 409, retryable: true);
        case PreviewFault.approveTimeout:
          _approve(interactionId);
          _note('… approve $interactionId timed out (outcome via events)');
          throw const StarSphereInteractionException.timeout();
        case PreviewFault.none:
          break;
      }
    }

    // The platform checks the revision the user saw (and its version).
    final state = InteractionState.fromWire(v['state']);
    if (v['superseded_by'] != null || answer.revision != v['revision']) {
      throw _refuse('stale_revision', 409);
    }
    if (state.isTerminal || !_answerable(v).contains(action.name)) {
      throw _refuse('interaction_not_answerable', 409);
    }
    if (action != InteractionAction.select &&
        answer.payloadVersion != v['payload_version']) {
      throw _refuse('stale_revision', 409);
    }

    switch (action) {
      case InteractionAction.approve:
        _approve(interactionId);
        _note('200 approve $interactionId → approved');
        return InteractionView.tryParse(_views[interactionId])!;
      case InteractionAction.reject:
        _set(interactionId, {
          'state': 'rejected',
          'reason': 'user_rejected',
          'answerable': <String>[],
        });
      case InteractionAction.cancel:
        _set(interactionId, {
          'state': 'cancelled',
          'reason': 'user_cancelled',
          'answerable': <String>[],
        });
      case InteractionAction.edit:
        final next = _supersede(interactionId, reason: 'edited');
        _note('200 edit $interactionId → $next');
        return InteractionView.tryParse(_views[next])!;
      case InteractionAction.select:
        _set(interactionId, {
          'answerable': <String>[],
          'outcome': {
            'selected': {
              'item_id': answer.itemId,
              'action_id': answer.actionId,
              'at': _now(),
            },
          },
        });
    }
    _note(
      '200 ${action.name} $interactionId → ${_views[interactionId]!['state']}',
    );
    return InteractionView.tryParse(_views[interactionId])!;
  }

  // ----------------------------------------------------------- lifecycle

  /// approved now (also as an event); executing and succeeded follow.
  void _approve(String id) {
    _update(id, {
      'state': 'approved',
      'approved_via': 'ui',
      'answerable': <String>[],
    });
    _later(step, () {
      _update(id, {
        'state': 'executing',
        'outcome': {'status': 'pending'},
      });
      _later(step, () {
        _update(id, {
          'state': 'succeeded',
          'outcome': {
            'status': 'succeeded',
            'message': {
              'en': 'SAMPLE: done in the local preview (nothing was sent).',
              'ar': 'عينة: تم في المعاينة المحلية (لم يُرسل شيء).',
            },
          },
        });
      });
    });
  }

  /// A new revision supersedes [id]: the sample's canned re-priced document
  /// (or the same document) with a new `payload_version`. With [announce]
  /// the events are sent now; otherwise they lag (the SDK must refresh).
  String _supersede(String id, {required String reason, bool announce = true}) {
    final old = _views[id]!;
    final sample = _sampleOf[id]!;
    final next = _nextId();
    _sampleOf[next] = sample;
    _views[next] = _viewJson(
      id: next,
      toolCallId: old['tool_call_id']! as String,
      revision: (old['revision']! as int) + 1,
      sample: sample,
      document: sample.revised ?? sample.document,
      supersedes: id,
    );
    _set(id, {
      'state': 'superseded',
      'reason': reason,
      'superseded_by': next,
      'answerable': <String>[],
    });
    _note('$id superseded by $next ($reason)');
    if (announce) {
      _emitUpdate(id);
      _emit('interaction_presented', _views[next]!);
    }
    return next;
  }

  // ------------------------------------------------------------- helpers

  Map<String, Object?> _viewJson({
    required String id,
    required String toolCallId,
    required int revision,
    required PreviewSample sample,
    required Map<String, Object?> document,
    String? supersedes,
  }) {
    final cards = document['kind'] == 'cards';
    return {
      'interaction_id': id,
      'tool_call_id': toolCallId,
      'revision': revision,
      'kind': document['kind'],
      'state': 'presented',
      'reason': null,
      'expires_at': DateTime.now().toUtc().add(sample.ttl).toIso8601String(),
      'supersedes': supersedes,
      'superseded_by': null,
      'requires_tap': sample.requiresTap,
      'payload_version': cards ? null : 'pv_preview_${++_versions}',
      'answerable': cards
          ? ['select']
          : [
              'approve',
              'reject',
              if (document['form'] != null) 'edit',
              'cancel',
            ],
      'document': document,
      'outcome': null,
      'confirmation': sample.voice == null
          ? null
          : {'ui': true, 'voice': sample.voice},
      'approved_via': null,
    };
  }

  List<Object?> _answerable(Map<String, Object?> v) =>
      v['answerable'] is List ? v['answerable']! as List : const [];

  void _set(String id, Map<String, Object?> changes) {
    _views[id] = {..._views[id]!, ...changes};
  }

  /// Applies [changes] and sends them as `interaction_updated`.
  void _update(String id, Map<String, Object?> changes) {
    if (_disposed || !_views.containsKey(id)) return;
    _set(id, changes);
    _note('event $id → ${_views[id]!['state']}');
    _emitUpdate(id);
  }

  void _emitUpdate(String id) {
    final v = _views[id]!;
    _emit('interaction_updated', {
      'interaction_id': id,
      'tool_call_id': v['tool_call_id'],
      'revision': v['revision'],
      'state': v['state'],
      'reason': v['reason'],
      'superseded_by': v['superseded_by'],
      'outcome': v['outcome'],
      'approved_via': v['approved_via'],
    });
  }

  void _emit(String type, Map<String, Object?> fields) {
    if (_disposed) return;
    final event = ConversationEvent.tryParse({
      ...fields,
      'type': type,
      'event_id': 'evt_preview_${++_sequence}',
      'session_id': sessionId,
      'sequence': _sequence,
      'occurred_at': _now(),
    });
    if (event != null) emit?.call(event);
  }

  StarSphereInteractionException _refuse(
    String code,
    int status, {
    bool retryable = false,
    List<InteractionIssue> issues = const [],
  }) {
    _note('$status $code');
    return StarSphereInteractionException(
      code: code,
      status: status,
      retryable: retryable,
      issues: issues,
    );
  }

  String _nextId() => 'itx_PREVIEW${(++_ids).toString().padLeft(4, '0')}';

  String _now() => DateTime.now().toUtc().toIso8601String();

  Future<void> _wait(Duration d) {
    final done = Completer<void>();
    _later(d, done.complete);
    return done.future;
  }

  void _later(Duration d, void Function() run) {
    late final Timer t;
    t = Timer(d, () {
      _timers.remove(t);
      if (!_disposed) run();
    });
    _timers.add(t);
  }

  void _cancelTimers() {
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
  }

  void _note(String line) {
    if (_disposed) return;
    final lines = [...log.value, line];
    log.value = lines.length > 40 ? lines.sublist(lines.length - 40) : lines;
  }
}
