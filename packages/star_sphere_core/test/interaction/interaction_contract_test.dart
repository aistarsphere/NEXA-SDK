// interaction/v1 golden files (vendored in test/fixtures/interaction_v1,
// see its README): documents, locale, values and lifecycle vectors, answer
// bodies.
import 'dart:convert';
import 'dart:io';

import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:test/test.dart';

const _root = 'test/fixtures/interaction_v1';

Object? _json(String path) =>
    jsonDecode(File('$_root/$path').readAsStringSync());

Map<String, Object?> _obj(String path) =>
    (_json(path)! as Map).cast<String, Object?>();

List<String> _names(String dir) =>
    Directory('$_root/fixtures/$dir')
        .listSync()
        .whereType<File>()
        .map((f) => f.uri.pathSegments.last)
        .where((n) => n.endsWith('.json'))
        .toList()
      ..sort();

/// The client view of a provider document (schema `card_action` / `cards`
/// descriptions): an `invoke` action has no `tool` / `arguments`, and
/// `page.next` is an empty object.
Object? _asView(Object? v, [String? key]) {
  if (v is List) return [for (final e in v) _asView(e)];
  if (v is! Map) return v;
  if (key == 'next') return <String, Object?>{};
  final invoke = v['kind'] == 'invoke';
  return {
    for (final MapEntry(key: k, :value) in v.entries)
      if (!(invoke && (k == 'tool' || k == 'arguments')))
        k as String: _asView(value, k),
  };
}

/// What a renderer reads from the actions and the pager of a document.
Object? _shape(InteractionDocument d) => switch (d) {
  CardsDocument() => [
    for (final i in d.items)
      for (final a in i.actions) '${i.id}/${a.id}/${a.kind.name}',
    d.page?.hasNext,
    d.page?.total,
    d.selection?.mode,
    d.expiresAt,
  ],
  DetailDocument() => [for (final a in d.actions) '${a.id}/${a.kind.name}'],
  ReceiptDocument() => [for (final a in d.actions) '${a.id}/${a.kind.name}'],
  _ => null,
};

void main() {
  group('fixtures', () {
    final manifest = _obj('fixtures/manifest.json');

    test('every valid fixture parses into its typed document', () {
      final valid = (manifest['valid']! as List).cast<String>();
      expect(_names('valid'), unorderedEquals(valid));
      for (final name in valid) {
        final raw = _obj('fixtures/valid/$name');
        final doc = InteractionDocument.parse(raw);
        expect(doc, isNot(isA<UnknownInteractionDocument>()), reason: name);
        expect(doc.kind, raw['kind'], reason: name);
        switch (doc) {
          case ProposalDocument():
            expect(doc.title.isEmpty, isFalse, reason: name);
            expect(doc.summary.isEmpty, isFalse, reason: name);
            expect(doc.facts.length, (raw['facts'] as List?)?.length ?? 0);
            expect(doc.lines.length, (raw['lines'] as List?)?.length ?? 0);
            expect(doc.totals.length, (raw['totals'] as List?)?.length ?? 0);
            expect(doc.images.length, (raw['images'] as List?)?.length ?? 0);
            final form = raw['form'] as Map?;
            if (form != null) {
              expect(
                doc.form!.fields.length,
                (form['fields']! as List).length,
                reason: name,
              );
            }
          case FormDocument():
            expect(doc.fields.length, (raw['fields']! as List).length);
          case CardsDocument():
            expect(doc.items.length, (raw['items']! as List).length);
          case DetailDocument():
            expect(doc.title.isEmpty, isFalse, reason: name);
            expect(doc.facts.length, (raw['facts'] as List?)?.length ?? 0);
            expect(
              doc.sections.length,
              (raw['sections'] as List?)?.length ?? 0,
            );
            expect(doc.actions.length, (raw['actions'] as List?)?.length ?? 0);
          case ReceiptDocument():
            expect(doc.title.isEmpty, isFalse, reason: name);
            expect(doc.status, isNotNull, reason: name);
            expect(doc.lines.length, (raw['lines'] as List?)?.length ?? 0);
            expect(doc.totals.length, (raw['totals'] as List?)?.length ?? 0);
          // PROPOSED kind: no Engine contract fixture exists for it.
          case QuestionDocument() || UnknownInteractionDocument():
            fail('unreachable');
        }
      }
    });

    test('every valid fixture parses the same in its client VIEW shape', () {
      for (final name in (manifest['valid']! as List).cast<String>()) {
        final raw = _obj('fixtures/valid/$name');
        final view = _asView(raw);
        // No provider-only member is left in what the SDK is sent.
        final text = jsonEncode(view);
        expect(text.contains('"arguments"'), isFalse, reason: name);
        expect(text.contains('"tool"'), isFalse, reason: name);
        final a = InteractionDocument.parse(raw);
        final b = InteractionDocument.parse(view);
        expect(b.runtimeType, a.runtimeType, reason: name);
        expect(_shape(b), _shape(a), reason: name);
        // Through the event payload, with the view's kind.
        final v = InteractionView.tryParse({
          'interaction_id': 'itx_AAAAAAAA',
          'tool_call_id': 'tc_1',
          'kind': raw['kind'],
          'state': 'presented',
          'revision': 1,
          'document': view,
        })!;
        expect(v.kind, isNot(InteractionKind.unknown), reason: name);
        expect(v.kind.name, raw['kind'], reason: name);
        expect(v.document.runtimeType, a.runtimeType, reason: name);
      }
    });

    test('order proposal: typed members, money as strings', () {
      final doc =
          InteractionDocument.parse(_obj('fixtures/valid/proposal-order.json'))
              as ProposalDocument;
      expect(doc.risk, InteractionRisk.normal);
      expect(doc.title.pick('ar'), isNotEmpty);
      expect(doc.totals.single.amount.amount, isA<String>());
      expect(doc.totals.single.amount.currency, matches(r'^[A-Z]{3}$'));
      expect(doc.confirmLabel, isNotNull);
      expect(doc.warnings, hasLength(1));
    });

    test('permission proposal: high risk, tap required', () {
      final doc =
          InteractionDocument.parse(
                _obj('fixtures/valid/proposal-permission.json'),
              )
              as ProposalDocument;
      expect(doc.risk, InteractionRisk.high);
      expect(doc.requiresTap, isTrue);
    });

    test('standalone form: all 11 field types incl. composite preset', () {
      final doc =
          InteractionDocument.parse(_obj('fixtures/valid/form-standalone.json'))
              as FormDocument;
      final byId = {for (final f in doc.fields) f.id: f};
      expect(byId['quantity'], isA<InteractionQuantityField>());
      expect(byId['size'], isA<InteractionChoiceField>());
      expect(
        (byId['size']! as InteractionChoiceField).options.last.disabled,
        isTrue,
      );
      expect(byId['extras'], isA<InteractionMultiChoiceField>());
      expect((byId['extras']! as InteractionMultiChoiceField).maxSelected, 2);
      expect(byId['tip'], isA<InteractionMoneyField>());
      expect((byId['tip']! as InteractionMoneyField).scale, 0);
      expect(byId['rating'], isA<InteractionNumberField>());
      expect(byId['day'], isA<InteractionDateField>());
      expect((byId['slot']! as InteractionTimeField).stepMinutes, 15);
      expect(byId['deliver_at'], isA<InteractionDateTimeField>());
      expect(byId['contactless'], isA<InteractionToggleField>());
      expect((byId['notes']! as InteractionTextField).multiline, isTrue);
      final composite = byId['new_address']! as InteractionCompositeField;
      expect(composite.preset, 'address');
      expect(composite.fields.map((f) => f.id), ['city', 'street', 'phone']);
      expect((composite.fields.last as InteractionTextField).input, 'phone');
      expect(
        doc.fields.map((f) => f.type).toSet(),
        InteractionFieldType.values.toSet(),
      );
      expect(doc.initialValues, {
        'quantity': 2,
        'size': 'large',
        'contactless': false,
      });
    });

    test('cards: layout, select and open_url actions', () {
      final doc =
          InteractionDocument.parse(_obj('fixtures/valid/cards-results.json'))
              as CardsDocument;
      expect(doc.layout, InteractionCardsLayout.carousel);
      final p1 = doc.item('p1')!;
      expect(p1.actions.map((a) => a.kind), [
        InteractionCardActionKind.select,
        InteractionCardActionKind.openUrl,
      ]);
      expect(p1.actions.last.url, startsWith('https://'));
      expect(p1.price!.amount, '10000');
      expect(doc.item('p2')!.body!.pick('en'), 'Two lines\nof text.');
    });

    test('invalid fixtures never crash the parser', () {
      final invalid = (manifest['invalid']! as Map).keys.cast<String>();
      expect(_names('invalid'), unorderedEquals(invalid));
      for (final name in invalid) {
        final raw = _json('fixtures/invalid/$name');
        expect(
          () => InteractionDocument.parse(raw),
          returnsNormally,
          reason: name,
        );
        // Also through the view (as an event document).
        expect(
          InteractionView.tryParse({
            'interaction_id': 'itx_AAAAAAAA',
            'kind': 'proposal',
            'state': 'presented',
            'revision': 1,
            'document': raw,
          }),
          isNotNull,
          reason: name,
        );
      }
    });

    test('defensive: unknown members, bad types, non-https images', () {
      final doc =
          InteractionDocument.parse({
                'schema': 'interaction/v1',
                'kind': 'proposal',
                'title': {'en': 'x' * 500},
                'summary': 'not an ltext',
                'risk': 'extreme',
                'future_member': {'a': 1},
                'images': [
                  {
                    'url': 'http://media.example.com/a.jpg',
                    'alt': <String, Object?>{},
                  },
                  {
                    'url': 'https://media.example.com/b.jpg',
                    'alt': <String, Object?>{},
                  },
                  for (var i = 0; i < 10; i++)
                    {
                      'url': 'https://media.example.com/$i.jpg',
                      'alt': <String, Object?>{},
                    },
                ],
                'lines': [
                  {
                    'id': 'bad id!',
                    'label': {'en': 'x'},
                  },
                  {
                    'id': 'l1',
                    'label': {'en': 'ok'},
                    'amount': {'amount': 1000, 'currency': 'IQD'},
                  },
                ],
                'form': {
                  'fields': [
                    {
                      'id': 'a',
                      'type': 'future_type',
                      'label': {'en': 'A'},
                    },
                    {
                      'id': 'c',
                      'type': 'composite',
                      'label': {'en': 'C'},
                      'fields': [
                        {
                          'id': 'n',
                          'type': 'composite',
                          'label': {'en': 'N'},
                          'fields': <Object>[],
                        },
                        {
                          'id': 't',
                          'type': 'toggle',
                          'label': {'en': 'T'},
                        },
                      ],
                    },
                  ],
                },
              })
              as ProposalDocument;
      expect(doc.title.pick('en').runes.length, LTextLimit.short);
      expect(doc.summary.isEmpty, isTrue);
      expect(doc.risk, InteractionRisk.normal);
      expect(doc.images, hasLength(InteractionCaps.images));
      expect(doc.images.first.url, 'https://media.example.com/b.jpg');
      expect(doc.lines.single.id, 'l1');
      // A JSON number is not Money.
      expect(doc.lines.single.amount, isNull);
      final c = doc.form!.fields.single as InteractionCompositeField;
      expect(c.fields.single.id, 't');
      expect(
        InteractionDocument.parse({'schema': 'interaction/v2', 'kind': 'x'}),
        isA<UnknownInteractionDocument>(),
      );
      expect(
        InteractionDocument.parse('nope'),
        isA<UnknownInteractionDocument>(),
      );
    });
  });

  group('vectors/locale.json', () {
    final cases = (_obj('vectors/locale.json')['cases']! as List)
        .cast<Map<String, Object?>>();
    for (final (i, c) in cases.indexed) {
      test('case $i: ${c['locale']}', () {
        final lt = LText.tryParse(c['ltext'])!;
        expect(lt.pick(c['locale'] as String?), c['picked']);
      });
    }
  });

  group('vectors/values.json', () {
    final vec = _obj('vectors/values.json');
    final form = _obj(vec['form']! as String);
    final doc = InteractionDocument.parse(form) as FormDocument;
    for (final c in (vec['cases']! as List).cast<Map<String, Object?>>()) {
      test('${c['name']}', () {
        final expected = [
          for (final i in (c['issues']! as List).cast<Map<String, Object?>>())
            InteractionIssue(
              field: i['field']! as String,
              code: i['code']! as String,
            ),
        ];
        expect(validateInteractionValues(form, c['values']), expected);
        expect(doc.validate(c['values']), expected);
      });
    }
  });

  group('vectors/lifecycle.json', () {
    final vec = _obj('vectors/lifecycle.json');
    InteractionState s(Object? v) {
      final st = InteractionState.fromWire(v);
      expect(st, isNot(InteractionState.unknown), reason: '$v');
      return st;
    }

    test('states, open and terminal sets', () {
      expect([
        for (final v in vec['states']! as List) s(v).wire,
      ], vec['states']);
      expect({
        for (final v in vec['open']! as List) s(v),
      }, InteractionLifecycle.open);
      expect({
        for (final v in vec['terminal']! as List) s(v),
      }, InteractionLifecycle.terminal);
      for (final v in vec['open']! as List) {
        expect(s(v).isOpen && !s(v).isTerminal, isTrue);
      }
      expect(InteractionState.unknown.isOpen, isFalse);
      expect(InteractionState.unknown.isTerminal, isFalse);
    });

    test('allowed transitions', () {
      for (final pair in (vec['allowed']! as List).cast<List<Object?>>()) {
        expect(
          InteractionLifecycle.canTransition(s(pair[0]), s(pair[1])),
          isTrue,
          reason: '$pair',
        );
      }
    });

    test('refused transitions', () {
      for (final pair in (vec['refused']! as List).cast<List<Object?>>()) {
        expect(
          InteractionLifecycle.canTransition(s(pair[0]), s(pair[1])),
          isFalse,
          reason: '$pair',
        );
      }
    });

    test('exactly the allowed set (no extra transition)', () {
      final allowed = {
        for (final p in (vec['allowed']! as List).cast<List<Object?>>())
          '${p[0]}>${p[1]}',
      };
      for (final a in InteractionState.values) {
        for (final b in InteractionState.values) {
          expect(
            InteractionLifecycle.canTransition(a, b),
            allowed.contains('${a.wire}>${b.wire}'),
            reason: '${a.wire}>${b.wire}',
          );
        }
      }
    });
  });

  group('answer bodies (handoff §4)', () {
    final proposal = InteractionView.tryParse({
      'interaction_id': 'itx_3f9KpQ2mZr7T',
      'tool_call_id': 'tc_1',
      'revision': 1,
      'kind': 'proposal',
      'state': 'presented',
      'payload_version': 'q_9c1e2b',
      'answerable': ['approve', 'reject', 'edit', 'cancel', 'future'],
    })!;
    final cards = InteractionView.tryParse({
      'interaction_id': 'itx_cards0001',
      'revision': 1,
      'kind': 'cards',
      'state': 'presented',
      'payload_version': null,
      'answerable': ['select'],
    })!;

    test('approve / reject / cancel carry revision + payload_version', () {
      expect(InteractionAnswer.approve(proposal).toJson(), {
        'action': 'approve',
        'revision': 1,
        'payload_version': 'q_9c1e2b',
      });
      expect(InteractionAnswer.reject(proposal).toJson(), {
        'action': 'reject',
        'revision': 1,
        'payload_version': 'q_9c1e2b',
      });
      expect(InteractionAnswer.cancel(proposal).toJson(), {
        'action': 'cancel',
        'revision': 1,
        'payload_version': 'q_9c1e2b',
      });
    });

    test('edit carries the values', () {
      expect(
        InteractionAnswer.edit(proposal, {
          'quantity': 3,
          'address': 'addr_2',
        }).toJson(),
        {
          'action': 'edit',
          'revision': 1,
          'payload_version': 'q_9c1e2b',
          'values': {'quantity': 3, 'address': 'addr_2'},
        },
      );
    });

    test('select: revision, item and action, no payload_version', () {
      expect(
        InteractionAnswer.select(
          cards,
          itemId: 'p1',
          actionId: 'choose',
        ).toJson(),
        {
          'action': 'select',
          'revision': 1,
          'item_id': 'p1',
          'action_id': 'choose',
        },
      );
    });

    test('unknown answerable values are ignored', () {
      expect(proposal.answerable, {
        InteractionAction.approve,
        InteractionAction.reject,
        InteractionAction.edit,
        InteractionAction.cancel,
      });
      expect(proposal.accepts(InteractionAction.select), isFalse);
    });
  });

  group('money and decimals', () {
    test('formatting groups digits and never computes', () {
      expect(formatInteractionDecimal('25000'), '25,000');
      expect(formatInteractionDecimal('-1234567.50'), '-1,234,567.50');
      expect(formatInteractionDecimal('999'), '999');
      expect(
        formatInteractionDecimal('25000', arabicIndicDigits: true),
        '٢٥,٠٠٠',
      );
      expect(formatInteractionDecimal('not a number'), 'not a number');
      expect(
        const InteractionMoney(
          amount: '1000.5',
          currency: 'USD',
        ).formatAmount(groupSeparator: '.', decimalSeparator: ','),
        '1.000,5',
      );
    });

    test('exact comparison beyond 64-bit doubles', () {
      expect(
        compareInteractionDecimals(
          '999999999999999.9999',
          '999999999999999.9998',
        ),
        1,
      );
      expect(compareInteractionDecimals('-0.5', '0'), -1);
      expect(compareInteractionDecimals('1.10', '1.1'), 0);
    });
  });
}
