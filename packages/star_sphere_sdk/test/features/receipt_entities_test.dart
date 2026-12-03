// Conversation-bound entity cards: receipts that document the same entity
// (an order placed, then its status asked) are one card in the
// conversation. The entity comes only from the receipts' authoritative tool
// results (through the host's resolver), is kept with the receipts' local
// snapshots (a restart, a history page without the result), and is never
// guessed from display text. The latest receipt is the entity's card
// (active, or final and read-only); earlier ones are its status history.
import 'package:clock/clock.dart';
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

/// AMEER-shaped results: `data.order {order_id, is_terminal}` or a
/// cancellation `data {order_id, cancelled}`.
StarSphereEntityRef? _orders(String tool, Map<String, Object?> result) {
  final data = result['data'];
  if (data is! Map) return null;
  final order = data['order'];
  if (order is Map && order['order_id'] is String) {
    return StarSphereEntityRef(
      key: 'order:${order['order_id']}',
      terminal: order['is_terminal'] == true,
    );
  }
  if (data['order_id'] is String && data['cancelled'] == true) {
    return StarSphereEntityRef(
      key: 'order:${data['order_id']}',
      terminal: true,
    );
  }
  return null;
}

Map<String, Object?> _receiptDoc(String status) => {
  ...fxContractDoc('receipt-order'),
  'status': {
    'code': status,
    'label': {'en': 'Status $status'},
    'tone': 'info',
  },
};

ConversationEvent _receipt(String id, String status) => fxPresented(
  id,
  view: fxView9(id, kind: 'receipt', document: _receiptDoc(status)),
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  group('StarSphereReceiptEntities', () {
    test('a successful result maps to its entity through the resolver; '
        'without a resolver, or for a result it does not know, nothing', () {
      final r = StarSphereReceiptEntities();
      r.noteResult('tc_1', 'food.place_order', {
        'data': {
          'order': {'order_id': 'o1'},
        },
      });
      expect(r.ofCall('tc_1'), isNull, reason: 'no resolver: no grouping');
      r.resolver = _orders;
      var notified = 0;
      r.addListener(() => notified++);
      r.noteResult('tc_1', 'food.place_order', {
        'data': {
          'order': {'order_id': 'o1', 'is_terminal': false},
        },
      });
      r.noteResult('tc_2', 'food.menu', {
        'data': {'items': <Object?>[]},
      });
      expect(r.ofCall('tc_1'), const StarSphereEntityRef(key: 'order:o1'));
      expect(r.ofCall('tc_2'), isNull);
      expect(notified, 1);
      // The same again changes nothing.
      r.noteResult('tc_1', 'food.place_order', {
        'data': {
          'order': {'order_id': 'o1', 'is_terminal': false},
        },
      });
      expect(notified, 1);
      r.clear();
      expect(r.ofCall('tc_1'), isNull, reason: 'sign-out keeps nothing');
    });

    test('a resolver that throws is ignored (the conversation goes on)', () {
      final r = StarSphereReceiptEntities(resolver: (_, _) => throw 'x');
      r.noteResult('tc_1', 't', {'a': 1});
      expect(r.ofCall('tc_1'), isNull);
    });

    test('entity refs round-trip; a malformed one is dropped', () {
      const ref = StarSphereEntityRef(key: 'order:o1', terminal: true);
      expect(StarSphereEntityRef.fromJson(ref.toJson()), ref);
      expect(StarSphereEntityRef.fromJson({'key': ''}), isNull);
      expect(StarSphereEntityRef.fromJson({'terminal': true}), isNull);
      expect(StarSphereEntityRef.fromJson('order:o1'), isNull);
    });
  });

  group('placing receipts', () {
    test('the latest receipt of an entity is its card; terminal comes from '
        'the latest; other entities and unknown receipts stay apart', () async {
      final ix = StarSphereInteractionController(api: _NoApi());
      final r = StarSphereReceiptEntities(resolver: _orders);
      ix.entities = r;
      await ix.attachSession(fxSession, grantedTokens: fxGranted9);
      final t0 = DateTime.utc(2026, 12, 3, 10);
      withClock(Clock.fixed(t0), () => ix.ingest(_receipt('itx_A1', 'placed')));
      withClock(
        Clock.fixed(t0.add(const Duration(minutes: 1))),
        () => ix.ingest(_receipt('itx_B1', 'placed')),
      );
      withClock(
        Clock.fixed(t0.add(const Duration(minutes: 5))),
        () => ix.ingest(_receipt('itx_A2', 'cancelled')),
      );
      withClock(
        Clock.fixed(t0.add(const Duration(minutes: 6))),
        () => ix.ingest(_receipt('itx_X', 'placed')),
      );
      r
        ..remember('tc_itx_A1', const StarSphereEntityRef(key: 'order:A'))
        ..remember(
          'tc_itx_A2',
          const StarSphereEntityRef(key: 'order:A', terminal: true),
        )
        ..remember('tc_itx_B1', const StarSphereEntityRef(key: 'order:B'));
      final places = starSpherePlaceReceipts(ix.interactions, r);
      expect(places['itx_A1']!.latest, isFalse);
      expect(places['itx_A2']!.latest, isTrue);
      expect(places['itx_A1']!.ref.terminal, isTrue, reason: 'as the latest');
      expect(places['itx_B1']!.latest, isTrue);
      expect(places['itx_B1']!.ref.terminal, isFalse);
      expect(places.containsKey('itx_X'), isFalse, reason: 'no entity known');
      expect(starSpherePlaceReceipts(ix.interactions, null), isEmpty);
      ix.dispose();
    });
  });

  group('kept with the snapshots', () {
    test('a snapshot round-trips its entity', () {
      final view = InteractionView.tryParse(
        fxView9('itx_R', kind: 'receipt', document: _receiptDoc('placed')),
      )!;
      final s = InteractionSnapshot(
        view: view,
        seenAt: DateTime.utc(2026, 12, 3),
        entity: const StarSphereEntityRef(key: 'order:o1'),
      );
      final back = InteractionSnapshot.fromJson(s.toJson())!;
      expect(back.entity, const StarSphereEntityRef(key: 'order:o1'));
      final plain = InteractionSnapshot(view: view, seenAt: s.seenAt);
      expect(plain.toJson().containsKey('entity'), isFalse);
      expect(InteractionSnapshot.fromJson(plain.toJson())!.entity, isNull);
    });

    test(
      'a receipt whose result arrived live is stored with its entity; '
      'after a restart (no result in the history) it is still grouped',
      () async {
        final store = InMemoryInteractionSnapshotStore();
        final live = StarSphereInteractionController(api: _NoApi());
        final r1 = StarSphereReceiptEntities(resolver: _orders);
        live
          ..entities = r1
          ..snapshots = store
          ..conversation = () => 'conv_1';
        await live.attachSession(fxSession, grantedTokens: fxGranted9);
        live.ingest(_receipt('itx_R1', 'placed'));
        // The approved write's result, after its receipt.
        r1.noteResult('tc_itx_R1', 'food.place_order', {
          'data': {
            'order': {'order_id': 'o1', 'is_terminal': false},
          },
        });
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        final saved = await store.load('conv_1');
        expect(saved.single.entity, const StarSphereEntityRef(key: 'order:o1'));
        live.dispose();

        // A new run: an empty registry; the stored snapshot names the entity.
        final r2 = StarSphereReceiptEntities(resolver: _orders);
        final next = StarSphereInteractionController(api: _NoApi())
          ..entities = r2
          ..snapshots = store
          ..conversation = () => 'conv_1';
        await next.attachSession('ses_next', grantedTokens: fxGranted9);
        await next.loadSnapshots();
        expect(next.interaction('itx_R1')?.stored, isTrue);
        expect(
          r2.ofCall('tc_itx_R1'),
          const StarSphereEntityRef(key: 'order:o1'),
        );
        next.dispose();
      },
    );
  });

  test(
    'a receipt seen during a call is stored by the call\'s controller '
    'with its entity; after the call and a restart the chat groups it',
    () async {
      final store = InMemoryInteractionSnapshotStore();
      final shared = StarSphereReceiptEntities(resolver: _orders);
      final call =
          StarSphereInteractionController(api: _NoApi(), fromCall: true)
            ..entities = shared
            ..snapshots = store
            ..conversation = () => 'conv_1';
      await call.attachSession(fxSession, grantedTokens: fxGranted9);
      call.ingest(_receipt('itx_V1', 'placed'));
      shared.noteResult('tc_itx_V1', 'food.place_order', {
        'data': {
          'order': {'order_id': 'o9'},
        },
      });
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      final saved = await store.load('conv_1');
      expect(saved.single.fromCall, isTrue);
      expect(saved.single.entity, const StarSphereEntityRef(key: 'order:o9'));
      call.dispose(); // the call ended

      final fresh = StarSphereReceiptEntities(resolver: _orders);
      final chat = StarSphereInteractionController(api: _NoApi())
        ..entities = fresh
        ..snapshots = store
        ..conversation = () => 'conv_1';
      await chat.attachSession('ses_chat', grantedTokens: fxGranted9);
      await chat.loadSnapshots();
      expect(chat.interaction('itx_V1')?.stored, isTrue);
      final places = starSpherePlaceReceipts(chat.interactions, fresh);
      expect(places['itx_V1']?.latest, isTrue);
      expect(places['itx_V1']?.ref.key, 'order:o9');
      chat.dispose();
    },
  );

  group('in the conversation', () {
    late StarSphereClient client;
    late StarSphereInteractionController ix;
    late StarSphereReceiptEntities entities;

    setUp(() {
      entities = StarSphereReceiptEntities(resolver: _orders);
      ix = StarSphereInteractionController(api: _NoApi())..entities = entities;
    });
    tearDown(() async {
      ix.dispose();
      await client.dispose();
    });

    Future<void> open(WidgetTester tester) async {
      client = await initMockClient();
      await ix.attachSession(
        fxSession,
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

    testWidgets('one order seen twice: the latest is its card (active, '
        'with when it was read), the earlier one a status-history line', (
      tester,
    ) async {
      await open(tester);
      ix.ingest(_receipt('itx_R1', 'placed'));
      await _settle(tester);
      // Before its result is known it is a plain receipt.
      expect(find.byKey(const Key('ix_entity_card_itx_R1')), findsNothing);
      entities.noteResult('tc_itx_R1', 'food.place_order', {
        'data': {
          'order': {'order_id': 'o1', 'is_terminal': false},
        },
      });
      await _settle(tester);
      expect(find.byKey(const Key('ix_entity_card_itx_R1')), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);

      // The user asks for the status: a new receipt of the same order.
      ix.ingest(_receipt('itx_R2', 'preparing'));
      entities.noteResult('tc_itx_R2', 'food.orders', {
        'data': {
          'order': {'order_id': 'o1', 'is_terminal': false},
        },
      });
      await _settle(tester);
      expect(find.byKey(const Key('ix_entity_card_itx_R2')), findsOneWidget);
      expect(find.byKey(const Key('ix_entity_card_itx_R1')), findsNothing);
      expect(find.byKey(const Key('ix_entity_history_itx_R1')), findsOneWidget);
      expect(
        find.byKey(const Key('ix_receipt_card_itx_R1')),
        findsNothing,
        reason: 'no second full card of the same order',
      );
      expect(find.textContaining('Status placed'), findsOneWidget);
      // The history line opens the earlier receipt as it was.
      await tester.tap(find.byKey(const Key('ix_entity_history_itx_R1')));
      await _settle(tester);
      expect(find.byKey(const Key('ix_receipt_card_itx_R1')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await _settle(tester);
    });

    testWidgets('a final status makes the card read-only history: compact, '
        'details on demand; the order is not shown as active', (tester) async {
      await open(tester);
      ix.ingest(_receipt('itx_R1', 'placed'));
      entities.noteResult('tc_itx_R1', 'food.place_order', {
        'data': {
          'order': {'order_id': 'o1', 'is_terminal': false},
        },
      });
      ix.ingest(_receipt('itx_R2', 'cancelled'));
      entities.noteResult('tc_itx_R2', 'food.cancel_order', {
        'data': {'order_id': 'o1', 'cancelled': true},
      });
      await _settle(tester);
      expect(find.text('Final'), findsOneWidget);
      expect(find.text('Active'), findsNothing);
      expect(find.byKey(const Key('ix_entity_compact_itx_R2')), findsOneWidget);
      expect(find.byKey(const Key('ix_receipt_card_itx_R2')), findsNothing);
      await tester.tap(find.byKey(const Key('ix_entity_details_itx_R2')));
      await _settle(tester);
      expect(find.byKey(const Key('ix_receipt_card_itx_R2')), findsOneWidget);
      // Two orders stay two cards.
      ix.ingest(_receipt('itx_S1', 'placed'));
      entities.noteResult('tc_itx_S1', 'food.place_order', {
        'data': {
          'order': {'order_id': 'o2'},
        },
      });
      await _settle(tester);
      expect(find.byKey(const Key('ix_entity_card_itx_S1')), findsOneWidget);
      expect(find.byKey(const Key('ix_entity_card_itx_R2')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await _settle(tester);
    });
  });
}
