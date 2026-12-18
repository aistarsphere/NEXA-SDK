// interaction/v1 Draft 9 (contract §15): typed facts, status, the new card
// members, detail, receipt, standalone form views, answers and outcomes.
// Data: the vendored contract fixtures (Engine commit e33936f).
import 'dart:convert';
import 'dart:io';

import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:test/test.dart';

const _root = 'test/fixtures/interaction_v1/fixtures';

Map<String, Object?> _obj(String path) =>
    (jsonDecode(File('$_root/$path').readAsStringSync()) as Map)
        .cast<String, Object?>();

InteractionFact _fact(Object? typed) => InteractionFact.tryParse({
  'label': {'en': 'L'},
  'value': {'en': 'text'},
  'typed': ?typed,
})!;

InteractionView _view(
  String kind, {
  List<String> answerable = const [],
  Map<String, Object?>? document,
  Map<String, Object?>? outcome,
  Map<String, Object?> extra = const {},
}) => InteractionView.tryParse({
  'interaction_id': 'itx_AAAAAAAA',
  'tool_call_id': 'tc_1',
  'revision': 3,
  'kind': kind,
  'state': 'presented',
  'payload_version': null,
  'answerable': answerable,
  'document': ?document,
  'outcome': ?outcome,
  ...extra,
})!;

void main() {
  group('typed facts (§15.1)', () {
    test('the 12 types', () {
      final money =
          _fact({
                'type': 'money',
                'amount': {'amount': '12.50', 'currency': 'USD'},
              }).typed!
              as InteractionTypedMoney;
      expect(money.amount.amount, '12.50');

      final price =
          _fact({
                'type': 'price',
                'amount': {'amount': '90.00', 'currency': 'USD'},
                'original': {'amount': '120.00', 'currency': 'USD'},
                'discount_percent': '25',
                'unit': {'en': 'per night'},
              }).typed!
              as InteractionTypedPrice;
      expect(price.original!.amount, '120.00');
      expect(price.discountPercent, '25');
      expect(price.unit!.pick('en'), 'per night');

      final date =
          _fact({'type': 'date', 'date': '2026-12-02'}).typed!
              as InteractionTypedDate;
      expect(date.date, '2026-12-02');
      expect(date.asDateTime, DateTime(2026, 12, 2));

      final time =
          _fact({'type': 'time', 'time': '14:05'}).typed!
              as InteractionTypedTime;
      expect([time.hour, time.minute], [14, 5]);

      final at =
          _fact({'type': 'datetime', 'at': '2026-12-01T11:00:00Z'}).typed!
              as InteractionTypedDateTime;
      expect(at.at.isUtc, isTrue);
      expect(at.at, DateTime.utc(2026, 12, 1, 11));

      final dur =
          _fact({'type': 'duration', 'minutes': 2880}).typed!
              as InteractionTypedDuration;
      expect(dur.duration, const Duration(days: 2));

      final qty =
          _fact({
                'type': 'quantity',
                'value': 3,
                'unit': {'en': 'seats'},
              }).typed!
              as InteractionTypedQuantity;
      expect(qty.value, 3);
      expect(qty.unit!.pick('en'), 'seats');

      final number =
          _fact({'type': 'number', 'value': '28.125'}).typed!
              as InteractionTypedNumber;
      expect(number.value, isA<String>());
      expect(number.value, '28.125');

      expect(
        (_fact({'type': 'percent', 'value': '10'}).typed!
                as InteractionTypedPercent)
            .value,
        '10',
      );
      final rating =
          _fact({'type': 'rating', 'value': '4.7', 'max': 5}).typed!
              as InteractionTypedRating;
      expect([rating.value, rating.max], ['4.7', 5]);

      final status =
          _fact({
                'type': 'status',
                'code': 'in_stock',
                'label': {'en': 'In stock'},
                'tone': 'positive',
              }).typed!
              as InteractionTypedStatus;
      expect(status.status.code, 'in_stock');
      expect(status.status.tone, InteractionTone.positive);

      expect(
        (_fact({'type': 'boolean', 'value': true}).typed!
                as InteractionTypedBoolean)
            .value,
        isTrue,
      );
    });

    test('every typed value names its wire type', () {
      const types = [
        'money',
        'price',
        'date',
        'time',
        'datetime',
        'duration',
        'quantity',
        'number',
        'percent',
        'rating',
        'status',
        'boolean',
      ];
      final samples = <String, Map<String, Object?>>{
        'money': {
          'amount': {'amount': '1', 'currency': 'USD'},
        },
        'price': {
          'amount': {'amount': '1', 'currency': 'USD'},
        },
        'date': {'date': '2026-01-01'},
        'time': {'time': '00:00'},
        'datetime': {'at': '2026-01-01T00:00:00Z'},
        'duration': {'minutes': 0},
        'quantity': {'value': 0},
        'number': {'value': '0'},
        'percent': {'value': '0'},
        'rating': {'value': '0', 'max': 1},
        'status': {
          'code': 'a',
          'label': {'en': 'A'},
          'tone': 'info',
        },
        'boolean': {'value': false},
      };
      for (final t in types) {
        expect(_fact({'type': t, ...samples[t]!}).typed?.type, t, reason: t);
      }
    });

    test('tolerant: the fact is kept, `value` is the fallback', () {
      for (final typed in <Object?>[
        null,
        'nope',
        {'type': 'future_type', 'x': 1},
        {'type': 'money'},
        {'type': 'money', 'amount': 12.5},
        {'type': 'number', 'value': 3.5},
        {'type': 'percent', 'value': 'ten'},
        {'type': 'rating', 'value': '4', 'max': 0},
        {'type': 'date', 'date': '2 Dec'},
        {'type': 'time', 'time': '25:00'},
        {'type': 'datetime', 'at': 'soon'},
        {'type': 'duration', 'minutes': -1},
        {'type': 'boolean', 'value': 'yes'},
        {'type': 'status', 'code': 'a', 'tone': 'positive'},
      ]) {
        final f = _fact(typed);
        expect(f.typed, isNull, reason: '$typed');
        expect(f.value.pick('en'), 'text', reason: '$typed');
      }
      // The invalid fixture: the document and its fact both survive.
      final doc =
          InteractionDocument.parse(_obj('invalid/typed-unknown-type.json'))
              as DetailDocument;
      expect(doc.facts.single.typed, isNull);
      expect(doc.facts.single.value.isEmpty, isFalse);
    });

    test('a price original in another currency is not struck through', () {
      final p =
          _fact({
                'type': 'price',
                'amount': {'amount': '90', 'currency': 'USD'},
                'original': {'amount': '120', 'currency': 'EUR'},
              }).typed!
              as InteractionTypedPrice;
      expect(p.original, isNull);
    });
  });

  group('status and original_price', () {
    test('tone falls back to neutral; unusable status is dropped', () {
      expect(
        InteractionStatus.tryParse({
          'code': 'x',
          'label': {'en': 'X'},
          'tone': 'sparkly',
        })!.tone,
        InteractionTone.neutral,
      );
      expect(InteractionTone.fromWire(null), InteractionTone.neutral);
      expect(InteractionStatus.tryParse({'code': 'x'}), isNull);
      // The invalid fixture keeps its item, with a neutral chip.
      final doc =
          InteractionDocument.parse(_obj('invalid/status-bad-tone.json'))
              as CardsDocument;
      expect(doc.items.single.status!.tone, InteractionTone.neutral);
    });

    test('item original_price needs a price in the same currency', () {
      final ok =
          InteractionDocument.parse(_obj('valid/cards-multi-select-paged.json'))
              as CardsDocument;
      expect(ok.item('p1')!.originalPrice!.amount, '5.00');
      expect(ok.item('p1')!.status!.tone, InteractionTone.positive);
      expect(ok.item('p2')!.originalPrice, isNull);
      final bad =
          InteractionDocument.parse(
                _obj('invalid/price-original-currency.json'),
              )
              as CardsDocument;
      expect(bad.items.single.price, isNotNull);
      expect(bad.items.single.originalPrice, isNull);
    });
  });

  group('cards/2', () {
    final doc =
        InteractionDocument.parse(_obj('valid/cards-multi-select-paged.json'))
            as CardsDocument;

    test('selection, page, expires_at, invoke action', () {
      expect(doc.isMultiSelect, isTrue);
      expect(doc.selection!.minSelected, 1);
      expect(doc.selection!.maxSelected, 3);
      expect(doc.selection!.submitLabel!.pick('ar'), 'أضف');
      expect(doc.selection!.allows(0), isFalse);
      expect(doc.selection!.allows(1), isTrue);
      expect(doc.selection!.allows(3), isTrue);
      expect(doc.selection!.allows(4), isFalse);
      expect(doc.page!.hasNext, isTrue);
      expect(doc.page!.total, 24);
      expect(doc.page!.label!.pick('en'), 'More add-ons');
      expect(doc.expiresAt, DateTime.utc(2026, 12, 1, 10));
      final p1 = doc.item('p1')!;
      expect(p1.action('details')!.kind, InteractionCardActionKind.invoke);
      expect(p1.action('pick')!.kind, InteractionCardActionKind.select);
      expect(p1.facts.single.typed, isA<InteractionTypedRating>());
    });

    test('view shape: invoke without tool/arguments, next: {}', () {
      // This "invalid" provider fixture IS the shape a client is sent.
      final v =
          InteractionDocument.parse(
                _obj('invalid/invoke-without-arguments.json'),
              )
              as CardsDocument;
      expect(
        v.items.single.actions.single.kind,
        InteractionCardActionKind.invoke,
      );
      final paged =
          InteractionDocument.parse({
                'schema': 'interaction/v1',
                'kind': 'cards',
                'layout': 'list',
                'page': {'next': <String, Object?>{}},
                'items': <Object>[],
              })
              as CardsDocument;
      expect(paged.page!.hasNext, isTrue);
    });

    test('a Draft 8 list has none of it; a page without next has no more', () {
      final d8 =
          InteractionDocument.parse(_obj('valid/cards-results.json'))
              as CardsDocument;
      expect(d8.selection, isNull);
      expect(d8.isMultiSelect, isFalse);
      expect(d8.page, isNull);
      expect(d8.expiresAt, isNull);
      final last =
          InteractionDocument.parse({
                'schema': 'interaction/v1',
                'kind': 'cards',
                'layout': 'list',
                'page': {'total': 24},
                'selection': {'mode': 'future'},
                'items': <Object>[],
              })
              as CardsDocument;
      expect(last.page!.hasNext, isFalse);
      expect(last.selection, isNull);
    });

    test('unknown action kinds are dropped, the item is kept', () {
      final d =
          InteractionDocument.parse({
                'schema': 'interaction/v1',
                'kind': 'cards',
                'layout': 'list',
                'items': [
                  {
                    'id': 'a',
                    'title': {'en': 'A'},
                    'actions': [
                      {
                        'id': 'x',
                        'label': {'en': 'X'},
                        'kind': 'teleport',
                      },
                      {
                        'id': 'y',
                        'label': {'en': 'Y'},
                        'kind': 'select',
                      },
                    ],
                  },
                ],
              })
              as CardsDocument;
      expect(d.items.single.actions.single.id, 'y');
    });
  });

  group('detail', () {
    test('stay: every member', () {
      final d =
          InteractionDocument.parse(_obj('valid/detail-stay.json'))
              as DetailDocument;
      expect(d.kind, 'detail');
      expect(d.title.pick('en'), 'Harbour Hotel');
      expect(d.subtitle, isNotNull);
      expect(d.images.single.url, startsWith('https://'));
      expect(d.badges, hasLength(1));
      expect(d.status!.code, 'available');
      expect(d.price!.amount, '90.00');
      expect(d.originalPrice!.amount, '120.00');
      expect(d.facts.first.typed, isA<InteractionTypedDateTime>());
      expect(d.facts.last.typed, isA<InteractionTypedDuration>());
      expect(d.sections, hasLength(2));
      expect(d.sections.first.facts.first.typed, isA<InteractionTypedNumber>());
      expect(d.sections.first.facts.last.typed, isA<InteractionTypedBoolean>());
      expect(d.sections.last.items.single.id, 'n1');
      expect(d.action('choose')!.kind, InteractionCardActionKind.select);
      expect(d.action('reviews')!.kind, InteractionCardActionKind.invoke);
      expect(d.expiresAt, isNull);
    });

    test('story: body and an open_url action', () {
      final d =
          InteractionDocument.parse(_obj('valid/detail-story.json'))
              as DetailDocument;
      expect(d.body, isNotNull);
      expect(
        d.actions.any((a) => a.kind == InteractionCardActionKind.openUrl),
        isTrue,
      );
    });

    test('caps; section items never carry actions', () {
      Map<String, Object?> img(int i) => {
        'url': 'https://media.example.com/$i.jpg',
        'alt': {'en': 'a'},
      };
      Map<String, Object?> fact(int i) => {
        'label': {'en': 'l$i'},
        'value': {'en': 'v'},
      };
      final d =
          InteractionDocument.parse({
                'schema': 'interaction/v1',
                'kind': 'detail',
                'title': {'en': 'T'},
                'future_member': 1,
                'images': [for (var i = 0; i < 12; i++) img(i)],
                'facts': [for (var i = 0; i < 30; i++) fact(i)],
                'sections': [
                  for (var s = 0; s < 14; s++)
                    {
                      'facts': [for (var i = 0; i < 30; i++) fact(i)],
                      'items': [
                        for (var i = 0; i < 30; i++)
                          {
                            'id': 'i$i',
                            'title': {'en': 'I'},
                            'actions': [
                              {
                                'id': 'c',
                                'label': {'en': 'C'},
                                'kind': 'select',
                              },
                            ],
                          },
                      ],
                    },
                ],
                'actions': [
                  for (var i = 0; i < 9; i++)
                    {
                      'id': 'a$i',
                      'label': {'en': 'A'},
                      'kind': 'select',
                    },
                ],
              })
              as DetailDocument;
      expect(d.images, hasLength(InteractionCaps.detailImages));
      expect(d.facts, hasLength(InteractionCaps.facts));
      expect(d.sections, hasLength(InteractionCaps.detailSections));
      expect(
        d.sections.first.facts,
        hasLength(InteractionCaps.detailSectionFacts),
      );
      expect(
        d.sections.first.items,
        hasLength(InteractionCaps.detailSectionItems),
      );
      expect(d.sections.first.items.first.actions, isEmpty);
      expect(d.actions, hasLength(InteractionCaps.detailActions));
      // The proposal's own image cap is unchanged.
      expect(InteractionCaps.images, 4);
    });
  });

  group('receipt', () {
    test('order: every member', () {
      final r =
          InteractionDocument.parse(_obj('valid/receipt-order.json'))
              as ReceiptDocument;
      expect(r.kind, 'receipt');
      expect(r.title.pick('ar'), isNotEmpty);
      expect(r.status!.code, 'confirmed');
      expect(r.status!.tone, InteractionTone.positive);
      expect(r.summary, isNotNull);
      expect(r.reference!.label.pick('en'), 'Order');
      expect(r.reference!.value.pick('en'), 'ORD-42');
      expect(r.issuedAt, DateTime.utc(2026, 11, 30, 20));
      expect(r.facts.first.typed, isA<InteractionTypedDate>());
      expect(r.facts.last.typed, isA<InteractionTypedPercent>());
      expect(r.lines.single.amount!.amount, '8.00');
      expect(r.totals.single.emphasis, isTrue);
      expect(r.actions.single.kind, InteractionCardActionKind.openUrl);
      expect(r.actions.single.url, startsWith('https://'));
    });

    test('only open_url actions survive; a missing status keeps it', () {
      final r =
          InteractionDocument.parse(_obj('invalid/receipt-invoke-action.json'))
              as ReceiptDocument;
      expect(r.actions, isEmpty);
      final noStatus =
          InteractionDocument.parse(_obj('invalid/receipt-without-status.json'))
              as ReceiptDocument;
      expect(noStatus.status, isNull);
      expect(noStatus.title.isEmpty, isFalse);
    });

    test('a receipt view accepts nothing, whatever it says', () {
      final v = _view(
        'receipt',
        answerable: ['select', 'approve', 'cancel'],
        document: _obj('valid/receipt-order.json'),
      );
      expect(v.kind, InteractionKind.receipt);
      expect(v.kind.isHistory, isTrue);
      expect(v.receipt, isNotNull);
      for (final a in InteractionAction.values) {
        expect(v.accepts(a), isFalse, reason: a.name);
      }
    });
  });

  group('views, answerable, outcome', () {
    test('kinds and the new answer actions', () {
      expect(InteractionKind.fromWire('form'), InteractionKind.form);
      expect(InteractionKind.fromWire('detail'), InteractionKind.detail);
      expect(InteractionKind.fromWire('receipt'), InteractionKind.receipt);
      expect(InteractionKind.fromWire('future'), InteractionKind.unknown);
      final v = _view(
        'cards',
        answerable: ['select', 'invoke', 'more', 'future'],
      );
      expect(v.answerable, {
        InteractionAction.select,
        InteractionAction.invoke,
        InteractionAction.more,
      });
      final f = _view(
        'form',
        answerable: ['submit', 'cancel'],
        document: _obj('valid/form-standalone.json'),
      );
      expect(f.kind, InteractionKind.form);
      expect(f.form, isNotNull);
      expect(f.proposal, isNull);
      expect(f.accepts(InteractionAction.submit), isTrue);
      expect(f.accepts(InteractionAction.approve), isFalse);
      final d = _view('detail', document: _obj('valid/detail-stay.json'));
      expect(d.detail, isNotNull);
    });

    test('the document token of each kind', () {
      expect(
        InteractionCapabilities.forKind(InteractionKind.form),
        'interactions.form/2',
      );
      expect(
        InteractionCapabilities.forKind(InteractionKind.detail),
        'interactions.detail/1',
      );
      expect(
        InteractionCapabilities.forKind(InteractionKind.receipt),
        'interactions.receipt/1',
      );
      expect(InteractionCapabilities.values, 'interactions.values/1');
      expect(InteractionCapabilities.cards2, 'interactions.cards/2');
    });

    test('a recorded answer survives a later update without an outcome; '
        'another outcome is still cleared', () {
      // Contract §2.3 / §15.2: a choice and a submission are recorded once.
      final f = _view('form', answerable: ['submit', 'cancel']).applyUpdate({
        'state': 'presented',
        'outcome': {
          'submitted': {
            'values': {'name': 'Sara'},
            'at': '2026-12-01T10:00:00Z',
          },
        },
      });
      final superseded = f.applyUpdate({
        'state': 'superseded',
        'reason': 'new_proposal',
        'superseded_by': null,
        'outcome': null,
      });
      expect(superseded.state, InteractionState.superseded);
      expect(superseded.outcome!.submitted!.values, {'name': 'Sara'});
      expect(superseded.answerable, isEmpty);

      final l = _view('cards', answerable: ['select']).applyUpdate({
        'state': 'presented',
        'outcome': {
          'selected': {
            'item_ids': ['p1', 'p2'],
            'action_id': 'pick',
          },
        },
      });
      final expired = l.applyUpdate({'state': 'expired', 'outcome': null});
      expect(expired.outcome!.selected!.itemIds, ['p1', 'p2']);

      // Not a record (a review's progress): cleared as before.
      final p = _view('proposal').applyUpdate({
        'state': 'executing',
        'outcome': {'status': 'pending'},
      });
      expect(p.outcome!.isPending, isTrue);
      expect(
        p.applyUpdate({'state': 'executing', 'outcome': null}).outcome,
        isNull,
      );
    });

    test('outcome.submitted; a recorded answer clears answerable', () {
      final f = _view('form', answerable: ['submit', 'cancel']);
      final after = f.applyUpdate({
        'state': 'presented',
        'outcome': {
          'submitted': {
            'values': {'name': 'Sara', 'seats': 2},
            'at': '2026-12-01T10:00:00Z',
          },
        },
      });
      expect(after.outcome!.submitted!.values, {'name': 'Sara', 'seats': 2});
      expect(after.outcome!.submitted!.at, '2026-12-01T10:00:00Z');
      expect(after.outcome!.isRecorded, isTrue);
      expect(after.answerable, isEmpty);
      expect(after.state, InteractionState.presented);
    });

    test('outcome.selected: one item, several items, a detail action', () {
      final one = const InteractionOutcome({
        'selected': {'item_id': 'p1', 'action_id': 'choose'},
      }).selected!;
      expect(one.itemId, 'p1');
      expect(one.itemIds, ['p1']);
      final many = const InteractionOutcome({
        'selected': {
          'item_ids': ['p1', 'p2'],
          'action_id': 'pick',
          'at': 't',
        },
      }).selected!;
      expect(many.itemIds, ['p1', 'p2']);
      expect(many.itemId, 'p1');
      expect(many.actionId, 'pick');
      final detail = const InteractionOutcome({
        'selected': {'action_id': 'choose'},
      }).selected!;
      expect(detail.itemIds, isEmpty);
      expect(detail.actionId, 'choose');
    });

    test('an oversized outcome keeps the recorded answer, not the data', () {
      final big = InteractionOutcome.bounded({
        'submitted': {
          'values': {'notes': 'x' * (InteractionCaps.maxBytes + 10)},
          'at': '2026-12-01T10:00:00Z',
        },
      });
      expect(big.submitted!.values, isEmpty);
      expect(big.submitted!.at, '2026-12-01T10:00:00Z');
      final sel = InteractionOutcome.bounded({
        'junk': 'x' * (InteractionCaps.maxBytes + 10),
        'selected': {
          'item_ids': ['p1', 'p2'],
          'action_id': 'pick',
        },
      });
      expect(sel.selected!.itemIds, ['p1', 'p2']);
      expect(sel.raw.containsKey('junk'), isFalse);
    });

    test('reasons are an open set kept as sent', () {
      final v = _view('cards', answerable: ['select']);
      for (final r in [
        InteractionReason.newDetail,
        InteractionReason.newForm,
        InteractionReason.nextPage,
        InteractionReason.newCards,
        InteractionReason.newProposal,
        InteractionReason.expired,
        InteractionReason.userCancelled,
        'reason_from_2031',
      ]) {
        final u = v.applyUpdate({'state': 'superseded', 'reason': r});
        expect(u.reason, r);
        expect(u.state, InteractionState.superseded);
        expect(u.answerable, isEmpty);
      }
    });

    test('invoked is read from an answer response', () {
      final v = _view(
        'cards',
        answerable: ['select', 'invoke'],
        extra: {
          'invoked': {
            'tool_call_id': 'tc_9',
            'status': 'succeeded',
            'interaction_id': 'itx_BBBBBBBB',
          },
        },
      );
      expect(v.invoked!.toolCallId, 'tc_9');
      expect(v.invoked!.status, 'succeeded');
      expect(v.invoked!.interactionId, 'itx_BBBBBBBB');
      expect(_view('cards').invoked, isNull);
      expect(_view('cards', extra: {'invoked': 'nope'}).invoked, isNull);
    });
  });

  group('answer bodies (handoff "Answers" table): exact JSON', () {
    final cards = _view('cards', answerable: ['select', 'invoke', 'more']);
    final detail = _view('detail', answerable: ['select', 'invoke']);
    final form = _view('form', answerable: ['submit', 'cancel']);

    test('multi select', () {
      expect(
        InteractionAnswer.selectMany(
          cards,
          itemIds: ['p1', 'p2'],
          actionId: 'pick',
        ).toJson(),
        {
          'action': 'select',
          'revision': 3,
          'item_ids': ['p1', 'p2'],
          'action_id': 'pick',
        },
      );
    });

    test('detail select names only the action', () {
      expect(
        InteractionAnswer.selectAction(detail, actionId: 'choose').toJson(),
        {'action': 'select', 'revision': 3, 'action_id': 'choose'},
      );
    });

    test('invoke: the action (and its item); never a tool or arguments', () {
      expect(
        InteractionAnswer.invoke(
          cards,
          itemId: 'p1',
          actionId: 'details',
        ).toJson(),
        {
          'action': 'invoke',
          'revision': 3,
          'item_id': 'p1',
          'action_id': 'details',
        },
      );
      expect(InteractionAnswer.invoke(detail, actionId: 'reviews').toJson(), {
        'action': 'invoke',
        'revision': 3,
        'action_id': 'reviews',
      });
    });

    test('more', () {
      expect(InteractionAnswer.more(cards).toJson(), {
        'action': 'more',
        'revision': 3,
      });
    });

    test('form submit and cancel', () {
      expect(
        InteractionAnswer.submit(form, {'name': 'Sara', 'seats': 2}).toJson(),
        {
          'action': 'submit',
          'revision': 3,
          'values': {'name': 'Sara', 'seats': 2},
        },
      );
      expect(InteractionAnswer.cancel(form).toJson(), {
        'action': 'cancel',
        'revision': 3,
      });
    });
  });
}
