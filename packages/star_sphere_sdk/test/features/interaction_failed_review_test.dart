// UI-10 / UI-11: what a failed review says. In a call its button only
// closes the panel, so it does not promise the conversation; without a
// provider reason the failure is said once, with no promise the SDK cannot
// keep.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'support/interaction_fixture.dart';

void main() {
  Future<StarSphereActiveInteractionController> failed(
    WidgetTester tester, {
    required bool voice,
    Map<String, Object?>? outcome,
  }) async {
    final s = await fxStart(tester);
    await tester.pumpWidget(
      fxApp(
        voice
            ? Align(
                alignment: Alignment.bottomCenter,
                child: StarSphereInteractionSurface(
                  active: s.active,
                  availableHeight: 600,
                  voice: true,
                ),
              )
            : fxHost(s.active),
      ),
    );
    s.ix
      ..ingest(fxPresented('itx_P1'))
      ..ingest(fxUpdated('itx_P1', 'approved'));
    await tester.pump(const Duration(milliseconds: 400));
    s.ix.ingest(fxUpdated('itx_P1', 'failed', outcome: outcome));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    return s.active;
  }

  testWidgets('UI-10: in a call the failed review\'s button is a neutral '
      '"Dismiss" (it only closes the panel)', (tester) async {
    final active = await failed(tester, voice: true);
    final button = fxKey('ix_back_itx_P1');
    expect(button, findsOneWidget);
    expect(
      find.descendant(of: button, matching: find.text('Dismiss')),
      findsOneWidget,
    );
    expect(find.text('Back to conversation'), findsNothing);
    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 400));
    expect(active.activeId, isNull);
  });

  testWidgets('UI-10: in the chat it still says "Back to conversation"', (
    tester,
  ) async {
    await failed(tester, voice: false);
    expect(
      find.descendant(
        of: fxKey('ix_back_itx_P1'),
        matching: find.text('Back to conversation'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('UI-11: without a provider reason the failure is said once', (
    tester,
  ) async {
    await failed(tester, voice: false);
    // The body's state line (the header pill repeats the state by design).
    expect(
      tester.widget<Text>(fxKey('ix_state_label_itx_P1')).data,
      "This didn't go through",
    );
    expect(fxKey('ix_failed_generic_itx_P1'), findsNothing);
    expect(find.textContaining("It didn't go through"), findsNothing);
    expect(fxKey('ix_back_itx_P1'), findsOneWidget);
  });

  testWidgets('UI-11: the provider\'s reason shows under the state', (
    tester,
  ) async {
    await failed(
      tester,
      voice: false,
      outcome: {
        'status': 'failed',
        'message': {'en': 'The provider declined it.'},
      },
    );
    expect(fxKey('ix_state_label_itx_P1'), findsOneWidget);
    expect(find.text('The provider declined it.'), findsOneWidget);
  });

  testWidgets('FX-09: a review minimised to its pill and then approved '
      '(by voice) opens again when it fails, with its reason and "Back to '
      'conversation"', (tester) async {
    final s = await fxStart(tester);
    await tester.pumpWidget(fxApp(fxHost(s.active)));
    s.ix.ingest(fxPresented('itx_P1'));
    await tester.pump(const Duration(milliseconds: 400));
    s.active.minimise();
    await tester.pump(const Duration(milliseconds: 400));
    expect(s.active.minimised, isTrue);

    // Approved elsewhere (spoken): the pill stays a pill while it runs.
    s.ix.ingest(fxUpdated('itx_P1', 'approved'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(s.active.minimised, isTrue);
    expect(fxKey('ix_back_itx_P1'), findsNothing);

    s.ix.ingest(
      fxUpdated(
        'itx_P1',
        'failed',
        outcome: {
          'status': 'failed',
          'message': {'en': 'The provider declined it.'},
        },
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(s.active.activeId, 'itx_P1');
    expect(s.active.minimised, isFalse, reason: 'a failure must be seen');
    expect(find.text('The provider declined it.'), findsOneWidget);
    final back = fxKey('ix_back_itx_P1');
    expect(
      find.descendant(of: back, matching: find.text('Back to conversation')),
      findsOneWidget,
    );
    // It never closes by itself.
    await tester.pump(const Duration(seconds: 5));
    expect(s.active.activeId, 'itx_P1');
    await tester.tap(back);
    await tester.pump(const Duration(milliseconds: 400));
    expect(s.active.activeId, isNull);
  });
}
