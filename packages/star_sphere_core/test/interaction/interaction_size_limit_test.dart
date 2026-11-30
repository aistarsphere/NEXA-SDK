// AUTH-19: an interaction document above a byte limit is not parsed and its
// raw form is not kept (memory, snapshot file).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/star_sphere_core.dart';

Map<String, Object?> _proposal({Object? padding}) => {
  'schema': 'interaction/v1',
  'kind': 'proposal',
  'title': {'en': 'Order'},
  'summary': {'en': 'Order 2 items.'},
  'risk': 'normal',
  'x_padding': ?padding,
};

int _bytes(Object? json) => utf8.encode(jsonEncode(json)).length;

void main() {
  test('above the limit: unknown, and the raw form is dropped', () {
    final json = _proposal(padding: 'x' * (InteractionCaps.maxBytes + 1));
    final doc = InteractionDocument.parse(json);
    expect(doc, isA<UnknownInteractionDocument>());
    expect(doc.kind, 'proposal');
    expect(doc.raw.containsKey('x_padding'), isFalse);
    expect(doc.raw.containsKey('summary'), isFalse);
    expect(_bytes(doc.raw), lessThan(200));
  });

  test('the limit is in bytes, not characters', () {
    // Arabic letters are two bytes each in UTF-8.
    final chars = InteractionCaps.maxBytes ~/ 2 + 1000;
    final json = _proposal(padding: 'ط' * chars);
    expect(jsonEncode(json).length, lessThan(InteractionCaps.maxBytes));
    expect(_bytes(json), greaterThan(InteractionCaps.maxBytes));
    expect(InteractionDocument.parse(json), isA<UnknownInteractionDocument>());
  });

  test('at the limit: parsed as before, raw kept', () {
    final empty = _bytes(_proposal(padding: ''));
    final json = _proposal(padding: 'x' * (InteractionCaps.maxBytes - empty));
    expect(_bytes(json), InteractionCaps.maxBytes);
    final doc = InteractionDocument.parse(json);
    expect(doc, isA<ProposalDocument>());
    expect(identical(doc.raw['summary'], json['summary']), isTrue);
  });

  test('an oversized unknown kind keeps no content either', () {
    final doc = InteractionDocument.parse({
      'schema': 'interaction/v1',
      'kind': 'k' * (InteractionCaps.maxBytes + 1),
    });
    expect(doc, isA<UnknownInteractionDocument>());
    expect(doc.raw, isEmpty);
  });

  test('a view with an oversized proposal has no proposal to confirm', () {
    final view = InteractionView.tryParse({
      'interaction_id': 'itx_1',
      'tool_call_id': 'tc_1',
      'revision': 1,
      'kind': 'proposal',
      'state': 'presented',
      'payload_version': 'q1',
      'answerable': ['approve', 'reject'],
      'document': _proposal(padding: 'x' * (InteractionCaps.maxBytes + 1)),
    })!;
    expect(view.proposal, isNull);
    expect(view.document, isA<UnknownInteractionDocument>());
  });

  test('every valid contract fixture is far below the limit', () {
    final dir = Directory('test/fixtures/interaction_v1/fixtures/valid');
    final files = dir.listSync().whereType<File>().toList();
    expect(files, isNotEmpty);
    for (final f in files) {
      expect(
        f.lengthSync(),
        lessThan(InteractionCaps.maxBytes ~/ 10),
        reason: f.path,
      );
    }
  });
}
