// Local interaction snapshots in the controller and the chat (design
// "History with compact references", "Session recovery & end"): chips of
// earlier sessions survive a restart read-only; open interactions that come
// back through `GET …/interactions?open=true` show the "restored" notice once
// and a restored review waits in Peek behind "Open review".
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart' show MockAuthProvider;
import 'package:star_sphere_sdk/src/features/chat/presentation/nexa_chat_view.dart';
import 'package:star_sphere_sdk/src/features/tools/sdk_temp_files.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

final class _Api implements StarSphereInteractionApi {
  List<Map<String, Object?>> open = [];
  int answers = 0;
  int restores = 0;

  @override
  Future<List<InteractionView>> openInteractions(String sessionId) async {
    restores++;
    return [for (final j in open) InteractionView.tryParse(j)!];
  }

  @override
  Future<InteractionView> interaction(String sessionId, String id) async =>
      InteractionView.tryParse(
        open.firstWhere((j) => j['interaction_id'] == id),
      )!;

  @override
  Future<InteractionView> answerInteraction(
    String sessionId,
    String id,
    InteractionAnswer answer,
  ) async {
    answers++;
    throw const StarSphereInteractionException(code: 'unavailable');
  }
}

const _granted = {
  'interactions',
  'interactions.proposal/1',
  'interactions.cards/1',
};

Map<String, Object?> _cardsView(
  String id, {
  String state = 'presented',
  String layout = 'list',
}) => {
  'interaction_id': id,
  'tool_call_id': 'tc_$id',
  'revision': 1,
  'kind': 'cards',
  'state': state,
  'answerable': ['select'],
  'document': {
    'schema': 'interaction/v1',
    'kind': 'cards',
    'layout': layout,
    'title': {'en': 'Nearby places'},
    'items': [
      for (var i = 0; i < 2; i++)
        {
          'id': 'i$i',
          'title': {'en': 'Place $i'},
          'actions': [
            {
              'id': 'choose',
              'kind': 'select',
              'label': {'en': 'Choose'},
            },
          ],
        },
    ],
  },
};

Map<String, Object?> _reviewView(String id, {int revision = 1}) => {
  'interaction_id': id,
  'tool_call_id': 'tc_$id',
  'revision': revision,
  'kind': 'proposal',
  'state': 'presented',
  'payload_version': 'pv1',
  'answerable': ['approve', 'reject'],
  'document': {
    'schema': 'interaction/v1',
    'kind': 'proposal',
    'title': {'en': 'Your cart'},
    'summary': {'en': 'Order 3 items for 25,000 IQD.'},
    'risk': 'normal',
  },
  'confirmation': {'ui': true, 'voice': false},
};

int _seq = 0;

ConversationEvent _presented(String sid, Map<String, Object?> view) =>
    ConversationEvent.tryParse({
      'type': 'interaction_presented',
      'event_id': 'evt_${++_seq}',
      'session_id': sid,
      'sequence': _seq,
      'occurred_at': DateTime.now().toUtc().toIso8601String(),
      ...view,
    })!;

StarSphereInteractionController _controller(
  _Api api,
  InteractionSnapshotStore store, {
  String conversation = 'conv_1',
}) =>
    StarSphereInteractionController(
        api: api,
        presentArmingDelay: const Duration(milliseconds: 300),
      )
      ..snapshots = store
      ..conversation = (() => conversation);

/// One run of the app: a list and a review shown, then the session ends.
Future<void> _firstRun(InteractionSnapshotStore store) async {
  final api = _Api();
  final ix = _controller(api, store);
  await ix.attachSession('ses_1', grantedTokens: _granted);
  ix
    ..ingest(_presented('ses_1', _cardsView('itx_cards')))
    ..ingest(_presented('ses_1', _reviewView('itx_review')))
    ..sessionEnded('ses_1');
  await pumpEventQueue();
  ix.dispose();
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
  group('controller', () {
    test('a restart draws earlier chips read-only; nothing stored is ever '
        'answered', () async {
      final store = InMemoryInteractionSnapshotStore();
      await _firstRun(store);
      expect(await store.load('conv_1'), hasLength(2));

      final api = _Api();
      final ix = _controller(api, store);
      await ix.attachSession('ses_2', grantedTokens: _granted);
      final ids = ix.interactions.map((e) => e.id).toList();
      expect(ids, ['itx_cards', 'itx_review']);
      final review = ix.interaction('itx_review')!;
      expect(review.stored, isTrue);
      expect(review.closedLocally, isTrue);
      expect(review.view.state, InteractionState.cancelled);
      expect(review.view.answerable, isEmpty);
      for (final a in InteractionAction.values) {
        expect(review.canAnswer(a), isFalse);
      }
      final r = await ix.approve('itx_review');
      expect(r.status, StarSphereAnswerStatus.notFound);
      final s = await ix.select('itx_cards', itemId: 'i0', actionId: 'choose');
      expect(s.status, StarSphereAnswerStatus.notFound);
      expect(api.answers, 0);
      ix.dispose();
    });

    test('another conversation (or no store) shows nothing stored', () async {
      final store = InMemoryInteractionSnapshotStore();
      await _firstRun(store);
      final other = _controller(_Api(), store, conversation: 'conv_2');
      await other.attachSession('ses_9', grantedTokens: _granted);
      expect(other.interactions, isEmpty);
      other.dispose();

      final none = StarSphereInteractionController(api: _Api());
      await none.attachSession('ses_9', grantedTokens: _granted);
      expect(none.interactions, isEmpty);
      none.dispose();
    });

    test('a stored id that comes back open is live, restored once and held '
        'before Confirm', () async {
      final store = InMemoryInteractionSnapshotStore();
      await store.save('conv_1', [
        InteractionSnapshot(
          view: InteractionView.tryParse(_reviewView('itx_review'))!,
          seenAt: DateTime.utc(2026, 11, 29),
        ),
      ]);
      final api = _Api()..open = [_reviewView('itx_review')];
      final ix = _controller(api, store);
      await ix.attachSession('ses_2', grantedTokens: _granted);
      final e = ix.interaction('itx_review')!;
      expect(e.stored, isFalse);
      expect(e.closedLocally, isFalse);
      expect(e.restored, isTrue);
      expect(e.isArming(), isTrue, reason: 'never pre-armed');
      expect(e.canAnswer(InteractionAction.approve), isFalse);
      expect(e.firstSeenAt, DateTime.utc(2026, 11, 29));
      expect(ix.interactions.where((i) => i.id == 'itx_review'), hasLength(1));

      // A reconnect to the same session restores again: no second notice.
      ix.acknowledgeRestored('itx_review');
      await ix.attachSession('ses_2', grantedTokens: _granted);
      expect(api.restores, 2);
      expect(ix.interaction('itx_review')!.restored, isFalse);
      ix.dispose();
    });

    test('a replaced revision is dropped from the store', () async {
      final store = InMemoryInteractionSnapshotStore();
      final ix = _controller(_Api(), store);
      await ix.attachSession('ses_1', grantedTokens: _granted);
      ix
        ..ingest(_presented('ses_1', _reviewView('itx_r1')))
        ..ingest(
          _presented('ses_1', {
            ..._reviewView('itx_r2', revision: 2),
            'supersedes': 'itx_r1',
          }),
        );
      await pumpEventQueue();
      expect((await store.load('conv_1')).map((s) => s.interactionId), [
        'itx_r2',
      ]);
      ix.dispose();
    });

    test('a deleted conversation is not written back on reset', () async {
      final store = InMemoryInteractionSnapshotStore();
      final ix = _controller(_Api(), store);
      await ix.attachSession('ses_1', grantedTokens: _granted);
      ix.ingest(_presented('ses_1', _cardsView('itx_cards')));
      await pumpEventQueue();
      expect(await store.load('conv_1'), hasLength(1));
      // History deletion: the store entry goes, then the chat starts over.
      ix.forgetSnapshots({'conv_1'});
      await store.remove('conv_1');
      ix
        ..sessionEnded('ses_1')
        ..reset();
      await pumpEventQueue();
      expect(await store.load('conv_1'), isEmpty);
      ix.dispose();
    });

    test('client signOut clears the store', () async {
      final store = InMemoryInteractionSnapshotStore();
      await _firstRun(store);
      final tmp = Directory.systemTemp.createTempSync('ix_signout_');
      SdkTempFiles.root = tmp;
      addTearDown(() {
        SdkTempFiles.root = null;
        tmp.deleteSync(recursive: true);
      });
      final client = await StarSphere.initialize(
        config: testConfig(),
        auth: MockAuthProvider(),
        overrides: NexaOverrides(chatTransport: fastMock()),
        interactionSnapshots: store,
        clientTools: NexaClientToolOptions(
          mediaStore: NexaMediaStore(root: Directory('${tmp.path}/m')),
        ),
      );
      expect(client.interactions.snapshots, same(store));
      addTearDown(client.dispose);
      // The receipts' entity links of this account go too.
      client.receiptEntities.remember(
        'tc_x',
        const StarSphereEntityRef(key: 'order:o1'),
      );
      await client.signOut();
      expect(await store.load('conv_1'), isEmpty);
      expect(client.receiptEntities.ofCall('tc_x'), isNull);
    });
  });

  group('chat', () {
    late StarSphereClient client;
    tearDown(() async => client.dispose());

    Future<void> pumpChat(
      WidgetTester tester,
      StarSphereInteractionController ix,
    ) async {
      client = await initMockClient();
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
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('after a restart the chip renders from the store and opens '
        'a read-only snapshot with no answer buttons', (tester) async {
      final store = InMemoryInteractionSnapshotStore();
      // The first run's real event queue (a restart is a new process).
      await tester.runAsync(() => _firstRun(store));
      final api = _Api();
      final ix = _controller(api, store);
      await ix.attachSession('ses_2', grantedTokens: _granted);
      await pumpChat(tester, ix);

      final chip = find.byKey(const Key('ix_ref_itx_cards'));
      expect(chip, findsOneWidget);
      expect(
        find.descendant(of: chip, matching: find.text('Session ended')),
        findsOneWidget,
      );
      final review = find.byKey(const Key('ix_ref_itx_review'));
      expect(review, findsOneWidget);
      expect(
        find.descendant(
          of: review,
          matching: find.text('Session ended before confirming'),
        ),
        findsOneWidget,
      );
      // Nothing stored is live: no surface.
      expect(find.byKey(const Key('ix_surface')), findsNothing);

      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ix_snapshot_itx_cards')), findsOneWidget);
      expect(find.text('Session ended — view only'), findsOneWidget);
      expect(find.text('Place 0'), findsOneWidget);
      expect(find.text('Choose'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const Key('ix_snapshot_itx_cards')),
          matching: find.byType(ButtonStyleButton),
        ),
        findsNothing,
      );
      expect(find.widgetWithText(FilledButton, 'Confirm'), findsNothing);
      expect(api.answers, 0);

      Navigator.of(tester.element(find.text('Place 0'))).pop();
      await tester.pumpAndSettle();
      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ix_snapshot_itx_review')), findsOneWidget);
      expect(find.text('Session ended — view only'), findsOneWidget);
      final sheet = find.byKey(const Key('ix_snapshot_itx_review'));
      expect(
        find.descendant(of: sheet, matching: find.byType(ButtonStyleButton)),
        findsNothing,
      );
      expect(api.answers, 0);

      await close(tester);
      ix.dispose();
    });

    testWidgets('a stored chip sits under its tool call; a stored grid '
        'snapshot has no action buttons', (tester) async {
      final store = InMemoryInteractionSnapshotStore();
      await tester.runAsync(() async {
        final first = _controller(_Api(), store);
        await first.attachSession('ses_1', grantedTokens: _granted);
        first
          ..ingest(_presented('ses_1', _cardsView('itx_grid', layout: 'grid')))
          ..sessionEnded('ses_1');
        await pumpEventQueue();
        first.dispose();
      });
      final api = _Api();
      final ix = _controller(api, store);
      await ix.attachSession('ses_2', grantedTokens: _granted);
      await pumpChat(tester, ix);
      Future<void> frames() async {
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      // The tool call comes back from history: the chip goes under it.
      client.toolCalls.ingest(
        ConversationEvent.tryParse({
          'type': 'tool_call_updated',
          'event_id': 'evt_${++_seq}',
          'session_id': 'ses_2',
          'sequence': _seq,
          'occurred_at': DateTime.now().toUtc().toIso8601String(),
          'tool_call_id': 'tc_itx_grid',
          'tool': 'places.search',
          'side': 'server',
          'status': 'completed',
          'arguments': const <String, Object?>{},
        })!,
      );
      await frames();
      final chip = find.byKey(const Key('ix_ref_itx_grid'));
      expect(chip, findsOneWidget);
      expect(find.byKey(const Key('nexa_loose_interactions')), findsNothing);
      final line = find.byKey(const Key('labeeb_activity_tc_itx_grid'));
      expect(line, findsOneWidget);
      expect(
        tester.getTopLeft(chip).dy,
        greaterThan(tester.getTopLeft(line).dy),
      );

      await tester.tap(chip);
      await frames();
      final sheet = find.byKey(const Key('ix_snapshot_itx_grid'));
      expect(sheet, findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.text('Place 1')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.byType(ButtonStyleButton)),
        findsNothing,
      );
      expect(api.answers, 0);
      Navigator.of(tester.element(sheet)).pop();
      await frames();
      await close(tester);
      ix.dispose();
    });

    testWidgets('a restored review waits in Peek with the notice and "Open '
        'review"; the notice shows once', (tester) async {
      final api = _Api()..open = [_reviewView('itx_review')];
      final ix = _controller(api, InMemoryInteractionSnapshotStore());
      await ix.attachSession('ses_2', grantedTokens: _granted);
      await pumpChat(tester, ix);

      expect(find.byKey(const Key('ix_surface')), findsOneWidget);
      expect(find.byKey(const Key('ix_restored_notice')), findsOneWidget);
      expect(
        find.text('Back to your open review · check it before confirming'),
        findsOneWidget,
      );
      expect(find.text('Review 1 · Restored'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('ix_restored_peek_itx_review')),
          matching: find.text('Order 3 items for 25,000 IQD.'),
        ),
        findsOneWidget,
      );
      final open = find.byKey(const Key('ix_restored_open_itx_review'));
      expect(open, findsOneWidget);
      // Peek is docked: no scrim, and Confirm is not offered there.
      expect(find.byKey(const Key('ix_scrim')), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Confirm'), findsNothing);

      await tester.tap(open);
      await tester.pump();
      expect(find.byKey(const Key('ix_restored_notice')), findsNothing);
      expect(find.text('Review 1 · Restored'), findsNothing);
      // Opened in its own detent, Confirm held again after opening.
      expect(find.byKey(const Key('ix_scrim')), findsOneWidget);
      expect(ix.interaction('itx_review')!.isArming(), isTrue);

      // A reconnect to the same session: no notice again.
      await ix.attachSession('ses_2', grantedTokens: _granted);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('ix_restored_notice')), findsNothing);
      expect(ix.interaction('itx_review')!.restored, isFalse);

      await close(tester);
      ix.dispose();
    });

    testWidgets('a restored list shows "Restored" in Peek', (tester) async {
      final api = _Api()..open = [_cardsView('itx_cards')];
      final ix = _controller(api, InMemoryInteractionSnapshotStore());
      await ix.attachSession('ses_2', grantedTokens: _granted);
      await pumpChat(tester, ix);
      expect(find.byKey(const Key('ix_surface')), findsOneWidget);
      expect(find.textContaining('Restored'), findsOneWidget);
      expect(find.byKey(const Key('ix_scrim')), findsNothing);
      await close(tester);
      ix.dispose();
    });
  });
}
