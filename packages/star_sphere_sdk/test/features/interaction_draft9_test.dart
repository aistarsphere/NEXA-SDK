// interaction/v1 Draft 9 (contract §15, handoff "Draft 9") below the
// widgets: token gate, the new answers and their local refusals, 409 / 429
// / 422, the busy control, who closes whom, detail over list, receipts as
// history, expiry, voice display-only, snapshots and restore.
//
// Documents are the vendored contract fixtures (Engine commit e33936f) in
// their client VIEW shape: `invoke` without `tool` / `arguments`,
// `page.next: {}`.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

const _sid = 'ses_1';
const _d8 = {
  'textChat',
  'toolCalling',
  'interactions',
  'interactions.proposal/1',
  'interactions.form/1',
  'interactions.cards/1',
};
const _d9 = {
  ..._d8,
  'interactions.values/1',
  'interactions.cards/2',
  'interactions.form/2',
  'interactions.detail/1',
  'interactions.receipt/1',
};

Object? _asView(Object? v, [String? key]) {
  if (v is List) return [for (final e in v) _asView(e)];
  if (v is! Map) return v;
  if (key == 'next') return <String, Object?>{};
  final invoke = v['kind'] == 'invoke';
  return {
    for (final MapEntry(key: k, :value) in v.entries)
      if (!(invoke && (k == 'tool' || k == 'arguments')))
        k as String: _asView(value, k),
  };
}

Map<String, Object?> _doc(String name) =>
    (_asView(
              jsonDecode(
                File(
                  '../star_sphere_core/test/fixtures/interaction_v1/'
                  'fixtures/valid/$name.json',
                ).readAsStringSync(),
              ),
            )!
            as Map)
        .cast<String, Object?>();

/// The multi-selection list (1..3 of 2 items, a pager, an invoke action).
Map<String, Object?> _multi() => _doc('cards-multi-select-paged');

/// The same list as a single choice.
Map<String, Object?> _single() => {
  ..._multi(),
  'selection': {'mode': 'single'},
};

/// A small standalone form (the fixture's needs many required values).
Map<String, Object?> _form() => {
  'schema': 'interaction/v1',
  'kind': 'form',
  'title': {'en': 'Attendees'},
  'fields': [
    {
      'id': 'quantity',
      'type': 'quantity',
      'label': {'en': 'Seats'},
      'min': 1,
      'max': 10,
      'required': true,
    },
    {
      'id': 'contactless',
      'type': 'toggle',
      'label': {'en': 'Contactless'},
    },
  ],
};

const _defaults = <String, (String, List<String>)>{
  'proposal': ('proposal-order', ['approve', 'reject', 'cancel']),
  'cards': ('cards-multi-select-paged', ['select', 'invoke', 'more']),
  'detail': ('detail-stay', ['select', 'invoke']),
  'form': ('form-standalone', ['submit', 'cancel']),
  'receipt': ('receipt-order', []),
};

Map<String, Object?> _viewJson(
  String id,
  String kind, {
  String state = 'presented',
  List<String>? answerable,
  Map<String, Object?>? document,
  Map<String, Object?>? outcome,
  String? expiresAt,
  String? supersedes,
  Map<String, Object?>? invoked,
}) => {
  'interaction_id': id,
  'tool_call_id': 'tc_$id',
  'revision': 1,
  'kind': kind,
  'state': state,
  'expires_at': expiresAt,
  'supersedes': supersedes,
  'superseded_by': null,
  'requires_tap': false,
  'payload_version': kind == 'proposal' ? 'q1' : null,
  'answerable': answerable ?? _defaults[kind]!.$2,
  'document':
      document ?? (kind == 'form' ? _form() : _doc(_defaults[kind]!.$1)),
  'outcome': outcome,
  'invoked': ?invoked,
};

InteractionView _view(String id, String kind, {List<String>? answerable}) =>
    InteractionView.tryParse(_viewJson(id, kind, answerable: answerable))!;

int _seq = 0;
DateTime _occurred = DateTime.utc(2026, 11, 28, 10);

ConversationEvent _event(
  String type,
  Map<String, Object?> fields, {
  String sessionId = _sid,
}) => ConversationEvent.tryParse({
  'type': type,
  'event_id': 'evt_${++_seq}',
  'session_id': sessionId,
  'sequence': _seq,
  'occurred_at': _occurred.toIso8601String(),
  ...fields,
})!;

ConversationEvent _presented(
  String id,
  String kind, {
  List<String>? answerable,
  Map<String, Object?>? document,
  String? expiresAt,
  String? supersedes,
  String sessionId = _sid,
}) => _event(
  'interaction_presented',
  _viewJson(
    id,
    kind,
    answerable: answerable,
    document: document,
    expiresAt: expiresAt,
    supersedes: supersedes,
  ),
  sessionId: sessionId,
);

ConversationEvent _updated(
  String id,
  String state, {
  String? reason,
  String? supersededBy,
  Map<String, Object?>? outcome,
}) => _event('interaction_updated', {
  'interaction_id': id,
  'tool_call_id': 'tc_$id',
  'revision': 1,
  'state': state,
  'reason': reason,
  'superseded_by': supersededBy,
  'outcome': outcome,
});

final class _FakeApi implements StarSphereInteractionApi {
  final List<({String id, Map<String, Object?> body})> answers = [];
  final List<String> gets = [];
  int openCalls = 0;
  List<InteractionView> open = const [];
  final Map<String, InteractionView> views = {};
  Future<InteractionView> Function(String id, InteractionAnswer a)? onAnswer;

  @override
  Future<List<InteractionView>> openInteractions(String sessionId) async {
    openCalls++;
    return open;
  }

  @override
  Future<InteractionView> interaction(String sessionId, String id) async {
    gets.add(id);
    final v = views[id];
    if (v == null) {
      throw const StarSphereInteractionException(
        code: 'interaction_not_found',
        status: 404,
      );
    }
    return v;
  }

  @override
  Future<InteractionView> answerInteraction(
    String sessionId,
    String interactionId,
    InteractionAnswer answer,
  ) {
    answers.add((id: interactionId, body: answer.toJson()));
    final f = onAnswer;
    if (f == null) throw StateError('no answer expected: ${answer.toJson()}');
    return f(interactionId, answer);
  }
}

final class _Transport implements ChatTransport {
  final List<StreamController<ConversationEvent>> streams = [];

  @override
  Stream<ConversationEvent> events(
    SessionId sessionId, {
    int afterSequence = 0,
  }) {
    final c = StreamController<ConversationEvent>();
    streams.add(c);
    return c.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeApi api;
  late StarSphereInteractionController c;

  setUp(() {
    _seq = 0;
    api = _FakeApi();
    c = StarSphereInteractionController(
      api: api,
      presentArmingDelay: Duration.zero,
    );
  });

  tearDown(() => c.dispose());

  Future<void> attach([Set<String> granted = _d9]) =>
      c.attachSession(_sid, grantedTokens: granted);

  /// The answer route echoes the source view.
  void echo() {
    api.onAnswer = (id, a) async => c.interaction(id)!.view;
  }

  InteractionState state(String id) => c.interaction(id)!.view.state;

  group('granted tokens', () {
    test('a Draft 8 session keeps dropping the Draft 9 document kinds, '
        'exactly as before', () async {
      await attach(_d8);
      c
        ..ingest(_presented('itx_D1', 'detail'))
        ..ingest(_presented('itx_F1', 'form'))
        ..ingest(_presented('itx_R1', 'receipt'))
        ..ingest(_presented('itx_L1', 'cards', document: _single()));
      expect(c.interactions.map((e) => e.id), ['itx_L1']);
      expect(c.grants(InteractionCapabilities.detail), isFalse);
      expect(c.grants(InteractionCapabilities.cards), isTrue);
    });

    test('each document kind needs its own token', () async {
      await attach({..._d8, 'interactions.receipt/1'});
      c
        ..ingest(_presented('itx_D1', 'detail'))
        ..ingest(_presented('itx_F1', 'form'))
        ..ingest(_presented('itx_R1', 'receipt'));
      expect(c.interactions.map((e) => e.id), ['itx_R1']);
    });

    test('the accessor names the tokens granted to THIS session', () async {
      expect(c.grantedTokens, isEmpty);
      await attach();
      expect(c.grantedTokens, _d9);
      expect(c.grants(InteractionCapabilities.values), isTrue);
      await c.attachSession('ses_2', grantedTokens: _d8);
      expect(c.grants(InteractionCapabilities.values), isFalse);
      c.reset();
      expect(c.grantedTokens, isEmpty);
    });

    test('a call\'s tool session exposes its own grant', () async {
      final call = StarSphereCallInteractions(
        transport: _Transport(),
        controller: StarSphereInteractionController(api: api, fromCall: true),
      );
      await call.begin('ses_tools', {
        'toolCalling',
        'interactions',
        'interactions.cards/1',
        'interactions.detail/1',
      });
      expect(call.controller.grants(InteractionCapabilities.detail), isTrue);
      expect(call.controller.grants(InteractionCapabilities.values), isFalse);
      expect(call.controller.grants(InteractionCapabilities.receipt), isFalse);
      await call.dispose();
    });
  });

  group('answers: exact bodies', () {
    setUp(() async {
      await attach();
      echo();
    });

    test('multi-selection: one answer with item_ids', () async {
      c.ingest(_presented('itx_L1', 'cards'));
      final r = await c.selectMany(
        'itx_L1',
        itemIds: ['p1', 'p2'],
        actionId: 'pick',
      );
      expect(r.ok, isTrue);
      expect(api.answers.single.body, {
        'action': 'select',
        'revision': 1,
        'item_ids': ['p1', 'p2'],
        'action_id': 'pick',
      });
    });

    test('select of one item on a multi list is a selection of one', () async {
      c.ingest(_presented('itx_L1', 'cards'));
      await c.select('itx_L1', itemId: 'p2', actionId: 'pick');
      expect(api.answers.single.body, {
        'action': 'select',
        'revision': 1,
        'item_ids': ['p2'],
        'action_id': 'pick',
      });
    });

    test('a single-choice list keeps the Draft 8 body', () async {
      c.ingest(_presented('itx_L1', 'cards', document: _single()));
      await c.select('itx_L1', itemId: 'p1', actionId: 'pick');
      expect(api.answers.single.body, {
        'action': 'select',
        'revision': 1,
        'item_id': 'p1',
        'action_id': 'pick',
      });
    });

    test('detail select names only the action', () async {
      c.ingest(_presented('itx_D1', 'detail'));
      await c.selectAction('itx_D1', actionId: 'choose');
      expect(api.answers.single.body, {
        'action': 'select',
        'revision': 1,
        'action_id': 'choose',
      });
    });

    test(
      'invoke on a card and on a detail: never a tool or arguments',
      () async {
        c
          ..ingest(_presented('itx_L1', 'cards'))
          ..ingest(_presented('itx_D1', 'detail'));
        await c.invoke('itx_L1', itemId: 'p1', actionId: 'details');
        await c.invoke('itx_D1', actionId: 'reviews');
        expect(api.answers.map((a) => a.body), [
          {
            'action': 'invoke',
            'revision': 1,
            'item_id': 'p1',
            'action_id': 'details',
          },
          {'action': 'invoke', 'revision': 1, 'action_id': 'reviews'},
        ]);
        for (final a in api.answers) {
          expect(a.body.containsKey('arguments'), isFalse);
          expect(a.body.containsKey('tool'), isFalse);
        }
      },
    );

    test('more', () async {
      c.ingest(_presented('itx_L1', 'cards'));
      await c.more('itx_L1');
      expect(api.answers.single.body, {'action': 'more', 'revision': 1});
    });

    test('form submit and cancel', () async {
      c
        ..ingest(_presented('itx_F1', 'form'))
        ..ingest(_presented('itx_F2', 'form'));
      await c.submitForm('itx_F1', {'quantity': 3, 'contactless': true});
      await c.cancel('itx_F2');
      expect(api.answers.map((a) => a.body), [
        {
          'action': 'submit',
          'revision': 1,
          'values': {'quantity': 3, 'contactless': true},
        },
        {'action': 'cancel', 'revision': 1},
      ]);
    });

    test('invoke returns what the platform started', () async {
      c.ingest(_presented('itx_L1', 'cards'));
      api.onAnswer = (id, a) async => InteractionView.tryParse(
        _viewJson(
          id,
          'cards',
          invoked: {
            'tool_call_id': 'tc_new',
            'status': 'succeeded',
            'interaction_id': 'itx_D9',
          },
        ),
      )!;
      final r = await c.invoke('itx_L1', itemId: 'p1', actionId: 'details');
      expect(r.ok, isTrue);
      expect(r.invoked!.toolCallId, 'tc_new');
      expect(r.invoked!.interactionId, 'itx_D9');
      // The source list is untouched and can be used again.
      expect(state('itx_L1'), InteractionState.presented);
      expect(c.interaction('itx_L1')!.view.invoked, isNull);
      expect(
        c.interaction('itx_L1')!.canAnswer(InteractionAction.invoke),
        isTrue,
      );
    });
  });

  group('local refusals send nothing', () {
    setUp(() => attach());

    test('an action that is not in answerable', () async {
      c
        ..ingest(_presented('itx_L1', 'cards', answerable: const []))
        ..ingest(_presented('itx_D1', 'detail', answerable: const []))
        ..ingest(_presented('itx_F1', 'form', answerable: const []));
      final results = [
        await c.select('itx_L1', itemId: 'p1', actionId: 'pick'),
        await c.selectMany('itx_L1', itemIds: ['p1'], actionId: 'pick'),
        await c.invoke('itx_L1', itemId: 'p1', actionId: 'details'),
        await c.more('itx_L1'),
        await c.selectAction('itx_D1', actionId: 'choose'),
        await c.invoke('itx_D1', actionId: 'reviews'),
        await c.submitForm('itx_F1', {'quantity': 3}),
        await c.cancel('itx_F1'),
      ];
      for (final r in results) {
        expect(r.status, StarSphereAnswerStatus.notAllowed);
        expect(r.code, 'not_answerable');
      }
      expect(api.answers, isEmpty);
    });

    test('only some actions answerable: the others are refused', () async {
      c.ingest(_presented('itx_L1', 'cards', answerable: ['select']));
      expect((await c.more('itx_L1')).code, 'not_answerable');
      expect(
        (await c.invoke('itx_L1', itemId: 'p1', actionId: 'details')).code,
        'not_answerable',
      );
      expect(api.answers, isEmpty);
    });

    test('items, actions and counts that were not shown', () async {
      c
        ..ingest(_presented('itx_L1', 'cards'))
        ..ingest(_presented('itx_D1', 'detail'));
      Future<String?> code(Future<StarSphereAnswerResult> f) async =>
          (await f).code;
      expect(
        await code(c.select('itx_L1', itemId: 'nope', actionId: 'pick')),
        'unknown_item',
      );
      expect(
        await code(
          c.selectMany('itx_L1', itemIds: ['p1', 'nope'], actionId: 'pick'),
        ),
        'unknown_item',
      );
      expect(
        await code(
          c.selectMany('itx_L1', itemIds: ['p1', 'p1'], actionId: 'pick'),
        ),
        'unknown_item',
      );
      expect(
        await code(c.selectMany('itx_L1', itemIds: [], actionId: 'pick')),
        'unknown_item',
      );
      // An invoke action is not a choice, and a choice is not an invoke.
      expect(
        await code(c.select('itx_L1', itemId: 'p1', actionId: 'details')),
        'unknown_item',
      );
      expect(
        await code(c.invoke('itx_L1', itemId: 'p1', actionId: 'pick')),
        'unknown_item',
      );
      expect(
        await code(c.invoke('itx_L1', itemId: 'p2', actionId: 'details')),
        'unknown_item',
      );
      expect(
        await code(c.selectAction('itx_D1', actionId: 'reviews')),
        'unknown_item',
      );
      expect(
        await code(c.invoke('itx_D1', actionId: 'choose')),
        'unknown_item',
      );
      expect(
        await code(c.invoke('itx_D1', itemId: 'n1', actionId: 'reviews')),
        'unknown_item',
      );
      expect(api.answers, isEmpty);
    });

    test('a selection outside min..max; several on a single list', () async {
      final strict = _multi();
      (strict['selection']! as Map)['min_selected'] = 2;
      (strict['selection']! as Map)['max_selected'] = 2;
      c
        ..ingest(_presented('itx_L1', 'cards', document: strict))
        ..ingest(_presented('itx_L2', 'cards', document: _single()));
      final few = await c.selectMany(
        'itx_L1',
        itemIds: ['p1'],
        actionId: 'pick',
      );
      expect(few.code, 'selection_bounds');
      final many = await c.selectMany(
        'itx_L2',
        itemIds: ['p1', 'p2'],
        actionId: 'pick',
      );
      expect(many.code, 'selection_bounds');
      expect(api.answers, isEmpty);
    });

    test('an action of another kind is never sent', () async {
      c
        ..ingest(
          _presented(
            'itx_F1',
            'form',
            answerable: ['submit', 'cancel', 'select', 'more', 'approve'],
          ),
        )
        ..ingest(
          _presented('itx_D1', 'detail', answerable: ['select', 'more']),
        );
      expect(
        (await c.answer('itx_F1', InteractionAction.approve)).code,
        'not_answerable',
      );
      expect((await c.more('itx_F1')).code, 'not_answerable');
      expect((await c.more('itx_D1')).code, 'not_answerable');
      expect((await c.submitForm('itx_D1', const {})).code, 'not_answerable');
      expect(api.answers, isEmpty);
    });

    test('invalid form values: issues, values kept, no request', () async {
      c.ingest(_presented('itx_F1', 'form'));
      final r = await c.submitForm('itx_F1', {'quantity': 9999});
      expect(r.status, StarSphereAnswerStatus.invalidValues);
      expect(r.issues, isNotEmpty);
      expect(c.interaction('itx_F1')!.issues, r.issues);
      expect(c.interaction('itx_F1')!.lastValues, {'quantity': 9999});
      expect(api.answers, isEmpty);
    });
  });

  group('refusals of the platform', () {
    setUp(() async {
      await attach();
      c
        ..ingest(_presented('itx_L1', 'cards'))
        ..ingest(_presented('itx_F1', 'form'));
    });

    void refuse(int status, String code, {int? retryAfter}) {
      api.onAnswer = (_, _) async => throw StarSphereInteractionException(
        code: code,
        status: status,
        retryAfterSeconds: retryAfter,
      );
    }

    test('409 not_invokable: reported, the control is usable again', () async {
      refuse(409, 'not_invokable');
      final r = await c.invoke('itx_L1', itemId: 'p1', actionId: 'details');
      expect(r.status, StarSphereAnswerStatus.notInvokable);
      final e = c.interaction('itx_L1')!;
      expect(e.lastError, 'not_invokable');
      expect(e.busy, isNull);
      expect(e.canAnswer(InteractionAction.invoke), isTrue);
      expect(state('itx_L1'), InteractionState.presented);
      expect(api.answers, hasLength(1));
    });

    test('409 voice_session', () async {
      refuse(409, 'voice_session');
      final r = await c.more('itx_L1');
      expect(r.status, StarSphereAnswerStatus.voiceSession);
      expect(c.interaction('itx_L1')!.lastError, 'voice_session');
      expect(api.answers, hasLength(1));
    });

    test('422 invalid_values on submit: the issues under the fields, the '
        'values kept', () async {
      api.onAnswer = (_, _) async => throw const StarSphereInteractionException(
        code: 'invalid_values',
        status: 422,
        issues: [InteractionIssue(field: 'quantity', code: 'out_of_range')],
      );
      final r = await c.submitForm('itx_F1', {'quantity': 3});
      expect(r.status, StarSphereAnswerStatus.invalidValues);
      final e = c.interaction('itx_F1')!;
      expect(e.issues.single.field, 'quantity');
      expect(e.lastValues, {'quantity': 3});
      expect(e.canAnswer(InteractionAction.submit), isTrue);
      expect(state('itx_F1'), InteractionState.presented);
    });

    test('429 rate_limited: held for retry_after_seconds, enabled again, '
        'never resent', () {
      fakeAsync((async) {
        refuse(429, 'rate_limited', retryAfter: 7);
        var notified = 0;
        c.addListener(() => notified++);
        late StarSphereAnswerResult r;
        unawaited(c.more('itx_L1').then((v) => r = v));
        async.flushMicrotasks();
        expect(r.status, StarSphereAnswerStatus.rateLimited);
        expect(r.retryAfter, const Duration(seconds: 7));
        expect(api.answers, hasLength(1));

        var e = c.interaction('itx_L1')!;
        expect(e.isRateLimited(), isTrue);
        expect(e.retryIn(), const Duration(seconds: 7));
        expect(e.canAnswer(InteractionAction.more), isFalse);
        expect(e.canAnswer(InteractionAction.invoke), isFalse);
        // Only reads are held: a choice or a form is not.
        expect(e.canAnswer(InteractionAction.select), isTrue);
        expect(
          c.interaction('itx_F1')!.canAnswer(InteractionAction.submit),
          isTrue,
        );
        expect(c.rateLimitedUntil, isNotNull);

        // A tap during the hold sends nothing.
        late StarSphereAnswerResult again;
        unawaited(
          c
              .invoke('itx_L1', itemId: 'p1', actionId: 'details')
              .then((v) => again = v),
        );
        async.flushMicrotasks();
        expect(again.status, StarSphereAnswerStatus.rateLimited);
        expect(again.retryAfter, const Duration(seconds: 7));
        expect(api.answers, hasLength(1));

        async.elapse(const Duration(seconds: 6));
        expect(
          c.interaction('itx_L1')!.canAnswer(InteractionAction.more),
          isFalse,
        );
        notified = 0;
        async.elapse(const Duration(seconds: 1));
        e = c.interaction('itx_L1')!;
        expect(notified, greaterThan(0), reason: 'the UI rebuilds once');
        expect(e.isRateLimited(), isFalse);
        expect(e.retryAt, isNull);
        expect(e.canAnswer(InteractionAction.more), isTrue);
        expect(c.rateLimitedUntil, isNull);

        // Enabled, not resent: only a new tap sends.
        async.elapse(const Duration(minutes: 5));
        expect(api.answers, hasLength(1));
        echo();
        unawaited(c.more('itx_L1'));
        async.flushMicrotasks();
        expect(api.answers, hasLength(2));
      });
    });

    test('429 holds the reads of the whole session, also a list that '
        'arrives during the hold', () {
      fakeAsync((async) {
        refuse(429, 'rate_limited', retryAfter: 10);
        unawaited(c.more('itx_L1'));
        async.flushMicrotasks();
        c.ingest(_presented('itx_D1', 'detail'));
        expect(
          c.interaction('itx_D1')!.canAnswer(InteractionAction.invoke),
          isFalse,
        );
        expect(
          c.interaction('itx_D1')!.canAnswer(InteractionAction.select),
          isTrue,
        );
        async.elapse(const Duration(seconds: 10));
        expect(
          c.interaction('itx_D1')!.canAnswer(InteractionAction.invoke),
          isTrue,
        );
      });
    });

    test('429 without retry_after_seconds: no hold', () async {
      refuse(429, 'rate_limited');
      final r = await c.more('itx_L1');
      expect(r.status, StarSphereAnswerStatus.rateLimited);
      expect(r.retryAfter, isNull);
      expect(
        c.interaction('itx_L1')!.canAnswer(InteractionAction.more),
        isTrue,
      );
      expect(api.answers, hasLength(1));
    });

    test('a timed-out invoke is pending and is not sent again', () async {
      api.views['itx_L1'] = _view('itx_L1', 'cards');
      api.onAnswer = (_, _) async =>
          throw const StarSphereInteractionException.timeout();
      final r = await c.invoke('itx_L1', itemId: 'p1', actionId: 'details');
      expect(r.status, StarSphereAnswerStatus.pending);
      expect(api.answers, hasLength(1));
      expect(c.interaction('itx_L1')!.busy, isNull);
    });
  });

  group('the busy control', () {
    setUp(() async {
      await attach();
      c.ingest(_presented('itx_L1', 'cards'));
    });

    test('names the tapped control until the response', () async {
      final response = Completer<InteractionView>();
      api.onAnswer = (_, _) => response.future;
      final f = c.invoke('itx_L1', itemId: 'p1', actionId: 'details');
      await null;
      var e = c.interaction('itx_L1')!;
      expect(
        e.busy,
        const StarSphereInteractionControl(
          InteractionAction.invoke,
          itemId: 'p1',
          actionId: 'details',
        ),
      );
      expect(
        e.isBusy(InteractionAction.invoke, itemId: 'p1', actionId: 'details'),
        isTrue,
      );
      expect(e.isBusy(InteractionAction.invoke, itemId: 'p2'), isFalse);
      expect(e.isBusy(InteractionAction.more), isFalse);
      // Nothing else of this interaction can be tapped meanwhile.
      expect(e.canAnswer(InteractionAction.more), isFalse);
      expect((await c.more('itx_L1')).status, StarSphereAnswerStatus.inFlight);
      expect(api.answers, hasLength(1));

      response.complete(_view('itx_L1', 'cards'));
      await f;
      e = c.interaction('itx_L1')!;
      expect(e.busy, isNull);
      expect(e.answering, isNull);
    });

    test('`more`: the next page arrives first and ends the spinner', () async {
      final response = Completer<InteractionView>();
      api.onAnswer = (_, _) => response.future;
      final f = c.more('itx_L1');
      await null;
      expect(c.interaction('itx_L1')!.isBusy(InteractionAction.more), isTrue);
      c
        ..ingest(_presented('itx_L2', 'cards'))
        ..ingest(
          _updated(
            'itx_L1',
            'superseded',
            reason: 'next_page',
            supersededBy: 'itx_L2',
          ),
        );
      expect(c.interaction('itx_L1')!.busy, isNull);
      expect(c.interaction('itx_L1')!.view.reason, 'next_page');
      response.complete(
        InteractionView.tryParse(
          _viewJson('itx_L1', 'cards', state: 'superseded', answerable: []),
        ),
      );
      await f;
      expect(state('itx_L1'), InteractionState.superseded);
      expect(state('itx_L2'), InteractionState.presented);
    });

    test('a redundant `presented` update changes nothing', () async {
      final response = Completer<InteractionView>();
      api.onAnswer = (_, _) => response.future;
      final f = c.invoke('itx_L1', itemId: 'p1', actionId: 'details');
      await null;
      final before = c.interaction('itx_L1')!;
      c.ingest(_updated('itx_L1', 'presented'));
      final after = c.interaction('itx_L1')!;
      expect(after.view.state, InteractionState.presented);
      expect(after.view.answerable, before.view.answerable);
      expect(after.view.document, same(before.view.document));
      expect(after.busy, before.busy);
      expect(after.answering, InteractionAction.invoke);
      expect(api.gets, isEmpty, reason: 'nothing to re-read');
      response.complete(_view('itx_L1', 'cards'));
      await f;
      // And again once idle.
      c.ingest(_updated('itx_L1', 'presented'));
      expect(
        c.interaction('itx_L1')!.canAnswer(InteractionAction.select),
        isTrue,
      );
    });
  });

  group('approval safety', () {
    test('submit / select / invoke / more never approve or arm a review', () {
      fakeAsync((async) {
        final api = _FakeApi();
        final c = StarSphereInteractionController(api: api);
        unawaited(c.attachSession(_sid, grantedTokens: _d9));
        async.flushMicrotasks();
        api.onAnswer = (id, a) async => c.interaction(id)!.view;
        c
          ..ingest(_presented('itx_P1', 'proposal'))
          ..ingest(_presented('itx_L1', 'cards'))
          ..ingest(_presented('itx_D1', 'detail'))
          ..ingest(_presented('itx_F1', 'form'));
        final armedAt = c.interaction('itx_P1')!.confirmArmedAt;
        expect(c.interaction('itx_P1')!.isArming(), isTrue);

        unawaited(c.selectMany('itx_L1', itemIds: ['p1'], actionId: 'pick'));
        unawaited(c.selectAction('itx_D1', actionId: 'choose'));
        unawaited(c.submitForm('itx_F1', {'quantity': 3}));
        async.flushMicrotasks();
        unawaited(c.invoke('itx_D1', actionId: 'reviews'));
        unawaited(c.more('itx_L1'));
        async.flushMicrotasks();

        expect(api.answers.map((a) => a.id), isNot(contains('itx_P1')));
        expect(
          api.answers.map((a) => a.body['action']),
          everyElement(isIn(['select', 'submit', 'invoke', 'more'])),
        );
        final p = c.interaction('itx_P1')!;
        expect(p.view.state, InteractionState.presented);
        expect(p.answering, isNull);
        expect(p.confirmArmedAt, armedAt, reason: 'the hold is untouched');
        expect(p.isArming(), isTrue);
        expect(p.canAnswer(InteractionAction.approve), isFalse);

        // Still held: an approve now is refused locally.
        late StarSphereAnswerResult early;
        unawaited(c.approve('itx_P1').then((v) => early = v));
        async.flushMicrotasks();
        expect(early.status, StarSphereAnswerStatus.notAllowed);
        expect(
          api.answers.map((a) => a.body['action']),
          isNot(contains('approve')),
        );

        // After the hold only the user's own tap approves, with the exact
        // revision and payload_version.
        async.elapse(const Duration(seconds: 2));
        unawaited(c.approve('itx_P1'));
        async.flushMicrotasks();
        expect(api.answers.last.body, {
          'action': 'approve',
          'revision': 1,
          'payload_version': 'q1',
        });
        c.dispose();
      });
    });

    test('the new actions are never sent to a review, whatever its '
        'answerable says', () async {
      await attach();
      c.ingest(
        _presented(
          'itx_P1',
          'proposal',
          answerable: [
            'approve',
            'reject',
            'submit',
            'select',
            'invoke',
            'more',
          ],
        ),
      );
      expect((await c.submitForm('itx_P1', const {})).code, 'not_answerable');
      expect(
        (await c.selectAction('itx_P1', actionId: 'choose')).code,
        'not_answerable',
      );
      expect(
        (await c.selectMany('itx_P1', itemIds: ['p1'], actionId: 'pick')).code,
        'not_answerable',
      );
      expect(
        (await c.invoke('itx_P1', actionId: 'reviews')).code,
        'not_answerable',
      );
      expect((await c.more('itx_P1')).code, 'not_answerable');
      expect(api.answers, isEmpty);
      expect(state('itx_P1'), InteractionState.presented);
    });

    test('a review still needs its payload_version; a form does not', () async {
      await attach();
      echo();
      final noVersion = _viewJson('itx_P1', 'proposal')
        ..['payload_version'] = null;
      c
        ..ingest(_event('interaction_presented', noVersion))
        ..ingest(_presented('itx_F1', 'form'));
      expect((await c.approve('itx_P1')).code, 'no_payload_version');
      expect((await c.cancel('itx_F1')).ok, isTrue);
      expect(api.answers.single.body, {'action': 'cancel', 'revision': 1});
    });
  });

  group('who closes whom (contract §15.3)', () {
    const all = {
      'itx_P0': 'proposal',
      'itx_L0': 'cards',
      'itx_D0': 'detail',
      'itx_F0': 'form',
      'itx_R0': 'receipt',
    };

    /// Presents one of each kind, then [kind] as `itx_NEW`. Returns the ids
    /// that are still open before any platform update.
    Future<void> present(String kind) async {
      await attach();
      for (final MapEntry(:key, :value) in all.entries) {
        c.ingest(_presented(key, value));
      }
      c.ingest(_presented('itx_NEW', kind));
      // Nothing is closed locally because something arrived.
      for (final id in all.keys) {
        expect(state(id), InteractionState.presented, reason: '$kind/$id');
        expect(
          c.interaction(id)!.view.answerable,
          _defaults[all[id]]!.$2.map(InteractionAction.fromWire).toSet(),
          reason: '$kind/$id',
        );
      }
    }

    /// The platform's `superseded` updates for [closed].
    void supersede(Map<String, String> closed) {
      for (final MapEntry(:key, :value) in closed.entries) {
        c.ingest(
          _updated(key, 'superseded', reason: value, supersededBy: 'itx_NEW'),
        );
      }
    }

    void expectClosed(Map<String, String> closed) {
      for (final id in all.keys) {
        final v = c.interaction(id)!.view;
        if (closed.containsKey(id)) {
          expect(v.state, InteractionState.superseded, reason: id);
          expect(v.reason, closed[id], reason: id);
          expect(v.supersededBy, 'itx_NEW', reason: id);
          expect(v.answerable, isEmpty, reason: id);
          for (final a in InteractionAction.values) {
            expect(c.interaction(id)!.canAnswer(a), isFalse, reason: id);
          }
        } else {
          expect(v.state, InteractionState.presented, reason: id);
        }
        // Closed or not, it stays in the conversation (a review replaced
        // by a newer review is left out, as before Draft 9).
        if (!(all[id] == 'proposal' && closed.containsKey(id))) {
          expect(c.interactions.map((e) => e.id), contains(id));
        }
      }
    }

    test('a review closes reviews, lists, forms and details; never '
        'receipts', () async {
      await present('proposal');
      const closed = {
        'itx_P0': 'new_proposal',
        'itx_L0': 'new_proposal',
        'itx_F0': 'new_proposal',
        'itx_D0': 'new_proposal',
      };
      supersede(closed);
      expectClosed(closed);
      expect(state('itx_R0'), InteractionState.presented);
    });

    test('a list closes older lists and details; never reviews, forms, '
        'receipts', () async {
      await present('cards');
      const closed = {'itx_L0': 'new_cards', 'itx_D0': 'new_cards'};
      supersede(closed);
      expectClosed(closed);
      expect(
        c.interaction('itx_P0')!.canAnswer(InteractionAction.approve),
        isTrue,
      );
      expect(
        c.interaction('itx_F0')!.canAnswer(InteractionAction.submit),
        isTrue,
      );
    });

    test('the next page closes its list with next_page', () async {
      await present('cards');
      supersede(const {'itx_L0': 'next_page'});
      expectClosed(const {'itx_L0': 'next_page'});
    });

    test('a detail closes older details; never the list it came from, '
        'reviews, forms, receipts', () async {
      await present('detail');
      const closed = {'itx_D0': 'new_detail'};
      supersede(closed);
      expectClosed(closed);
      final list = c.interaction('itx_L0')!;
      expect(list.view.state, InteractionState.presented);
      expect(list.canAnswer(InteractionAction.select), isTrue);
      expect(list.canAnswer(InteractionAction.more), isTrue);
    });

    test('a form closes forms, lists and details; never reviews, '
        'receipts', () async {
      await present('form');
      const closed = {
        'itx_F0': 'new_form',
        'itx_L0': 'new_form',
        'itx_D0': 'new_form',
      };
      supersede(closed);
      expectClosed(closed);
      expect(
        c.interaction('itx_P0')!.canAnswer(InteractionAction.approve),
        isTrue,
      );
    });

    test('a receipt closes nothing', () async {
      await present('receipt');
      expectClosed(const {});
      for (final id in ['itx_P0', 'itx_L0', 'itx_D0', 'itx_F0']) {
        expect(c.interaction(id)!.view.answerable, isNotEmpty);
      }
    });

    test('`supersedes` on anything but a review hides nothing', () async {
      await attach();
      c
        ..ingest(_presented('itx_P0', 'proposal'))
        ..ingest(_presented('itx_R1', 'receipt', supersedes: 'itx_P0'))
        ..ingest(_presented('itx_L1', 'cards', supersedes: 'itx_P0'));
      expect(c.interactions.map((e) => e.id), ['itx_P0', 'itx_R1', 'itx_L1']);
      expect(state('itx_P0'), InteractionState.presented);
      expect(
        c.interaction('itx_P0')!.canAnswer(InteractionAction.approve),
        isTrue,
      );
    });

    test('an unknown reason is kept as sent', () async {
      await attach();
      c
        ..ingest(_presented('itx_D0', 'detail'))
        ..ingest(_updated('itx_D0', 'superseded', reason: 'reason_from_2031'));
      expect(c.interaction('itx_D0')!.view.reason, 'reason_from_2031');
      expect(state('itx_D0'), InteractionState.superseded);
    });
  });

  group('detail over the list (active surface)', () {
    late StarSphereActiveInteractionController active;

    setUp(() async {
      await attach();
      echo();
      active = StarSphereActiveInteractionController(
        c,
        selectHold: Duration.zero,
      );
    });

    tearDown(() => active.dispose());

    test('the list stays under the detail; closing returns to it', () {
      c.ingest(_presented('itx_L1', 'cards'));
      expect(active.activeId, 'itx_L1');
      expect(active.beneathId, isNull);

      c.ingest(_presented('itx_D1', 'detail'));
      expect(active.activeId, 'itx_D1');
      expect(active.beneathId, 'itx_L1');
      expect(active.beneath!.canAnswer(InteractionAction.select), isTrue);
      expect(active.isOpen('itx_L1'), isTrue);

      expect(active.closeDetail(), isTrue);
      expect(active.activeId, 'itx_L1');
      expect(active.beneathId, isNull);
      // Client-only: nothing was sent, the detail is still open.
      expect(api.answers, isEmpty);
      expect(state('itx_D1'), InteractionState.presented);
      expect(active.isOpen('itx_D1'), isTrue);
      expect(active.closeDetail(), isFalse, reason: 'the list is no detail');

      // Its chip opens it again, over the list.
      expect(active.open('itx_D1'), isTrue);
      expect(active.activeId, 'itx_D1');
      expect(active.beneathId, 'itx_L1');
    });

    test('a newer detail replaces the older one over the same list', () {
      c
        ..ingest(_presented('itx_L1', 'cards'))
        ..ingest(_presented('itx_D1', 'detail'))
        ..ingest(_presented('itx_D2', 'detail'))
        ..ingest(
          _updated(
            'itx_D1',
            'superseded',
            reason: 'new_detail',
            supersededBy: 'itx_D2',
          ),
        );
      expect(active.activeId, 'itx_D2');
      expect(active.beneathId, 'itx_L1');
      active.closeDetail();
      expect(active.activeId, 'itx_L1');
    });

    test('the platform closing the detail returns to the list by itself', () {
      c
        ..ingest(_presented('itx_L1', 'cards'))
        ..ingest(_presented('itx_D1', 'detail'))
        ..ingest(_updated('itx_D1', 'expired', reason: 'expired'));
      expect(active.activeId, 'itx_L1');
    });

    test('the list closed under the detail: closing it hides the surface', () {
      c
        ..ingest(_presented('itx_L1', 'cards'))
        ..ingest(_presented('itx_D1', 'detail'))
        ..ingest(_updated('itx_L1', 'expired', reason: 'expired'));
      expect(active.activeId, 'itx_D1');
      expect(active.beneathId, isNull);
      active.closeDetail();
      expect(active.activeId, isNull);
    });

    test('a review wins; when it ends the detail and its list are back', () {
      c
        ..ingest(_presented('itx_L1', 'cards'))
        ..ingest(_presented('itx_D1', 'detail'))
        ..ingest(_presented('itx_P1', 'proposal'));
      // (The platform would also close the list and the detail; even if
      // it did not, the review is what the user must answer.)
      expect(active.activeId, 'itx_P1');
      expect(active.beneathId, isNull);
      c.ingest(_updated('itx_P1', 'rejected', reason: 'user_rejected'));
      expect(active.activeId, 'itx_D1');
      expect(active.beneathId, 'itx_L1');
    });

    test('a form takes the surface; a receipt never does', () async {
      c.ingest(_presented('itx_R1', 'receipt'));
      expect(active.activeId, isNull);
      expect(active.isOpen('itx_R1'), isFalse);
      expect(active.open('itx_R1'), isFalse);
      c.ingest(_presented('itx_F1', 'form'));
      expect(active.activeId, 'itx_F1');
      c.ingest(
        _updated(
          'itx_F1',
          'presented',
          outcome: {
            'submitted': {
              'values': {'quantity': 3},
              'at': '2026-12-01T10:00:00Z',
            },
          },
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(active.activeId, isNull, reason: 'a submitted form is done');
      expect(c.interaction('itx_F1')!.view.outcome!.submitted, isNotNull);
    });

    test('a chosen detail leaves the surface; the list is back', () async {
      c
        ..ingest(_presented('itx_L1', 'cards'))
        ..ingest(_presented('itx_D1', 'detail'));
      api.onAnswer = (id, a) async => InteractionView.tryParse(
        _viewJson(
          id,
          'detail',
          answerable: [],
          outcome: {
            'selected': {'action_id': 'choose', 'at': 't'},
          },
        ),
      )!;
      final r = await c.selectAction('itx_D1', actionId: 'choose');
      expect(r.ok, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(c.interaction('itx_D1')!.view.outcome!.selected!.itemIds, isEmpty);
      expect(active.activeId, 'itx_L1');
    });
  });

  group('receipts are history', () {
    setUp(() => attach());

    test('never answerable, whatever the view says', () async {
      c.ingest(
        _presented(
          'itx_R1',
          'receipt',
          answerable: ['select', 'cancel', 'approve', 'submit', 'more'],
        ),
      );
      final e = c.interaction('itx_R1')!;
      for (final a in InteractionAction.values) {
        expect(e.canAnswer(a), isFalse, reason: a.name);
        expect((await c.answer('itx_R1', a, actionId: 'invoice')).ok, isFalse);
      }
      expect(api.answers, isEmpty);
      expect(e.view.receipt!.actions.single.url, startsWith('https://'));
    });

    test('whatever state a receipt carries (the contract names none), it '
        'is kept, survives the session end and is stored unchanged', () async {
      final store = InMemoryInteractionSnapshotStore();
      c
        ..snapshots = store
        ..conversation = () => 'conv_r';
      for (final (id, s) in [
        ('itx_R1', 'succeeded'),
        ('itx_R2', 'state_from_2031'),
        ('itx_R3', 'pending'),
      ]) {
        c.ingest(
          _event('interaction_presented', _viewJson(id, 'receipt', state: s)),
        );
      }
      expect(c.interactions.map((e) => e.id), ['itx_R1', 'itx_R2', 'itx_R3']);
      c.ingest(_event('session_ended', {'reason': 'ended'}));
      expect(state('itx_R1'), InteractionState.succeeded);
      expect(state('itx_R2'), InteractionState.unknown);
      expect(state('itx_R3'), InteractionState.pending);
      for (final e in c.interactions) {
        expect(e.closedLocally, isFalse, reason: e.id);
        expect(e.view.receipt, isNotNull, reason: e.id);
        expect(e.canAnswer(InteractionAction.select), isFalse, reason: e.id);
      }
      await Future<void>.delayed(Duration.zero);
      final c2 = StarSphereInteractionController(api: _FakeApi())
        ..snapshots = store
        ..conversation = () => 'conv_r';
      addTearDown(c2.dispose);
      await c2.attachSession('ses_2', grantedTokens: _d9);
      expect(c2.interaction('itx_R1')!.view.state, InteractionState.succeeded);
      expect(c2.interaction('itx_R3')!.view.state, InteractionState.pending);
      for (final id in ['itx_R1', 'itx_R2', 'itx_R3']) {
        final e = c2.interaction(id)!;
        expect(e.view.receipt!.reference, isNotNull, reason: id);
        expect(e.view.reason, isNull, reason: id);
        expect(e.closedLocally, isFalse, reason: id);
      }
    });

    test('never superseded, cancelled or expired by an update', () {
      c.ingest(_presented('itx_R1', 'receipt'));
      for (final s in ['superseded', 'cancelled', 'expired']) {
        c.ingest(_updated('itx_R1', s, reason: 'new_proposal'));
        expect(state('itx_R1'), InteractionState.presented, reason: s);
        expect(c.interaction('itx_R1')!.view.reason, isNull, reason: s);
      }
      expect(c.interactions.single.id, 'itx_R1');
    });

    test('a form the user already sent is not relabelled cancelled when '
        'its session ends (seen on the Nubia: «cancelled» over «sent»)', () {
      c
        ..ingest(_presented('itx_F2', 'form'))
        ..ingest(
          _updated(
            'itx_F2',
            'presented',
            outcome: {
              'submitted': {
                'values': {'range': ''},
                'at': '2026-12-20T00:17:36Z',
              },
            },
          ),
        )
        ..ingest(_event('session_ended', {'reason': 'ended'}));
      final f = c.interaction('itx_F2')!;
      expect(f.view.state, isNot(InteractionState.cancelled));
      expect(f.view.reason, isNot('session_ended'));
      expect(f.view.outcome?.submitted, isNotNull);
    });

    test('not ended by session_ended, by the host ending the session, or '
        'by a new session', () async {
      c
        ..ingest(_presented('itx_R1', 'receipt'))
        ..ingest(_presented('itx_L1', 'cards'))
        ..ingest(_presented('itx_D1', 'detail'))
        ..ingest(_presented('itx_F1', 'form'))
        ..ingest(_event('session_ended', {'reason': 'ended'}));
      for (final id in ['itx_L1', 'itx_D1', 'itx_F1']) {
        expect(state(id), InteractionState.cancelled, reason: id);
        expect(c.interaction(id)!.view.reason, 'session_ended');
        expect(c.interaction(id)!.closedLocally, isTrue);
      }
      var r = c.interaction('itx_R1')!;
      expect(r.view.state, InteractionState.presented);
      expect(r.closedLocally, isFalse);
      expect(r.view.reason, isNull);

      c.sessionEnded();
      await c.attachSession('ses_2', grantedTokens: _d9);
      r = c.interaction('itx_R1')!;
      expect(r.view.state, InteractionState.presented);
      expect(r.closedLocally, isFalse);
      expect(c.interactions.map((e) => e.id), contains('itx_R1'));
    });

    test('a reconnect does not ask for it and does not drop it', () async {
      c
        ..ingest(_presented('itx_R1', 'receipt'))
        ..ingest(_presented('itx_L1', 'cards'));
      api.open = [_view('itx_L1', 'cards')];
      final opens = api.openCalls;
      await c.setOnline(false);
      await c.setOnline(true);
      expect(api.openCalls, opens + 1);
      // Not in `?open=true`, and never read one by one (a 404 would drop
      // it).
      expect(api.gets, isEmpty);
      expect(state('itx_R1'), InteractionState.presented);
      expect(c.interactions.map((e) => e.id), ['itx_R1', 'itx_L1']);
    });

    test('only receipts on screen: a reconnect reads nothing', () async {
      c.ingest(_presented('itx_R1', 'receipt'));
      final opens = api.openCalls;
      await c.setOnline(false);
      await c.setOnline(true);
      expect(api.openCalls, opens);
      expect(c.answersAvailable, isTrue);
    });

    test(
      'a restore without it keeps it, without a "restored" notice',
      () async {
        c.ingest(_presented('itx_R1', 'receipt'));
        api.open = [_view('itx_L1', 'cards')];
        await c.restore(knownBefore: const {});
        expect(c.interaction('itx_R1')!.restored, isFalse);
        expect(c.interaction('itx_L1')!.restored, isTrue);
        expect(state('itx_R1'), InteractionState.presented);
      },
    );
  });

  group('snapshots: what survives a restart', () {
    test(
      'a receipt comes back as it was; an open list comes back ended',
      () async {
        final store = InMemoryInteractionSnapshotStore();
        c
          ..snapshots = store
          ..conversation = () => 'conv_1';
        await attach();
        c
          ..ingest(_presented('itx_R1', 'receipt'))
          ..ingest(_presented('itx_L1', 'cards'))
          ..ingest(_presented('itx_F1', 'form'))
          ..ingest(
            _updated(
              'itx_F1',
              'presented',
              outcome: {
                'submitted': {
                  'values': {'quantity': 3},
                  'at': '2026-12-01T10:00:00Z',
                },
              },
            ),
          );
        await Future<void>.delayed(Duration.zero);

        final saved = await store.load('conv_1');
        expect(saved.map((s) => s.interactionId), [
          'itx_R1',
          'itx_L1',
          'itx_F1',
        ]);
        final json = saved.first.toJson();
        expect(json['kind'], 'receipt');
        expect(json.containsKey('answerable'), isFalse);
        expect(json.containsKey('invoked'), isFalse);

        // The app restarts: a new controller, a new session.
        final api2 = _FakeApi();
        final c2 = StarSphereInteractionController(api: api2)
          ..snapshots = store
          ..conversation = () => 'conv_1';
        addTearDown(c2.dispose);
        await c2.attachSession('ses_2', grantedTokens: _d9);

        final r = c2.interaction('itx_R1')!;
        expect(r.stored, isTrue);
        expect(r.view.kind, InteractionKind.receipt);
        expect(r.view.state, InteractionState.presented);
        expect(r.view.reason, isNull);
        expect(r.closedLocally, isFalse);
        final doc = r.view.receipt!;
        expect(doc.status!.code, 'confirmed');
        expect(doc.reference!.value.pick('en'), 'ORD-42');
        expect(doc.facts.first.typed, isA<InteractionTypedDate>());
        expect(doc.lines.single.amount!.amount, '8.00');
        expect(doc.actions.single.url, startsWith('https://'));
        expect(r.canAnswer(InteractionAction.select), isFalse);

        final l = c2.interaction('itx_L1')!;
        expect(l.view.state, InteractionState.cancelled);
        expect(l.view.reason, 'session_ended');
        expect(l.closedLocally, isTrue);
        expect(l.view.cards!.isMultiSelect, isTrue);

        final f = c2.interaction('itx_F1')!;
        expect(f.view.kind, InteractionKind.form);
        expect(f.view.outcome!.submitted!.values, {'quantity': 3});
        expect(f.canAnswer(InteractionAction.submit), isFalse);

        // A stored snapshot is never answered.
        expect((await c2.more('itx_L1')).ok, isFalse);
        expect(api2.answers, isEmpty);
      },
    );

    test('the file store round-trips a receipt and a detail', () async {
      final dir = await Directory.systemTemp.createTemp('d9_snap');
      addTearDown(() => dir.delete(recursive: true));
      JsonFileInteractionSnapshotStore open() =>
          JsonFileInteractionSnapshotStore.forAccount(
            dir,
            applicationId: 'app',
            accountKey: 'acct',
          );
      await open().save('conv_1', [
        InteractionSnapshot(
          view: _view('itx_R1', 'receipt'),
          seenAt: DateTime.utc(2026, 12),
        ),
        InteractionSnapshot(
          view: _view('itx_D1', 'detail'),
          seenAt: DateTime.utc(2026, 12, 2),
        ),
      ]);
      final back = await open().load('conv_1');
      expect(back.map((s) => s.view.kind), [
        InteractionKind.receipt,
        InteractionKind.detail,
      ]);
      expect(back.first.view.receipt!.totals.single.emphasis, isTrue);
      expect(back.last.view.detail!.sections, hasLength(2));
      expect(back.last.view.answerable, isEmpty);
    });
  });

  group('expiry', () {
    setUp(() => attach());

    test('`interaction_updated expired`: kept for the UI, no controls', () {
      c
        ..ingest(_presented('itx_L1', 'cards'))
        ..ingest(_presented('itx_D1', 'detail'))
        ..ingest(_presented('itx_F1', 'form'));
      for (final id in ['itx_L1', 'itx_D1', 'itx_F1']) {
        c.ingest(_updated(id, 'expired', reason: 'expired'));
        final e = c.interaction(id)!;
        expect(e.view.state, InteractionState.expired);
        expect(e.view.reason, 'expired');
        expect(e.view.document, isNotNull, reason: 'still drawn, greyed');
        for (final a in InteractionAction.values) {
          expect(e.canAnswer(a), isFalse, reason: '$id/${a.name}');
        }
      }
      expect(c.interactions, hasLength(3));
    });

    test('expires_at is available and disables the controls on the '
        'device clock', () {
      fakeAsync((async) {
        final api = _FakeApi();
        final c = StarSphereInteractionController(api: api);
        unawaited(c.attachSession(_sid, grantedTokens: _d9));
        async.flushMicrotasks();
        _occurred = DateTime.now().toUtc();
        final at = _occurred.add(const Duration(minutes: 5));
        final doc = _multi()..['expires_at'] = at.toIso8601String();
        c
          // The view's own expires_at …
          ..ingest(
            _presented('itx_D1', 'detail', expiresAt: at.toIso8601String()),
          )
          // … or only the document's.
          ..ingest(_presented('itx_L1', 'cards', document: doc));
        var notified = 0;
        c.addListener(() => notified++);
        for (final id in ['itx_D1', 'itx_L1']) {
          final e = c.interaction(id)!;
          expect(e.localExpiresAt, isNotNull, reason: id);
          expect(e.remaining(), const Duration(minutes: 5), reason: id);
          expect(e.canAnswer(InteractionAction.select), isTrue, reason: id);
        }
        expect(c.interaction('itx_L1')!.view.cards!.expiresAt, at);
        async.elapse(const Duration(minutes: 5));
        expect(notified, greaterThan(0));
        for (final id in ['itx_D1', 'itx_L1']) {
          final e = c.interaction(id)!;
          expect(e.isExpired(), isTrue, reason: id);
          expect(e.canAnswer(InteractionAction.select), isFalse, reason: id);
          expect(e.canAnswer(InteractionAction.invoke), isFalse, reason: id);
        }
        late StarSphereAnswerResult r;
        unawaited(c.more('itx_L1').then((v) => r = v));
        async.flushMicrotasks();
        expect(r.code, 'expired');
        expect(api.answers, isEmpty);
        c.dispose();
        _occurred = DateTime.utc(2026, 11, 28, 10);
      });
    });
  });

  group('voice: display only', () {
    test('lists, details and forms of a call are shown and cannot be '
        'answered', () async {
      final transport = _Transport();
      final call = StarSphereCallInteractions(
        transport: transport,
        controller: StarSphereInteractionController(api: api, fromCall: true),
      );
      addTearDown(call.dispose);
      await call.begin('ses_tools', _d9);
      final cc = call.controller;
      for (final (id, kind) in [
        ('itx_L1', 'cards'),
        ('itx_D1', 'detail'),
        ('itx_F1', 'form'),
        ('itx_R1', 'receipt'),
      ]) {
        transport.streams.last.add(
          _presented(id, kind, answerable: const [], sessionId: 'ses_tools'),
        );
      }
      await Future<void>.delayed(Duration.zero);
      expect(cc.interactions.map((e) => e.id), [
        'itx_L1',
        'itx_D1',
        'itx_F1',
        'itx_R1',
      ]);
      // The documents are there to draw …
      expect(cc.interaction('itx_L1')!.view.cards!.items, hasLength(2));
      expect(cc.interaction('itx_D1')!.view.detail, isNotNull);
      expect(cc.interaction('itx_F1')!.view.form!.fields, isNotEmpty);
      expect(cc.interaction('itx_R1')!.view.receipt, isNotNull);
      expect(cc.interaction('itx_D1')!.fromCall, isTrue);
      // … and the newest is on the call's surface, over the list.
      expect(call.active.activeId, 'itx_F1');
      // … but nothing can be sent.
      for (final e in cc.interactions) {
        for (final a in InteractionAction.values) {
          expect(e.canAnswer(a), isFalse, reason: '${e.id}/${a.name}');
        }
      }
      final results = [
        await cc.select('itx_L1', itemId: 'p1', actionId: 'pick'),
        await cc.selectMany('itx_L1', itemIds: ['p1'], actionId: 'pick'),
        await cc.invoke('itx_L1', itemId: 'p1', actionId: 'details'),
        await cc.more('itx_L1'),
        await cc.selectAction('itx_D1', actionId: 'choose'),
        await cc.invoke('itx_D1', actionId: 'reviews'),
        await cc.submitForm('itx_F1', {'quantity': 3}),
        await cc.cancel('itx_F1'),
      ];
      expect(
        results.map((r) => r.status),
        everyElement(StarSphereAnswerStatus.notAllowed),
      );
      expect(api.answers, isEmpty);
    });
  });

  group('the widgets with Draft 9 documents present', () {
    testWidgets('nothing throws; the new kinds are drawn', (tester) async {
      // Its own controller, disposed inside the test (expiry timers).
      final c = StarSphereInteractionController(
        api: api,
        presentArmingDelay: Duration.zero,
      );
      await c.attachSession(_sid, grantedTokens: _d9);
      c
        ..ingest(_presented('itx_L1', 'cards'))
        ..ingest(_presented('itx_D1', 'detail'))
        ..ingest(_presented('itx_F1', 'form'))
        ..ingest(_presented('itx_R1', 'receipt'));
      final active = StarSphereActiveInteractionController(c);
      await tester.pumpWidget(
        MaterialApp(
          supportedLocales: NexaLocale.supported,
          localizationsDelegates: NexaLocale.delegates,
          home: Scaffold(
            body: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    child: StarSphereInteractionList(controller: c),
                  ),
                ),
                StarSphereInteractionSurface(
                  active: active,
                  availableHeight: 400,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('ix_detail')), findsWidgets);
      expect(find.byKey(const Key('ix_form')), findsWidgets);
      expect(find.byKey(const Key('ix_receipt')), findsOneWidget);
      active.closeDetail();
      c.ingest(_updated('itx_F1', 'expired', reason: 'expired'));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      // Let image and motion timers finish.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
      active.dispose();
      c.dispose();
    });
  });
}
