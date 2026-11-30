// Functional interaction states (design "Review lifecycle states", "Result
// & list states", "Placing & outcome", "Cart review & edit", "Checkout"):
// a running action cannot be hidden, failed / unknown outcomes stay until
// read, local expiry closes the review, a material revision raises one
// notice, offline disables every answer (re-read on reconnect), and a
// pending interaction shows a skeleton.
import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

const _sid = 'ses_1';
const _granted = {
  'interactions',
  'interactions.proposal/1',
  'interactions.form/1',
  'interactions.cards/1',
};

final class _Api implements StarSphereInteractionApi {
  final Map<String, InteractionView> views = {};
  List<InteractionView> open = const [];
  int openCalls = 0;
  final List<String> reads = [];
  final List<(String, InteractionAnswer)> answers = [];
  Object? failOpen;
  Future<InteractionView> Function(String id, InteractionAnswer a)? onAnswer;

  @override
  Future<List<InteractionView>> openInteractions(String sessionId) async {
    openCalls++;
    final f = failOpen;
    if (f != null) throw f;
    return open;
  }

  @override
  Future<InteractionView> interaction(String sessionId, String id) async {
    reads.add(id);
    final v = views[id];
    if (v == null) {
      throw const StarSphereInteractionException(code: 'interaction_not_found');
    }
    return v;
  }

  @override
  Future<InteractionView> answerInteraction(
    String sessionId,
    String interactionId,
    InteractionAnswer answer,
  ) {
    answers.add((interactionId, answer));
    return onAnswer!(interactionId, answer);
  }
}

Map<String, Object?> _proposalDoc({
  String total = '21600',
  String summary = 'Order 3 items.',
  Map<String, Object?>? form,
}) => {
  'schema': 'interaction/v1',
  'kind': 'proposal',
  'title': {'en': 'Order'},
  'summary': {'en': summary},
  'risk': 'normal',
  'lines': [
    {
      'id': 'l1',
      'label': {'en': 'Line 1'},
      'quantity': 1,
    },
  ],
  'totals': [
    {
      'label': {'en': 'Total'},
      'amount': {'amount': total, 'currency': 'IQD'},
    },
  ],
  'form': ?form,
};

const _noteForm = <String, Object?>{
  'schema': 'interaction/v1',
  'kind': 'form',
  'fields': [
    {
      'id': 'note',
      'type': 'text',
      'label': {'en': 'Note'},
    },
  ],
};

Map<String, Object?> _cardsDoc({String layout = 'list'}) => {
  'schema': 'interaction/v1',
  'kind': 'cards',
  'layout': layout,
  'title': {'en': 'Results'},
  'items': [
    {
      'id': 'i1',
      'title': {'en': 'Item 1'},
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
  String kind = 'proposal',
  String state = 'presented',
  int revision = 1,
  Map<String, Object?>? document,
  bool noDocument = false,
  DateTime? expiresAt,
  List<String>? answerable,
  String? supersedes,
  Map<String, Object?>? outcome,
  String toolCallId = 'tc_1',
}) => {
  'interaction_id': id,
  'tool_call_id': toolCallId,
  'revision': revision,
  'kind': kind,
  'state': state,
  'requires_tap': false,
  'payload_version': kind == 'proposal' ? 'pv_$revision' : null,
  'answerable':
      answerable ??
      (state == 'pending'
          ? <String>[]
          : kind == 'cards'
          ? ['select']
          : ['approve', 'reject', 'cancel', 'edit']),
  if (!noDocument)
    'document': document ?? (kind == 'cards' ? _cardsDoc() : _proposalDoc()),
  'confirmation': {'ui': true, 'voice': false},
  'expires_at': ?expiresAt?.toIso8601String(),
  'supersedes': ?supersedes,
  'outcome': ?outcome,
};

int _seq = 0;

ConversationEvent _presented(String id, {DateTime? at, Object? view}) =>
    ConversationEvent.tryParse({
      'type': 'interaction_presented',
      'event_id': 'evt_${++_seq}',
      'session_id': _sid,
      'sequence': _seq,
      'occurred_at': (at ?? clock.now().toUtc()).toIso8601String(),
      ...(view ?? _viewJson(id)) as Map<String, Object?>,
    })!;

ConversationEvent _updated(
  String id,
  String state, {
  Map<String, Object?>? outcome,
  List<String>? answerable,
}) => ConversationEvent.tryParse({
  'type': 'interaction_updated',
  'event_id': 'evt_${++_seq}',
  'session_id': _sid,
  'sequence': _seq,
  'occurred_at': clock.now().toUtc().toIso8601String(),
  'interaction_id': id,
  'tool_call_id': 'tc_1',
  'revision': 1,
  'state': state,
  'outcome': ?outcome,
  'answerable': ?answerable,
})!;

InteractionView _view(String id, {String state = 'presented', int rev = 1}) =>
    InteractionView.tryParse(_viewJson(id, state: state, revision: rev))!;

Widget _app(Widget child, {bool reduceMotion = false}) => MaterialApp(
  localizationsDelegates: NexaLocale.delegates,
  supportedLocales: NexaLocale.supported,
  locale: const Locale('en'),
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: Scaffold(body: child),
    ),
  ),
);

Widget _host(StarSphereActiveInteractionController active) =>
    StarSphereInteractionHost(
      active: active,
      dockedHeight: 600,
      overlayHeight: 700,
      builder: (context, docked) => Column(
        children: [
          const Expanded(child: SizedBox.expand(key: Key('history'))),
          ?docked,
        ],
      ),
    );

void main() {
  late _Api api;
  late StarSphereInteractionController ix;

  setUp(() {
    _seq = 0;
    api = _Api();
  });

  // ------------------------------------------------------------ unit

  group('active controller', () {
    late StarSphereActiveInteractionController active;

    Future<void> start({ValueNotifier<bool>? online}) async {
      ix = StarSphereInteractionController(
        api: api,
        presentArmingDelay: Duration.zero,
      );
      await ix.attachSession(_sid, grantedTokens: _granted);
      active = StarSphereActiveInteractionController(ix, online: online);
    }

    tearDown(() {
      active.dispose();
      ix.dispose();
    });

    test('approved / executing: locked, minimise does nothing', () {
      fakeAsync((async) {
        start();
        async.flushMicrotasks();
        ix.ingest(_presented('itx_P1'));
        expect(active.locked, isFalse);
        ix.ingest(_updated('itx_P1', 'approved'));
        expect(active.locked, isTrue);
        active.minimise();
        expect(active.minimised, isFalse);
        expect(active.activeId, 'itx_P1');
        ix.ingest(_updated('itx_P1', 'executing'));
        active.minimise();
        expect(active.minimised, isFalse);
        // Succeeded: unlocked, holds 1.2 s, then folds to its chip.
        ix.ingest(_updated('itx_P1', 'succeeded'));
        expect(active.locked, isFalse);
        async.elapse(const Duration(milliseconds: 1250));
        expect(active.activeId, isNull);
      });
    });

    test('failed: never auto-closes; "back" sends it to its chip', () {
      fakeAsync((async) {
        start();
        async.flushMicrotasks();
        ix
          ..ingest(_presented('itx_P1'))
          ..ingest(_updated('itx_P1', 'approved'))
          ..ingest(_updated('itx_P1', 'failed'));
        async.elapse(const Duration(seconds: 30));
        expect(active.activeId, 'itx_P1');
        // Its chip is not "open": a tap shows the snapshot.
        expect(active.isOpen('itx_P1'), isFalse);
        active.minimise();
        expect(active.activeId, isNull);
        expect(ix.interaction('itx_P1')!.view.state, InteractionState.failed);
      });
    });

    test('an old failed review never claims the surface', () {
      fakeAsync((async) {
        start();
        async.flushMicrotasks();
        ix.ingest(
          _presented('itx_P1', view: _viewJson('itx_P1', state: 'failed')),
        );
        expect(active.activeId, isNull);
      });
    });

    test('local expiry: unanswerable at zero, closes after the hold; the '
        'server event stays authoritative', () {
      fakeAsync((async) {
        start();
        async.flushMicrotasks();
        final now = clock.now().toUtc();
        ix.ingest(
          _presented(
            'itx_P1',
            at: now,
            view: _viewJson(
              'itx_P1',
              expiresAt: now.add(const Duration(seconds: 5)),
            ),
          ),
        );
        expect(
          ix.interaction('itx_P1')!.canAnswer(InteractionAction.approve),
          isTrue,
        );
        async.elapse(const Duration(seconds: 5));
        final e = ix.interaction('itx_P1')!;
        expect(e.isExpired(), isTrue);
        expect(e.canAnswer(InteractionAction.approve), isFalse);
        expect(active.activeId, 'itx_P1', reason: 'shows "expired" a moment');
        async.elapse(const Duration(milliseconds: 1300));
        expect(active.activeId, isNull);
        expect(active.isOpen('itx_P1'), isFalse);
        ix.ingest(_updated('itx_P1', 'expired'));
        expect(ix.interaction('itx_P1')!.view.state, InteractionState.expired);
        expect(active.activeId, isNull);
      });
    });

    test('offline: every answer is refused, nothing is queued; reconnect '
        're-reads, then answers come back armed', () {
      fakeAsync((async) {
        final online = ValueNotifier(false);
        ix = StarSphereInteractionController(
          api: api,
          presentArmingDelay: const Duration(milliseconds: 500),
        );
        ix.attachSession(_sid, grantedTokens: _granted);
        async.flushMicrotasks();
        active = StarSphereActiveInteractionController(ix, online: online);
        expect(ix.offline, isTrue);
        ix.ingest(_presented('itx_P1'));
        ix.ingest(_presented('itx_P2', view: _viewJson('itx_P2')));
        async.elapse(const Duration(seconds: 1));
        api.onAnswer = (_, _) async => _view('itx_P1', state: 'approved');
        StarSphereAnswerResult? r;
        ix.approve('itx_P1').then((v) => r = v);
        async.flushMicrotasks();
        expect(r!.status, StarSphereAnswerStatus.notAllowed);
        expect(r!.code, 'offline');
        expect(api.answers, isEmpty);

        // Back: P1 still open (listed), P2 closed meanwhile (read by id).
        final opens = api.openCalls;
        api.open = [_view('itx_P1')];
        api.views['itx_P2'] = _view('itx_P2', state: 'cancelled');
        online.value = true;
        expect(ix.resyncing, isTrue);
        expect(ix.answersAvailable, isFalse);
        async.flushMicrotasks();
        expect(api.openCalls, opens + 1);
        expect(api.reads, contains('itx_P2'));
        expect(
          ix.interaction('itx_P2')!.view.state,
          InteractionState.cancelled,
        );
        expect(ix.answersAvailable, isTrue);
        // Confirm is re-armed, never pre-armed.
        expect(
          ix.interaction('itx_P1')!.canAnswer(InteractionAction.approve),
          isFalse,
        );
        async.elapse(const Duration(milliseconds: 600));
        expect(
          ix.interaction('itx_P1')!.canAnswer(InteractionAction.approve),
          isTrue,
        );
        // Nothing was sent on its own.
        expect(api.answers, isEmpty);
      });
    });

    test('a failed re-read keeps answers off and is tried again', () {
      fakeAsync((async) {
        final online = ValueNotifier(true);
        start(online: online);
        async.flushMicrotasks();
        ix.ingest(_presented('itx_P1'));
        online.value = false;
        expect(ix.offline, isTrue);
        api.failOpen = const NetworkException(
          NexaErrorCode.networkOffline,
          'down',
        );
        online.value = true;
        async.flushMicrotasks();
        expect(ix.answersAvailable, isFalse);
        api
          ..failOpen = null
          ..open = [_view('itx_P1')];
        async.elapse(const Duration(seconds: 3));
        expect(ix.answersAvailable, isTrue);
      });
    });

    test('two views on one controller: the older source is followed again '
        'when the newer goes away', () {
      fakeAsync((async) {
        final first = ValueNotifier(true);
        start(online: first);
        async.flushMicrotasks();
        final second = ValueNotifier(true);
        final other = StarSphereActiveInteractionController(ix, online: second);
        other.dispose();
        async.flushMicrotasks();
        first.value = false;
        async.flushMicrotasks();
        expect(ix.offline, isTrue, reason: 'still follows the first view');
      });
    });

    test('unbinding (the chat view went away) behaves as connected', () {
      fakeAsync((async) {
        final online = ValueNotifier(false);
        start(online: online);
        async.flushMicrotasks();
        expect(ix.offline, isTrue);
        active.dispose();
        async.flushMicrotasks();
        expect(ix.offline, isFalse);
        expect(ix.answersAvailable, isTrue);
        active = StarSphereActiveInteractionController(ix);
      });
    });
  });

  group('values-changed notice', () {
    setUp(() async {
      ix = StarSphereInteractionController(
        api: api,
        presentArmingDelay: Duration.zero,
      );
      await ix.attachSession(_sid, grantedTokens: _granted);
    });
    tearDown(() => ix.dispose());

    test('raised once for the revision that changed values', () {
      ix.ingest(_presented('itx_P1'));
      expect(ix.interaction('itx_P1')!.valuesChanged, isFalse);
      ix.ingest(
        _presented(
          'itx_P1',
          view: _viewJson(
            'itx_P1',
            revision: 2,
            document: _proposalDoc(total: '25000'),
          ),
        ),
      );
      expect(ix.interaction('itx_P1')!.valuesChanged, isTrue);
      expect(ix.interaction('itx_P1')!.reviewUpdated, isFalse);
      // A newer revision that changes nothing does not repeat it.
      ix.ingest(
        _presented(
          'itx_P1',
          view: _viewJson(
            'itx_P1',
            revision: 3,
            document: _proposalDoc(total: '25000'),
          ),
        ),
      );
      expect(ix.interaction('itx_P1')!.valuesChanged, isFalse);
      // A plain re-read of the same revision changes nothing either.
      ix.ingest(
        _presented(
          'itx_P1',
          view: _viewJson(
            'itx_P1',
            revision: 3,
            document: _proposalDoc(total: '25000', summary: 'Other'),
          ),
        ),
      );
      expect(ix.interaction('itx_P1')!.valuesChanged, isFalse);
    });

    test(
      "the user's own edit: notice when values changed, none when not",
      () async {
        ix.ingest(
          _presented(
            'itx_P1',
            view: _viewJson('itx_P1', document: _proposalDoc(form: _noteForm)),
          ),
        );
        api.onAnswer = (_, _) async => InteractionView.tryParse(
          _viewJson(
            'itx_P2',
            revision: 2,
            supersedes: 'itx_P1',
            document: _proposalDoc(total: '30000', form: _noteForm),
          ),
        )!;
        final r = await ix.edit('itx_P1', const {});
        expect(r.ok, isTrue, reason: '${r.code}');
        final b = ix.interaction('itx_P2')!;
        expect(b.valuesChanged, isTrue);
        expect(b.reviewUpdated, isFalse, reason: 'own edit: no safety notice');
        expect(b.isArming(), isFalse);

        api.onAnswer = (_, _) async => InteractionView.tryParse(
          _viewJson(
            'itx_P3',
            revision: 3,
            supersedes: 'itx_P2',
            document: _proposalDoc(total: '30000', form: _noteForm),
          ),
        )!;
        await ix.edit('itx_P2', const {});
        expect(ix.interaction('itx_P3')!.valuesChanged, isFalse);
      },
    );

    test('titles and labels are not material', () {
      final a = InteractionDocument.parse(_proposalDoc());
      final b = InteractionDocument.parse(
        _proposalDoc()..['title'] = {'en': 'Renamed'},
      );
      expect(starSphereValuesDiffer(a, b), isFalse);
      final c = InteractionDocument.parse(_proposalDoc(summary: 'New'));
      expect(starSphereValuesDiffer(a, c), isTrue);
    });
  });

  // ---------------------------------------------------------- widgets

  group('surface', () {
    late StarSphereActiveInteractionController active;
    late ValueNotifier<bool> online;

    Future<void> mount(
      WidgetTester tester, {
      bool connected = true,
      bool reduceMotion = false,
      Duration arming = Duration.zero,
    }) async {
      online = ValueNotifier(connected);
      ix = StarSphereInteractionController(
        api: api,
        presentArmingDelay: arming,
      );
      await tester.runAsync(
        () => ix.attachSession(_sid, grantedTokens: _granted),
      );
      active = StarSphereActiveInteractionController(ix, online: online);
      addTearDown(() {
        active.dispose();
        ix.dispose();
      });
      await tester.pumpWidget(_app(_host(active), reduceMotion: reduceMotion));
    }

    Finder byKey(String k) => find.byKey(Key(k));

    testWidgets('executing: a compact strip above the composer (progress, '
        'no ✕, no scrim); back and swipes cannot hide it', (tester) async {
      await mount(tester);
      ix.ingest(_presented('itx_P1'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(byKey('ix_surface_close'), findsOneWidget);
      expect(byKey('ix_scrim'), findsOneWidget);
      ix.ingest(_updated('itx_P1', 'approved'));
      ix.ingest(_updated('itx_P1', 'executing'));
      await tester.pump(const Duration(milliseconds: 400));
      // Design "Executing": the user can keep chatting. The review is a
      // docked strip; the full review stays mounted offstage.
      expect(byKey('ix_executing_strip_itx_P1'), findsOneWidget);
      expect(find.text('Working on it…'), findsOneWidget);
      expect(byKey('ix_confirm_itx_P1'), findsNothing);
      expect(byKey('ix_surface_close'), findsNothing);
      expect(byKey('ix_scrim'), findsNothing);
      expect(active.locked, isTrue);
      // Docked above the composer area, below the history.
      expect(
        tester.getRect(byKey('ix_executing_strip_itx_P1')).top,
        greaterThanOrEqualTo(tester.getRect(byKey('history')).bottom),
      );
      // Nothing hides it: minimise is refused while it runs.
      active.minimise();
      await tester.pump(const Duration(milliseconds: 400));
      expect(active.minimised, isFalse);
      await tester.fling(
        byKey('ix_executing_strip_itx_P1'),
        const Offset(0, 300),
        900,
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(active.minimised, isFalse);
      expect(byKey('ix_executing_strip_itx_P1'), findsOneWidget);
    });

    testWidgets('executing: the outcome opens the review again', (
      tester,
    ) async {
      await mount(tester);
      ix
        ..ingest(_presented('itx_P1'))
        ..ingest(_updated('itx_P1', 'executing'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(byKey('ix_executing_strip_itx_P1'), findsOneWidget);
      ix.ingest(
        _updated('itx_P1', 'succeeded', outcome: {'status': 'succeeded'}),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(byKey('ix_executing_strip_itx_P1'), findsNothing);
      expect(byKey('ix_scrim'), findsOneWidget);
      expect(active.detent, StarSphereSurfaceDetent.sheet);
      // Then it folds into its chip after the success hold.
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 400));
      expect(active.activeId, isNull);
    });

    testWidgets('executing under reduced motion: a static progress strip', (
      tester,
    ) async {
      await mount(tester, reduceMotion: true);
      ix
        ..ingest(_presented('itx_P1'))
        ..ingest(_updated('itx_P1', 'executing'));
      await tester.pumpAndSettle();
      expect(byKey('ix_executing_strip_itx_P1'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('failed: reason + "Back to conversation"; never auto-closes', (
      tester,
    ) async {
      await mount(tester);
      ix
        ..ingest(_presented('itx_P1'))
        ..ingest(_updated('itx_P1', 'executing'));
      await tester.pump(const Duration(milliseconds: 400));
      ix.ingest(
        _updated(
          'itx_P1',
          'failed',
          outcome: {
            'status': 'failed',
            'message': {'en': 'The shop declined the order.'},
          },
        ),
      );
      await tester.pump(const Duration(seconds: 10));
      // The review rises again from the executing strip.
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('The shop declined the order.'), findsOneWidget);
      expect(byKey('ix_failed_generic_itx_P1'), findsNothing);
      expect(byKey('ix_back_itx_P1'), findsOneWidget);
      await tester.tap(byKey('ix_back_itx_P1'));
      await tester.pump(const Duration(milliseconds: 400));
      // The close (220 ms slide) runs from the next frame.
      await tester.pump(const Duration(milliseconds: 400));
      expect(byKey('ix_surface'), findsNothing);
      expect(active.activeId, isNull);
    });

    testWidgets('failed without a reason: the state line says it once', (
      tester,
    ) async {
      await mount(tester);
      ix
        ..ingest(_presented('itx_P1'))
        ..ingest(_updated('itx_P1', 'approved'));
      await tester.pump(const Duration(milliseconds: 400));
      ix.ingest(_updated('itx_P1', 'failed'));
      await tester.pump(const Duration(seconds: 3));
      expect(byKey('ix_state_label_itx_P1'), findsOneWidget);
      expect(byKey('ix_failed_generic_itx_P1'), findsNothing);
      expect(byKey('ix_back_itx_P1'), findsOneWidget);
    });

    testWidgets('outcome unknown: warning card and "Got it" in the body', (
      tester,
    ) async {
      await mount(tester);
      ix
        ..ingest(_presented('itx_P1'))
        ..ingest(_updated('itx_P1', 'approved'));
      await tester.pump(const Duration(milliseconds: 400));
      ix.ingest(_updated('itx_P1', 'outcome_unknown'));
      await tester.pump(const Duration(seconds: 10));
      // The review rises again from the executing strip.
      await tester.pump(const Duration(milliseconds: 400));
      expect(byKey('ix_unknown_itx_P1'), findsOneWidget);
      expect(
        find.text(
          "We couldn't confirm whether it went through. Don't try again "
          "until it's checked.",
        ),
        findsOneWidget,
      );
      await tester.tap(byKey('ix_ack_itx_P1'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(active.activeId, isNull);
    });

    testWidgets('expiring: warning tone under a minute, "Expired" at zero, '
        'then closes', (tester) async {
      await mount(tester);
      final now = clock.now().toUtc();
      ix.ingest(
        _presented(
          'itx_P1',
          at: now,
          view: _viewJson(
            'itx_P1',
            expiresAt: now.add(const Duration(seconds: 70)),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(byKey('ix_countdown_itx_P1'), findsOneWidget);
      expect(byKey('ix_countdown_soon_itx_P1'), findsNothing);
      await tester.pump(const Duration(seconds: 15));
      await tester.pump(const Duration(seconds: 1));
      expect(byKey('ix_countdown_soon_itx_P1'), findsOneWidget);
      // 70.4 s: expired 0.4 s ago, still shown (hold 1.2 s).
      await tester.pump(const Duration(seconds: 54));
      await tester.pump();
      expect(find.text('Expired'), findsWidgets);
      expect(
        tester.widget<FilledButton>(byKey('ix_confirm_itx_P1')).onPressed,
        isNull,
      );
      await tester.pump(const Duration(milliseconds: 1300));
      await tester.pump(const Duration(milliseconds: 400));
      expect(byKey('ix_surface'), findsNothing);
      expect(api.answers, isEmpty);
    });

    testWidgets('offline: banner, every action disabled; reconnect re-reads '
        'and re-arms', (tester) async {
      await mount(
        tester,
        connected: false,
        arming: const Duration(milliseconds: 500),
      );
      ix.ingest(_presented('itx_P1'));
      await tester.pump(const Duration(seconds: 1));
      expect(byKey('ix_surface_offline'), findsOneWidget);
      expect(
        find.text("Offline — actions come back when you're connected"),
        findsOneWidget,
      );
      FilledButton confirm() =>
          tester.widget<FilledButton>(byKey('ix_confirm_itx_P1'));
      expect(confirm().onPressed, isNull);
      expect(
        tester.widget<FilledButton>(byKey('ix_reject_itx_P1')).onPressed,
        isNull,
      );
      await tester.tap(byKey('ix_confirm_itx_P1'), warnIfMissed: false);
      expect(api.answers, isEmpty);

      api.open = [_view('itx_P1')];
      online.value = true;
      await tester.pump();
      await tester.pump();
      expect(byKey('ix_surface_offline'), findsNothing);
      expect(api.openCalls, greaterThanOrEqualTo(2));
      expect(confirm().onPressed, isNull, reason: 're-armed');
      await tester.pump(const Duration(milliseconds: 600));
      expect(confirm().onPressed, isNotNull);
      expect(api.answers, isEmpty);
    });

    testWidgets('offline: a list cannot be chosen from', (tester) async {
      await mount(tester, connected: false);
      ix.ingest(_presented('itx_C1', view: _viewJson('itx_C1', kind: 'cards')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(byKey('ix_surface_offline'), findsOneWidget);
      final choose = find.text('Choose');
      expect(choose, findsOneWidget);
      await tester.tap(choose, warnIfMissed: false);
      await tester.pump();
      expect(api.answers, isEmpty);
    });

    testWidgets('pending: a skeleton shaped like the layout, then the view', (
      tester,
    ) async {
      await mount(tester);
      ix.ingest(
        _presented(
          'itx_C1',
          view: _viewJson(
            'itx_C1',
            kind: 'cards',
            state: 'pending',
            document: _cardsDoc(layout: 'grid'),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(byKey('ix_skeleton_grid'), findsOneWidget);
      expect(find.bySemanticsLabel('Loading…'), findsWidgets);
      api.views['itx_C1'] = InteractionView.tryParse(
        _viewJson(
          'itx_C1',
          kind: 'cards',
          document: _cardsDoc(layout: 'grid'),
        ),
      )!;
      ix.ingest(_updated('itx_C1', 'presented'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(byKey('ix_skeleton_grid'), findsNothing);
      expect(find.text('Item 1'), findsOneWidget);
    });

    testWidgets('pending without a document: list rows; presented without '
        'one reads the view', (tester) async {
      await mount(tester, reduceMotion: true);
      ix.ingest(
        _presented(
          'itx_C1',
          view: _viewJson(
            'itx_C1',
            kind: 'cards',
            state: 'pending',
            noDocument: true,
          ),
        ),
      );
      // Static under reduced motion: it settles.
      await tester.pumpAndSettle();
      expect(byKey('ix_skeleton_list'), findsOneWidget);
      expect(byKey('ix_surface_title'), findsOneWidget);
      api.views['itx_C1'] = InteractionView.tryParse(
        _viewJson('itx_C1', kind: 'cards'),
      )!;
      ix.ingest(_updated('itx_C1', 'presented', answerable: ['select']));
      await tester.pumpAndSettle();
      expect(api.reads, contains('itx_C1'));
      expect(byKey('ix_skeleton_list'), findsNothing);
      expect(find.text('Item 1'), findsOneWidget);
    });

    testWidgets('pending review: a review-shaped skeleton', (tester) async {
      await mount(tester);
      ix.ingest(
        _presented('itx_P1', view: _viewJson('itx_P1', state: 'pending')),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(byKey('ix_skeleton_review'), findsOneWidget);
      expect(byKey('ix_confirm_itx_P1'), findsNothing);
    });

    testWidgets('a revision that changed values shows one subtle notice', (
      tester,
    ) async {
      await mount(tester);
      ix.ingest(_presented('itx_P1'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(byKey('ix_values_changed_itx_P1'), findsNothing);
      ix.ingest(
        _presented(
          'itx_P1',
          view: _viewJson(
            'itx_P1',
            revision: 2,
            document: _proposalDoc(total: '25000'),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(byKey('ix_values_changed_itx_P1'), findsOneWidget);
      expect(byKey('ix_review_updated_itx_P1'), findsNothing);
      ix.ingest(
        _presented(
          'itx_P1',
          view: _viewJson(
            'itx_P1',
            revision: 3,
            document: _proposalDoc(total: '25000'),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(byKey('ix_values_changed_itx_P1'), findsNothing);
    });
  });

  group('form', () {
    final form =
        InteractionDocument.parse({
              'schema': 'interaction/v1',
              'kind': 'form',
              'fields': [
                {
                  'id': 'qty',
                  'type': 'quantity',
                  'label': {'en': 'Line 1'},
                  'min': 0,
                  'max': 9,
                  'default': 2,
                },
                {
                  'id': 'note',
                  'type': 'text',
                  'label': {'en': 'Note'},
                },
              ],
            })
            as FormDocument;

    testWidgets('"Edited" pill on changed fields; submit becomes primary', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          SingleChildScrollView(
            child: StarSphereInteractionForm(form: form, onSubmit: (_) {}),
          ),
        ),
      );
      expect(find.byKey(const Key('ix_edited_qty')), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const Key('ix_form_submit')),
          matching: find.text('Update'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('ix_qty_inc_qty')));
      await tester.pump();
      expect(find.text('Edited: was 2'), findsOneWidget);
      expect(
        tester.widget(find.byKey(const Key('ix_form_submit'))),
        isA<FilledButton>(),
      );
      await tester.enterText(find.byKey(const Key('ix_input_note')), 'Hi');
      await tester.pump();
      expect(find.byKey(const Key('ix_edited_note')), findsOneWidget);
      expect(find.text('Edited'), findsOneWidget);
      // Back to the presented value: no pill.
      await tester.tap(find.byKey(const Key('ix_qty_dec_qty')));
      await tester.pump();
      expect(find.byKey(const Key('ix_edited_qty')), findsNothing);
    });

    testWidgets('Arabic submit copy is "حدّث"', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: NexaLocale.delegates,
          supportedLocales: NexaLocale.supported,
          locale: const Locale('ar'),
          home: Scaffold(
            body: StarSphereInteractionForm(form: form, onSubmit: (_) {}),
          ),
        ),
      );
      expect(find.text('حدّث'), findsOneWidget);
    });
  });
}
