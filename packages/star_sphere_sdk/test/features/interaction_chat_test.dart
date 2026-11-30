// interaction/v1 in the chat timeline: an interaction renders under its
// tool call's card, one without a card is appended, and nothing renders
// without the capability (the confirmation card path stays).
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_bloc.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_event.dart';
import 'package:star_sphere_sdk/src/features/chat/presentation/nexa_chat_view.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

final class _NoApi implements StarSphereInteractionApi {
  List<InteractionView> open = const [];
  int openCalls = 0;

  @override
  Future<List<InteractionView>> openInteractions(String sessionId) async {
    openCalls++;
    return open;
  }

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

Map<String, Object?> _proposal(String title) => {
  'schema': 'interaction/v1',
  'kind': 'proposal',
  'title': {'en': title},
  'summary': {'en': 'Order 2 items for 25,000 IQD.'},
  'risk': 'normal',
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

Map<String, Object?> _view(String id, String toolCallId, String title) => {
  'interaction_id': id,
  'tool_call_id': toolCallId,
  'revision': 1,
  'kind': 'proposal',
  'state': 'presented',
  'payload_version': 'q1',
  'answerable': ['approve', 'reject'],
  'document': _proposal(title),
  'confirmation': {'ui': true, 'voice': false},
};

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late StarSphereClient client;
  late StarSphereInteractionController ix;
  late _NoApi api;
  const sid = 'ses_chat';

  setUp(() => ix = StarSphereInteractionController(api: api = _NoApi()));
  tearDown(() async {
    ix.dispose();
    await client.dispose();
  });

  Future<void> open(WidgetTester tester, Set<String> granted) async {
    client = await initMockClient();
    await ix.attachSession(sid, grantedTokens: granted);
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

  testWidgets('the chat binds its connection: connected → answerable; the '
      'view going away leaves the controller connected', (tester) async {
    await open(tester, _granted);
    expect(ix.offline, isFalse);
    expect(ix.answersAvailable, isTrue);
    await close(tester);
    expect(ix.offline, isFalse);
    expect(ix.answersAvailable, isTrue);
  });

  Future<ChatBloc> openWithReview(WidgetTester tester) async {
    await open(tester, _granted);
    ix.ingest(
      _event(sid, 'interaction_presented', _view('itx_A0000001', 'tc_1', 'R')),
    );
    await _settle(tester);
    await tester.pump(const Duration(seconds: 2));
    api.open = [InteractionView.tryParse(_view('itx_A0000001', 'tc_1', 'R'))!];
    return BlocProvider.of<ChatBloc>(
      tester.element(find.byKey(const Key('ix_surface'))),
    );
  }

  FilledButton confirm(WidgetTester tester) => tester.widget<FilledButton>(
    find.byKey(const Key('ix_confirm_itx_A0000001')),
  );

  testWidgets('executing: the composer stays usable under the strip; a '
      'failed outcome opens over it and the typed text survives', (
    tester,
  ) async {
    await openWithReview(tester);
    expect(find.byKey(const Key('ix_scrim')), findsOneWidget);
    Map<String, Object?> update(String state) => {
      'interaction_id': 'itx_A0000001',
      'tool_call_id': 'tc_1',
      'revision': 1,
      'state': state,
    };
    ix.ingest(_event(sid, 'interaction_updated', update('executing')));
    await _settle(tester);
    expect(
      find.byKey(const Key('ix_executing_strip_itx_A0000001')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('ix_scrim')), findsNothing);
    // Above the composer.
    expect(
      tester
          .getRect(find.byKey(const Key('ix_executing_strip_itx_A0000001')))
          .bottom,
      lessThanOrEqualTo(
        tester.getRect(find.byKey(const Key('nexa_composer_field'))).top,
      ),
    );
    await tester.tap(find.byKey(const Key('nexa_composer_field')));
    await tester.enterText(
      find.byKey(const Key('nexa_composer_field')),
      'still here',
    );
    await _settle(tester);
    expect(find.text('still here'), findsOneWidget);
    ix.ingest(_event(sid, 'interaction_updated', update('failed')));
    await _settle(tester);
    expect(find.byKey(const Key('ix_back_itx_A0000001')), findsOneWidget);
    expect(
      tester.getRect(find.byKey(const Key('ix_back_itx_A0000001'))).bottom,
      lessThanOrEqualTo(tester.view.physicalSize.height),
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('nexa_composer_field')))
          .controller!
          .text,
      'still here',
    );
  });

  testWidgets('a routine stream reconnect (< 2 s) is not offline: no '
      'banner, no re-read, Confirm stays armed', (tester) async {
    final bloc = await openWithReview(tester);
    expect(confirm(tester).onPressed, isNotNull);
    final reads = api.openCalls;
    bloc.add(
      const ChatTransportFailed(
        TransportException('Event stream interrupted.', retryable: true),
      ),
    );
    await tester.pump();
    expect(bloc.state.connection, ChatConnection.reconnecting);
    var sawBanner = false;
    for (
      var i = 0;
      i < 15 && bloc.state.connection != ChatConnection.connected;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
      sawBanner |= find
          .byKey(const Key('ix_surface_offline'))
          .evaluate()
          .isNotEmpty;
    }
    expect(bloc.state.connection, ChatConnection.connected);
    await tester.pump(const Duration(seconds: 3));
    expect(sawBanner, isFalse);
    expect(ix.offline, isFalse);
    expect(api.openCalls, reads, reason: 'nothing to re-read');
    expect(confirm(tester).onPressed, isNotNull);
    await close(tester);
  });

  testWidgets('a connection down for 2 s disables the open review with the '
      'offline banner; reconnecting re-reads and re-arms it', (tester) async {
    final bloc = await openWithReview(tester);
    final reads = api.openCalls;
    // Not retried automatically: stays down.
    bloc.add(
      const ChatTransportFailed(
        TransportException('Lost the stream.', retryable: false),
      ),
    );
    await tester.pump();
    expect(bloc.state.connection, isNot(ChatConnection.connected));
    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.byKey(const Key('ix_surface_offline')), findsNothing);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const Key('ix_surface_offline')), findsOneWidget);
    expect(confirm(tester).onPressed, isNull);

    bloc.add(const ChatStarted());
    for (
      var i = 0;
      i < 40 && bloc.state.connection != ChatConnection.connected;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(bloc.state.connection, ChatConnection.connected);
    await tester.pump();
    await tester.pump();
    expect(api.openCalls, greaterThan(reads));
    expect(find.byKey(const Key('ix_surface_offline')), findsNothing);
    expect(confirm(tester).onPressed, isNull, reason: 're-armed');
    await tester.pump(const Duration(seconds: 2));
    expect(confirm(tester).onPressed, isNotNull);
    await close(tester);
  });

  testWidgets('chips under the tool call (or appended without one); the '
      'newest review is in the surface; a chip re-opens its review', (
    tester,
  ) async {
    await open(tester, _granted);
    client.toolCalls.ingest(
      _event(sid, 'tool_call_updated', {
        'tool_call_id': 'tc_1',
        'tool': 'shop.order.place',
        'side': 'server',
        'status': 'awaiting_approval',
        'arguments': const <String, Object?>{},
      }),
    );
    ix
      ..ingest(
        _event(
          sid,
          'interaction_presented',
          _view('itx_A0000001', 'tc_1', 'Placed'),
        ),
      )
      ..ingest(
        _event(
          sid,
          'interaction_presented',
          _view('itx_B0000002', 'tc_2', 'Loose'),
        ),
      );
    await _settle(tester);

    // History: one chip per interaction, never the full card.
    final underCard = find.descendant(
      of: find
          .ancestor(
            of: find.byKey(const Key('labeeb_activity_tc_1')),
            matching: find.byType(Column),
          )
          .first,
      matching: find.byKey(const Key('ix_ref_itx_A0000001')),
    );
    expect(underCard, findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('nexa_loose_interactions')),
        matching: find.byKey(const Key('ix_ref_itx_B0000002')),
      ),
      findsOneWidget,
    );
    // The surface: exactly one active interaction (the newest review).
    expect(
      find.descendant(
        of: find.byKey(const Key('ix_surface')),
        matching: find.byKey(const Key('ix_card_itx_B0000002')),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('ix_card_itx_A0000001')), findsNothing);
    expect(find.byKey(const Key('ix_hint_tap')), findsOneWidget);

    // The review is drawn over the history with a scrim: the chips behind
    // it are reachable once it is minimised to its pill.
    expect(find.byKey(const Key('ix_scrim')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ix_surface_close')));
    await _settle(tester);
    expect(find.byKey(const Key('ix_scrim')), findsNothing);
    // A chip of an open review brings it into the surface.
    await tester.tap(find.byKey(const Key('ix_ref_itx_A0000001')));
    await _settle(tester);
    expect(
      find.descendant(
        of: find.byKey(const Key('ix_surface')),
        matching: find.byKey(const Key('ix_card_itx_A0000001')),
      ),
      findsOneWidget,
    );
    // ✕ only minimises: nothing is answered.
    await tester.tap(find.byKey(const Key('ix_surface_close')));
    await _settle(tester);
    expect(find.byKey(const Key('ix_surface_pill')), findsOneWidget);
    expect(
      ix.interaction('itx_A0000001')!.view.state,
      InteractionState.presented,
    );
    await close(tester);
  });

  testWidgets('without the capability nothing renders', (tester) async {
    await open(tester, const {'textChat', 'toolCalling'});
    ix.ingest(
      _event(sid, 'interaction_presented', _view('itx_C0000003', 'tc_3', 'X')),
    );
    await _settle(tester);
    expect(ix.enabled, isFalse);
    expect(find.byKey(const Key('ix_card_itx_C0000003')), findsNothing);
    expect(find.byKey(const Key('nexa_loose_interactions')), findsNothing);
    await close(tester);
  });

  testWidgets('a form review opens in Focus over the chat with a pinned '
      'footer; back / ✕ minimise it and its draft survives', (tester) async {
    await open(tester, {..._granted, 'interactions.form/1'});
    ix.ingest(
      _event(sid, 'interaction_presented', {
        ..._view('itx_F0000001', 'tc_9', 'Booking'),
        'answerable': ['approve', 'reject', 'edit'],
        'document': {
          ..._proposal('Booking'),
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
        },
      }),
    );
    await _settle(tester);
    expect(find.byKey(const Key('ix_scrim')), findsOneWidget);
    expect(
      find.byKey(const Key('ix_sticky_footer_itx_F0000001')),
      findsOneWidget,
    );
    final field = find.descendant(
      of: find.byKey(const Key('ix_field_note')),
      matching: find.byType(EditableText),
    );
    await tester.enterText(field, 'leave at the door');
    await _settle(tester);
    // Unsent edits: Confirm would approve the old values, so it waits.
    expect(find.byKey(const Key('ix_unsent_itx_F0000001')), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const Key('ix_confirm_itx_F0000001')),
          )
          .onPressed,
      isNull,
    );
    // Sending the edit fails (this platform refuses every answer): the
    // values were not applied, so Confirm stays unavailable.
    await tester.ensureVisible(find.byKey(const Key('ix_form_submit')));
    await tester.tap(find.byKey(const Key('ix_form_submit')));
    await _settle(tester);
    expect(find.byKey(const Key('ix_unsent_itx_F0000001')), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const Key('ix_confirm_itx_F0000001')),
          )
          .onPressed,
      isNull,
    );

    // Android back minimises the review (it does not leave the chat).
    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(find.byKey(const Key('ix_scrim')), findsNothing);
    expect(find.byKey(const Key('ix_surface_pill')), findsOneWidget);
    expect(
      ix.interaction('itx_F0000001')!.view.state,
      InteractionState.presented,
    );

    // Restored: back in Focus with the draft kept.
    await tester.tap(find.byKey(const Key('ix_surface_pill')));
    await _settle(tester);
    expect(find.byKey(const Key('ix_scrim')), findsOneWidget);
    expect(find.text('leave at the door'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a permission prompt of another tool call makes an open list '
      'step aside to its pill; nothing is sent', (tester) async {
    await open(tester, _granted);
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
    await _settle(tester);
    expect(find.byKey(const Key('ix_surface')), findsOneWidget);
    expect(find.byKey(const Key('ix_surface_pill')), findsNothing);

    client.toolCalls.ingest(
      _event(sid, 'tool_call_updated', {
        'tool_call_id': 'tc_loc',
        'tool': 'device.location.get_current',
        'side': 'client',
        'status': 'awaiting_approval',
        'arguments': const <String, Object?>{},
      }),
    );
    await _settle(tester);
    expect(find.byKey(const Key('ix_surface_pill')), findsOneWidget);
    expect(
      ix.interaction('itx_L0000001')!.view.state,
      InteractionState.presented,
    );
    await close(tester);
  });
}
