// FX-03: an interaction `outcome` above the byte limit of documents
// (AUTH-19) is not kept in full: only its short, known members stay, so
// nothing large is held in memory or written to the snapshot file.
import 'dart:convert';

import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:test/test.dart';

int _bytes(Object? json) => utf8.encode(jsonEncode(json)).length;

Map<String, Object?> _view({Object? outcome, String kind = 'proposal'}) => {
  'interaction_id': 'itx_1',
  'tool_call_id': 'tc_1',
  'revision': 1,
  'kind': kind,
  'state': 'presented',
  'outcome': ?outcome,
};

final _big = 'x' * (InteractionCaps.maxBytes + 1);

void main() {
  test('a view with an oversized outcome keeps status and code only', () {
    final view = InteractionView.tryParse(
      _view(
        outcome: {
          'status': 'failed',
          'code': 'provider_error',
          'message': {'en': _big},
          'x_debug': _big,
        },
      ),
    )!;
    final outcome = view.outcome!;
    expect(outcome.status, 'failed');
    expect(outcome.code, 'provider_error');
    expect(outcome.message('en'), isNull);
    expect(outcome.raw.keys, unorderedEquals(['status', 'code']));
    expect(_bytes(outcome.raw), lessThan(200));
  });

  test('an update with an oversized outcome is bounded the same way', () {
    final view = InteractionView.tryParse(_view())!;
    final next = view.applyUpdate({
      'state': 'failed',
      'outcome': {'status': 'failed', 'message': _big},
    });
    expect(next.state, InteractionState.failed);
    expect(next.outcome!.status, 'failed');
    expect(next.outcome!.raw.containsKey('message'), isFalse);
    expect(_bytes(next.outcome!.raw), lessThan(200));
  });

  test('an oversized outcome keeps a recorded choice (a chosen list must '
      'not become answerable again)', () {
    final view = InteractionView.tryParse(
      _view(
        kind: 'cards',
        outcome: {
          'selected': {
            'item_id': 'i1',
            'action_id': 'choose',
            'at': '2026-12-01T10:00:00Z',
            'x_extra': _big,
          },
        },
      ),
    )!;
    final selected = view.outcome!.selected!;
    expect(selected.itemId, 'i1');
    expect(selected.actionId, 'choose');
    expect(selected.at, '2026-12-01T10:00:00Z');
    expect(_bytes(view.outcome!.raw), lessThan(200));
  });

  test('oversized members themselves are dropped, not truncated', () {
    final view = InteractionView.tryParse(
      _view(outcome: {'status': _big, 'code': 'c'}),
    )!;
    expect(view.outcome!.status, isNull);
    expect(view.outcome!.code, 'c');
  });

  test('the limit is in bytes, not characters', () {
    const chars = InteractionCaps.maxBytes ~/ 2 + 1000;
    final outcome = {'status': 'failed', 'message': 'ط' * chars};
    expect(jsonEncode(outcome).length, lessThan(InteractionCaps.maxBytes));
    final view = InteractionView.tryParse(_view(outcome: outcome))!;
    expect(view.outcome!.raw.containsKey('message'), isFalse);
  });

  test('at the limit: kept as it came', () {
    final empty = _bytes({'status': 'failed', 'message': ''});
    final outcome = {
      'status': 'failed',
      'message': 'x' * (InteractionCaps.maxBytes - empty),
    };
    expect(_bytes(outcome), InteractionCaps.maxBytes);
    final view = InteractionView.tryParse(_view(outcome: outcome))!;
    expect(view.outcome!.message('en'), outcome['message']);
    expect(view.outcome!.raw.keys, unorderedEquals(['status', 'message']));
  });
}
