// Design "Dish search · Local filter": Arabic normalisation and matching
// over an item's own texts. Generic: no synonyms, no tool or domain terms.
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

InteractionCardItem _item(Map<String, Object?> item) =>
    (InteractionDocument.parse({
              'schema': 'interaction/v1',
              'kind': 'cards',
              'layout': 'list',
              'items': [item],
            })
            as CardsDocument)
        .items
        .single;

void main() {
  group('starSphereNormalizeForSearch', () {
    test('folds Iraqi / Persian letters, taa marbuta, alef maqsura', () {
      expect(starSphereNormalizeForSearch('پاچة'), 'باجه');
      expect(starSphereNormalizeForSearch('باچه'), 'باجه');
      expect(starSphereNormalizeForSearch('ڤيتامين'), 'فيتامين');
      expect(starSphereNormalizeForSearch('گص'), 'كص');
      expect(starSphereNormalizeForSearch('مستشفى'), 'مستشفي');
    });

    test('folds hamza forms', () {
      expect(starSphereNormalizeForSearch('أإآ'), 'ااا');
      expect(starSphereNormalizeForSearch('مؤمن'), 'مومن');
      expect(starSphereNormalizeForSearch('بئر'), 'بير');
    });

    test('removes tashkeel and tatweel; lower-cases Latin; collapses '
        'spaces', () {
      expect(starSphereNormalizeForSearch('كلّه'), 'كله');
      expect(starSphereNormalizeForSearch('مَشْوِيَّات'), 'مشويات');
      expect(starSphereNormalizeForSearch('بـــاچة'), 'باجه');
      expect(starSphereNormalizeForSearch('  Pacha   BOX '), 'pacha box');
    });
  });

  group('starSphereCardItemMatches', () {
    final item = _item({
      'id': 'd1',
      'title': {'ar': 'پاچة كاملة'},
      'subtitle': {'ar': 'مطعم الحاج · الكرادة'},
      'badges': [
        {'ar': 'خصم ٢٠٪'},
      ],
      'facts': [
        {
          'label': {'en': 'Time'},
          'value': {'en': '25 min'},
        },
      ],
    });

    test('matches title, subtitle, badges and facts with normalisation', () {
      expect(starSphereCardItemMatches(item, 'باچه'), isTrue);
      expect(starSphereCardItemMatches(item, 'الكراده'), isTrue);
      expect(starSphereCardItemMatches(item, 'خصم'), isTrue);
      expect(starSphereCardItemMatches(item, '25 MIN'), isTrue);
    });

    test('every word must match; empty query matches everything', () {
      expect(starSphereCardItemMatches(item, 'باچة كاملة'), isTrue);
      expect(starSphereCardItemMatches(item, 'باچة غنم'), isFalse);
      expect(starSphereCardItemMatches(item, '   '), isTrue);
    });
  });
}
