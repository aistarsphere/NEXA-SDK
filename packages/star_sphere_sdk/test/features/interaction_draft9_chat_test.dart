// interaction/v1 Draft 9 in the chat timeline: a receipt is a card at its
// place in the conversation (never a chip, never the active surface) and
// stays through newer interactions and the session end; lists, details and
// forms keep their reference chips; a detail opens in the surface.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/src/features/chat/presentation/nexa_chat_view.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';
import 'support/interaction_fixture.dart';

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

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late StarSphereClient client;
  late StarSphereInteractionController ix;
  const sid = fxSession;

  setUp(() => ix = StarSphereInteractionController(api: _NoApi()));
  tearDown(() async {
    ix.dispose();
    await client.dispose();
  });

  Future<void> open(WidgetTester tester) async {
    client = await initMockClient();
    await ix.attachSession(
      sid,
      grantedTokens: {...fxGranted9, 'textChat', 'toolCalling'},
    );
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

  testWidgets('a stored receipt of an earlier session is drawn again as a '
      'card with its typed facts, also when this session lacks values/1', (
    tester,
  ) async {
    final store = InMemoryInteractionSnapshotStore();
    final earlier = StarSphereInteractionController(api: _NoApi());
    await tester.runAsync(
      () => earlier.attachSession(sid, grantedTokens: fxGranted9),
    );
    earlier
      ..snapshots = store
      ..conversation = () => 'conv_1';
    earlier.ingest(
      fxPresented(
        'itx_R1',
        view: fxView9(
          'itx_R1',
          kind: 'receipt',
          document: fxContractDoc('receipt-order'),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    client = await initMockClient();
    earlier.dispose();

    ix
      ..snapshots = store
      ..conversation = () => 'conv_1';
    await tester.runAsync(
      () => ix.attachSession(
        // A new session, which negotiated Draft 8 only.
        'ses_next',
        grantedTokens: {...fxGranted, 'textChat', 'toolCalling'},
      ),
    );
    expect(ix.interaction('itx_R1')?.stored, isTrue);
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
    expect(find.byKey(const Key('ix_receipt')), findsOneWidget);
    expect(find.byKey(const Key('ix_status_confirmed')), findsOneWidget);
    expect(find.byKey(const Key('ix_typed_date')), findsOneWidget);
    expect(find.byKey(const Key('ix_ref_itx_R1')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await _settle(tester);
  });

  testWidgets('a receipt is a card in the conversation, not a chip and not '
      'the surface; it stays after a review and the session end', (
    tester,
  ) async {
    await open(tester);
    ix.ingest(
      fxPresented(
        'itx_R1',
        view: fxView9(
          'itx_R1',
          kind: 'receipt',
          document: fxContractDoc('receipt-order'),
        ),
      ),
    );
    await _settle(tester);
    expect(find.byKey(const Key('ix_receipt')), findsOneWidget);
    expect(find.text('Order confirmed'), findsOneWidget);
    expect(find.text('ORD-42'), findsOneWidget);
    expect(find.byKey(const Key('ix_ref_itx_R1')), findsNothing);
    expect(find.byKey(const Key('ix_surface')), findsNothing);

    // A detail keeps a chip in the history and opens in the surface.
    ix.ingest(
      fxPresented(
        'itx_D1',
        view: fxView9(
          'itx_D1',
          kind: 'detail',
          document: fxContractDoc('detail-story'),
          answerable: ['select'],
        ),
      ),
    );
    await _settle(tester);
    expect(find.byKey(const Key('ix_ref_itx_D1')), findsOneWidget);
    expect(find.byKey(const Key('ix_detail')), findsOneWidget);
    expect(find.byKey(const Key('ix_receipt')), findsOneWidget);

    // A review closes the detail; the receipt is untouched.
    ix
      ..ingest(fxPresented('itx_P1'))
      ..ingest(fxUpdated('itx_D1', 'superseded', reason: 'new_proposal'));
    await _settle(tester);
    expect(find.byKey(const Key('ix_receipt')), findsOneWidget);
    expect(find.byKey(const Key('ix_greyed_itx_R1')), findsNothing);

    ix.sessionEnded();
    await _settle(tester);
    expect(find.byKey(const Key('ix_receipt')), findsOneWidget);
    expect(find.byKey(const Key('ix_greyed_itx_R1')), findsNothing);
    expect(find.text('Order confirmed'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await _settle(tester);
  });
}
