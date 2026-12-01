// Copy rules of the SDK's own strings: the SDK is generic, so its texts
// name no domain and promise nothing it cannot know.
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

void main() {
  _dialectTests();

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
    expect(ar.ixFailedGeneric, 'لم تتم العملية.');
  });
}

/// Words and letters of spoken dialects that never occur in Modern Standard
/// Arabic UI text. Whole words only ("هواي" is not "هواية", "أكو" is not
/// "أكون", "راح" is not "اقتراح").
const _dialectWords = [
  'هسه',
  'هسة',
  'راح',
  'شنو',
  'شلون',
  'ماكو',
  'أكو',
  'اكو',
  'هواي',
  'مو',
  'بعدين',
  'شوية',
  'شي',
  'هذي',
  'بهذي',
  'المايك',
  'مايك',
];

/// Arabic letters and marks (a word boundary is anything else).
const _arabicLetter = r'[ء-ْٰ-ۓ]';

Map<String, String> _arabicArb() {
  final raw =
      jsonDecode(File('lib/l10n/nexa_ar.arb').readAsStringSync())
          as Map<String, dynamic>;
  return {
    for (final e in raw.entries)
      if (!e.key.startsWith('@')) e.key: e.value as String,
  };
}

void _dialectTests() {
  final arb = _arabicArb();
  final words = RegExp(
    '(?<!$_arabicLetter)(?:${_dialectWords.join('|')})(?!$_arabicLetter)',
  );

  test('UI-07: the SDK\'s Arabic is Modern Standard Arabic: no dialect '
      'letters or words in nexa_ar.arb', () {
    expect(arb.length, greaterThan(500));
    final hits = <String>[
      for (final e in arb.entries)
        if (e.value.contains('گ') ||
            e.value.contains('چ') ||
            words.hasMatch(e.value))
          '${e.key}: ${e.value}',
    ];
    expect(hits, isEmpty);
  });

  test('UI-07: the dialect check finds what it is meant to find, and only '
      'that', () {
    for (final dialect in [
      'ما گدرنا نشغّل المايك',
      'الصوت مو متوفر هسه.',
      'غير متصل — راح تتفعّل',
      'استُبدلت القائمة السابقة بهذي',
      'ما في شي يطابق',
    ]) {
      expect(
        words.hasMatch(dialect) || dialect.contains('گ'),
        isTrue,
        reason: dialect,
      );
    }
    for (final standard in [
      'اقتراح جديد',
      'هواية القراءة',
      'أكون جاهزًا',
      'موقعك الحالي',
      'لا شيء يطابق',
      'بهذه القائمة',
      'مشاركة موقعي',
    ]) {
      expect(words.hasMatch(standard), isFalse, reason: standard);
    }
  });

  test('UI-07: one idea, one text (retry, working)', () {
    expect(arb['ixActivityRetry'], arb['ixRetry']);
    expect(arb['ixExecuting'], arb['panelWorking']);
    expect(arb['vmRecordingStatus'], startsWith(arb['recRecording']!));
  });
}
