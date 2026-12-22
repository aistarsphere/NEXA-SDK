// The question interaction on screen (design page 15): the card in
// the chat, its states, the call's numbered choices, Glass and Pastel,
// RTL and large text, and the chat's waiting strip and composer tie.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/src/features/chat/presentation/nexa_chat_view.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

const _sid = 'ses_qw';
const _granted = {
  'textChat',
  'toolCalling',
  'interactions',
  'interactions.question/1',
};

Map<String, Object?> _view(String name, {String? id}) {
  final f =
      jsonDecode(
            File(
              'test/fixtures/interaction_question/$name.json',
            ).readAsStringSync(),
          )
          as Map;
  final v = (f['view']! as Map).cast<String, Object?>();
  return {...v, 'interaction_id': ?id};
}

int _seq = 0;

ConversationEvent _presented(Map<String, Object?> view, {String sid = _sid}) =>
    ConversationEvent.tryParse({
      'type': 'interaction_presented',
      'event_id': 'evt_q_${++_seq}',
      'session_id': sid,
      'sequence': _seq,
      'occurred_at': DateTime.now().toUtc().toIso8601String(),
      ...view,
    })!;

ConversationEvent _updated(
  String id,
  String state, {
  Map<String, Object?>? outcome,
  String? reason,
  String? approvedVia,
}) => ConversationEvent.tryParse({
  'type': 'interaction_updated',
  'event_id': 'evt_q_${++_seq}',
  'session_id': _sid,
  'sequence': _seq,
  'occurred_at': DateTime.now().toUtc().toIso8601String(),
  'interaction_id': id,
  'revision': 1,
  'state': state,
  'outcome': ?outcome,
  'reason': ?reason,
  'approved_via': ?approvedVia,
})!;

final class _Api implements StarSphereInteractionApi {
  final List<(String, Map<String, Object?>)> answers = [];
  Future<InteractionView> Function(String id, InteractionAnswer a)? onAnswer;

  @override
  Future<List<InteractionView>> openInteractions(String sessionId) async =>
      const [];

  @override
  Future<InteractionView> interaction(String sessionId, String id) =>
      throw const StarSphereInteractionException(code: 'interaction_not_found');

  @override
  Future<InteractionView> answerInteraction(
    String sessionId,
    String interactionId,
    InteractionAnswer answer,
  ) {
    answers.add((interactionId, answer.toJson()));
    return onAnswer!(interactionId, answer);
  }
}

InteractionView _accepted(InteractionView v, InteractionAnswer a) => v.copyWith(
  answerable: const {},
  outcome: InteractionOutcome({
    'answered': {'values': a.values, 'via': 'ui', 'at': '2026-12-19T10:01:00Z'},
  }),
);

Widget _app(
  Widget child, {
  Locale locale = const Locale('ar'),
  double textScale = 1,
  StarSphereSkin skin = StarSphereSkin.glassDark,
}) => MaterialApp(
  theme: ThemeData(extensions: [skin]),
  localizationsDelegates: NexaLocale.delegates,
  supportedLocales: NexaLocale.supported,
  locale: locale,
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: child,
        ),
      ),
    ),
  ),
);

Finder _k(String k) => find.byKey(Key(k));

void main() {
  late _Api api;
  late StarSphereInteractionController ix;

  setUp(() {
    api = _Api();
    ix = StarSphereInteractionController(
      api: api,
      presentArmingDelay: Duration.zero,
    );
  });
  tearDown(() => ix.dispose());

  Future<void> attach(WidgetTester tester) =>
      tester.runAsync(() => ix.attachSession(_sid, grantedTokens: _granted));

  Widget card(String id, {bool inCall = false}) => StarSphereQuestionAsker(
    name: 'أمير',
    child: StarSphereInteractionCard(
      controller: ix,
      interactionId: id,
      inCall: inCall,
    ),
  );

  testWidgets('single text question: asker, prompt, toggle; '
      'submit enables once answered and folds to the answer chip', (
    tester,
  ) async {
    await attach(tester);
    ix.ingest(_presented(_view('single_text_escape')));
    api.onAnswer = (id, a) async => _accepted(ix.interaction(id)!.view, a);
    await tester.pumpWidget(_app(card('itx_q_lab')));
    expect(find.text('سؤال من خدمة'), findsOneWidget);
    expect(_k('question_toggle_itx_q_lab_not_printed'), findsOneWidget);
    expect(_k('question_skip_itx_q_lab'), findsOneWidget);
    expect(_k('question_type_hint_itx_q_lab'), findsOneWidget);
    FilledButton submit() =>
        tester.widget<FilledButton>(_k('question_submit_itx_q_lab'));
    expect(submit().onPressed, isNull, reason: 'nothing answered');
    await tester.enterText(_k('question_text_itx_q_lab_q_range'), '30 – 400');
    await tester.pump();
    expect(submit().onPressed, isNotNull);
    await tester.tap(_k('question_submit_itx_q_lab'));
    await tester.pump();
    await tester.pump();
    expect(api.answers.single.$2['values'], {'q_range': '30 – 400'});
    expect(_k('question_answered_itx_q_lab'), findsOneWidget);
    expect(find.text('30 – 400'), findsOneWidget);
    expect(find.text('أجبت'), findsOneWidget);
    expect(_k('question_submit_itx_q_lab'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a group: one card, progress, draft kept across a rebuild, '
      'one submit', (tester) async {
    await attach(tester);
    ix.ingest(_presented(_view('group_single_multiple')));
    await tester.pumpWidget(
      _app(card('itx_q_order'), locale: const Locale('en')),
    );
    expect(find.text('0 of 3 answered'), findsOneWidget);
    expect(find.text('Send answers'), findsOneWidget);
    await tester.tap(_k('question_option_itx_q_order_q_size_large'));
    await tester.pump();
    await tester.tap(_k('question_option_itx_q_order_q_remove_no_onion'));
    await tester.pump();
    expect(find.text('2 of 3 answered'), findsOneWidget);
    expect(
      _k('question_draft_kept_itx_q_order'),
      findsNothing,
      reason: 'complete: every required question is answered',
    );
    // The card goes away (scrolled off) and comes back: the draft stays.
    await tester.pumpWidget(_app(const SizedBox()));
    await tester.pumpWidget(
      _app(card('itx_q_order'), locale: const Locale('en')),
    );
    expect(find.text('2 of 3 answered'), findsOneWidget);
    final submit = tester.widget<FilledButton>(
      _k('question_submit_itx_q_order'),
    );
    expect(submit.onPressed, isNotNull);
    final gate = Completer<InteractionView>();
    api.onAnswer = (_, _) => gate.future;
    await tester.tap(_k('question_submit_itx_q_order'));
    await tester.pump();
    expect(find.text('Sending…'), findsOneWidget);
    await tester.tap(_k('question_submit_itx_q_order'), warnIfMissed: false);
    await tester.pump();
    expect(api.answers, hasLength(1), reason: 'locked while sending');
    expect(api.answers.single.$2['values'], {
      'q_size': 'large',
      'q_remove': ['no_onion'],
    });
    final v = ix.interaction('itx_q_order')!.view;
    gate.complete(
      _accepted(v, InteractionAnswer.submit(v, {'q_size': 'large'})),
    );
    await tester.pump();
    await tester.pump();
    expect(_k('question_answered_itx_q_order'), findsOneWidget);
  });

  testWidgets('a network failure keeps the answer and offers retry with the '
      'same values', (tester) async {
    await attach(tester);
    ix.ingest(_presented(_view('single_text_escape')));
    api.onAnswer = (_, _) async =>
        throw const NetworkException(NexaErrorCode.networkOffline, 'offline');
    await tester.pumpWidget(_app(card('itx_q_lab')));
    await tester.tap(_k('question_toggle_itx_q_lab_not_printed'));
    await tester.pump();
    await tester.tap(_k('question_submit_itx_q_lab'));
    await tester.pump();
    await tester.pump();
    expect(_k('question_failed_itx_q_lab'), findsOneWidget);
    api.onAnswer = (id, a) async => _accepted(ix.interaction(id)!.view, a);
    await tester.tap(_k('question_retry_itx_q_lab'));
    await tester.pump();
    await tester.pump();
    expect(api.answers, hasLength(2));
    expect(api.answers[0].$2, api.answers[1].$2);
    expect(find.text('غير مطبوع في الورقة'), findsOneWidget);
  });

  testWidgets('states: invalid field marked, choice withdrawn, skipped, '
      'expired, answered by voice', (tester) async {
    await attach(tester);
    ix.ingest(_presented(_view('group_single_multiple')));
    api.onAnswer = (_, _) async => throw const StarSphereInteractionException(
      code: 'invalid_values',
      status: 422,
      issues: [
        InteractionIssue(field: 'q_size', code: 'option_unavailable'),
        InteractionIssue(field: 'q_note', code: 'too_long'),
      ],
    );
    await tester.pumpWidget(_app(card('itx_q_order')));
    await tester.tap(_k('question_option_itx_q_order_q_size_family'));
    await tester.pump();
    await tester.tap(_k('question_submit_itx_q_order'));
    await tester.pump();
    await tester.pump();
    expect(_k('question_gone_itx_q_order_family'), findsOneWidget);
    expect(find.text('«عائلي» لم يعد متاحًا. اختر غيره.'), findsOneWidget);
    expect(_k('question_option_itx_q_order_q_size_family'), findsNothing);
    expect(_k('question_issue_itx_q_order_q_note'), findsOneWidget);

    ix.ingest(_presented(_view('single_text_escape')));
    ix.ingest(_updated('itx_q_lab', 'cancelled', reason: 'user_cancelled'));
    await tester.pumpWidget(_app(card('itx_q_lab')));
    expect(find.text('تخطّيته'), findsOneWidget);
    expect(_k('question_submit_itx_q_lab'), findsNothing);

    ix.ingest(_presented(_view('alone_single')));
    ix.ingest(_updated('itx_q_people', 'expired', reason: 'expired'));
    await tester.pumpWidget(_app(card('itx_q_people')));
    expect(find.text('انتهت المهلة'), findsOneWidget);

    ix.ingest(_presented(_view('alone_single', id: 'itx_q_voice')));
    ix.ingest(
      _updated(
        'itx_q_voice',
        'presented',
        approvedVia: 'voice',
        outcome: {
          'answered': {
            'via': 'voice',
            'values': {'q_people': 'p2'},
          },
        },
      ),
    );
    await tester.pumpWidget(_app(card('itx_q_voice')));
    expect(find.text('بالصوت'), findsOneWidget);
    expect(find.text('شخصان'), findsOneWidget);
  });

  testWidgets('an assistant question names the host\'s assistant', (
    tester,
  ) async {
    await attach(tester);
    ix.ingest(_presented(_view('alone_single')));
    await tester.pumpWidget(_app(card('itx_q_people')));
    expect(find.text('سؤال من أمير'), findsOneWidget);
    expect(
      _k('question_type_hint_itx_q_people'),
      findsNothing,
      reason: 'choices only: typing cannot answer them',
    );
  });

  testWidgets('in a call: choices numbered for voice; the card changes only '
      'with the platform', (tester) async {
    await attach(tester);
    ix.ingest(_presented({..._view('alone_single'), 'answerable': <String>[]}));
    await tester.pumpWidget(_app(card('itx_q_people', inCall: true)));
    expect(find.text('قل الرقم أو الاسم، أو اضغط'), findsOneWidget);
    for (final n in ['1', '2', '3', '4']) {
      expect(find.text(n), findsOneWidget);
    }
    expect(
      _k('question_submit_itx_q_people'),
      findsNothing,
      reason: 'display only when the call answers by voice',
    );
    expect(find.bySemanticsLabel(RegExp('الخيار 2')), findsOneWidget);
    // Voice won the race: resolved once from the event.
    ix.ingest(
      _updated(
        'itx_q_people',
        'presented',
        approvedVia: 'voice',
        outcome: {
          'answered': {
            'via': 'voice',
            'values': {'q_people': 'p3_4'},
          },
        },
      ),
    );
    await tester.pump();
    expect(_k('question_answered_itx_q_people'), findsOneWidget);
    expect(find.text('3 إلى 4'), findsOneWidget);
  });

  for (final (name, skin) in [
    ('Glass', StarSphereSkin.glassDark),
    ('Pastel', StarSphereSkin.pastelLight),
  ]) {
    testWidgets('$name, RTL, 2x text: the group wraps without overflow; '
        'actions ≥ 44', (tester) async {
      tester.view.physicalSize = const Size(360 * 3, 800 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await attach(tester);
      ix.ingest(_presented(_view('group_single_multiple')));
      await tester.pumpWidget(
        _app(card('itx_q_order'), textScale: 2, skin: skin),
      );
      expect(tester.takeException(), isNull);
      for (final k in [
        'question_submit_itx_q_order',
        'question_skip_itx_q_order',
        'question_option_itx_q_order_q_size_large',
        'question_option_itx_q_order_q_remove_no_onion',
      ]) {
        expect(
          tester.getSize(_k(k)).height,
          greaterThanOrEqualTo(44),
          reason: k,
        );
      }
    });
  }

  for (final fromCall in [false, true]) {
    testWidgets('the Active Interaction Surface${fromCall ? ' of a call' : ''}'
        ' shows the question once, answerable only from the view', (
      tester,
    ) async {
      final c = StarSphereInteractionController(
        api: api,
        presentArmingDelay: Duration.zero,
        fromCall: fromCall,
      );
      addTearDown(c.dispose);
      await tester.runAsync(
        () => c.attachSession(_sid, grantedTokens: _granted),
      );
      final active = StarSphereActiveInteractionController(c);
      addTearDown(active.dispose);
      c.ingest(
        _presented({
          ..._view('alone_single'),
          // A call's tool session answers by voice: display only.
          if (fromCall) 'answerable': <String>[],
        }),
      );
      expect(active.activeId, 'itx_q_people');
      expect(
        starSphereDetentFor(c.interaction('itx_q_people')!.view),
        StarSphereSurfaceDetent.sheet,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: const [StarSphereSkin.pastelLight]),
          localizationsDelegates: NexaLocale.delegates,
          supportedLocales: NexaLocale.supported,
          locale: const Locale('ar'),
          home: Scaffold(
            body: StarSphereInteractionHost(
              active: active,
              fromCall: fromCall,
              dockedHeight: 440,
              overlayHeight: 560,
              builder: (context, docked) => Column(
                children: [
                  const Expanded(child: SizedBox()),
                  ?docked,
                ],
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
      expect(find.byType(StarSphereQuestionCard), findsOneWidget);
      expect(_k('question_card_itx_q_people'), findsOneWidget);
      expect(
        _k('question_submit_itx_q_people'),
        fromCall ? findsNothing : findsOneWidget,
      );
      if (fromCall) {
        expect(find.text('قل الرقم أو الاسم، أو اضغط'), findsOneWidget);
      }
      // Answered (by voice in the call): the surface lets it go.
      c.ingest(
        _updated(
          'itx_q_people',
          'presented',
          outcome: {
            'answered': {
              'via': 'voice',
              'values': {'q_people': 'p1'},
            },
          },
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(active.activeId, isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });
  }

  testWidgets('a dev fixture outlives a session attach (SIMULATED)', (
    tester,
  ) async {
    final id = const StarSphereQuestionFixtures(
      enabled: true,
    ).present(ix, StarSphereQuestionFixture.labRange)!;
    await attach(tester);
    expect(ix.openQuestions.single.id, id);
    ix.sessionEnded();
    expect(ix.openQuestions.single.id, id);
  });

  group('chat', () {
    late StarSphereClient client;
    tearDown(() async => client.dispose());

    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      client = await initMockClient();
      await ix.attachSession(_sid, grantedTokens: _granted);
      final base = client.chatView() as NexaChatView;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: NexaLocale.delegates,
          supportedLocales: NexaLocale.supported,
          home: Scaffold(
            body: NexaChatView(
              createBloc: base.createBloc,
              settings: base.settings,
              media: base.media,
              toolCalls: base.toolCalls,
              interactions: ix,
              inlineInteractions: true,
            ),
          ),
        ),
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('an unrelated message is not an answer; the strip says a '
        'question waits, ties the composer, and the typed text answers it '
        'through the interaction route', (tester) async {
      await open(tester);
      ix.ingest(_presented(_view('single_text_escape')));
      await settle(tester);
      expect(_k('question_card_itx_q_lab'), findsOneWidget);
      expect(_k('question_waiting_strip'), findsNothing);

      await tester.enterText(
        _k('nexa_composer_field'),
        'when is a fasting test best?',
      );
      await tester.pump();
      await tester.tap(_k('nexa_composer_send'));
      await settle(tester);
      expect(api.answers, isEmpty, reason: 'an ordinary message');
      expect(_k('question_waiting_strip'), findsOneWidget);

      await tester.tap(_k('question_waiting_strip'));
      await settle(tester);
      expect(_k('question_reply_bar'), findsOneWidget);
      api.onAnswer = (id, a) async => _accepted(ix.interaction(id)!.view, a);
      await tester.enterText(_k('nexa_composer_field'), 'From 30 to 400');
      await tester.pump();
      await tester.tap(_k('nexa_composer_send'));
      await settle(tester);
      expect(api.answers.single.$2, {
        'action': 'submit',
        'revision': 1,
        'values': {'q_range': 'From 30 to 400'},
      });
      expect(_k('question_reply_bar'), findsNothing);
      expect(_k('question_waiting_strip'), findsNothing);
      expect(_k('question_answered_itx_q_lab'), findsOneWidget);
    });

    testWidgets('the card\'s hint ties the composer; ✕ unties it', (
      tester,
    ) async {
      await open(tester);
      ix.ingest(_presented(_view('single_text_escape')));
      await settle(tester);
      await tester.tap(_k('question_type_hint_itx_q_lab'));
      await settle(tester);
      expect(_k('question_reply_bar'), findsOneWidget);
      await tester.tap(_k('question_untie'));
      await settle(tester);
      expect(_k('question_reply_bar'), findsNothing);
      expect(ix.composerTie.value, isNull);
    });

    testWidgets('a dev fixture shows in the chat (SIMULATED)', (tester) async {
      await open(tester);
      const StarSphereQuestionFixtures(
        enabled: true,
        answerDelay: Duration.zero,
      ).present(ix, StarSphereQuestionFixture.restaurantGroup);
      await settle(tester);
      expect(find.byType(StarSphereQuestionCard), findsOneWidget);
    });
  });
}
