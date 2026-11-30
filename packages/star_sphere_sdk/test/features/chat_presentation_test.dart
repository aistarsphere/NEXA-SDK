// Chat presentation (design "Principles & anatomy", "Chat · searching",
// "Dish search", "Component library · Activity line", "Flutter mapping"):
// typing collapses the surface, the local list filter, one activity line
// per turn, and nexa.ui/1 documents through the Active Interaction Surface.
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
      'occurred_at': DateTime.now().toUtc().toIso8601String(),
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

// ignore: unused_element (used by the activity line tests)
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
}
