// AUTH-18: a build whose configuration is refused shows a static screen
// instead of stopping before runApp (a blank screen).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/not_configured_app.dart';

const _reason =
    'A production build needs AMEER_BASE_URL (AMEER Backend sign-in).';

void main() {
  test('a valid configuration shows nothing', () {
    expect(notConfiguredScreen(() {}), isNull);
  });

  test('other errors are not swallowed', () {
    expect(
      () => notConfiguredScreen(() => throw ArgumentError('bug')),
      throwsArgumentError,
    );
  });

  testWidgets('a refused configuration shows the screen in English and '
      'Arabic, without the reason', (tester) async {
    final screen = notConfiguredScreen(() => throw StateError(_reason));
    expect(screen, isNotNull);

    await tester.pumpWidget(screen!);

    expect(find.text('This build is not configured.'), findsOneWidget);
    expect(find.text('هذه النسخة غير مهيأة.'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.text('هذه النسخة غير مهيأة.'))),
      TextDirection.rtl,
    );
    // Nothing about the configuration itself.
    expect(find.textContaining('AMEER'), findsNothing);
    expect(find.textContaining('URL'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('it fits a small screen with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(2)),
        child: NotConfiguredApp(),
      ),
    );

    expect(tester.takeException(), isNull);
  });
}
