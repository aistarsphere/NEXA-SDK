// The chat's own interactions inline (the chat's default layout): a review
// or a list is a card in the conversation, answered there; nothing is
// docked above the composer or drawn over the chat by itself, and a long
// list opens in full only on the user's tap.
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

int _seq = 0;

ConversationEvent _event(String sid, String type, Map<String, Object?> f) =>
    ConversationEvent.tryParse({
      'type': type,
      'event_id': 'evt_${++_seq}',
      'session_id': sid,
      'sequence': _seq,
      'occurred_at': DateTime.now().toUtc().toIso8601String(),
      ...f,
    })!;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late StarSphereClient client;
  late StarSphereInteractionController ix;
  const sid = 'ses_inline';

  setUp(() => ix = StarSphereInteractionController(api: _NoApi()));
  tearDown(() async {
    ix.dispose();
    await client.dispose();
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    client = await initMockClient();
    await ix.attachSession(sid, grantedTokens: _granted);
    final base = client.chatView() as NexaChatView;
    expect(base.inlineInteractions, isTrue, reason: 'the chat default');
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
    await _settle(tester);
  }

  testWidgets('a review is a card in the conversation with its Confirm; '
      'no surface, no scrim', (tester) async {
    await open(tester);
    ix.ingest(
      _event(sid, 'interaction_presented', {
        'interaction_id': 'itx_R0000001',
        'tool_call_id': 'tc_1',
        'revision': 1,
        'kind': 'proposal',
        'state': 'presented',
        'payload_version': 'q1',
        'answerable': ['approve', 'reject'],
        'document': {
          'schema': 'interaction/v1',
          'kind': 'proposal',
          'title': {'en': 'Your order'},
          'summary': {'en': 'Order 2 items for 25,000 IQD.'},
          'risk': 'normal',
        },
        'confirmation': {'ui': true, 'voice': false},
      }),
    );
    await _settle(tester);
    expect(find.byKey(const Key('ix_inline_itx_R0000001')), findsOneWidget);
    expect(find.byKey(const Key('ix_confirm_itx_R0000001')), findsOneWidget);
    expect(find.byKey(const Key('ix_surface')), findsNothing);
    expect(find.byKey(const Key('ix_scrim')), findsNothing);
    expect(find.byKey(const Key('ix_surface_pill')), findsNothing);
    // In the conversation, above the composer.
    expect(
      tester.getRect(find.byKey(const Key('ix_inline_itx_R0000001'))).top,
      lessThan(
        tester.getRect(find.byKey(const Key('nexa_composer_field'))).top,
      ),
    );
    await tester.pump(const Duration(seconds: 2)); // Confirm arms
  });

  testWidgets('a long list shows its first rows; Show all opens the rest '
      'on a tap', (tester) async {
    await open(tester);
    ix.ingest(
      _event(sid, 'interaction_presented', {
        'interaction_id': 'itx_L0000001',
        'tool_call_id': 'tc_list',
        'revision': 1,
        'kind': 'cards',
        'state': 'presented',
        'answerable': ['select'],
        'document': {
          'schema': 'interaction/v1',
          'kind': 'cards',
          'layout': 'list',
          'title': {'en': 'Places'},
          'items': [
            for (var i = 0; i < 6; i++)
              {
                'id': 'p$i',
                'title': {'en': 'Place $i'},
              },
          ],
        },
        'confirmation': {'ui': true, 'voice': false},
      }),
    );
    await _settle(tester);
    expect(find.byKey(const Key('ix_surface')), findsNothing);
    expect(find.text('Place 0'), findsOneWidget);
    expect(find.text('Place 2'), findsOneWidget);
    expect(find.text('Place 3'), findsNothing);
    expect(find.text('Show all (6)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ix_inline_all_itx_L0000001')));
    await tester.pumpAndSettle();
    final sheet = find.byKey(const Key('ix_inline_sheet_itx_L0000001'));
    expect(sheet, findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.text('Place 5')),
      findsOneWidget,
    );
  });

  testWidgets('a list that arrives opens with motion (grows, fades in); '
      'the bottom of the chat stays in view while it grows', (tester) async {
    await open(tester);
    ix.ingest(
      _event(sid, 'interaction_presented', {
        'interaction_id': 'itx_M0000001',
        'tool_call_id': 'tc_motion',
        'revision': 1,
        'kind': 'cards',
        'state': 'presented',
        'answerable': ['select'],
        'document': {
          'schema': 'interaction/v1',
          'kind': 'cards',
          'layout': 'list',
          'title': {'en': 'Places'},
          'items': [
            for (var i = 0; i < 3; i++)
              {
                'id': 'p$i',
                'title': {'en': 'Place $i'},
              },
          ],
        },
        'confirmation': {'ui': true, 'voice': false},
      }),
    );
    final card = find.byKey(const Key('ix_inline_itx_M0000001'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final mid = tester.getSize(card).height;
    await _settle(tester);
    final full = tester.getSize(card).height;
    expect(mid, greaterThan(0));
    expect(mid, lessThan(full * 0.8), reason: 'still opening at 120 ms');
    expect(
      tester.getRect(card).bottom,
      lessThanOrEqualTo(
        tester.getRect(find.byKey(const Key('nexa_composer_field'))).top,
      ),
      reason: 'the whole card is in view above the composer',
    );
  });
}
