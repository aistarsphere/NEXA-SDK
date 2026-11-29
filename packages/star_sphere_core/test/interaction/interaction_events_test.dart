import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:test/test.dart';

Map<String, Object?> _env(String type, Map<String, Object?> fields) => {
  'type': type,
  'event_id': 'evt_1',
  'session_id': 'ses_1',
  'sequence': 41,
  'occurred_at': '2026-11-28T10:00:00.000Z',
  ...fields,
};

void main() {
  test('interaction_presented: envelope, id, revision and the view', () {
    final e = ConversationEvent.tryParse(
      _env('interaction_presented', {
        'interaction_id': 'itx_3f9KpQ2mZr7T',
        'tool_call_id': 'tc_1',
        'revision': 1,
        'kind': 'proposal',
        'state': 'presented',
        'expires_at': '2026-11-28T10:10:00.000Z',
        'supersedes': null,
        'superseded_by': null,
        'requires_tap': false,
        'payload_version': 'q_9c1e2b',
        'answerable': ['approve', 'reject', 'edit', 'cancel'],
        'confirmation': {'ui': true, 'voice': false},
        'future_member': 1,
        'document': {
          'schema': 'interaction/v1',
          'kind': 'proposal',
          'title': {'ar': 'طلب', 'en': 'Order'},
          'summary': {'en': 'Order 2 items.'},
          'risk': 'normal',
        },
      }),
    );
    expect(e, isA<InteractionPresentedEvent>());
    final p = e! as InteractionPresentedEvent;
    expect(p.sequence, 41);
    expect(p.interactionId, 'itx_3f9KpQ2mZr7T');
    expect(p.revision, 1);
    final v = p.view!;
    expect(v.kind, InteractionKind.proposal);
    expect(v.state, InteractionState.presented);
    expect(v.payloadVersion, 'q_9c1e2b');
    expect(v.expiresAt, DateTime.utc(2026, 11, 28, 10, 10));
    expect(v.confirmation!.voice, isFalse);
    expect(v.proposal!.title.pick('ar'), 'طلب');
    expect(v.accepts(InteractionAction.approve), isTrue);
  });

  test('interaction_updated: state, reason, outcome; unknown state kept', () {
    final e =
        ConversationEvent.tryParse(
              _env('interaction_updated', {
                'interaction_id': 'itx_3f9KpQ2mZr7T',
                'tool_call_id': 'tc_1',
                'revision': 1,
                'state': 'succeeded',
                'reason': null,
                'superseded_by': null,
                'approved_via': 'ui',
                'outcome': {'status': 'succeeded', 'message': 'Order placed.'},
              }),
            )
            as InteractionUpdatedEvent;
    expect(e.state, InteractionState.succeeded);
    final base = InteractionView.tryParse({
      'interaction_id': 'itx_3f9KpQ2mZr7T',
      'revision': 1,
      'kind': 'proposal',
      'state': 'executing',
      'answerable': ['approve'],
    })!;
    final next = base.applyUpdate(e.payload);
    expect(next.state, InteractionState.succeeded);
    expect(next.outcome!.message('en'), 'Order placed.');
    expect(next.approvedVia, 'ui');
    expect(next.answerable, isEmpty);

    final odd = base.applyUpdate({'state': 'brand_new_state'});
    expect(odd.state, InteractionState.executing);
  });

  test('cards selection outcome clears answerable', () {
    final base = InteractionView.tryParse({
      'interaction_id': 'itx_cards0001',
      'revision': 1,
      'kind': 'cards',
      'state': 'presented',
      'answerable': ['select'],
    })!;
    final next = base.applyUpdate({
      'state': 'presented',
      'outcome': {
        'selected': {'item_id': 'p1', 'action_id': 'choose', 'at': 'x'},
      },
    });
    expect(next.outcome!.selected!.itemId, 'p1');
    expect(next.answerable, isEmpty);
  });

  test('interaction event without interaction_id is unsupported', () {
    final e = ConversationEvent.tryParse(_env('interaction_updated', {}));
    expect(e, isA<UnsupportedEvent>());
  });

  test('tool_call_progress acknowledged: message and t_ack', () {
    final e =
        ConversationEvent.tryParse(
              _env('tool_call_progress', {
                'tool_call_id': 'tc_1',
                'tool': 'shop.place_order',
                'state': 'acknowledged',
                'message': {
                  'ar': 'جارٍ تجهيز طلبك…',
                  'en': 'Preparing your order…',
                },
                't_ack': '2026-11-28T10:00:00.120Z',
                'unknown': true,
              }),
            )
            as ToolCallProgressEvent;
    expect(e.isAcknowledged, isTrue);
    expect(e.messageText!.pick('en'), 'Preparing your order…');
    expect(e.ackAt, DateTime.parse('2026-11-28T10:00:00.120Z'));
  });

  test('tool_call_progress finished: timing marks', () {
    final e =
        ConversationEvent.tryParse(
              _env('tool_call_progress', {
                'tool_call_id': 'tc_1',
                'tool': 'shop.place_order',
                'state': 'finished',
                't_tool_start': '2026-11-28T10:00:00.121Z',
                't_tool_end': '2026-11-28T10:00:01.902Z',
              }),
            )
            as ToolCallProgressEvent;
    expect(e.isFinished, isTrue);
    expect(e.toolEndAt!.difference(e.toolStartAt!).inMilliseconds, 1781);
    expect(e.message, isNull);
  });

  test('tool_call_progress with malformed optional members still parses', () {
    final e = ConversationEvent.tryParse(
      _env('tool_call_progress', {
        'tool_call_id': 'tc_1',
        'tool': 't',
        'state': 'running',
        'message': 'plain string',
        't_ack': 12,
        'waited_s': 'x',
      }),
    );
    expect(e, isA<ToolCallProgressEvent>());
    final p = e! as ToolCallProgressEvent;
    expect(p.message, isNull);
    expect(p.tAck, isNull);
    expect(p.waitedS, isNull);
  });

  test('the reducer ignores interaction events', () {
    final e = ConversationEvent.tryParse(
      _env('interaction_presented', {'interaction_id': 'itx_AAAAAAAA'}),
    )!;
    final s = const ConversationReducer().reduce(const ConversationState(), e);
    expect(s.messages, isEmpty);
    expect(s.lastSequence, 41);
  });
}
