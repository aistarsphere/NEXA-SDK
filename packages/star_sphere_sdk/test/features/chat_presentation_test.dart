// Chat presentation (design "Principles & anatomy", "Chat · searching",
// "Dish search", "Component library · Activity line", "Flutter mapping"):
// typing collapses the surface, the local list filter, one activity line
// per turn, and nexa.ui/1 documents through the Active Interaction Surface.
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/src/features/chat/presentation/nexa_chat_view.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

final class _NoApi implements StarSphereInteractionApi {
  @override
  Future<List<InteractionView>> openInteractions(String sessionId) async =>
      const [];

  @override
  Future<InteractionView> interaction(String sessionId, String id) =>
      throw const StarSphereInteractionException(code: 'interaction_not_found');

  @override
  Future<InteractionView> answerInteraction(
    String sessionId,
    String id,
    InteractionAnswer answer,
  ) => throw const StarSphereInteractionException(code: 'unavailable');
}

const _granted = {
  'textChat',
  'toolCalling',
  'interactions',
  'interactions.proposal/1',
  'interactions.cards/1',
};

const _sid = 'ses_present';
int _seq = 0;

ConversationEvent _event(String type, Map<String, Object?> f) =>
    ConversationEvent.tryParse({
      'type': type,
      'event_id': 'evt_${++_seq}',
      'session_id': _sid,
      'sequence': _seq,
      'occurred_at': clock.now().toUtc().toIso8601String(),
      ...f,
    })!;

Map<String, Object?> _item(String id, String title, {String? subtitle}) => {
  'id': id,
  'title': {'ar': title, 'en': title},
  'subtitle': ?(subtitle == null ? null : {'ar': subtitle, 'en': subtitle}),
  'actions': [
    {
      'id': 'choose',
      'label': {'en': 'Choose', 'ar': 'اختيار'},
      'kind': 'select',
    },
  ],
};

ConversationEvent _cards(
  String id,
  String toolCallId,
  List<Map<String, Object?>> items,
) => _event('interaction_presented', {
  'interaction_id': id,
  'tool_call_id': toolCallId,
  'revision': 1,
  'kind': 'cards',
  'state': 'presented',
  'answerable': ['select'],
  'document': {
    'schema': 'interaction/v1',
    'kind': 'cards',
    'layout': 'list',
    'title': {'en': 'Results', 'ar': 'النتائج'},
    'items': items,
  },
  'confirmation': {'ui': true, 'voice': false},
});

ConversationEvent _toolCall(
  String id,
  String status, {
  String tool = 'provider.search',
}) => _event('tool_call_updated', {
  'tool_call_id': id,
  'tool': tool,
  'side': 'server',
  'status': status,
  'arguments': const <String, Object?>{},
});

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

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
  late StarSphereClient client;
  late StarSphereInteractionController ix;

  setUp(() {
    _seq = 0;
    ix = StarSphereInteractionController(api: _NoApi());
  });
  tearDown(() async {
    ix.dispose();
    await client.dispose();
  });

  Future<void> open(
    WidgetTester tester, {
    Set<String> granted = _granted,
  }) async {
    client = await initMockClient();
    await ix.attachSession(_sid, grantedTokens: granted);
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
          ),
        ),
      ),
    );
    await _settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await _settle(tester);
  }

  group('typing collapses the surface', () {
    testWidgets('focusing or typing in the composer brings an expanded list '
        'back to Peek; nothing is sent or cancelled', (tester) async {
      await open(tester);
      ix.ingest(
        _cards('itx_T0000001', 'tc_t', [
          for (var i = 0; i < 4; i++) _item('p$i', 'Place $i'),
        ]),
      );
      await _settle(tester);
      await tester.tap(find.byKey(const Key('ix_surface_show_all')));
      await _settle(tester);
      // Sheet: drawn over the composer.
      expect(find.byKey(const Key('ix_scrim')), findsOneWidget);
      // Collapse, focus the composer, expand again, then type.
      await tester.tap(find.byKey(const Key('ix_surface_collapse')));
      await _settle(tester);
      expect(find.byKey(const Key('ix_scrim')), findsNothing);
      await tester.tap(find.byKey(const Key('nexa_composer_field')));
      await _settle(tester);
      await tester.tap(find.byKey(const Key('ix_surface_expand')));
      await _settle(tester);
      expect(find.byKey(const Key('ix_scrim')), findsOneWidget);
      // The keyboard is still up: the first character collapses the list.
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'h',
          selection: TextSelection.collapsed(offset: 1),
        ),
      );
      await _settle(tester);
      expect(find.byKey(const Key('ix_scrim')), findsNothing);
      expect(find.byKey(const Key('ix_surface')), findsOneWidget);
      expect(find.byKey(const Key('ix_surface_pill')), findsNothing);
      expect(
        ix.interaction('itx_T0000001')!.view.state,
        InteractionState.presented,
      );

      // Focus gained (keyboard down first) also collapses it.
      FocusManager.instance.primaryFocus?.unfocus();
      await _settle(tester);
      await tester.tap(find.byKey(const Key('ix_surface_expand')));
      await _settle(tester);
      expect(find.byKey(const Key('ix_scrim')), findsOneWidget);
      final composer = tester.widget<TextField>(
        find.byKey(const Key('nexa_composer_field')),
      );
      composer.focusNode!.requestFocus();
      await _settle(tester);
      expect(find.byKey(const Key('ix_scrim')), findsNothing);
      expect(find.byKey(const Key('ix_surface')), findsOneWidget);
      await close(tester);
    });
  });
  group('local filter', () {
    final dishes = [
      _item('d1', 'پاچة كاملة', subtitle: 'Haji · 25 min'),
      _item('d2', 'باچة غنم', subtitle: 'Adhamiya · 35 min'),
      _item('d3', 'كلّه وكراعين', subtitle: 'Furat · 40 min'),
      _item('d4', 'Pacha Box', subtitle: 'Burger · 20 min'),
      _item('d5', 'باچة الجمعة', subtitle: 'Friday only'),
      _item('d6', 'تشريب', subtitle: 'Karrada'),
    ];

    testWidgets('a Sheet of six or more items filters locally with Arabic '
        'normalisation; nothing is sent; Peek clears it', (tester) async {
      await open(tester);
      ix.ingest(_cards('itx_F0000001', 'tc_f', dishes));
      await _settle(tester);
      // Peek: no field.
      expect(find.byKey(const Key('ix_filter_field')), findsNothing);
      await tester.tap(find.byKey(const Key('ix_surface_show_all')));
      await _settle(tester);
      expect(find.byKey(const Key('ix_filter_field')), findsOneWidget);
      expect(find.byKey(const Key('ix_item_d6')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('ix_filter_field')), 'پاچه');
      await _settle(tester);
      for (final id in ['d1', 'd2', 'd5']) {
        expect(find.byKey(Key('ix_item_$id')), findsOneWidget, reason: id);
      }
      for (final id in ['d3', 'd4', 'd6']) {
        expect(find.byKey(Key('ix_item_$id')), findsNothing, reason: id);
      }
      expect(find.byKey(const Key('ix_filter_matches')), findsOneWidget);
      // Typing in the filter is not typing in the composer: still a Sheet.
      expect(find.byKey(const Key('ix_scrim')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('ix_filter_field')), 'zzz');
      await _settle(tester);
      expect(find.byKey(const Key('ix_filter_empty')), findsOneWidget);
      expect(find.byKey(const Key('ix_item_d1')), findsNothing);

      // Back to Peek: the query is gone.
      await tester.tap(find.byKey(const Key('ix_surface_collapse')));
      await _settle(tester);
      expect(find.byKey(const Key('ix_filter_field')), findsNothing);
      expect(find.byKey(const Key('ix_filter_empty')), findsNothing);
      expect(find.byKey(const Key('ix_item_d1')), findsOneWidget);
      expect(
        ix.interaction('itx_F0000001')!.view.state,
        InteractionState.presented,
      );
      await close(tester);
    });

    testWidgets('a short list has no filter field', (tester) async {
      await open(tester);
      ix.ingest(_cards('itx_F0000002', 'tc_f', dishes.take(5).toList()));
      await _settle(tester);
      await tester.tap(find.byKey(const Key('ix_surface_show_all')));
      await _settle(tester);
      expect(find.byKey(const Key('ix_scrim')), findsOneWidget);
      expect(find.byKey(const Key('ix_filter_field')), findsNothing);
      await close(tester);
    });
  });
  group('activity line', () {
    ConversationEvent progress(
      String id,
      String state, {
      String? phrase,
      String at = '2026-11-30T10:00:00Z',
    }) => _event('tool_call_progress', {
      'tool_call_id': id,
      'tool': 'provider.search',
      'state': state,
      'message': ?(phrase == null ? null : {'en': phrase}),
      't_ack': at,
    });

    Finder lineText(String id, String text) => find.descendant(
      of: find.byKey(Key('labeeb_activity_$id')),
      matching: find.textContaining(text, findRichText: true),
    );

    testWidgets('calls of one turn share one line: the latest phrase while '
        'running, then a check, the kept phrase and the total count', (
      tester,
    ) async {
      await open(tester);
      client.toolCalls
        ..ingest(_toolCall('tc_a', 'running'))
        ..ingest(_toolCall('tc_b', 'running'));
      ix
        ..ingest(progress('tc_a', 'acknowledged', phrase: 'Finding places…'))
        ..ingest(
          progress(
            'tc_b',
            'acknowledged',
            phrase: 'Checking menus…',
            at: '2026-11-30T10:00:02Z',
          ),
        );
      await _settle(tester);
      expect(find.byKey(const Key('labeeb_activity_tc_a')), findsOneWidget);
      expect(find.byKey(const Key('labeeb_activity_tc_b')), findsNothing);
      expect(lineText('tc_a', 'Checking menus…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsWidgets);

      // tc_b finishes first: tc_a still runs, its phrase is the live one.
      client.toolCalls.ingest(_toolCall('tc_b', 'succeeded'));
      ix.ingest(progress('tc_b', 'finished'));
      await _settle(tester);
      expect(lineText('tc_a', 'Finding places…'), findsOneWidget);

      client.toolCalls.ingest(_toolCall('tc_a', 'succeeded'));
      ix
        ..ingest(progress('tc_a', 'finished'))
        ..ingest(
          _cards('itx_A0000001', 'tc_a', [
            for (var i = 0; i < 3; i++) _item('a$i', 'A $i'),
          ]),
        )
        ..ingest(
          _cards('itx_B0000001', 'tc_b', [
            for (var i = 0; i < 2; i++) _item('b$i', 'B $i'),
          ]),
        );
      await _settle(tester);
      expect(find.byKey(const Key('labeeb_activity_tc_b')), findsNothing);
      // The last call's phrase is kept after it finished.
      expect(lineText('tc_a', 'Checking menus…'), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('labeeb_activity_meta_tc_a')))
            .data,
        contains('5 results'),
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('labeeb_activity_tc_a')),
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsOneWidget,
      );
      // Both lists keep their chips under the one line.
      final turn = find.byKey(const Key('labeeb_turn_tc_a'));
      for (final id in ['itx_A0000001', 'itx_B0000001']) {
        expect(
          find.descendant(of: turn, matching: find.byKey(Key('ix_ref_$id'))),
          findsOneWidget,
        );
      }
      await close(tester);
    });

    testWidgets('a finished call with nothing to count: no "one moment" text '
        'under the check', (tester) async {
      await open(tester);
      client.toolCalls.ingest(_toolCall('tc_h', 'running'));
      ix.ingest(
        _event('tool_call_progress', {
          'tool_call_id': 'tc_h',
          'tool': 'provider.check',
          'state': 'acknowledged',
          'message': {'en': 'One moment…'},
        }),
      );
      await _settle(tester);
      final line = find.byKey(const Key('labeeb_activity_tc_h'));
      final words = find.descendant(
        of: line,
        matching: find.textContaining('One moment…', findRichText: true),
      );
      expect(words, findsOneWidget);
      client.toolCalls.ingest(_toolCall('tc_h', 'succeeded'));
      await _settle(tester);
      expect(line, findsOneWidget);
      expect(words, findsNothing);
      await close(tester);
    });

    testWidgets('a call that needs the user keeps its own card', (
      tester,
    ) async {
      await open(tester);
      client.toolCalls
        ..ingest(_toolCall('tc_a', 'running'))
        ..ingest(
          _event('tool_call_updated', {
            'tool_call_id': 'tc_ok',
            'tool': 'device.location.get_current',
            'side': 'client',
            'status': 'awaiting_approval',
            'arguments': const <String, Object?>{},
          }),
        )
        ..ingest(_toolCall('tc_c', 'running'));
      await _settle(tester);
      expect(find.byKey(const Key('labeeb_activity_tc_a')), findsOneWidget);
      expect(find.byKey(const Key('labeeb_activity_tc_c')), findsNothing);
      expect(find.byKey(const Key('labeeb_activity_tc_ok')), findsNothing);
      expect(find.byType(StarSphereToolCallCard), findsOneWidget);
      await close(tester);
    });

    testWidgets('an empty list says "No results" and opens no surface', (
      tester,
    ) async {
      await open(tester);
      client.toolCalls.ingest(_toolCall('tc_e', 'succeeded'));
      ix.ingest(_cards('itx_E0000001', 'tc_e', const []));
      await _settle(tester);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('labeeb_activity_meta_tc_e')))
            .data,
        contains('No results'),
      );
      expect(find.byKey(const Key('ix_surface')), findsNothing);
      expect(find.byKey(const Key('ix_ref_itx_E0000001')), findsNothing);
      await close(tester);
    });

    testWidgets('a denied call shows its line without a retry chip', (
      tester,
    ) async {
      await open(tester);
      client.toolCalls.ingest(_toolCall('tc_d', 'denied'));
      await _settle(tester);
      expect(find.byKey(const Key('labeeb_activity_tc_d')), findsOneWidget);
      expect(find.byKey(const Key('labeeb_activity_retry_tc_d')), findsNothing);
      await close(tester);
    });

    testWidgets('a failed call shows the error line; its retry chip sends '
        'the user message again, visibly', (tester) async {
      await open(tester);
      await tester.enterText(
        find.byKey(const Key('nexa_composer_field')),
        'find me food',
      );
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await _settle(tester);
      Finder sent() => find.textContaining('find me food', findRichText: true);
      final before = sent().evaluate().length;
      expect(before, greaterThan(0));

      // Tool items carry the wall clock, messages the test clock (ahead
      // after the pumps): let the wall clock pass the message.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1500)),
      );
      client.toolCalls
        ..ingest(_toolCall('tc_x', 'running'))
        ..ingest(_toolCall('tc_y', 'failed'));
      await _settle(tester);
      final retry = find.byKey(const Key('labeeb_activity_retry_tc_x'));
      expect(retry, findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('labeeb_activity_tc_x')),
          matching: find.byIcon(Icons.warning_amber_rounded),
        ),
        findsOneWidget,
      );
      await tester.tap(retry);
      await _settle(tester);
      expect(sent().evaluate().length, greaterThan(before));
      // The turn is history now: no second retry on it.
      expect(retry, findsNothing);
      await close(tester);
    });
  });
  group('nexa.ui/1 documents through the surface', () {
    ConversationEvent ui(String id, String presentation) =>
        _event('ui_presented', {
          'tool_call_id': 'tc_ui_$id',
          'ui': {
            'schema': 'nexa.ui/1',
            'id': id,
            'category': 'places_maps',
            'presentation': presentation,
            'title': {'en': 'Doc $id'},
            'root': {
              'id': 'list',
              'type': 'choice',
              'options': [
                {'id': 'o1', 'label': 'First', 'ordinal': 1},
                {'id': 'o2', 'label': 'Second', 'ordinal': 2},
              ],
              'on_select': {'type': 'send_ui_event', 'event': 'select'},
            },
          },
        });

    testWidgets('inline_card opens in Peek with a chip in history; expand '
        'to Sheet; ✕ back to the chip; the chip re-opens it', (tester) async {
      await open(tester);
      client.toolCalls.ingest(ui('ui_inline_1', 'inline_card'));
      await _settle(tester);
      expect(find.byKey(const Key('ui_surface')), findsOneWidget);
      expect(find.byKey(const Key('ix_scrim')), findsNothing);
      expect(find.byKey(const Key('ui_ref_ui_inline_1')), findsOneWidget);
      expect(find.byType(NexaUiDocumentCard), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const Key('ui_surface')),
          matching: find.text('Second'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('ui_surface_expand')));
      await _settle(tester);
      expect(find.byKey(const Key('ix_scrim')), findsOneWidget);
      // Typing collapses it back to Peek, as a list.
      await tester.tap(find.byKey(const Key('ui_surface_collapse')));
      await _settle(tester);
      expect(find.byKey(const Key('ix_scrim')), findsNothing);

      await tester.tap(find.byKey(const Key('ui_surface_close')));
      await _settle(tester);
      expect(find.byKey(const Key('ui_surface')), findsNothing);
      expect(find.byKey(const Key('ui_ref_ui_inline_1')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ui_ref_ui_inline_1')));
      await _settle(tester);
      expect(find.byKey(const Key('ui_surface')), findsOneWidget);
      await close(tester);
    });

    testWidgets('modal → Focus over the whole chat (back '
        'closes); bottom_sheet → Sheet', (tester) async {
      await open(tester);
      client.toolCalls.ingest(ui('ui_modal_1', 'modal'));
      await _settle(tester);
      expect(find.byKey(const Key('ix_scrim')), findsOneWidget);
      expect(find.byKey(const Key('ui_surface_expand')), findsNothing);
      await tester.tapAt(const Offset(5, 5));
      await _settle(tester);
      expect(find.byKey(const Key('ui_surface')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(find.byKey(const Key('ui_surface')), findsNothing);
      expect(find.byKey(const Key('ui_ref_ui_modal_1')), findsOneWidget);

      client.toolCalls.ingest(ui('ui_sheet_1', 'bottom_sheet'));
      await _settle(tester);
      expect(find.byKey(const Key('ix_scrim')), findsOneWidget);
      expect(find.byKey(const Key('ui_surface_title')), findsOneWidget);
      expect(find.text('Doc ui_sheet_1'), findsWidgets);
      // A scrim tap closes a Sheet document to its chip.
      await tester.tapAt(const Offset(5, 5));
      await _settle(tester);
      expect(find.byKey(const Key('ui_surface')), findsNothing);
      await close(tester);
    });

    testWidgets('an active interaction wins; a device approval makes the '
        'document step aside', (tester) async {
      await open(tester);
      client.toolCalls.ingest(ui('ui_inline_2', 'inline_card'));
      await _settle(tester);
      expect(find.byKey(const Key('ui_surface')), findsOneWidget);

      ix.ingest(_cards('itx_W0000001', 'tc_w', [_item('p1', 'Place 1')]));
      await _settle(tester);
      expect(find.byKey(const Key('ix_surface')), findsOneWidget);
      expect(find.byKey(const Key('ui_surface')), findsNothing);

      // The list is chosen elsewhere / closes: the document is back.
      ix.ingest(
        _event('interaction_updated', {
          'interaction_id': 'itx_W0000001',
          'tool_call_id': 'tc_w',
          'revision': 1,
          'state': 'cancelled',
        }),
      );
      await _settle(tester);
      expect(find.byKey(const Key('ui_surface')), findsOneWidget);

      client.toolCalls.ingest(
        _event('tool_call_updated', {
          'tool_call_id': 'tc_loc',
          'tool': 'device.location.get_current',
          'side': 'client',
          'status': 'awaiting_approval',
          'arguments': const <String, Object?>{},
        }),
      );
      await _settle(tester);
      expect(find.byKey(const Key('ui_surface')), findsNothing);
      expect(find.byKey(const Key('ui_ref_ui_inline_2')), findsOneWidget);
      await close(tester);
    });
    testWidgets('a document next to an open list: the list steps aside to '
        'its pill; the chip brings the document back; a review keeps its '
        'place and the chip opens the document as a sheet', (tester) async {
      await open(tester);
      ix.ingest(
        _cards('itx_L0000009', 'tc_l', [
          for (var i = 0; i < 3; i++) _item('p$i', 'Place $i'),
        ]),
      );
      await _settle(tester);
      expect(find.byKey(const Key('ix_surface')), findsOneWidget);

      client.toolCalls.ingest(ui('ui_inline_3', 'inline_card'));
      await _settle(tester);
      expect(find.byKey(const Key('ui_surface')), findsOneWidget);
      expect(find.byKey(const Key('ix_surface_pill')), findsOneWidget);

      // The list's pill: the list is back, the document waits.
      await tester.tap(find.byKey(const Key('ix_surface_pill')));
      await _settle(tester);
      expect(find.byKey(const Key('ui_surface')), findsNothing);
      expect(find.byKey(const Key('ix_surface_pill')), findsNothing);
      // The document's chip: the list steps aside again.
      await tester.tap(find.byKey(const Key('ui_ref_ui_inline_3')));
      await _settle(tester);
      expect(find.byKey(const Key('ui_surface')), findsOneWidget);
      expect(find.byKey(const Key('ix_surface_pill')), findsOneWidget);
      expect(
        ix.interaction('itx_L0000009')!.view.state,
        InteractionState.presented,
      );

      // A review on screen keeps its place.
      ix.ingest(
        _event('interaction_presented', {
          'interaction_id': 'itx_R0000009',
          'tool_call_id': 'tc_r',
          'revision': 1,
          'kind': 'proposal',
          'state': 'presented',
          'payload_version': 'q1',
          'answerable': ['approve', 'reject'],
          'document': {
            'schema': 'interaction/v1',
            'kind': 'proposal',
            'title': {'en': 'Order'},
            'summary': {'en': 'Order 2 items.'},
            'risk': 'normal',
          },
          'confirmation': {'ui': true, 'voice': false},
        }),
      );
      await _settle(tester);
      expect(find.byKey(const Key('ui_surface')), findsNothing);
      expect(find.byKey(const Key('ix_card_itx_R0000009')), findsOneWidget);
      // Over the scrim the chip is not reachable; minimise the review,
      // restore it, then open the document from code as the chip would.
      final ctx = tester.element(find.byKey(const Key('ix_surface')));
      final docs = StarSphereActiveUiDocumentController(client.toolCalls);
      addTearDown(docs.dispose);
      final active = StarSphereActiveInteractionController(ix);
      addTearDown(active.dispose);
      expect(
        starSphereShowUiDocument(
          ctx,
          docs,
          'ui_inline_3',
          interactions: active,
        ),
        isFalse,
      );
      await _settle(tester);
      expect(find.byKey(const Key('nexa_ui_sheet')), findsOneWidget);
      expect(
        ix.interaction('itx_R0000009')!.view.state,
        InteractionState.presented,
      );
      await close(tester);
    });
  });
}
