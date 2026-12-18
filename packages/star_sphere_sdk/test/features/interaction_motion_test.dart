// Design "Checkout · focused review" (Focus takes the whole app screen)
// and "Transitions & motion": state outcomes of the motion, not pixel
// timing — Focus drawn in the root overlay keeps the same element, a list
// is resized by dragging (snap thresholds), Confirm shows its arming fill
// and is enabled only by the controller, a replaced list says so once.
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

const _sid = 'ses_motion';
const _granted = {
  'interactions',
  'interactions.proposal/1',
  'interactions.form/1',
  'interactions.cards/1',
};

final class _Api implements StarSphereInteractionApi {
  final Map<String, InteractionView> views = {};

  @override
  Future<List<InteractionView>> openInteractions(String sessionId) async =>
      const [];

  @override
  Future<InteractionView> interaction(String sessionId, String id) async =>
      views[id] ??
      (throw const StarSphereInteractionException(
        code: 'interaction_not_found',
      ));

  @override
  Future<InteractionView> answerInteraction(
    String sessionId,
    String interactionId,
    InteractionAnswer answer,
  ) async => throw const StarSphereInteractionException(code: 'not_allowed');
}

Map<String, Object?> _cardsDoc(int n, {String title = 'Results'}) => {
  'schema': 'interaction/v1',
  'kind': 'cards',
  'layout': 'list',
  'title': {'en': title},
  'items': [
    for (var i = 1; i <= n; i++)
      {
        'id': 'i$i',
        'title': {'en': '$title $i'},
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

Map<String, Object?> _proposalDoc({
  String total = '21600',
  bool form = false,
}) => {
  'schema': 'interaction/v1',
  'kind': 'proposal',
  'title': {'en': 'Order'},
  'summary': {'en': 'Order 3 items.'},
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
  if (form)
    'form': {
      'schema': 'interaction/v1',
      'kind': 'form',
      'fields': [
        {
          'id': 'note',
          'type': 'text',
          'label': {'en': 'Note'},
        },
      ],
    },
};

int _seq = 0;

ConversationEvent _event(String type, Map<String, Object?> fields) =>
    ConversationEvent.tryParse({
      'type': type,
      'event_id': 'evt_${++_seq}',
      'session_id': _sid,
      'sequence': _seq,
      'occurred_at': clock.now().toUtc().toIso8601String(),
      ...fields,
    })!;

ConversationEvent _presented(
  String id, {
  String kind = 'proposal',
  Map<String, Object?>? document,
  int revision = 1,
  String? supersedes,
  bool requiresTap = false,
  String state = 'presented',
  bool noDocument = false,
}) => _event('interaction_presented', {
  'interaction_id': id,
  'tool_call_id': 'tc_$id',
  'revision': revision,
  'kind': kind,
  'state': state,
  'requires_tap': requiresTap,
  'payload_version': kind == 'proposal' ? 'pv_$revision' : null,
  'answerable': state == 'pending'
      ? <String>[]
      : kind == 'cards'
      ? ['select']
      : ['approve', 'reject', 'cancel', 'edit'],
  if (!noDocument)
    'document': document ?? (kind == 'cards' ? _cardsDoc(6) : _proposalDoc()),
  'confirmation': {'ui': true, 'voice': false},
  'supersedes': ?supersedes,
});

ConversationEvent _updated(
  String id,
  String state, {
  String? reason,
  Map<String, Object?>? document,
  List<String>? answerable,
}) => _event('interaction_updated', {
  'interaction_id': id,
  'tool_call_id': 'tc_$id',
  'revision': 1,
  'state': state,
  'reason': ?reason,
  'document': ?document,
  'answerable': ?answerable,
});

void main() {
  // These tests describe the adaptive detents (Peek, drag-to-resize, the
  // call's 42 % list share); the full-viewport default has its own tests.
  setUp(
    () => StarSphereActiveInteractionController.defaultLayout =
        StarSphereSurfaceLayout.adaptive,
  );
  tearDown(
    () => StarSphereActiveInteractionController.defaultLayout =
        StarSphereSurfaceLayout.fullViewport,
  );
  late StarSphereInteractionController ix;
  late StarSphereActiveInteractionController active;
  late _Api api;

  setUp(() => _seq = 0);

  Future<void> mount(
    WidgetTester tester, {
    bool reduceMotion = false,
    Duration arming = Duration.zero,
  }) async {
    ix = StarSphereInteractionController(
      api: api = _Api(),
      presentArmingDelay: arming,
    );
    await tester.runAsync(
      () => ix.attachSession(_sid, grantedTokens: _granted),
    );
    active = StarSphereActiveInteractionController(ix);
    addTearDown(() {
      active.dispose();
      ix.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: NexaLocale.delegates,
        supportedLocales: NexaLocale.supported,
        locale: const Locale('en'),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: reduceMotion),
            child: Scaffold(
              // The host app's own app bar: Focus must cover it.
              appBar: AppBar(title: const Text('Host app')),
              body: LayoutBuilder(
                builder: (context, box) => StarSphereInteractionHost(
                  active: active,
                  dockedHeight: box.maxHeight - 72,
                  overlayHeight: box.maxHeight,
                  builder: (context, docked) => Column(
                    children: [
                      const Expanded(child: SizedBox.expand()),
                      ?docked,
                      const SizedBox(key: Key('composer'), height: 72),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Finder byKey(String k) => find.byKey(Key(k));

  group('Focus', () {
    testWidgets('covers the whole app screen (above the host app bar), '
        'keeps the same element: a draft survives minimise and restore', (
      tester,
    ) async {
      await mount(tester);
      ix.ingest(_presented('itx_F1', document: _proposalDoc(form: true)));
      await settle(tester);
      expect(active.detent, StarSphereSurfaceDetent.focus);
      expect(byKey('ix_focus_layer'), findsOneWidget);
      // Drawn over the host's app bar, from the top of the screen.
      final appBar = tester.getRect(find.byType(AppBar));
      expect(tester.getRect(byKey('ix_focus_layer')).top, 0);
      expect(tester.getRect(byKey('ix_surface')).top, lessThan(appBar.bottom));
      // Its own ⌄ app bar; a tap where the host's title is lands on Focus.
      expect(
        find.descendant(
          of: byKey('ix_surface_close'),
          matching: find.byIcon(Icons.keyboard_arrow_down_rounded),
        ),
        findsOneWidget,
      );
      final hits = tester
          .hitTestOnBinding(tester.getCenter(find.text('Host app')))
          .path
          .map((e) => e.target);
      expect(
        hits.whereType<RenderParagraph>().any(
          (p) => p.text.toPlainText() == 'Host app',
        ),
        isFalse,
      );

      final field = find.descendant(
        of: byKey('ix_field_note'),
        matching: find.byType(EditableText),
      );
      await tester.enterText(field, 'leave at the door');
      await settle(tester);
      final formState = tester.state(find.byType(StarSphereInteractionForm));

      // Back minimises (Focus is never dragged closed; back = ⌄).
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(active.minimised, isTrue);
      expect(byKey('ix_focus_layer'), findsNothing);
      expect(byKey('ix_surface_pill'), findsOneWidget);

      await tester.tap(byKey('ix_surface_pill'));
      await settle(tester);
      expect(byKey('ix_focus_layer'), findsOneWidget);
      expect(find.text('leave at the door'), findsOneWidget);
      expect(
        tester.state(find.byType(StarSphereInteractionForm)),
        same(formState),
        reason: 'the same element, not a rebuilt form',
      );
      // ⌄ minimises too; nothing was sent.
      await tester.tap(byKey('ix_surface_close'));
      await settle(tester);
      expect(active.minimised, isTrue);
      expect(ix.interaction('itx_F1')!.view.state, InteractionState.presented);
    });

    testWidgets('a swipe on the Focus header never closes it', (tester) async {
      await mount(tester);
      ix.ingest(_presented('itx_F2', document: _proposalDoc(form: true)));
      await settle(tester);
      await tester.fling(byKey('ix_surface_title'), const Offset(0, 400), 2000);
      await settle(tester);
      expect(active.minimised, isFalse);
      expect(byKey('ix_focus_layer'), findsOneWidget);
    });
  });

  testWidgets('hosts composed inside one another (a call around the chat) '
      'show one Focus over the app; focusOverApp: false keeps it in place', (
    tester,
  ) async {
    ix = StarSphereInteractionController(api: api = _Api());
    await tester.runAsync(
      () => ix.attachSession(_sid, grantedTokens: _granted),
    );
    final outer = StarSphereActiveInteractionController(ix);
    final inner = StarSphereActiveInteractionController(ix);
    addTearDown(() {
      outer.dispose();
      inner.dispose();
      ix.dispose();
    });
    Widget app({required bool overApp}) => MaterialApp(
      localizationsDelegates: NexaLocale.delegates,
      supportedLocales: NexaLocale.supported,
      locale: const Locale('en'),
      home: Scaffold(
        appBar: AppBar(title: const Text('Host app')),
        body: StarSphereInteractionHost(
          active: outer,
          fromCall: true,
          focusOverApp: overApp,
          dockedHeight: 400,
          overlayHeight: 480,
          builder: (context, callDocked) => StarSphereInteractionHost(
            active: inner,
            focusOverApp: overApp,
            dockedHeight: 400,
            overlayHeight: 480,
            builder: (context, docked) => Column(
              children: [
                const Expanded(child: SizedBox.expand()),
                ?callDocked,
                ?docked,
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(app(overApp: true));
    ix.ingest(_presented('itx_N1', document: _proposalDoc(form: true)));
    await settle(tester);
    expect(find.byKey(const Key('ix_focus_layer')), findsOneWidget);
    await tester.pumpWidget(app(overApp: false));
    await settle(tester);
    expect(find.byKey(const Key('ix_focus_layer')), findsNothing);
    expect(find.byKey(const Key('ix_surface')), findsNWidgets(2));
  });

  group('drag to resize (Peek ↔ Sheet)', () {
    Future<void> peek(WidgetTester tester, {bool reduceMotion = false}) async {
      await mount(tester, reduceMotion: reduceMotion);
      ix.ingest(_presented('itx_L1', kind: 'cards'));
      await settle(tester);
      expect(active.detent, StarSphereSurfaceDetent.peek);
    }

    testWidgets('follows the finger with the scrim tied to the drag; a short '
        'slow drag springs back to Peek', (tester) async {
      await peek(tester);
      final before = tester.getRect(byKey('ix_surface')).height;
      final g = await tester.startGesture(
        tester.getCenter(byKey('ix_surface_title')),
      );
      await g.moveBy(const Offset(0, -20));
      await g.moveBy(const Offset(0, -60));
      await tester.pump();
      // Following the finger: taller than Peek, drawn over the chat with a
      // partial scrim.
      expect(tester.getRect(byKey('ix_surface')).height, greaterThan(before));
      expect(byKey('ix_scrim'), findsOneWidget);
      final scrim = tester.widget<ColoredBox>(
        find.descendant(
          of: byKey('ix_scrim'),
          matching: find.byType(ColoredBox),
        ),
      );
      expect(scrim.color.a, greaterThan(0));
      expect(scrim.color.a, lessThan(0.36));
      await tester.pump(const Duration(milliseconds: 600));
      await g.up();
      await settle(tester);
      expect(active.expanded, isFalse);
      expect(active.detent, StarSphereSurfaceDetent.peek);
      expect(byKey('ix_scrim'), findsNothing);
    });

    testWidgets('a slow drag past half way settles in the Sheet', (
      tester,
    ) async {
      await peek(tester);
      await tester.timedDrag(
        byKey('ix_surface_title'),
        const Offset(0, -320),
        const Duration(seconds: 2),
      );
      await settle(tester);
      expect(active.expanded, isTrue);
      expect(active.detent, StarSphereSurfaceDetent.sheet);
    });

    testWidgets('a short fling faster than 800 px/s snaps to the next '
        'detent; a slower one does not', (tester) async {
      await peek(tester);
      await tester.fling(byKey('ix_surface_title'), const Offset(0, -90), 300);
      await settle(tester);
      expect(active.expanded, isFalse, reason: '300 px/s: back to Peek');
      await tester.fling(byKey('ix_surface_title'), const Offset(0, -90), 1500);
      await settle(tester);
      expect(active.expanded, isTrue, reason: '1500 px/s: up to the Sheet');
      // From the Sheet a fast fling down goes to Peek (the next detent),
      // not to the pill.
      await tester.fling(byKey('ix_surface_title'), const Offset(0, 90), 1500);
      await settle(tester);
      expect(active.expanded, isFalse);
      expect(active.minimised, isFalse);
      // From Peek a fast fling down minimises.
      await tester.fling(byKey('ix_surface_title'), const Offset(0, 90), 1500);
      await settle(tester);
      expect(active.minimised, isTrue);
      expect(ix.interaction('itx_L1')!.view.state, InteractionState.presented);
    });

    testWidgets('reduced motion: the release jumps to the detent', (
      tester,
    ) async {
      await peek(tester, reduceMotion: true);
      await tester.fling(byKey('ix_surface_title'), const Offset(0, -90), 1500);
      await tester.pump();
      expect(active.expanded, isTrue);
    });
  });

  group('Confirm arming fill', () {
    testWidgets('a fill shows while armed ("Confirm getting ready"); '
        'Confirm is enabled only when the hold ends', (tester) async {
      final semantics = tester.ensureSemantics();
      await mount(tester, arming: const Duration(milliseconds: 1500));
      ix.ingest(_presented('itx_A1'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 300));
      expect(byKey('ix_arming_itx_A1'), findsOneWidget);
      FilledButton confirm() =>
          tester.widget<FilledButton>(byKey('ix_confirm_itx_A1'));
      expect(confirm().onPressed, isNull);
      expect(find.bySemanticsLabel('Confirm getting ready'), findsOneWidget);
      semantics.dispose();
      // The label itself never changes.
      expect(
        find.descendant(
          of: byKey('ix_confirm_itx_A1'),
          matching: find.text('Confirm'),
        ),
        findsOneWidget,
      );
      await tester.pump(const Duration(milliseconds: 1200));
      expect(confirm().onPressed, isNotNull);
      await tester.pump();
      expect(byKey('ix_arming_itx_A1'), findsNothing);
    });

    testWidgets('reduced motion: no fill animation, the hold stays', (
      tester,
    ) async {
      await mount(
        tester,
        reduceMotion: true,
        arming: const Duration(milliseconds: 1500),
      );
      ix.ingest(_presented('itx_A2'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(byKey('ix_arming_itx_A2'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(byKey('ix_confirm_itx_A2')).onPressed,
        isNull,
      );
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pump();
      expect(
        tester.widget<FilledButton>(byKey('ix_confirm_itx_A2')).onPressed,
        isNotNull,
      );
    });
  });

  group('replace (new_cards)', () {
    testWidgets('the new list says once, for 3 s, that it replaced the '
        'previous one', (tester) async {
      await mount(tester);
      ix.ingest(_presented('itx_C1', kind: 'cards'));
      await settle(tester);
      expect(byKey('ix_replaced_notice_itx_C1'), findsNothing);
      ix
        ..ingest(
          _presented(
            'itx_C2',
            kind: 'cards',
            document: _cardsDoc(3, title: 'Menu'),
          ),
        )
        ..ingest(_updated('itx_C1', 'superseded', reason: 'new_cards'));
      await settle(tester);
      expect(active.activeId, 'itx_C2');
      expect(byKey('ix_replaced_notice_itx_C2'), findsOneWidget);
      expect(
        find.text('Replaced the previous list with this one'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 3));
      await settle(tester);
      expect(byKey('ix_replaced_notice_itx_C2'), findsNothing);
      // Minimised and back: not again.
      active.minimise();
      await settle(tester);
      active.restore();
      await settle(tester);
      expect(byKey('ix_replaced_notice_itx_C2'), findsNothing);
    });
  });

  group('replace (new_cards), platform order', () {
    testWidgets('the old list superseded first, the new one pending then '
        'presented: the notice still shows once', (tester) async {
      await mount(tester);
      ix.ingest(_presented('itx_D1', kind: 'cards'));
      await settle(tester);
      ix.ingest(_updated('itx_D1', 'superseded', reason: 'new_cards'));
      await tester.pump(const Duration(milliseconds: 50));
      ix.ingest(
        _presented('itx_D2', kind: 'cards', state: 'pending', noDocument: true),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(active.activeId, 'itx_D2', reason: 'a skeleton meanwhile');
      // Presented without a document: the SDK reads the view once.
      api.views['itx_D2'] = InteractionView.tryParse({
        'interaction_id': 'itx_D2',
        'tool_call_id': 'tc_itx_D2',
        'revision': 1,
        'kind': 'cards',
        'state': 'presented',
        'requires_tap': false,
        'answerable': ['select'],
        'document': _cardsDoc(3, title: 'Menu'),
        'confirmation': {'ui': true, 'voice': false},
      })!;
      ix.ingest(_updated('itx_D2', 'presented', answerable: ['select']));
      await settle(tester);
      expect(active.activeId, 'itx_D2');
      expect(byKey('ix_replaced_notice_itx_D2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('exits', () {
    for (final outcome in ['rejected', 'succeeded']) {
      testWidgets('a Focus review that closes ($outcome) while a list waits '
          'in Peek: the list docks, nothing overflows', (tester) async {
        await mount(tester);
        ix.ingest(_presented('itx_E1', kind: 'cards'));
        await settle(tester);
        ix.ingest(_presented('itx_E2', document: _proposalDoc(form: true)));
        await settle(tester);
        expect(active.activeId, 'itx_E2');
        expect(byKey('ix_focus_layer'), findsOneWidget);
        if (outcome == 'succeeded') {
          ix
            ..ingest(_updated('itx_E2', 'approved'))
            ..ingest(_updated('itx_E2', 'executing'));
          await settle(tester);
        }
        ix.ingest(_updated('itx_E2', outcome));
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          expect(tester.takeException(), isNull);
        }
        expect(active.activeId, 'itx_E1');
        expect(byKey('ix_focus_layer'), findsNothing);
        expect(byKey('ix_surface'), findsOneWidget);
      });
    }

    testWidgets('a review closing in Focus with nothing behind it plays its '
        'exit, then the surface is gone', (tester) async {
      await mount(tester);
      ix.ingest(_presented('itx_X1', document: _proposalDoc(form: true)));
      await settle(tester);
      ix.ingest(_updated('itx_X1', 'rejected'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(byKey('ix_focus_layer'), findsOneWidget, reason: 'sliding out');
      await settle(tester);
      expect(byKey('ix_focus_layer'), findsNothing);
      expect(byKey('ix_surface'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('revision', () {
    testWidgets('a revision with changed values flashes them once', (
      tester,
    ) async {
      await mount(tester);
      ix.ingest(_presented('itx_R1'));
      await settle(tester);
      expect(byKey('ix_value_flash'), findsNothing);
      ix.ingest(
        _presented(
          'itx_R2',
          revision: 2,
          supersedes: 'itx_R1',
          document: _proposalDoc(total: '25000'),
        ),
      );
      await tester.pump();
      final e = ix.interaction('itx_R2')!;
      expect(e.valuesChanged, isTrue);
      expect(e.changedValues, {'total:0'});
      expect(byKey('ix_value_flash'), findsOneWidget);
      await settle(tester);
    });
  });
}
