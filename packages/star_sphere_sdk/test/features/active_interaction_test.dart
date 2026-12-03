// Design "ActiveInteractionController": one active interaction per
// conversation surface, derived from the interaction store with no network
// call of its own; client-only minimise; visible holds on select / outcome.
import 'package:fake_async/fake_async.dart';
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
  @override
  Future<List<InteractionView>> openInteractions(String sessionId) async =>
      const [];
  @override
  Future<InteractionView> interaction(String sessionId, String id) =>
      throw UnimplementedError();
  @override
  Future<InteractionView> answerInteraction(
    String sessionId,
    String interactionId,
    InteractionAnswer answer,
  ) => throw UnimplementedError();
}

Map<String, Object?> _cards({int items = 2}) => {
  'schema': 'interaction/v1',
  'kind': 'cards',
  'layout': 'list',
  'title': {'en': 'Results'},
  'items': [
    for (var i = 0; i < items; i++)
      {
        'id': 'i$i',
        'title': {'en': 'Item $i'},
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

Map<String, Object?> _proposal({String risk = 'normal', int lines = 1}) => {
  'schema': 'interaction/v1',
  'kind': 'proposal',
  'title': {'en': 'Order'},
  'summary': {'en': 'Order 2 items.'},
  'risk': risk,
  'lines': [
    for (var i = 0; i < lines; i++)
      {
        'id': 'l$i',
        'label': {'en': 'Line $i'},
      },
  ],
};

int _seq = 0;

ConversationEvent _presented(
  String id, {
  required String kind,
  Map<String, Object?>? document,
  String toolCallId = 'tc_1',
}) => ConversationEvent.tryParse({
  'type': 'interaction_presented',
  'event_id': 'evt_${++_seq}',
  'session_id': _sid,
  'sequence': _seq,
  'occurred_at': DateTime.utc(2026, 11, 30, 10).toIso8601String(),
  'interaction_id': id,
  'tool_call_id': toolCallId,
  'revision': 1,
  'kind': kind,
  'state': 'presented',
  'requires_tap': false,
  'payload_version': kind == 'proposal' ? 'pv_1' : null,
  'answerable': kind == 'cards' ? ['select'] : ['approve', 'reject', 'cancel'],
  'document': document ?? (kind == 'cards' ? _cards() : _proposal()),
  'confirmation': {'ui': true, 'voice': false},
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
  'occurred_at': DateTime.utc(2026, 11, 30, 10).toIso8601String(),
  'interaction_id': id,
  'tool_call_id': toolCallId,
  'revision': 1,
  'state': state,
  'outcome': outcome,
})!;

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

  setUp(() async {
    _seq = 0;
    ix = StarSphereInteractionController(api: _Api());
    await ix.attachSession(_sid, grantedTokens: _granted);
    active = StarSphereActiveInteractionController(ix);
  });

  tearDown(() {
    active.dispose();
    ix.dispose();
  });

  test('nothing open: no active interaction', () {
    expect(active.activeId, isNull);
    expect(active.detent, isNull);
  });

  test('newest cards are active in peek; a newer list replaces it', () {
    ix.ingest(_presented('itx_A1', kind: 'cards'));
    expect(active.activeId, 'itx_A1');
    expect(active.detent, StarSphereSurfaceDetent.peek);
    ix
      ..ingest(_updated('itx_A1', 'superseded'))
      ..ingest(_presented('itx_B1', kind: 'cards', toolCallId: 'tc_2'));
    expect(active.activeId, 'itx_B1');
  });

  test('a review wins over a list; the list comes back after it', () {
    ix
      ..ingest(_presented('itx_A1', kind: 'cards'))
      ..ingest(_presented('itx_P1', kind: 'proposal', toolCallId: 'tc_2'));
    expect(active.activeId, 'itx_P1');
    expect(active.detent, StarSphereSurfaceDetent.sheet);
    ix.ingest(_updated('itx_P1', 'rejected', toolCallId: 'tc_2'));
    expect(active.activeId, 'itx_A1');
  });

  test('high risk or long reviews open focused', () {
    ix.ingest(
      _presented(
        'itx_P1',
        kind: 'proposal',
        document: _proposal(risk: 'high'),
      ),
    );
    expect(active.detent, StarSphereSurfaceDetent.focus);
    ix.ingest(
      _presented(
        'itx_P2',
        kind: 'proposal',
        toolCallId: 'tc_2',
        document: _proposal(lines: 5),
      ),
    );
    expect(active.activeId, 'itx_P2');
    expect(active.detent, StarSphereSurfaceDetent.focus);
  });

  test('expand / collapse switch peek and sheet', () {
    ix.ingest(_presented('itx_A1', kind: 'cards'));
    active.expand();
    expect(active.detent, StarSphereSurfaceDetent.sheet);
    active.collapse();
    expect(active.detent, StarSphereSurfaceDetent.peek);
  });

  test('minimise is client-only and the pill restores it', () {
    ix.ingest(_presented('itx_A1', kind: 'cards'));
    active.minimise();
    expect(active.minimised, isTrue);
    expect(active.activeId, 'itx_A1', reason: 'still open on the platform');
    expect(ix.interaction('itx_A1')!.view.state, InteractionState.presented);
    active.restore();
    expect(active.minimised, isFalse);
  });

  test('a choice stays visible for the select hold, then closes', () {
    fakeAsync((async) {
      ix.ingest(_presented('itx_A1', kind: 'cards'));
      ix.ingest(
        _updated(
          'itx_A1',
          'presented',
          outcome: {
            'selected': {'item_id': 'i0', 'action_id': 'choose'},
          },
        ),
      );
      expect(active.activeId, 'itx_A1');
      async.elapse(const Duration(milliseconds: 650));
      expect(active.activeId, isNull);
    });
  });

  test('a finished review holds, an unknown outcome stays until read', () {
    fakeAsync((async) {
      ix.ingest(_presented('itx_P1', kind: 'proposal'));
      ix.ingest(_updated('itx_P1', 'approved'));
      ix.ingest(_updated('itx_P1', 'executing'));
      expect(active.activeId, 'itx_P1');
      ix.ingest(_updated('itx_P1', 'succeeded'));
      expect(active.activeId, 'itx_P1');
      async.elapse(const Duration(milliseconds: 1250));
      expect(active.activeId, isNull);

      ix.ingest(_presented('itx_P2', kind: 'proposal', toolCallId: 'tc_2'));
      ix.ingest(_updated('itx_P2', 'approved', toolCallId: 'tc_2'));
      ix.ingest(_updated('itx_P2', 'outcome_unknown', toolCallId: 'tc_2'));
      async.elapse(const Duration(seconds: 10));
      expect(active.activeId, 'itx_P2', reason: 'never auto-closes');
      active.minimise();
      expect(active.activeId, isNull);
    });
  });

  test('a chip opens an open interaction; a closed one is not reopened', () {
    ix
      ..ingest(_presented('itx_A1', kind: 'cards'))
      ..ingest(_presented('itx_P1', kind: 'proposal', toolCallId: 'tc_2'));
    expect(active.open('itx_A1'), isTrue);
    expect(active.activeId, 'itx_A1');
    expect(active.detent, StarSphereSurfaceDetent.sheet);
    ix.ingest(_updated('itx_A1', 'superseded'));
    expect(active.open('itx_A1'), isFalse);
    expect(active.activeId, 'itx_P1');
  });

  test('a review that arrives wins over a list the user pinned', () {
    ix
      ..ingest(_presented('itx_A1', kind: 'cards'))
      ..ingest(_presented('itx_P1', kind: 'proposal', toolCallId: 'tc_2'));
    expect(active.open('itx_A1'), isTrue);
    expect(active.activeId, 'itx_A1');
    ix.ingest(_presented('itx_P2', kind: 'proposal', toolCallId: 'tc_3'));
    expect(active.activeId, 'itx_P2');
  });

  test('a review first answerable through an update is held too', () async {
    final held = StarSphereInteractionController(
      api: _Api(),
      presentArmingDelay: const Duration(milliseconds: 60),
    );
    addTearDown(held.dispose);
    await held.attachSession(_sid, grantedTokens: _granted);
    final pending = ConversationEvent.tryParse({
      'type': 'interaction_presented',
      'event_id': 'evt_p',
      'session_id': _sid,
      'sequence': 1,
      'occurred_at': DateTime.utc(2026, 11, 30, 10).toIso8601String(),
      'interaction_id': 'itx_P9',
      'tool_call_id': 'tc_9',
      'revision': 1,
      'kind': 'proposal',
      'state': 'pending',
      'requires_tap': false,
      'payload_version': 'pv_1',
      'answerable': <String>[],
      'document': _proposal(),
      'confirmation': {'ui': true, 'voice': false},
    })!;
    held.ingest(pending);
    final now = ConversationEvent.tryParse({
      'type': 'interaction_updated',
      'event_id': 'evt_u',
      'session_id': _sid,
      'sequence': 2,
      'occurred_at': DateTime.utc(2026, 11, 30, 10).toIso8601String(),
      'interaction_id': 'itx_P9',
      'tool_call_id': 'tc_9',
      'revision': 1,
      'state': 'presented',
      'answerable': ['approve', 'reject', 'cancel'],
    })!;
    held.ingest(now);
    final e = held.interaction('itx_P9')!;
    expect(e.view.answerable, contains(InteractionAction.approve));
    expect(e.canAnswer(InteractionAction.approve), isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(
      held.interaction('itx_P9')!.canAnswer(InteractionAction.approve),
      isTrue,
    );
  });

  test('an approval prompt makes a list step aside; reviews stay', () {
    ix.ingest(_presented('itx_A1', kind: 'cards'));
    active.expand();
    active.yieldToPrompt();
    expect(active.minimised, isTrue);
    expect(active.activeId, 'itx_A1', reason: 'still open, only minimised');
    expect(ix.interaction('itx_A1')!.view.state, InteractionState.presented);
    active.restore();
    expect(active.detent, StarSphereSurfaceDetent.peek);

    ix.ingest(_presented('itx_P1', kind: 'proposal', toolCallId: 'tc_2'));
    active.yieldToPrompt();
    expect(active.activeId, 'itx_P1');
    expect(active.minimised, isFalse, reason: 'a review never yields');
  });

  test('a sent message collapses an expanded list to Peek', () {
    ix.ingest(_presented('itx_A1', kind: 'cards'));
    active.expand();
    expect(active.detent, StarSphereSurfaceDetent.sheet);
    active.noteUserMessage();
    expect(active.detent, StarSphereSurfaceDetent.peek);
    expect(active.activeId, 'itx_A1');
  });

  test('typing collapses an expanded list to Peek and keeps the rest', () {
    ix.ingest(_presented('itx_A1', kind: 'cards'));
    var notified = 0;
    active
      ..open('itx_A1')
      ..addListener(() => notified++);
    expect(active.detent, StarSphereSurfaceDetent.sheet);
    active.noteUserTyping();
    expect(active.detent, StarSphereSurfaceDetent.peek);
    expect(active.activeId, 'itx_A1');
    expect(active.minimised, isFalse);
    expect(notified, 1);
    // Already at Peek: nothing changes, nothing is announced.
    active.noteUserTyping();
    expect(notified, 1);
    // A minimised list stays minimised.
    active
      ..expand()
      ..minimise()
      ..noteUserTyping();
    expect(active.minimised, isTrue);
    expect(ix.interaction('itx_A1')!.view.state, InteractionState.presented);
  });

  test('typing never collapses a review', () {
    ix.ingest(_presented('itx_R1', kind: 'proposal'));
    expect(active.detent, StarSphereSurfaceDetent.sheet);
    active.noteUserTyping();
    expect(active.detent, StarSphereSurfaceDetent.sheet);
    expect(active.minimised, isFalse);
  });

  test(
    'a newer revision of an unanswered review holds Confirm again',
    () async {
      final held = StarSphereInteractionController(
        api: _Api(),
        presentArmingDelay: const Duration(milliseconds: 60),
      );
      addTearDown(held.dispose);
      await held.attachSession(_sid, grantedTokens: _granted);
      held.ingest(_presented('itx_R1', kind: 'proposal'));
      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(
        held.interaction('itx_R1')!.canAnswer(InteractionAction.approve),
        isTrue,
      );
      held.ingest(
        ConversationEvent.tryParse({
          'type': 'interaction_presented',
          'event_id': 'evt_rev2',
          'session_id': _sid,
          'sequence': 99,
          'occurred_at': DateTime.utc(2026, 11, 30, 10).toIso8601String(),
          'interaction_id': 'itx_R1',
          'tool_call_id': 'tc_1',
          'revision': 2,
          'kind': 'proposal',
          'state': 'presented',
          'requires_tap': false,
          'payload_version': 'pv_2',
          'answerable': ['approve', 'reject', 'cancel'],
          'document': _proposal(lines: 2),
          'confirmation': {'ui': true, 'voice': false},
        })!,
      );
      expect(
        held.interaction('itx_R1')!.canAnswer(InteractionAction.approve),
        isFalse,
        reason: 'rev 2 changed what Confirm approves',
      );
      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(
        held.interaction('itx_R1')!.canAnswer(InteractionAction.approve),
        isTrue,
      );
    },
  );
}
