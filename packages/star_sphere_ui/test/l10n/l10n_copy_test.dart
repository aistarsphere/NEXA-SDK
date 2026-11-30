// Copy rules of the SDK's own strings: the SDK is generic, so its texts
// name no domain and promise nothing it cannot know.
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

void main() {
  final ar = lookupNexaLocalizations(const Locale('ar'));
  final en = lookupNexaLocalizations(const Locale('en'));

  test('UI-22: a review\'s "more lines" is a neutral noun in Arabic', () {
    for (final n in [1, 2, 3, 11, 100]) {
      final text = ar.ixMoreLines(n);
      expect(text, isNot(contains('صنف')), reason: 'count $n');
      expect(text, isNot(contains('أصناف')), reason: 'count $n');
      expect(text, contains('عن'), reason: 'count $n');
    }
    expect(ar.ixMoreLines(3), '+ 3 عناصر');
    expect(en.ixMoreLines(3), '+ 3 more items');
  });

  test('UI-11: the generic failure text promises nothing about the '
      "provider's side", () {
    expect(en.ixFailedGeneric, "It didn't go through.");
    expect(ar.ixFailedGeneric, 'ما تمت العملية.');
  });
}
