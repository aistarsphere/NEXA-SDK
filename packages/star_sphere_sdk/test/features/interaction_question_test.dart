// PROPOSED `kind: question` (`interactions.question/1`): the document, the
// token gate, the answers (`submit`, `cancel`) with their local checks, a
// draft kept across failures, the composer tie, duplicates, restore and
// stale answers. Fixtures: test/fixtures/interaction_question/ (synthetic).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

const _sid = 'ses_q';
const _granted = {
  'textChat',
  'toolCalling',
  'interactions',
  'interactions.question/1',
};

Map<String, Object?> fixture(String name) =>
    (jsonDecode(
              File(
                'test/fixtures/interaction_question/$name.json',
              ).readAsStringSync(),
            )
            as Map)
        .cast<String, Object?>();

Map<String, Object?> viewOf(String name) =>
    (fixture(name)['view']! as Map).cast<String, Object?>();

List<Map<String, Object?>> eventsOf(String name) => [
  for (final e in fixture(name)['events']! as List)
    (e as Map).cast<String, Object?>(),
];

ConversationEvent event(Map<String, Object?> fields, {String sid = _sid}) =>
    ConversationEvent.tryParse({
      'event_id': 'evt_${fields['sequence']}_${fields['type']}',
      'session_id': sid,
      'occurred_at': '2026-12-19T10:00:00Z',
      ...fields,
    })!;

int _seq = 100;

ConversationEvent presented(Map<String, Object?> view) =>
    event({'type': 'interaction_presented', 'sequence': ++_seq, ...view});

final class QApi implements StarSphereInteractionApi {
  final List<(String, Map<String, Object?>)> answers = [];
  Future<InteractionView> Function(String id, InteractionAnswer a)? onAnswer;
  List<InteractionView> open = const [];
  final Map<String, InteractionView> views = {};

  @override
  Future<List<InteractionView>> openInteractions(String sessionId) async =>
      open;

  @override
  Future<InteractionView> interaction(String sessionId, String id) async {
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
    answers.add((interactionId, answer.toJson()));
    final f = onAnswer;
    if (f == null) throw StateError('no answer expected');
    return f(interactionId, answer);
  }
}

InteractionView accepted(InteractionView v, InteractionAnswer a) => v.copyWith(
  answerable: const {},
  outcome: InteractionOutcome({
    'submitted': {'values': a.values, 'at': '2026-12-19T10:01:00Z'},
  }),
);

void main() {
  late QApi api;
  late StarSphereInteractionController c;

  setUp(() {
    api = QApi();
    c = StarSphereInteractionController(
      api: api,
      presentArmingDelay: Duration.zero,
    );
  });
  tearDown(() => c.dispose());

  Future<void> attach([Set<String> granted = _granted]) =>
      c.attachSession(_sid, grantedTokens: granted);

  group('document (PROPOSED)', () {
    test('parses the three kinds, the asker, the escape and caps', () {
      final v = InteractionView.tryParse(viewOf('group_single_multiple'))!;
      expect(v.kind, InteractionKind.question);
      final q = v.question!;
      expect(q.asker, InteractionQuestionAsker.tool);
      expect(q.askerName!.pick('en'), 'Example Grill');
      expect(q.isGroup, isTrue);
      expect(q.skippable, isTrue);
      expect(
        [for (final x in q.questions) x.type],
        [
          InteractionQuestionType.single,
          InteractionQuestionType.multiple,
          InteractionQuestionType.text,
        ],
      );
      expect(q.questions[1].required, isFalse);
      expect(q.questions[2].maxLength, 200);
      final lab = InteractionView.tryParse(viewOf('single_text_escape'))!;
      expect(lab.question!.questions.single.escape!.id, 'not_printed');

      final many = {
        ...viewOf('alone_single')['document']! as Map,
        'questions': [
          for (var i = 0; i < 12; i++)
            {
              'id': 'q$i',
              'prompt': {'en': 'Q$i'},
              'answer': {
                'type': 'single',
                'options': [
                  for (var j = 0; j < 20; j++)
                    {
                      'id': 'o$j',
                      'label': {'en': 'O$j'},
                    },
                ],
              },
            },
        ],
      };
      final capped = InteractionDocument.parse(many) as QuestionDocument;
      expect(capped.questions, hasLength(InteractionCaps.questions));
      expect(
        capped.questions.first.options,
        hasLength(InteractionCaps.questionOptions),
      );
    });

    test('a document without a usable question is unknown', () {
      final d = InteractionDocument.parse({
        'schema': 'interaction/v1',
        'kind': 'question',
        'questions': [
          {
            'id': 'q1',
            'answer': {'type': 'text'},
          },
        ],
      });
      expect(d, isA<UnknownInteractionDocument>());
    });

    test('validate: required, max_length, options, min / max, escape', () {
      final q = InteractionView.tryParse(
        viewOf('group_single_multiple'),
      )!.question!;
      expect(q.validate({}), [
        const InteractionIssue(field: 'q_size', code: 'required'),
      ]);
      expect(q.validate({'q_size': 'xl'}).single.code, 'not_an_option');
      expect(
        q
            .validate({
              'q_size': 'large',
              'q_remove': ['no_onion', 'no_onion'],
            })
            .single
            .code,
        'duplicate',
      );
      expect(
        q.validate({'q_size': 'large', 'q_note': 'x' * 201}).single.code,
        'too_long',
      );
      expect(
        q.validate({'q_size': 'large', 'q_x': 'y'}).single.code,
        'unknown_field',
      );
      expect(q.validate({'q_size': 'large'}), isEmpty);
      final lab = InteractionView.tryParse(
        viewOf('single_text_escape'),
      )!.question!;
      expect(
        lab.validate({
          'q_range': {'escape': 'not_printed'},
        }),
        isEmpty,
      );
      expect(
        lab
            .validate({
              'q_range': {'escape': 'other'},
            })
            .single
            .code,
        'not_an_option',
      );
      expect(lab.validate({'q_range': '   '}).single.code, 'required');
    });

    test('the dev adapter documents equal the versioned fixtures', () {
      for (final (fixtureName, f) in [
        ('single_text_escape', StarSphereQuestionFixture.labRange),
        ('group_single_multiple', StarSphereQuestionFixture.restaurantGroup),
        ('alone_single', StarSphereQuestionFixture.alone),
      ]) {
        expect(
          jsonEncode(StarSphereQuestionFixtures.document(f)),
          jsonEncode(viewOf(fixtureName)['document']),
          reason: fixtureName,
        );
      }
    });
  });

  group('token gate', () {
    test(
      'rendered only when the session granted interactions.question/1',
      () async {
        await attach({'interactions'});
        c.ingest(presented(viewOf('single_text_escape')));
        expect(c.interactions, isEmpty, reason: 'the text fallback stands');
        expect(c.openQuestions, isEmpty);
      },
    );

    test('the Draft 9 preset requests it; off by default', () {
      expect(
        StarSphereInteractionsConfig.draft9.requestedTokens,
        contains(InteractionCapabilities.question),
      );
      expect(
        StarSphereInteractionsConfig.all.requestedTokens,
        isNot(contains(InteractionCapabilities.question)),
      );
      expect(const StarSphereInteractionsConfig().question, isFalse);
    });
  });

  group('answers', () {
    test(
      'single text question: submit {revision, values}, then accepted',
      () async {
        await attach();
        c.ingest(presented(viewOf('single_text_escape')));
        api.onAnswer = (id, a) async => accepted(c.interaction(id)!.view, a);
        final r = await c.submitQuestion('itx_q_lab', {
          'q_range': ' 30 – 400 ',
        });
        expect(r.ok, isTrue);
        expect(api.answers.single.$2, {
          'action': 'submit',
          'revision': 1,
          'values': {'q_range': '30 – 400'},
        });
        final e = c.interaction('itx_q_lab')!;
        expect(e.view.outcome!.submitted!.values, {'q_range': '30 – 400'});
        expect(c.openQuestions, isEmpty);
      },
    );

    test('a group: missing required refused locally, draft kept; a full '
        'answer sends only what was answered', () async {
      await attach();
      c.ingest(presented(viewOf('group_single_multiple')));
      final local = await c.submitQuestion('itx_q_order', {
        'q_remove': ['no_onion'],
      });
      expect(local.status, StarSphereAnswerStatus.invalidValues);
      expect(api.answers, isEmpty, reason: 'checked before any request');
      expect(c.interaction('itx_q_order')!.lastValues, {
        'q_remove': ['no_onion'],
      });
      api.onAnswer = (id, a) async => accepted(c.interaction(id)!.view, a);
      await c.submitQuestion('itx_q_order', {
        'q_size': 'large',
        'q_remove': ['no_onion', 'no_spicy'],
        'q_note': '',
      });
      expect(api.answers.single.$2['values'], {
        'q_size': 'large',
        'q_remove': ['no_onion', 'no_spicy'],
      });
    });

    test('skip is cancel {revision}; only when skippable', () async {
      await attach();
      c.ingest(presented(viewOf('alone_single')));
      api.onAnswer = (id, a) async => c
          .interaction(id)!
          .view
          .copyWith(
            state: InteractionState.cancelled,
            reason: InteractionReason.userCancelled,
            answerable: const {},
          );
      final r = await c.skipQuestion('itx_q_people');
      expect(r.ok, isTrue);
      expect(api.answers.single.$2, {'action': 'cancel', 'revision': 1});
      final doc = {
        ...viewOf('alone_single')['document']! as Map,
        'skippable': false,
      };
      c.ingest(
        presented({
          ...viewOf('alone_single'),
          'interaction_id': 'itx_q_people2',
          'document': doc,
        }),
      );
      expect(
        (await c.skipQuestion('itx_q_people2')).status,
        StarSphereAnswerStatus.notAllowed,
      );
    });

    test('a network failure keeps the draft; the retry sends the same '
        'values for the same revision', () async {
      await attach();
      c.ingest(presented(viewOf('single_text_escape')));
      api.onAnswer = (_, _) async =>
          throw const NetworkException(NexaErrorCode.networkOffline, 'offline');
      final first = await c.submitQuestion('itx_q_lab', {'q_range': '30–400'});
      expect(first.status, StarSphereAnswerStatus.failed);
      final kept = c.interaction('itx_q_lab')!;
      expect(kept.lastValues, {'q_range': '30–400'});
      expect(kept.answering, isNull);
      api.onAnswer = (id, a) async => accepted(c.interaction(id)!.view, a);
      final retry = await c.submitQuestion('itx_q_lab', kept.lastValues!);
      expect(retry.ok, isTrue);
      expect(api.answers[0].$2, api.answers[1].$2);
      expect(api.answers[1].$2['revision'], 1);
    });

    test('a second submit while one is in flight sends nothing', () async {
      await attach();
      c.ingest(presented(viewOf('single_text_escape')));
      final gate = Completer<InteractionView>();
      api.onAnswer = (_, _) => gate.future;
      final first = c.submitQuestion('itx_q_lab', {'q_range': 'a'});
      final second = await c.submitQuestion('itx_q_lab', {'q_range': 'a'});
      expect(second.status, StarSphereAnswerStatus.inFlight);
      gate.complete(
        accepted(
          c.interaction('itx_q_lab')!.view,
          InteractionAnswer.submit(c.interaction('itx_q_lab')!.view, {
            'q_range': 'a',
          }),
        ),
      );
      await first;
      expect(api.answers, hasLength(1));
    });

    test(
      'a refused choice is withdrawn; the rest of the draft is kept',
      () async {
        await attach();
        c.ingest(presented(viewOf('group_single_multiple')));
        api.onAnswer = (_, _) async =>
            throw const StarSphereInteractionException(
              code: 'invalid_values',
              status: 422,
              issues: [
                InteractionIssue(field: 'q_size', code: 'option_unavailable'),
              ],
            );
        final r = await c.submitQuestion('itx_q_order', {
          'q_size': 'family',
          'q_note': 'Extra bread',
        });
        expect(r.status, StarSphereAnswerStatus.invalidValues);
        final gone = c.withdrawnChoices('itx_q_order').single;
        expect(gone.optionId, 'family');
        expect(gone.label.pick('ar'), 'عائلي');
        expect(c.interaction('itx_q_order')!.lastValues, {
          'q_note': 'Extra bread',
        });
      },
    );

    test('stale revision: refreshed to the newer one, never resent', () async {
      await attach();
      c.ingest(presented(viewOf('alone_single')));
      final newer = InteractionView.tryParse({
        ...viewOf('alone_single'),
        'interaction_id': 'itx_q_people',
        'state': 'superseded',
        'superseded_by': 'itx_q_people_r2',
        'answerable': <String>[],
      })!;
      api.views['itx_q_people'] = newer;
      api.views['itx_q_people_r2'] = InteractionView.tryParse({
        ...viewOf('alone_single'),
        'interaction_id': 'itx_q_people_r2',
        'revision': 2,
        'supersedes': 'itx_q_people',
      })!;
      api.onAnswer = (_, _) async => throw const StarSphereInteractionException(
        code: 'stale_revision',
        status: 409,
      );
      c.keepDraft('itx_q_people', {'q_people': 'p2'});
      final r = await c.submitQuestion('itx_q_people', {'q_people': 'p2'});
      expect(r.status, StarSphereAnswerStatus.staleRevision);
      await Future<void>.delayed(Duration.zero);
      expect(api.answers, hasLength(1));
      expect(
        c.interaction('itx_q_people')!.view.state,
        InteractionState.superseded,
      );
      final r2 = c.interaction('itx_q_people_r2')!;
      expect(r2.lastValues, {'q_people': 'p2'}, reason: 'draft carried');
      expect(
        [for (final e in c.interactions) e.id],
        ['itx_q_people_r2'],
        reason: 'one card: the old one is replaced in place',
      );
    });

    test('expired: refused with the expired state', () async {
      await attach();
      c.ingest(presented(viewOf('single_text_escape')));
      api.onAnswer = (_, _) async => throw const StarSphereInteractionException(
        code: 'interaction_expired',
        status: 410,
      );
      final r = await c.submitQuestion('itx_q_lab', {'q_range': 'a'});
      expect(r.status, StarSphereAnswerStatus.expired);
      expect(c.interaction('itx_q_lab')!.view.state, InteractionState.expired);
      expect(c.openQuestions, isEmpty);
    });
  });

  group('events', () {
    test('superseded then expired: one copy, never resurrected', () async {
      await attach();
      for (final e in eventsOf('superseded_expired')) {
        c.ingest(event(e));
      }
      expect([for (final e in c.interactions) e.id], ['itx_q_size_2']);
      expect(
        c.interaction('itx_q_size_2')!.view.state,
        InteractionState.expired,
      );
      expect(c.openQuestions, isEmpty);
    });

    test('a duplicate presentation is applied once; a re-delivery after the '
        'answer never reopens it', () async {
      await attach();
      var notified = 0;
      c.addListener(() => notified++);
      final events = eventsOf('duplicate_event');
      c
        ..ingest(event(events[0]))
        ..ingest(event(events[1]));
      expect(notified, 1, reason: 'the duplicate changes nothing');
      expect(c.interactions, hasLength(1));
      c
        ..ingest(event(events[2]))
        ..ingest(event(events[3]));
      final e = c.interaction('itx_q_dup')!;
      expect(e.view.outcome!.submitted!.values, {'q_people': 'p2'});
      expect(e.view.answerable, isEmpty);
      expect(c.openQuestions, isEmpty);
      expect(c.interactions, hasLength(1));
    });

    test('restored history: a snapshot draws the answered question '
        'resolved, never open', () async {
      final store = _MemoryStore();
      c
        ..snapshots = store
        ..conversation = () => 'conv_1';
      await attach();
      final events = eventsOf('duplicate_event');
      c
        ..ingest(event(events[0]))
        ..ingest(event(events[2]));
      await Future<void>.delayed(Duration.zero);
      expect(store.saved['conv_1'], isNotEmpty);

      final next = StarSphereInteractionController(api: QApi())
        ..snapshots = store
        ..conversation = () => 'conv_1';
      addTearDown(next.dispose);
      await next.attachSession('ses_new', grantedTokens: _granted);
      final e = next.interaction('itx_q_dup')!;
      expect(e.stored, isTrue);
      expect(e.view.outcome!.submitted, isNotNull);
      expect(e.canAnswer(InteractionAction.submit), isFalse);
      expect(next.openQuestions, isEmpty);
    });
  });

  group('composer tie', () {
    test('an ordinary message never answers; it marks the question '
        'waiting', () async {
      await attach();
      c.ingest(presented(viewOf('single_text_escape')));
      expect(c.waitingQuestion, isNull);
      c.noteUserMessage();
      expect(api.answers, isEmpty);
      expect(c.waitingQuestion?.id, 'itx_q_lab');
    });

    test('tied: the text answers the text question with the card draft; '
        'accepted unties', () async {
      await attach();
      c.ingest(presented(viewOf('group_single_multiple')));
      c.keepDraft('itx_q_order', {'q_size': 'large'});
      expect(c.tieComposer('itx_q_order'), isTrue);
      expect(c.composerTie.value, 'itx_q_order');
      api.onAnswer = (id, a) async => accepted(c.interaction(id)!.view, a);
      final r = await c.answerQuestionWithText('itx_q_order', 'Extra bread');
      expect(r.ok, isTrue);
      expect(api.answers.single.$2['values'], {
        'q_size': 'large',
        'q_note': 'Extra bread',
      });
      expect(c.composerTie.value, isNull);
    });

    test('a question without a text question cannot be tied', () async {
      await attach();
      c.ingest(presented(viewOf('alone_single')));
      expect(c.tieComposer('itx_q_people'), isFalse);
      expect(c.composerTie.value, isNull);
    });
  });

  group('dev fixtures (SIMULATED)', () {
    test('nothing unless enabled', () async {
      await attach({'interactions'});
      expect(
        const StarSphereQuestionFixtures(
          enabled: false,
        ).present(c, StarSphereQuestionFixture.labRange),
        isNull,
      );
      expect(c.interactions, isEmpty);
    });

    test('shown without the token, answered locally, never stored', () async {
      final store = _MemoryStore();
      c
        ..snapshots = store
        ..conversation = () => 'conv_dev';
      await attach({'interactions'});
      final id = const StarSphereQuestionFixtures(
        enabled: true,
        answerDelay: Duration.zero,
      ).present(c, StarSphereQuestionFixture.labRange)!;
      expect(c.isSimulated(id), isTrue);
      expect(c.openQuestions.single.id, id);
      final r = await c.submitQuestion(id, {
        'q_range': {'escape': 'not_printed'},
      });
      expect(r.ok, isTrue);
      expect(api.answers, isEmpty, reason: 'no network');
      expect(c.interaction(id)!.view.outcome!.submitted, isNotNull);
      expect(await c.refresh(id), isNotNull, reason: 'not dropped');
      await Future<void>.delayed(Duration.zero);
      expect(store.saved['conv_dev'] ?? const [], isEmpty);
    });
  });
}

final class _MemoryStore implements InteractionSnapshotStore {
  @override
  Future<void> remove(String conversationId) async =>
      saved.remove(conversationId);

  @override
  Future<void> clear() async => saved.clear();

  final Map<String, List<InteractionSnapshot>> saved = {};

  @override
  Future<List<InteractionSnapshot>> load(String conversationId) async => [
    for (final s in saved[conversationId] ?? const <InteractionSnapshot>[])
      InteractionSnapshot.fromJson(
        jsonDecode(jsonEncode(s.toJson())) as Map<String, Object?>,
      )!,
  ];

  @override
  Future<void> save(
    String conversationId,
    List<InteractionSnapshot> items, {
    Set<String> drop = const {},
  }) async {
    saved[conversationId] = items;
  }
}
