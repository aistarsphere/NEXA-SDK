// Design polish of the Active Interaction Surface (design "Surface header",
// "Review block", "Quantity stepper", "Item row & tile", dark "tone, not
// borders", "Executing", "Select → collapse"): header meta and state pill
// of reviews, the review body order with collapsing lines, the stepper,
// the dark surface without an outline, list overflow / lazy rows / per-row
// errors / Peek tiles, the executing strip above a usable composer, and the
// flight of a choice into its chip.
import 'package:clock/clock.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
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
  final List<(String, InteractionAnswer)> answers = [];
  Future<InteractionView> Function(String id, InteractionAnswer a)? onAnswer;

  @override
  Future<List<InteractionView>> openInteractions(String sessionId) async =>
      const [];

  @override
  Future<InteractionView> interaction(String sessionId, String id) async {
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

Map<String, Object?> _line(int i) => {
  'id': 'l$i',
  'label': {'en': 'Line $i'},
  'quantity': 1,
  'amount': {'amount': '${i}000', 'currency': 'IQD'},
};

Map<String, Object?> _proposalDoc({
  int lines = 1,
  String summary = 'Order 3 items.',
  bool facts = false,
  bool warnings = false,
  bool images = false,
  String risk = 'normal',
  Map<String, Object?>? form,
}) => {
  'schema': 'interaction/v1',
  'kind': 'proposal',
  'title': {'en': 'Order'},
  'summary': {'en': summary},
  'risk': risk,
  'lines': [for (var i = 1; i <= lines; i++) _line(i)],
  'totals': [
    {
      'label': {'en': 'Total'},
      'amount': {'amount': '21600', 'currency': 'IQD'},
      'emphasis': true,
    },
  ],
  if (facts)
    'facts': [
      {
        'label': {'en': 'Address'},
        'value': {'en': 'Karrada'},
      },
    ],
  if (warnings)
    'warnings': [
      {'en': 'Prices may change.'},
    ],
  if (images)
    'images': [
      for (var i = 0; i < 5; i++)
        {
          'url': 'https://example.com/$i.png',
          'alt': {'en': 'Image $i'},
        },
    ],
  'form': ?form,
};

Map<String, Object?> _item(String id, {List<Map<String, Object?>>? actions}) =>
    {
      'id': id,
      'title': {'en': 'Item $id'},
      'actions':
          actions ??
          [
            {
              'id': 'choose',
              'label': {'en': 'Choose'},
              'kind': 'select',
            },
          ],
    };

Map<String, Object?> _cardsDoc({
  String layout = 'list',
  int items = 1,
  List<Map<String, Object?>>? actions,
}) => {
  'schema': 'interaction/v1',
  'kind': 'cards',
  'layout': layout,
  'title': {'en': 'Results'},
  'items': [for (var i = 1; i <= items; i++) _item('i$i', actions: actions)],
};

Map<String, Object?> _viewJson(
  String id, {
  String kind = 'proposal',
  String state = 'presented',
  int revision = 1,
  Map<String, Object?>? document,
  String? supersedes,
  String toolCallId = 'tc_1',
}) => {
  'interaction_id': id,
  'tool_call_id': toolCallId,
  'revision': revision,
  'kind': kind,
  'state': state,
  'requires_tap': false,
  'payload_version': kind == 'proposal' ? 'pv_$revision' : null,
  'answerable': kind == 'cards'
      ? ['select']
      : ['approve', 'reject', 'cancel', 'edit'],
  'document': document ?? (kind == 'cards' ? _cardsDoc() : _proposalDoc()),
  'confirmation': {'ui': true, 'voice': false},
  'supersedes': ?supersedes,
};

int _seq = 0;

ConversationEvent _presented(Map<String, Object?> view) =>
    ConversationEvent.tryParse({
      'type': 'interaction_presented',
      'event_id': 'evt_${++_seq}',
      'session_id': _sid,
      'sequence': _seq,
      'occurred_at': clock.now().toUtc().toIso8601String(),
      ...view,
    })!;

ConversationEvent _updated(
  String id,
  String state, {
  Map<String, Object?>? outcome,
  String toolCallId = 'tc_1',
}) => ConversationEvent.tryParse({
  'type': 'interaction_updated',
  'event_id': 'evt_${++_seq}',
  'session_id': _sid,
  'sequence': _seq,
  'occurred_at': clock.now().toUtc().toIso8601String(),
  'interaction_id': id,
  'tool_call_id': toolCallId,
  'revision': 1,
  'state': state,
  'outcome': ?outcome,
})!;

Widget _app(
  Widget child, {
  bool reduceMotion = false,
  Brightness brightness = Brightness.light,
}) => MaterialApp(
  localizationsDelegates: NexaLocale.delegates,
  supportedLocales: NexaLocale.supported,
  locale: const Locale('en'),
  theme: ThemeData(brightness: brightness),
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: Scaffold(body: child),
    ),
  ),
);

Widget _host(
  StarSphereActiveInteractionController active, {
  Widget? history,
  Widget? below,
}) => StarSphereInteractionHost(
  active: active,
  dockedHeight: 600,
  overlayHeight: 700,
  builder: (context, docked) => Column(
    children: [
      Expanded(child: history ?? const SizedBox.expand(key: Key('history'))),
      ?docked,
      ?below,
    ],
  ),
);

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
  late _Api api;
  late StarSphereInteractionController ix;
  late StarSphereActiveInteractionController active;

  setUp(() {
    _seq = 0;
    api = _Api();
  });

  Future<void> mount(
    WidgetTester tester, {
    bool reduceMotion = false,
    Brightness brightness = Brightness.light,
    Widget? history,
    Widget? below,
    Size size = const Size(800, 900),
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    ix = StarSphereInteractionController(
      api: api,
      presentArmingDelay: Duration.zero,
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
      _app(
        _host(active, history: history, below: below),
        reduceMotion: reduceMotion,
        brightness: brightness,
      ),
    );
  }

  Finder byKey(String k) => find.byKey(Key(k));

  // ------------------------------------------------------------ header

  group('review header', () {
    testWidgets('revision 1: no meta (the summary is the body)', (
      tester,
    ) async {
      await mount(tester);
      ix.ingest(_presented(_viewJson('itx_P1')));
      await tester.pumpAndSettle();
      expect(byKey('ix_surface'), findsOneWidget);
      expect(byKey('ix_surface_meta'), findsNothing);
      expect(byKey('ix_summary'), findsOneWidget);
    });

    testWidgets('revision 2: "Review 2" under the title', (tester) async {
      await mount(tester);
      ix.ingest(
        _presented(_viewJson('itx_P2', revision: 2, supersedes: 'itx_P1')),
      );
      await tester.pumpAndSettle();
      final meta = tester.widget<StarSphereBidiText>(byKey('ix_surface_meta'));
      expect(meta.text, 'Review 2');
    });

    testWidgets('executing: the state pill shows (strip header)', (
      tester,
    ) async {
      await mount(tester);
      ix.ingest(_presented(_viewJson('itx_P1')));
      await tester.pumpAndSettle();
      expect(byKey('ix_surface_state'), findsNothing);
      ix.ingest(_updated('itx_P1', 'executing'));
      await tester.pump(const Duration(milliseconds: 400));
      // Running: the compact strip carries the state pill.
      expect(
        find.descendant(
          of: byKey('ix_executing_strip_itx_P1'),
          matching: find.textContaining('In progress'),
        ),
        findsOneWidget,
      );
    });
  });

  // ------------------------------------------------------------ body

  group('review block', () {
    testWidgets(
      'order: summary, facts, lines, warnings, images; the total pinned',
      (tester) async {
        await mount(tester);
        ix.ingest(
          _presented(
            _viewJson(
              'itx_P1',
              document: _proposalDoc(
                lines: 2,
                facts: true,
                warnings: true,
                images: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        double y(Finder f) => tester.getTopLeft(f).dy;
        final summary = y(byKey('ix_summary'));
        final line = y(byKey('ix_line_l1'));
        final total = y(byKey('ix_total_0'));
        final fact = y(byKey('ix_fact_0'));
        final warning = y(byKey('ix_warning_0'));
        final image = y(byKey('ix_image_0'));
        // Design "Review": summary, facts, lines, warnings, totals, images.
        expect(summary, lessThan(fact));
        expect(fact, lessThan(line));
        expect(line, lessThan(warning));
        expect(warning, lessThan(image));
        // In a sheet the total is pinned with the footer, under the content.
        expect(image, lessThan(total));
        expect(byKey('ix_image_4'), findsNothing, reason: '≤ 4 images');
      },
    );

    testWidgets('lines collapse after 4 outside Focus; "+ n" shows the rest', (
      tester,
    ) async {
      await mount(tester);
      ix.ingest(_presented(_viewJson('itx_P1', document: _proposalDoc())));
      await tester.pumpAndSettle();
      // The card body outside Focus: an inline card with the flag on.
      await tester.pumpWidget(
        _app(
          SingleChildScrollView(
            child: StarSphereProposalBody(
              document:
                  InteractionDocument.parse(_proposalDoc(lines: 7))
                      as ProposalDocument,
              collapseLinesAfter: 4,
            ),
          ),
        ),
      );
      expect(byKey('ix_line_l4'), findsOneWidget);
      expect(byKey('ix_line_l5'), findsNothing);
      expect(find.text('+ 3 more items'), findsOneWidget);
      await tester.tap(byKey('ix_lines_more'));
      await tester.pump();
      expect(byKey('ix_line_l7'), findsOneWidget);
      expect(byKey('ix_lines_more'), findsNothing);
    });

    testWidgets('a changed line beyond the limit is never hidden', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          SingleChildScrollView(
            child: StarSphereProposalBody(
              document:
                  InteractionDocument.parse(_proposalDoc(lines: 7))
                      as ProposalDocument,
              collapseLinesAfter: 4,
              changed: const {'line:l6'},
              flashToken: 'r2',
            ),
          ),
        ),
      );
      expect(byKey('ix_line_l6'), findsOneWidget);
      expect(byKey('ix_lines_more'), findsNothing);
    });

    testWidgets('Focus shows every line', (tester) async {
      await mount(tester);
      ix.ingest(
        _presented(_viewJson('itx_P1', document: _proposalDoc(lines: 7))),
      );
      await tester.pumpAndSettle();
      expect(active.detent, StarSphereSurfaceDetent.focus);
      await tester.scrollUntilVisible(
        byKey('ix_line_l7'),
        100,
        scrollable: find
            .descendant(
              of: byKey('ix_surface'),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(byKey('ix_line_l7'), findsOneWidget);
      expect(byKey('ix_lines_more'), findsNothing);
    });
  });

  // ------------------------------------------------------------ dark

  group('dark theme', () {
    testWidgets('the surface has no outline; tone separates it', (
      tester,
    ) async {
      await mount(tester, brightness: Brightness.dark);
      ix.ingest(_presented(_viewJson('itx_C1', kind: 'cards')));
      await tester.pumpAndSettle();
      final m = tester.widget<Material>(byKey('ix_surface'));
      final shape = m.shape! as RoundedRectangleBorder;
      expect(shape.side, BorderSide.none);
      final scheme = Theme.of(tester.element(byKey('ix_surface'))).colorScheme;
      expect(m.color, isNot(scheme.surface));
    });

    testWidgets('light theme keeps its hairline', (tester) async {
      await mount(tester);
      ix.ingest(_presented(_viewJson('itx_C1', kind: 'cards')));
      await tester.pumpAndSettle();
      final m = tester.widget<Material>(byKey('ix_surface'));
      final shape = m.shape! as RoundedRectangleBorder;
      expect(shape.side, isNot(BorderSide.none));
    });
  });

  // ------------------------------------------------------------ stepper

  group('quantity stepper', () {
    FormDocument qtyForm({int min = 0, int max = 5, int step = 1, int? def}) =>
        InteractionDocument.parse({
              'schema': 'interaction/v1',
              'kind': 'form',
              'submit_label': {'en': 'Update'},
              'fields': [
                {
                  'id': 'qty',
                  'type': 'quantity',
                  'label': {'en': 'Quantity'},
                  'min': min,
                  'max': max,
                  'step': step,
                  'unit': {'en': 'pcs'},
                  'default': ?def,
                },
              ],
            })
            as FormDocument;

    Future<List<Map<String, Object?>>> pumpForm(
      WidgetTester tester,
      FormDocument form, {
      Map<String, Object?>? values,
    }) async {
      final sent = <Map<String, Object?>>[];
      await tester.pumpWidget(
        _app(
          SingleChildScrollView(
            child: StarSphereInteractionForm(
              form: form,
              initialValues: values,
              onSubmit: sent.add,
            ),
          ),
        ),
      );
      return sent;
    }

    String value(WidgetTester tester) =>
        tester.widget<Text>(byKey('ix_qty_value_qty')).data!;

    testWidgets('a 48 px track (2 px around 44 px targets)', (tester) async {
      await pumpForm(tester, qtyForm(), values: {'qty': 2});
      expect(tester.getSize(byKey('ix_qty_pill_qty')).height, 48);
      expect(tester.getSize(byKey('ix_qty_dec_qty')), const Size(44, 44));
      expect(tester.getSize(byKey('ix_qty_inc_qty')), const Size(44, 44));
    });

    testWidgets('at 1 (min 0) "−" is a trash icon that removes (0)', (
      tester,
    ) async {
      await pumpForm(tester, qtyForm(), values: {'qty': 2});
      expect(
        find.descendant(
          of: byKey('ix_qty_dec_qty'),
          matching: find.byIcon(Icons.remove_rounded),
        ),
        findsOneWidget,
      );
      await tester.tap(byKey('ix_qty_dec_qty'));
      await tester.pump();
      expect(value(tester), '1');
      expect(
        find.descendant(
          of: byKey('ix_qty_dec_qty'),
          matching: find.byIcon(Icons.delete_outline_rounded),
        ),
        findsOneWidget,
      );
      await tester.tap(byKey('ix_qty_dec_qty'));
      await tester.pump();
      expect(value(tester), '0');
      // At 0 nothing is left to remove.
      final dec = tester.widget<GestureDetector>(byKey('ix_qty_dec_qty'));
      expect(dec.onTap, isNull);
    });

    testWidgets('min 1: no trash, "−" disables at min', (tester) async {
      await pumpForm(tester, qtyForm(min: 1), values: {'qty': 2});
      await tester.tap(byKey('ix_qty_dec_qty'));
      await tester.pump();
      expect(value(tester), '1');
      expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
      expect(
        tester.widget<GestureDetector>(byKey('ix_qty_dec_qty')).onTap,
        isNull,
      );
    });

    testWidgets('step and max are respected', (tester) async {
      await pumpForm(tester, qtyForm(max: 6, step: 2), values: {'qty': 2});
      await tester.tap(byKey('ix_qty_inc_qty'));
      await tester.pump();
      expect(value(tester), '4');
      await tester.tap(byKey('ix_qty_inc_qty'));
      await tester.pump();
      expect(value(tester), '6');
      expect(
        tester.widget<GestureDetector>(byKey('ix_qty_inc_qty')).onTap,
        isNull,
      );
    });

    testWidgets('long-press repeats up to max', (tester) async {
      await pumpForm(tester, qtyForm(max: 9), values: {'qty': 1});
      final g = await tester.startGesture(
        tester.getCenter(byKey('ix_qty_inc_qty')),
      );
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 110));
      }
      await g.up();
      await tester.pump();
      expect(value(tester), '9');
    });

    testWidgets('a short long-press is one step', (tester) async {
      await pumpForm(tester, qtyForm(max: 9), values: {'qty': 1});
      await tester.longPress(byKey('ix_qty_inc_qty'));
      await tester.pump();
      expect(value(tester), '2');
    });

    testWidgets('long-press "−" stops before the remove step', (tester) async {
      await pumpForm(tester, qtyForm(), values: {'qty': 5});
      final g = await tester.startGesture(
        tester.getCenter(byKey('ix_qty_dec_qty')),
      );
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 110));
      }
      await g.up();
      await tester.pump();
      expect(value(tester), '1', reason: 'removing needs a deliberate tap');
    });

    testWidgets('the value is announced (adjustable, with unit)', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpForm(tester, qtyForm(), values: {'qty': 3});
      final node = tester.getSemantics(byKey('ix_qty_qty'));
      expect(node.value, '3 pcs');
      expect(node.label, contains('Quantity'));
      expect(node.flagsCollection.isLiveRegion, isTrue);
      await tester.tap(byKey('ix_qty_inc_qty'));
      await tester.pump();
      expect(tester.getSemantics(byKey('ix_qty_qty')).value, '4 pcs');
      handle.dispose();
    });

    testWidgets('a step still marks the field edited and is sent', (
      tester,
    ) async {
      final sent = await pumpForm(tester, qtyForm(), values: {'qty': 2});
      await tester.tap(byKey('ix_qty_inc_qty'));
      await tester.pump();
      expect(byKey('ix_edited_qty'), findsOneWidget);
      await tester.tap(find.text('Update'));
      await tester.pump();
      expect(sent.single['qty'], 3);
    });
  });

  // ------------------------------------------------------------ lists

  group('lists', () {
    List<Map<String, Object?>> threeActions() => [
      {
        'id': 'choose',
        'label': {'en': 'Choose'},
        'kind': 'select',
      },
      {
        'id': 'web',
        'label': {'en': 'Website'},
        'kind': 'open_url',
        'url': 'https://example.com/i',
      },
      {
        'id': 'alt',
        'label': {'en': 'Pick as gift'},
        'kind': 'select',
      },
    ];

    testWidgets('the select is the primary pill, the next action a quiet '
        'text action, the rest in ⋯ (links keep ↗)', (tester) async {
      await mount(tester);
      api.onAnswer = (id, a) async => InteractionView.tryParse(
        _viewJson(id, kind: 'cards', document: _cardsDoc(items: 4)),
      )!;
      ix.ingest(
        _presented(
          _viewJson(
            'itx_C1',
            kind: 'cards',
            document: _cardsDoc(items: 4, actions: threeActions()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(byKey('ix_select_i1_choose'), findsOneWidget);
      // Design "List row": the second action is drawn beside the pill.
      expect(byKey('ix_open_i1_web'), findsOneWidget);
      expect(byKey('ix_select_i1_alt'), findsNothing);
      await tester.tap(byKey('ix_more_i1'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: byKey('ix_open_i1_web'),
          matching: find.byIcon(Icons.north_east_rounded),
        ),
        findsOneWidget,
      );
      await tester.tap(byKey('ix_select_i1_alt'));
      await tester.pumpAndSettle();
      expect(api.answers.single.$2.toJson()['action_id'], 'alt');
    });

    testWidgets('a failed select: the error under that row; the row is back '
        'to normal', (tester) async {
      await mount(tester);
      api.onAnswer = (_, _) async =>
          throw const StarSphereInteractionException(code: 'boom', status: 500);
      ix.ingest(
        _presented(
          _viewJson('itx_C1', kind: 'cards', document: _cardsDoc(items: 4)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(byKey('ix_select_i2_choose'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: byKey('ix_item_notice_i2'),
          matching: byKey('ix_notice_itx_C1'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: byKey('ix_item_notice_i1'),
          matching: byKey('ix_notice_itx_C1'),
        ),
        findsNothing,
      );
      final pill = tester.widget<FilledButton>(byKey('ix_select_i2_choose'));
      expect(pill.onPressed, isNotNull);
    });

    testWidgets('a failed select of a row Peek does not show: under the list', (
      tester,
    ) async {
      final doc = _cardsDoc(items: 4);
      await tester.pumpWidget(
        _app(
          StarSphereCardsView(
            document: InteractionDocument.parse(doc) as CardsDocument,
            maxItems: 2,
            itemNotice: (
              itemId: 'i4',
              notice: const Text('failed', key: Key('n')),
            ),
          ),
        ),
      );
      expect(byKey('n'), findsOneWidget);
      expect(
        tester.getTopLeft(byKey('n')).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(byKey('ix_item_i2')).dy),
      );
    });

    testWidgets('a long list builds its rows lazily in the Sheet; the filter '
        'and choosing still work', (tester) async {
      await mount(tester);
      api.onAnswer = (id, a) async => InteractionView.tryParse(
        _viewJson(id, kind: 'cards', document: _cardsDoc(items: 30)),
      )!;
      ix.ingest(
        _presented(
          _viewJson('itx_C1', kind: 'cards', document: _cardsDoc(items: 30)),
        ),
      );
      await tester.pumpAndSettle();
      // Peek: two rows of the same lazy list, "Show all (30)".
      expect(byKey('ix_lazy_list'), findsOneWidget);
      expect(byKey('ix_item_i3'), findsNothing);
      expect(byKey('ix_surface_show_all'), findsOneWidget);
      await tester.tap(byKey('ix_surface_show_all'));
      await tester.pumpAndSettle();
      expect(byKey('ix_lazy_list'), findsOneWidget);
      expect(byKey('ix_item_i1'), findsOneWidget);
      expect(byKey('ix_item_i30'), findsNothing, reason: 'not built yet');
      await tester.scrollUntilVisible(
        byKey('ix_item_i30'),
        200,
        scrollable: find.descendant(
          of: byKey('ix_lazy_list'),
          matching: find.byType(Scrollable),
        ),
      );
      expect(byKey('ix_item_i30'), findsOneWidget);
      // The local filter narrows the lazy list.
      await tester.enterText(byKey('ix_filter_field'), 'Item i27');
      await tester.pumpAndSettle();
      expect(byKey('ix_item_i27'), findsOneWidget);
      expect(byKey('ix_item_i1'), findsNothing);
      await tester.tap(byKey('ix_select_i27_choose'));
      await tester.pump();
      expect(api.answers.single.$2.toJson()['item_id'], 'i27');
      await tester.pump(const Duration(milliseconds: 50));
      // The choice is recorded: ✓ on the row, held 600 ms, then closed.
      ix.ingest(
        _updated(
          'itx_C1',
          'presented',
          outcome: {
            'selected': {'item_id': 'i27', 'action_id': 'choose'},
          },
        ),
      );
      await tester.pump();
      expect(byKey('ix_chosen_i27'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      expect(byKey('ix_surface'), findsOneWidget, reason: 'held');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(byKey('ix_surface'), findsNothing);
    });

    testWidgets('≤ 3 items in Peek: horizontal tiles, all of them', (
      tester,
    ) async {
      await mount(tester);
      ix.ingest(
        _presented(
          _viewJson('itx_C1', kind: 'cards', document: _cardsDoc(items: 3)),
        ),
      );
      await tester.pumpAndSettle();
      expect(active.detent, StarSphereSurfaceDetent.peek);
      expect(byKey('ix_carousel'), findsOneWidget);
      for (final id in ['i1', 'i2', 'i3']) {
        expect(byKey('ix_item_$id'), findsOneWidget);
      }
      expect(byKey('ix_surface_show_all'), findsNothing);
      // Side by side.
      expect(
        tester.getTopLeft(byKey('ix_item_i1')).dy,
        tester.getTopLeft(byKey('ix_item_i2')).dy,
      );
    });

    testWidgets('Peek tiles at 360 × 640: the select pill is on screen', (
      tester,
    ) async {
      await mount(tester, size: const Size(360, 640));
      ix.ingest(
        _presented(
          _viewJson('itx_C1', kind: 'cards', document: _cardsDoc(items: 3)),
        ),
      );
      await tester.pumpAndSettle();
      final pill = tester.getRect(byKey('ix_select_i1_choose'));
      final surface = tester.getRect(byKey('ix_surface'));
      expect(pill.bottom, lessThanOrEqualTo(surface.bottom));
      expect(pill.bottom, lessThanOrEqualTo(640));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a carousel in Peek: horizontal tiles, not cut to 2', (
      tester,
    ) async {
      await mount(tester);
      ix.ingest(
        _presented(
          _viewJson(
            'itx_C1',
            kind: 'cards',
            document: _cardsDoc(layout: 'carousel', items: 6),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(byKey('ix_carousel'), findsOneWidget);
      expect(byKey('ix_item_i3'), findsOneWidget);
      expect(byKey('ix_surface_show_all'), findsNothing);
    });

    testWidgets('4 items in Peek: two rows and "Show all"', (tester) async {
      await mount(tester);
      ix.ingest(
        _presented(
          _viewJson('itx_C1', kind: 'cards', document: _cardsDoc(items: 4)),
        ),
      );
      await tester.pumpAndSettle();
      expect(byKey('ix_carousel'), findsNothing);
      expect(byKey('ix_item_i2'), findsOneWidget);
      expect(byKey('ix_item_i3'), findsNothing);
      expect(byKey('ix_surface_show_all'), findsOneWidget);
    });
  });

  // ------------------------------------------------------------ flight

  group('fold flight', () {
    Widget chip() => Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Builder(
          builder: (_) => StarSphereInteractionReference(
            active: active,
            interactionId: 'itx_C1',
          ),
        ),
      ),
    );

    Future<void> choose(WidgetTester tester) async {
      ix.ingest(
        _presented(
          _viewJson('itx_C1', kind: 'cards', document: _cardsDoc(items: 4)),
        ),
      );
      await tester.pumpAndSettle();
      expect(byKey('ix_surface'), findsOneWidget);
      ix.ingest(
        _updated(
          'itx_C1',
          'presented',
          outcome: {
            'selected': {'item_id': 'i2', 'action_id': 'choose'},
          },
        ),
      );
      await tester.pump();
      expect(byKey('ix_chosen_i2'), findsOneWidget);
      // The 600 ms hold, then the surface leaves.
      await tester.pump(const Duration(milliseconds: 650));
    }

    double chipOpacity(WidgetTester tester) => tester
        .widget<Opacity>(
          find
              .ancestor(
                of: byKey('ix_ref_itx_C1'),
                matching: find.byType(Opacity),
              )
              .first,
        )
        .opacity;

    testWidgets('a choice flies from the surface into its chip (300 ms)', (
      tester,
    ) async {
      await mount(tester, history: chip());
      await choose(tester);
      await tester.pump(); // launched after the frame
      final chipRect = tester.getRect(byKey('ix_ref_itx_C1'));
      final flight = byKey('ix_fold_flight');
      expect(flight, findsOneWidget);
      final start = tester.getRect(flight);
      expect(start.top, greaterThan(chipRect.bottom), reason: 'from the dock');
      expect(chipOpacity(tester), 0, reason: 'the chip waits for it');
      await tester.pump(const Duration(milliseconds: 150));
      final mid = tester.getRect(flight);
      expect(mid.top, lessThan(start.top));
      expect(mid.top, greaterThan(chipRect.top));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(flight, findsNothing);
      expect(chipOpacity(tester), 1);
      expect(byKey('ix_surface'), findsNothing);
    });

    testWidgets('a choice in the Sheet flies into its chip too', (
      tester,
    ) async {
      await mount(tester, history: chip());
      ix.ingest(
        _presented(
          _viewJson('itx_C1', kind: 'cards', document: _cardsDoc(items: 4)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(byKey('ix_surface_show_all'));
      await tester.pumpAndSettle();
      expect(byKey('ix_scrim'), findsOneWidget);
      ix.ingest(
        _updated(
          'itx_C1',
          'presented',
          outcome: {
            'selected': {'item_id': 'i3', 'action_id': 'choose'},
          },
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pump();
      expect(byKey('ix_fold_flight'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(byKey('ix_fold_flight'), findsNothing);
      expect(byKey('ix_ref_itx_C1'), findsOneWidget);
    });

    testWidgets('reduced motion: no flight (a 120 ms fade)', (tester) async {
      await mount(tester, history: chip(), reduceMotion: true);
      await choose(tester);
      await tester.pump();
      expect(byKey('ix_fold_flight'), findsNothing);
      await tester.pumpAndSettle();
      expect(byKey('ix_surface'), findsNothing);
    });

    testWidgets('no chip on screen: the in-place fold', (tester) async {
      await mount(tester);
      await choose(tester);
      await tester.pump();
      expect(byKey('ix_fold_flight'), findsNothing);
      await tester.pumpAndSettle();
      expect(byKey('ix_surface'), findsNothing);
    });
  });
}
