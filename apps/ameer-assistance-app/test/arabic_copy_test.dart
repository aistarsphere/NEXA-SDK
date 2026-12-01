// Guards the glossary of AMEER's Arabic shell text (docs/ARABIC_COPY.md).
import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/assistant/app_strings.dart';

void main() {
  final ar = AppStrings.ofCode('ar');

  test('every retry text of the shell uses the same word', () {
    expect(ar.tryAgain, 'جرّب مرة ثانية');
    for (final text in [
      ar.deleteDataFailed,
      ar.signInFailed,
      ar.connectionProblemBody,
    ]) {
      expect(text, contains(ar.tryAgain.substring(0, 4)));
      expect(text, endsWith('مرة ثانية.'));
    }
    for (final text in [ar.signInUnavailable, ar.assistantUnavailableBody]) {
      expect(text, endsWith('جرّب بعد شوية.'));
    }
  });

  test('the shell keeps one word per idea', () {
    final texts = [
      ar.historyUnavailable,
      ar.deleteDataFailed,
      ar.privacyNote,
      ar.notConnectedTitle,
      ar.notConnectedBody,
      ar.signInFailed,
      ar.signInUnavailable,
      ar.assistantUnavailableTitle,
      ar.assistantUnavailableBody,
      ar.connectionProblemTitle,
      ar.connectionProblemBody,
      ar.tryAgain,
      ar.signOutConfirmBody,
      ar.diagNoCall,
      ar.diagUnavailable('x', lastKnown: true),
    ];
    for (final text in texts) {
      for (final word in const ['حاول', 'الميكروفون', 'غير متا', 'تعذّر']) {
        expect(text, isNot(contains(word)), reason: '$text: $word');
      }
    }
  });

  test('English is untouched', () {
    final en = AppStrings.ofCode('en');
    expect(en.tryAgain, 'Try again');
    expect(en.signInTitle, 'Welcome to AMEER');
  });
}
