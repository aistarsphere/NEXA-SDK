// UI-17: a sending Confirm / Reject / Select keeps its accessible name
// (the spinner replaces the visible label only), and the countdown shows
// its words when the width allows.
import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'support/interaction_fixture.dart';

void main() {
  testWidgets('a sending Confirm is still named "Confirm"; the answer is '
      'the exact revision and payload version, sent once', (tester) async {
    final handle = tester.ensureSemantics();
    final s = await fxStart(tester);
    final pending = Completer<InteractionView>();
    s.api.onAnswer = (_, _) => pending.future;
    await tester.pumpWidget(fxApp(fxHost(s.active)));
    s.ix.ingest(fxPresented('itx_P1'));
    await fxSettle(tester);
    final confirm = fxKey('ix_confirm_itx_P1');
    await tester.tap(confirm);
    await tester.pump();
    expect(
      find.descendant(
        of: confirm,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: confirm, matching: find.bySemanticsLabel('Confirm')),
      findsOneWidget,
    );
    // Safety unchanged: one answer, for what was on screen; busy = disabled.
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    expect(s.api.answers, hasLength(1));
    final (id, answer) = s.api.answers.single;
    expect(id, 'itx_P1');
    expect(answer.action, InteractionAction.approve);
    expect(answer.revision, 1);
    expect(answer.payloadVersion, 'pv_1');
    handle.dispose();
  });

  testWidgets('a sending Reject is still named "Reject"', (tester) async {
    final handle = tester.ensureSemantics();
    final s = await fxStart(tester);
    s.api.onAnswer = (_, _) => Completer<InteractionView>().future;
    await tester.pumpWidget(fxApp(fxHost(s.active)));
    s.ix.ingest(fxPresented('itx_P1'));
    await fxSettle(tester);
    final reject = fxKey('ix_reject_itx_P1');
    await tester.tap(reject);
    await tester.pump();
    expect(
      find.descendant(of: reject, matching: find.bySemanticsLabel('Reject')),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('a sending Select is still named by its action label', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final s = await fxStart(tester);
    s.api.onAnswer = (_, _) => Completer<InteractionView>().future;
    await tester.pumpWidget(fxApp(fxHost(s.active)));
    s.ix.ingest(
      fxPresented('itx_L1', view: fxViewJson('itx_L1', kind: 'cards')),
    );
    await fxSettle(tester);
    final select = fxKey('ix_select_i1_choose');
    await tester.tap(select);
    await tester.pump();
    expect(
      find.descendant(
        of: select,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: select, matching: find.bySemanticsLabel('Choose')),
      findsOneWidget,
    );
    handle.dispose();
  });

  Map<String, Object?> expiring({bool totals = true}) => fxViewJson(
    'itx_P1',
    document: fxProposalDoc(totals: totals),
    expiresAt: clock.now().toUtc().add(
      const Duration(minutes: 14, seconds: 56, milliseconds: 500),
    ),
  );

  // Runs the review's expiry and its hold out (no timer left behind).
  Future<void> expire(WidgetTester tester) async {
    await tester.pump(const Duration(minutes: 15));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('the countdown shows "Expires in" with the time when the '
      'width allows', (tester) async {
    final s = await fxStart(tester);
    await tester.pumpWidget(fxApp(fxHost(s.active)));
    s.ix.ingest(fxPresented('itx_P1', view: expiring()));
    await fxSettle(tester);
    final row = fxKey('ix_countdown_itx_P1');
    expect(
      find.descendant(of: row, matching: find.textContaining('Expires in')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.textContaining('14:5')),
      findsOneWidget,
    );
    await expire(tester);
  });

  testWidgets('the countdown falls back to the time alone when the words do '
      'not fit; the time is never cut', (tester) async {
    final s = await fxStart(tester);
    s.ix.ingest(fxPresented('itx_P1', view: expiring(totals: false)));
    await tester.pumpWidget(
      fxApp(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 200,
            child: SingleChildScrollView(
              child: StarSphereInteractionCard(
                controller: s.ix,
                interactionId: 'itx_P1',
                frameless: true,
              ),
            ),
          ),
        ),
        textScale: 2,
      ),
    );
    await tester.pump();
    final row = fxKey('ix_countdown_itx_P1');
    expect(
      find.descendant(of: row, matching: find.textContaining('Expires in')),
      findsNothing,
    );
    final time = find.descendant(of: row, matching: find.byType(Text));
    expect(tester.widget<Text>(time).data, startsWith('14:5'));
    expect(tester.takeException(), isNull);
    await expire(tester);
  });
}
