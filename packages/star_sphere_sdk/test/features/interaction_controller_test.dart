import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

const _sid = 'ses_1';
const _granted = {
  'textChat',
  'toolCalling',
  'interactions',
  'interactions.proposal/1',
  'interactions.form/1',
  'interactions.cards/1',
};

final Map<String, Object?> _form = {
  'schema': 'interaction/v1',
  'kind': 'form',
  'fields': [
    {
      'id': 'quantity',
      'type': 'quantity',
      'label': {'en': 'Quantity'},
      'min': 1,
      'max': 10,
      'required': true,
    },
  ],
};

Map<String, Object?> _proposalDoc({bool form = true}) => {
  'schema': 'interaction/v1',
  'kind': 'proposal',
  'title': {'en': 'Order', 'ar': 'طلب'},
  'summary': {'en': 'Order 2 items for 25,000 IQD.'},
  'risk': 'normal',
  'totals': [
    {
      'label': {'en': 'Total'},
      'amount': {'amount': '25000', 'currency': 'IQD'},
      'emphasis': true,
    },
  ],
  'form': ?(form ? _form : null),
};

Map<String, Object?> _cardsDoc() => {
  'schema': 'interaction/v1',
  'kind': 'cards',
  'layout': 'list',
  'items': [
    {
      'id': 'p1',
      'title': {'en': 'Item A'},
      'actions': [
        {
          'id': 'choose',
          'label': {'en': 'Choose'},
          'kind': 'select',
        },
      ],
    },
  ],
};

Map<String, Object?> _viewJson(
  String id, {
  int revision = 1,
  String state = 'presented',
  String kind = 'proposal',
  String? payloadVersion = 'q1',
  String? supersedes,
  String? supersededBy,
  String? expiresAt,
  List<String>? answerable,
  Map<String, Object?>? document,
  Map<String, Object?>? outcome,
}) => {
  'interaction_id': id,
  'tool_call_id': 'tc_1',
  'revision': revision,
  'kind': kind,
  'state': state,
  'expires_at': expiresAt,
  'supersedes': supersedes,
  'superseded_by': supersededBy,
  'requires_tap': false,
  'payload_version': payloadVersion,
  'answerable':
      answerable ??
      (kind == 'cards'
          ? ['select']
          : state == 'presented'
          ? ['approve', 'reject', 'edit', 'cancel']
          : <String>[]),
  'document': document ?? (kind == 'cards' ? _cardsDoc() : _proposalDoc()),
  'outcome': outcome,
  'confirmation': {'ui': true, 'voice': false},
};

InteractionView _view(
  String id, {
  int revision = 1,
  String state = 'presented',
  String? payloadVersion = 'q1',
  String? supersedes,
  String? supersededBy,
  String kind = 'proposal',
  Map<String, Object?>? outcome,
  String? expiresAt,
}) => InteractionView.tryParse(
  _viewJson(
    id,
    revision: revision,
    state: state,
    payloadVersion: payloadVersion,
    supersedes: supersedes,
    supersededBy: supersededBy,
    kind: kind,
    outcome: outcome,
    expiresAt: expiresAt,
  ),
)!;

int _seq = 0;
DateTime _occurred = DateTime.utc(2026, 11, 28, 10);

ConversationEvent _event(
  String type,
  Map<String, Object?> fields, {
  int? sequence,
  DateTime? occurredAt,
  String sessionId = _sid,
}) => ConversationEvent.tryParse({
  'type': type,
  'event_id': 'evt_${++_seq}',
  'session_id': sessionId,
  'sequence': sequence ?? _seq,
  'occurred_at': (occurredAt ?? _occurred).toIso8601String(),
  ...fields,
})!;

ConversationEvent _presented(
  String id, {
  int? sequence,
  DateTime? occurredAt,
  String kind = 'proposal',
  String? supersedes,
  int revision = 1,
  String payloadVersion = 'q1',
  String? expiresAt,
}) => _event(
  'interaction_presented',
  _viewJson(
    id,
    kind: kind,
    supersedes: supersedes,
    revision: revision,
    payloadVersion: kind == 'cards' ? null : payloadVersion,
    expiresAt: expiresAt,
  ),
  sequence: sequence,
  occurredAt: occurredAt,
);

ConversationEvent _updated(
  String id,
  String state, {
  int? sequence,
  String? reason,
  String? supersededBy,
  Map<String, Object?>? outcome,
}) => _event('interaction_updated', {
  'interaction_id': id,
  'tool_call_id': 'tc_1',
  'revision': 1,
  'state': state,
  'reason': reason,
  'superseded_by': supersededBy,
  'outcome': outcome,
}, sequence: sequence);

typedef _Answer = ({String sessionId, String id, Map<String, Object?> body});

final class _FakeApi implements StarSphereInteractionApi {
  final List<_Answer> answers = [];
  final List<String> gets = [];
  int openCalls = 0;
  List<InteractionView> open = const [];
  final Map<String, InteractionView> views = {};
  Future<InteractionView> Function(String id, InteractionAnswer a)? onAnswer;
  Object? openError;

  @override
  Future<List<InteractionView>> openInteractions(String sessionId) async {
    openCalls++;
    final e = openError;
    if (e != null) throw e;
    return open;
  }

  @override
  Future<InteractionView> interaction(
    String sessionId,
    String interactionId,
  ) async {
    gets.add(interactionId);
    final v = views[interactionId];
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
    answers.add((
      sessionId: sessionId,
      id: interactionId,
      body: answer.toJson(),
    ));
    return onAnswer!(interactionId, answer);
  }
}

void main() {
  late _FakeApi api;
  late StarSphereInteractionController c;
  late MemoryNexaDiagnostics diagnostics;

  setUp(() {
    _seq = 0;
    api = _FakeApi();
    diagnostics = MemoryNexaDiagnostics();
    // The present hold has its own test; the others answer at once.
    c = StarSphereInteractionController(
      api: api,
      diagnostics: diagnostics,
      presentArmingDelay: Duration.zero,
    );
  });

  tearDown(() => c.dispose());

  Future<void> attach({Set<String> granted = _granted}) =>
      c.attachSession(_sid, grantedTokens: granted);

  group('capability', () {
    test(
      'not granted: no restore, events not rendered, answers refused',
      () async {
        await attach(granted: const {'textChat', 'toolCalling'});
        expect(c.enabled, isFalse);
        expect(api.openCalls, 0);
        c.ingest(_presented('itx_A0000001'));
        expect(c.interactions, isEmpty);
        final r = await c.approve('itx_A0000001');
        expect(r.status, StarSphereAnswerStatus.notFound);
        expect(api.answers, isEmpty);
      },
    );

    test('403 capability_not_granted switches to the fallback', () async {
      await attach();
      c.ingest(_presented('itx_A0000001'));
      api.onAnswer = (_, _) => Future.error(
        const StarSphereInteractionException(
          code: 'capability_not_granted',
          status: 403,
        ),
      );
      final r = await c.approve('itx_A0000001');
      expect(r.status, StarSphereAnswerStatus.capabilityNotGranted);
      expect(c.capabilityFallback, isTrue);
      expect(c.enabled, isFalse);
      c.ingest(_presented('itx_B0000001'));
      expect(c.interaction('itx_B0000001'), isNull);
    });
  });

  group('arming', () {
    test('a newly presented review holds approve, then accepts it', () async {
      final armed = StarSphereInteractionController(
        api: api,
        presentArmingDelay: const Duration(milliseconds: 80),
      );
      addTearDown(armed.dispose);
      await armed.attachSession(_sid, grantedTokens: _granted);
      armed.ingest(_presented('itx_A0000001'));
      expect(
        armed.interaction('itx_A0000001')!.canAnswer(InteractionAction.approve),
        isFalse,
      );
      // Rejecting is never held.
      expect(
        armed.interaction('itx_A0000001')!.canAnswer(InteractionAction.reject),
        isTrue,
      );
      final held = await armed.approve('itx_A0000001');
      expect(held.status, isNot(StarSphereAnswerStatus.accepted));
      expect(api.answers, isEmpty, reason: 'nothing sent while armed');
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(
        armed.interaction('itx_A0000001')!.canAnswer(InteractionAction.approve),
        isTrue,
      );
    });
  });

  group('events', () {
    test('restore renders the open list after attach', () async {
      api.open = [_view('itx_A0000001'), _view('itx_C0000001', kind: 'cards')];
      await attach();
      expect(api.openCalls, 1);
      expect(c.interactions.map((e) => e.id), ['itx_A0000001', 'itx_C0000001']);
      expect(
        c.interactions.first.view.proposal!.totals.single.amount.amount,
        '25000',
      );
    });

    test('a card presented while pending becomes selectable when the '
        'update moves it to presented (the view is read again)', () async {
      // The platform emits `interaction_presented` before the row moves to
      // `presented` (answerable: []), then `interaction_updated` without
      // `answerable`: the client reads the view once to learn it.
      await attach();
      api.views['itx_C0000001'] = _view('itx_C0000001', kind: 'cards');
      c.ingest(
        _event(
          'interaction_presented',
          _viewJson(
            'itx_C0000001',
            kind: 'cards',
            state: 'pending',
            payloadVersion: null,
            answerable: const [],
          ),
          sequence: 7,
        ),
      );
      expect(
        c.interaction('itx_C0000001')!.canAnswer(InteractionAction.select),
        isFalse,
      );
      c.ingest(_updated('itx_C0000001', 'presented', sequence: 8));
      await pumpEventQueue();
      expect(api.gets, ['itx_C0000001']);
      expect(
        c.interaction('itx_C0000001')!.canAnswer(InteractionAction.select),
        isTrue,
      );
    });

    test('an update that names its answerable set is not read again', () async {
      await attach();
      c.ingest(_presented('itx_A0000001', sequence: 3));
      c.ingest(_updated('itx_A0000001', 'presented', sequence: 4));
      await pumpEventQueue();
      expect(api.gets, isEmpty, reason: 'already presented: nothing to learn');
    });

    test(
      'presented then updated; stale replay and regressions ignored',
      () async {
        await attach();
        c.ingest(_presented('itx_A0000001', sequence: 10));
        c.ingest(_updated('itx_A0000001', 'approved', sequence: 11));
        c.ingest(_updated('itx_A0000001', 'executing', sequence: 12));
        // A replay of the presented event (lower sequence) is ignored.
        c.ingest(_presented('itx_A0000001', sequence: 10));
        expect(
          c.interaction('itx_A0000001')!.view.state,
          InteractionState.executing,
        );
        c.ingest(
          _updated(
            'itx_A0000001',
            'succeeded',
            sequence: 13,
            outcome: {'status': 'succeeded', 'message': 'Order placed.'},
          ),
        );
        final v = c.interaction('itx_A0000001')!.view;
        expect(v.state, InteractionState.succeeded);
        expect(v.outcome!.message('en'), 'Order placed.');
        expect(v.document, isA<ProposalDocument>(), reason: 'document kept');
        // A late copy of an older state never moves it back.
        c.ingest(_updated('itx_A0000001', 'executing', sequence: 14));
        expect(
          c.interaction('itx_A0000001')!.view.state,
          InteractionState.succeeded,
        );
      },
    );

    test(
      'a new proposal that supersedes hides the older one in place',
      () async {
        await attach();
        c.ingest(_presented('itx_A0000001'));
        c.ingest(_presented('itx_C0000001', kind: 'cards'));
        c.ingest(
          _updated(
            'itx_A0000001',
            'superseded',
            reason: 'stale',
            supersededBy: 'itx_B0000001',
          ),
        );
        c.ingest(
          _presented(
            'itx_B0000001',
            supersedes: 'itx_A0000001',
            revision: 2,
            payloadVersion: 'q2',
          ),
        );
        expect(c.interactions.map((e) => e.id), [
          'itx_B0000001',
          'itx_C0000001',
        ]);
      },
    );

    test(
      'older cards stay visible, greyed by their superseded state',
      () async {
        await attach();
        c.ingest(_presented('itx_C0000001', kind: 'cards'));
        c.ingest(_presented('itx_D0000001', kind: 'cards'));
        c.ingest(_updated('itx_C0000001', 'superseded', reason: 'new_cards'));
        expect(c.interactions.map((e) => e.id), [
          'itx_C0000001',
          'itx_D0000001',
        ]);
        final old = c.interaction('itx_C0000001')!;
        expect(old.view.state, InteractionState.superseded);
        expect(old.canAnswer(InteractionAction.select), isFalse);
      },
    );

    test('session_ended closes everything locally', () async {
      await attach();
      c.ingest(_presented('itx_A0000001'));
      c.ingest(_presented('itx_B0000001'));
      c.ingest(_updated('itx_B0000001', 'approved'));
      c.ingest(_updated('itx_B0000001', 'executing'));
      c.ingest(_event('session_ended', {'reason': 'user_ended'}));
      final a = c.interaction('itx_A0000001')!;
      expect(a.view.state, InteractionState.cancelled);
      expect(a.view.reason, 'session_ended');
      expect(a.canAnswer(InteractionAction.approve), isFalse);
      // An approval already executing keeps its state (its outcome is the
      // provider's), but nothing can be answered any more.
      final b = c.interaction('itx_B0000001')!;
      expect(b.view.state, InteractionState.executing);
      expect(b.closedLocally, isTrue);
    });

    test('a renewed session keeps the old interactions, closed', () async {
      await attach();
      c.ingest(_presented('itx_A0000001', sequence: 5));
      await c.attachSession('ses_2', grantedTokens: _granted);
      final a = c.interaction('itx_A0000001')!;
      expect(a.view.state, InteractionState.cancelled);
      expect(a.closedLocally, isTrue);
      expect(c.interactions.map((e) => e.id), ['itx_A0000001']);
      // Sequences restart with the new session.
      c.ingest(
        _event(
          'interaction_presented',
          _viewJson('itx_B0000001'),
          sequence: 1,
          sessionId: 'ses_2',
        ),
      );
      expect(c.interactions.map((e) => e.id), ['itx_A0000001', 'itx_B0000001']);
      c.reset();
      expect(c.interactions, isEmpty);
    });

    test('events of another session are ignored', () async {
      await attach();
      c.ingest(
        _event(
          'interaction_presented',
          _viewJson('itx_A0000001'),
          sessionId: 'ses_other',
        ),
      );
      expect(c.interactions, isEmpty);
    });
  });

  group('answers', () {
    setUp(() async {
      await attach();
      c.ingest(_presented('itx_A0000001'));
    });

    test('approve sends the rendered revision and payload_version', () async {
      api.onAnswer = (id, _) async => _view(id, state: 'succeeded');
      final r = await c.approve('itx_A0000001');
      expect(r.ok, isTrue);
      expect(api.answers.single.body, {
        'action': 'approve',
        'revision': 1,
        'payload_version': 'q1',
      });
      expect(
        c.interaction('itx_A0000001')!.view.state,
        InteractionState.succeeded,
      );
    });

    test(
      'double tap sends a single request; buttons disabled in flight',
      () async {
        final reply = Completer<InteractionView>();
        api.onAnswer = (_, _) => reply.future;
        final first = c.approve('itx_A0000001');
        final e = c.interaction('itx_A0000001')!;
        expect(e.answering, InteractionAction.approve);
        expect(e.canAnswer(InteractionAction.approve), isFalse);
        expect(e.canAnswer(InteractionAction.reject), isFalse);
        final second = await c.approve('itx_A0000001');
        final third = await c.reject('itx_A0000001');
        expect(second.status, StarSphereAnswerStatus.inFlight);
        expect(third.status, StarSphereAnswerStatus.inFlight);
        reply.complete(
          _view(
            'itx_A0000001',
            state: 'executing',
            outcome: {'status': 'pending'},
          ),
        );
        expect((await first).ok, isTrue);
        expect(api.answers, hasLength(1));
        final after = c.interaction('itx_A0000001')!;
        expect(after.answering, isNull);
        expect(after.view.outcome!.isPending, isTrue);
      },
    );

    test('edit: the new proposal replaces the old one in place', () async {
      c.ingest(_presented('itx_Z0000001', kind: 'cards'));
      api.onAnswer = (id, a) async => _view(
        'itx_B0000001',
        revision: 2,
        payloadVersion: 'q2',
        supersedes: id,
      );
      final r = await c.edit('itx_A0000001', {'quantity': 3});
      expect(r.ok, isTrue);
      expect(r.view!.interactionId, 'itx_B0000001');
      expect(api.answers.single.body, {
        'action': 'edit',
        'revision': 1,
        'payload_version': 'q1',
        'values': {'quantity': 3},
      });
      expect(c.interactions.map((e) => e.id), ['itx_B0000001', 'itx_Z0000001']);
      expect(
        c.interaction('itx_A0000001')!.view.state,
        InteractionState.superseded,
      );
      // The events that follow change nothing visible (no duplicate).
      c.ingest(
        _updated(
          'itx_A0000001',
          'superseded',
          reason: 'edited',
          supersededBy: 'itx_B0000001',
        ),
      );
      c.ingest(
        _presented(
          'itx_B0000001',
          supersedes: 'itx_A0000001',
          revision: 2,
          payloadVersion: 'q2',
        ),
      );
      expect(c.interactions.map((e) => e.id), ['itx_B0000001', 'itx_Z0000001']);
      // The next answer uses the new revision.
      api.onAnswer = (id, _) async =>
          _view(id, revision: 2, payloadVersion: 'q2', state: 'succeeded');
      await c.approve('itx_B0000001');
      expect(api.answers.last.body, {
        'action': 'approve',
        'revision': 2,
        'payload_version': 'q2',
      });
    });

    test('edit with invalid values: checked locally, nothing sent', () async {
      api.onAnswer = (_, _) => fail('must not be sent');
      final r = await c.edit('itx_A0000001', {'quantity': 11});
      expect(r.status, StarSphereAnswerStatus.invalidValues);
      expect(
        r.issues.single,
        const InteractionIssue(field: 'quantity', code: 'out_of_range'),
      );
      final e = c.interaction('itx_A0000001')!;
      expect(e.issues, r.issues);
      expect(e.lastValues, {'quantity': 11});
    });

    test('422 invalid_values: issues on the fields, values kept', () async {
      api.onAnswer = (_, _) => Future.error(
        const StarSphereInteractionException(
          code: 'invalid_values',
          status: 422,
          issues: [InteractionIssue(field: 'quantity', code: 'step')],
        ),
      );
      final r = await c.edit('itx_A0000001', {'quantity': 4});
      expect(r.status, StarSphereAnswerStatus.invalidValues);
      final e = c.interaction('itx_A0000001')!;
      expect(e.issues.single.code, 'step');
      expect(e.lastValues, {'quantity': 4});
      expect(e.answering, isNull);
      expect(e.canAnswer(InteractionAction.edit), isTrue);
    });

    test('409 stale_revision: refreshed by GET, never resubmitted', () async {
      api.views['itx_A0000001'] = _view('itx_A0000001', state: 'superseded');
      api.onAnswer = (_, _) => Future.error(
        const StarSphereInteractionException(
          code: 'stale_revision',
          status: 409,
        ),
      );
      final r = await c.approve('itx_A0000001');
      expect(r.status, StarSphereAnswerStatus.staleRevision);
      expect(api.answers, hasLength(1));
      expect(api.gets, ['itx_A0000001']);
      expect(
        c.interaction('itx_A0000001')!.view.state,
        InteractionState.superseded,
      );
      await pumpEventQueue();
      expect(api.answers, hasLength(1));
    });

    test(
      '409 interaction_not_answerable: GET shows the current state',
      () async {
        api.views['itx_A0000001'] = _view('itx_A0000001', state: 'approved');
        api.onAnswer = (_, _) => Future.error(
          const StarSphereInteractionException(
            code: 'interaction_not_answerable',
            status: 409,
          ),
        );
        final r = await c.reject('itx_A0000001');
        expect(r.status, StarSphereAnswerStatus.notAnswerable);
        expect(
          c.interaction('itx_A0000001')!.view.state,
          InteractionState.approved,
        );
      },
    );

    test('410 interaction_expired marks it expired', () async {
      api.onAnswer = (_, _) => Future.error(
        const StarSphereInteractionException(
          code: 'interaction_expired',
          status: 410,
        ),
      );
      final r = await c.approve('itx_A0000001');
      expect(r.status, StarSphereAnswerStatus.expired);
      final e = c.interaction('itx_A0000001')!;
      expect(e.view.state, InteractionState.expired);
      expect(e.canAnswer(InteractionAction.approve), isFalse);
    });

    test('410 session_ended closes every interaction', () async {
      c.ingest(_presented('itx_B0000001'));
      api.onAnswer = (_, _) => Future.error(
        const StarSphereInteractionException(
          code: 'session_ended',
          status: 410,
        ),
      );
      final r = await c.approve('itx_A0000001');
      expect(r.status, StarSphereAnswerStatus.sessionEnded);
      for (final e in c.interactions) {
        expect(e.closedLocally, isTrue);
        expect(e.view.state, InteractionState.cancelled);
      }
    });

    test('404 drops the interaction', () async {
      api.onAnswer = (_, _) => Future.error(
        const StarSphereInteractionException(
          code: 'interaction_not_found',
          status: 404,
        ),
      );
      final r = await c.approve('itx_A0000001');
      expect(r.status, StarSphereAnswerStatus.notFound);
      expect(c.interaction('itx_A0000001'), isNull);
      expect(c.interactions, isEmpty);
    });

    test('approve timeout is not a failure: one GET shows the state', () async {
      api.views['itx_A0000001'] = _view('itx_A0000001', state: 'approved');
      api.onAnswer = (_, _) =>
          Future.error(const StarSphereInteractionException.timeout());
      final r = await c.approve('itx_A0000001');
      expect(r.status, StarSphereAnswerStatus.pending);
      expect(api.gets, ['itx_A0000001']);
      final e = c.interaction('itx_A0000001')!;
      expect(e.view.state, InteractionState.approved);
      expect(e.awaitingOutcome, isFalse);
      for (final a in InteractionAction.values) {
        expect(e.canAnswer(a), isFalse, reason: a.name);
      }
      c.ingest(_updated('itx_A0000001', 'executing'));
      c.ingest(_updated('itx_A0000001', 'succeeded'));
      expect(
        c.interaction('itx_A0000001')!.view.state,
        InteractionState.succeeded,
      );
      expect(api.answers, hasLength(1));
    });

    test('timeout while still presented: the user may tap again', () async {
      api.views['itx_A0000001'] = _view('itx_A0000001');
      api.onAnswer = (_, _) =>
          Future.error(const StarSphereInteractionException.timeout());
      final r = await c.approve('itx_A0000001');
      expect(r.status, StarSphereAnswerStatus.pending);
      final e = c.interaction('itx_A0000001')!;
      expect(e.view.state, InteractionState.presented);
      expect(e.canAnswer(InteractionAction.approve), isTrue);
      expect(api.answers, hasLength(1), reason: 'never resubmitted');
    });

    test('an approval by voice (event) disables every button', () async {
      c
        ..ingest(_updated('itx_A0000001', 'approved'))
        ..ingest(
          _event('interaction_updated', {
            'interaction_id': 'itx_A0000001',
            'tool_call_id': 'tc_1',
            'revision': 1,
            'state': 'executing',
            'approved_via': 'voice',
            'outcome': {'status': 'pending'},
          }),
        );
      final e = c.interaction('itx_A0000001')!;
      expect(e.view.approvedVia, 'voice');
      for (final a in InteractionAction.values) {
        expect(e.canAnswer(a), isFalse, reason: a.name);
      }
    });

    test('approve answered superseded: the new revision is fetched', () async {
      api.views['itx_B0000001'] = _view(
        'itx_B0000001',
        revision: 2,
        payloadVersion: 'q2',
        supersedes: 'itx_A0000001',
      );
      api.onAnswer = (id, _) async =>
          _view(id, state: 'superseded', supersededBy: 'itx_B0000001');
      final r = await c.approve('itx_A0000001');
      expect(r.ok, isTrue);
      await pumpEventQueue();
      expect(api.gets, ['itx_B0000001']);
      expect(c.interactions.map((e) => e.id), ['itx_B0000001']);
      // The user tapped Confirm on what is no longer shown: the newer
      // revision says so and holds Confirm for a moment.
      final b = c.interaction('itx_B0000001')!;
      expect(b.reviewUpdated, isTrue);
      expect(b.canAnswer(InteractionAction.approve), isFalse);
      expect(b.canAnswer(InteractionAction.reject), isTrue);
      expect(
        b.canAnswer(
          InteractionAction.approve,
          clock.now().add(c.reviewArmingDelay),
        ),
        isTrue,
      );
      expect(api.answers, hasLength(1), reason: 'the user decides again');
    });

    test('409 stale_revision: the newer revision is flagged, approve is held '
        'while arming (nothing sent), then answered by a new tap', () async {
      api.views['itx_A0000001'] = _view(
        'itx_A0000001',
        state: 'superseded',
        supersededBy: 'itx_B0000001',
      ).copyWith(reason: 'stale');
      api.views['itx_B0000001'] = _view(
        'itx_B0000001',
        revision: 2,
        payloadVersion: 'q2',
        supersedes: 'itx_A0000001',
      );
      api.onAnswer = (_, _) => Future.error(
        const StarSphereInteractionException(
          code: 'stale_revision',
          status: 409,
        ),
      );
      final r = await c.approve('itx_A0000001');
      expect(r.status, StarSphereAnswerStatus.staleRevision);
      await pumpEventQueue();
      final b = c.interaction('itx_B0000001')!;
      expect(b.reviewUpdated, isTrue);
      expect(b.isArming(), isTrue);
      expect(
        diagnostics.records.map((e) => e.$1),
        contains('chat.interaction_review_updated'),
      );

      // A second tap of a double tap lands during arming: refused locally.
      final held = await c.approve('itx_B0000001');
      expect(held.status, StarSphereAnswerStatus.notAllowed);
      expect(api.answers, hasLength(1), reason: 'never carried over');

      api.onAnswer = (id, _) async =>
          _view(id, revision: 2, payloadVersion: 'q2', state: 'approved');
      final later = clock.now().add(const Duration(seconds: 2));
      final ok = await withClock(
        Clock.fixed(later),
        () => c.approve('itx_B0000001'),
      );
      expect(ok.ok, isTrue);
      expect(api.answers, hasLength(2));
      expect(api.answers.last.body['revision'], 2);
    });

    test('a superseding presentation while the approve is in flight is '
        'flagged', () async {
      final gate = Completer<InteractionView>();
      api.onAnswer = (_, _) => gate.future;
      final pending = c.approve('itx_A0000001');
      c
        ..ingest(
          _presented(
            'itx_B0000001',
            supersedes: 'itx_A0000001',
            revision: 2,
            payloadVersion: 'q2',
          ),
        )
        ..ingest(
          _updated(
            'itx_A0000001',
            'superseded',
            reason: 'stale',
            supersededBy: 'itx_B0000001',
          ),
        );
      gate.completeError(
        const StarSphereInteractionException(
          code: 'stale_revision',
          status: 409,
        ),
      );
      await pending;
      expect(c.interaction('itx_B0000001')!.reviewUpdated, isTrue);
    });

    test('no flag for a revision the user did not answer, nor for their '
        'own edit (even after an earlier failed approve)', () async {
      // Replaced before any tap: nothing to warn about.
      c.ingest(
        _presented(
          'itx_B0000001',
          supersedes: 'itx_A0000001',
          revision: 2,
          payloadVersion: 'q2',
        ),
      );
      expect(c.interaction('itx_B0000001')!.reviewUpdated, isFalse);

      // An approve that failed, then the user's edit: an expected re-price.
      c.ingest(_presented('itx_E0000001'));
      api.onAnswer = (_, _) => Future.error(
        const StarSphereInteractionException(code: 'internal', status: 500),
      );
      await c.approve('itx_E0000001');
      api.onAnswer = (id, _) async => _view(
        'itx_E0000002',
        revision: 2,
        payloadVersion: 'q2',
        supersedes: id,
      );
      final r = await c.edit('itx_E0000001', {'quantity': 3});
      expect(r.ok, isTrue);
      c.ingest(
        _updated(
          'itx_E0000001',
          'superseded',
          reason: 'edited',
          supersededBy: 'itx_E0000002',
        ),
      );
      final e2 = c.interaction('itx_E0000002')!;
      expect(e2.reviewUpdated, isFalse);
      expect(e2.canAnswer(InteractionAction.approve), isTrue);
    });

    test(
      'a new review that closes a list the user chose from is not an '
      'updated review (interaction/v1 §15.3: a proposal supersedes lists)',
      () async {
        // With the present hold on, as in production.
        final c = StarSphereInteractionController(
          api: api,
          diagnostics: diagnostics,
          presentArmingDelay: const Duration(seconds: 2),
        );
        addTearDown(c.dispose);
        await c.attachSession(_sid, grantedTokens: _granted);
        c.ingest(_presented('itx_L0000001', kind: 'cards'));
        api.onAnswer = (id, _) async => _view(
          id,
          kind: 'cards',
          payloadVersion: null,
          outcome: {
            'selected': {'item_id': 'p1', 'action_id': 'choose'},
          },
        );
        final chosen = await c.select(
          'itx_L0000001',
          itemId: 'p1',
          actionId: 'choose',
        );
        expect(chosen.ok, isTrue);
        // The platform presents the review and names the list it closes.
        c
          ..ingest(
            _updated(
              'itx_L0000001',
              'superseded',
              reason: 'new_proposal',
              supersededBy: 'itx_R0000001',
            ),
          )
          ..ingest(_presented('itx_R0000001', supersedes: 'itx_L0000001'));
        final review = c.interaction('itx_R0000001')!;
        expect(review.reviewUpdated, isFalse);
        // The ordinary hold of a newly shown review still applies.
        expect(review.confirmArmedAt, isNotNull);
        expect(review.canAnswer(InteractionAction.approve), isFalse);
      },
    );

    test('a proposal without payload_version is not answered', () async {
      c.ingest(
        _event(
          'interaction_presented',
          _viewJson('itx_N0000001', payloadVersion: null),
        ),
      );
      api.onAnswer = (_, _) => fail('must not be sent');
      final r = await c.approve('itx_N0000001');
      expect(r.status, StarSphereAnswerStatus.notAllowed);
      expect(r.code, 'no_payload_version');
    });

    test('select: item and action; assistant_busy is retryable', () async {
      c.ingest(_presented('itx_C0000001', kind: 'cards'));
      api.onAnswer = (_, _) => Future.error(
        const StarSphereInteractionException(
          code: 'assistant_busy',
          status: 409,
          retryable: true,
        ),
      );
      final busy = await c.select(
        'itx_C0000001',
        itemId: 'p1',
        actionId: 'choose',
      );
      expect(busy.status, StarSphereAnswerStatus.assistantBusy);
      expect(busy.retryable, isTrue);
      expect(api.answers.single.body, {
        'action': 'select',
        'revision': 1,
        'item_id': 'p1',
        'action_id': 'choose',
      });
      // Retry after the reply ended.
      api.onAnswer = (id, _) async => _view(
        id,
        kind: 'cards',
        payloadVersion: null,
        outcome: {
          'selected': {'item_id': 'p1', 'action_id': 'choose'},
        },
      );
      final ok = await c.select(
        'itx_C0000001',
        itemId: 'p1',
        actionId: 'choose',
      );
      expect(ok.ok, isTrue);
      final unknown = await c.select(
        'itx_C0000001',
        itemId: 'p9',
        actionId: 'choose',
      );
      expect(unknown.status, StarSphereAnswerStatus.notAllowed);
      expect(api.answers, hasLength(2));
    });
  });

  group('expiry', () {
    test(
      'countdown corrected by the server skew; buttons off at zero',
      () async {
        final local = DateTime.utc(2026, 11, 28, 10, 0, 0);
        await withClock(Clock.fixed(local), () async {
          await attach();
          // The server clock is 30 s ahead of the device.
          final server = local.add(const Duration(seconds: 30));
          c.ingest(
            _presented(
              'itx_A0000001',
              occurredAt: server,
              expiresAt: server
                  .add(const Duration(minutes: 10))
                  .toIso8601String(),
            ),
          );
        });
        final e = c.interaction('itx_A0000001')!;
        expect(c.serverSkew, const Duration(seconds: 30));
        expect(e.remaining(local), const Duration(minutes: 10));
        final almost = local.add(const Duration(minutes: 9, seconds: 59));
        expect(e.canAnswer(InteractionAction.approve, almost), isTrue);
        final over = local.add(const Duration(minutes: 10));
        expect(e.remaining(over), Duration.zero);
        expect(e.canAnswer(InteractionAction.approve, over), isFalse);
        await withClock(Clock.fixed(over), () async {
          final r = await c.approve('itx_A0000001');
          expect(r.status, StarSphereAnswerStatus.notAllowed);
          expect(r.code, 'expired');
        });
        expect(api.answers, isEmpty);
      },
    );
  });

  test('a restored countdown follows the skew of later events', () async {
    final local = DateTime.utc(2026, 11, 28, 10);
    api.open = [
      _view(
        'itx_A0000001',
        expiresAt: local.add(const Duration(minutes: 5)).toIso8601String(),
      ),
    ];
    await withClock(Clock.fixed(local), () async {
      await attach();
      expect(
        c.interaction('itx_A0000001')!.remaining(local),
        const Duration(minutes: 5),
      );
      // The server turns out to be 60 s ahead.
      c.ingest(
        _event('assistant_text_delta', {
          'message_id': 'm1',
          'delta_index': 0,
          'text': 'x',
        }, occurredAt: local.add(const Duration(seconds: 60))),
      );
    });
    expect(
      c.interaction('itx_A0000001')!.remaining(local),
      const Duration(minutes: 4),
    );
  });

  group('progress message', () {
    test('acknowledged until the reply or the tool finishes', () async {
      await attach(granted: const {'textChat'});
      c.ingest(
        _event('tool_call_progress', {
          'tool_call_id': 'tc_1',
          'tool': 'shop.place_order',
          'state': 'acknowledged',
          'message': {'ar': 'جارٍ تجهيز طلبك…', 'en': 'Preparing your order…'},
          't_ack': '2026-11-28T10:00:00.120Z',
        }),
      );
      expect(
        c.progressMessages['tc_1']!.message.pick('ar'),
        'جارٍ تجهيز طلبك…',
      );
      c.ingest(
        _event('tool_call_progress', {
          'tool_call_id': 'tc_1',
          'tool': 'shop.place_order',
          'state': 'finished',
        }),
      );
      expect(c.progressMessages, isEmpty);

      c.ingest(
        _event('tool_call_progress', {
          'tool_call_id': 'tc_2',
          'tool': 'shop.place_order',
          'state': 'acknowledged',
          'message': {'en': 'Preparing…'},
        }),
      );
      c.ingest(
        _event('assistant_text_delta', {
          'message_id': 'm1',
          'delta_index': 0,
          'text': 'Done',
        }),
      );
      expect(c.progressMessages, isEmpty);
    });

    test('the last phrase is kept after the call finished (a finished '
        'phrase wins); reset forgets it', () async {
      await attach(granted: const {'textChat'});
      c
        ..ingest(
          _event('tool_call_progress', {
            'tool_call_id': 'tc_1',
            'tool': 'provider.search',
            'state': 'acknowledged',
            'message': {'en': 'Looking for places…'},
          }),
        )
        ..ingest(
          _event('tool_call_progress', {
            'tool_call_id': 'tc_1',
            'tool': 'provider.search',
            'state': 'finished',
          }),
        );
      expect(c.progressMessages, isEmpty);
      expect(c.lastProgressPhrase('tc_1')!.pick('en'), 'Looking for places…');
      expect(c.finishedPhrase('tc_1'), isNull);
      c.ingest(
        _event('assistant_text_delta', {
          'message_id': 'm1',
          'delta_index': 0,
          'text': 'x',
        }),
      );
      expect(c.lastProgressPhrase('tc_1'), isNotNull);
      c.ingest(
        _event('tool_call_progress', {
          'tool_call_id': 'tc_1',
          'tool': 'provider.search',
          'state': 'finished',
          'message': {'en': 'Search failed · no answer'},
        }),
      );
      expect(
        c.lastProgressPhrase('tc_1')!.pick('en'),
        'Search failed · no answer',
      );
      expect(c.finishedPhrase('tc_1')!.pick('en'), 'Search failed · no answer');
      expect(c.lastProgressPhrase('tc_2'), isNull);
      c.reset();
      expect(c.lastProgressPhrase('tc_1'), isNull);
    });
  });

  test('diagnostics carry ids, states and codes only', () async {
    await attach();
    c.ingest(_presented('itx_A0000001'));
    api.onAnswer = (_, _) => Future.error(
      const StarSphereInteractionException(
        code: 'invalid_values',
        status: 422,
        issues: [InteractionIssue(field: 'quantity', code: 'step')],
      ),
    );
    await c.edit('itx_A0000001', {'quantity': 4});
    for (final (_, data) in diagnostics.records) {
      for (final v in data.values) {
        expect(v, anyOf(isNull, isA<num>(), isA<bool>(), isA<String>()));
        expect('$v', isNot(contains('25,000')));
        expect('$v', isNot(contains('Order')));
      }
      expect(data.keys, isNot(contains('values')));
      expect(data.keys, isNot(contains('document')));
    }
  });
}
