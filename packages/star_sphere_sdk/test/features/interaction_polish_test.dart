// Design polish of the Active Interaction Surface (design "Surface header",
// "Review block", "Quantity stepper", "Item row & tile", dark "tone, not
// borders", "Executing", "Select → collapse"): header meta and state pill
// of reviews, the review body order with collapsing lines, the stepper,
// the dark surface without an outline, list overflow / lazy rows / per-row
// errors / Peek tiles, the executing strip above a usable composer, and the
// flight of a choice into its chip.
import 'package:clock/clock.dart';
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

    testWidgets('executing: the state pill shows in the header', (
      tester,
    ) async {
      await mount(tester);
      ix.ingest(_presented(_viewJson('itx_P1')));
      await tester.pumpAndSettle();
      expect(byKey('ix_surface_state'), findsNothing);
      ix.ingest(_updated('itx_P1', 'executing'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.descendant(
          of: byKey('ix_surface_state'),
          matching: find.textContaining('In progress'),
        ),
        findsOneWidget,
      );
    });
  });

  // ------------------------------------------------------------ body

  group('review block', () {
    testWidgets('order: summary, lines, totals, facts, warnings, images', (
      tester,
    ) async {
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
      expect(summary, lessThan(line));
      expect(line, lessThan(total));
      expect(total, lessThan(fact));
      expect(fact, lessThan(warning));
      expect(warning, lessThan(image));
      expect(byKey('ix_image_4'), findsNothing, reason: '≤ 4 images');
    });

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
}
