// UI-08: one mapping from lifecycle state to label and icon. The history
// chip / header pill and the in-body state line say the same thing with
// the same icon (the pill keeps its own background).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'support/interaction_fixture.dart';

void main() {
  for (final state in const [
    'approved',
    'executing',
    'succeeded',
    'failed',
    'outcome_unknown',
    'rejected',
    'expired',
    'cancelled',
    'superseded',
  ]) {
    testWidgets('$state: the chip pill and the state line agree', (
      tester,
    ) async {
      final s = await fxStart(tester);
      s.ix.ingest(
        fxPresented('itx_P1', view: fxViewJson('itx_P1', state: state)),
      );
      final view = s.ix.interaction('itx_P1')!.view;
      await tester.pumpWidget(
        fxApp(
          Column(
            children: [
              StarSphereInteractionReference(
                active: s.active,
                interactionId: 'itx_P1',
              ),
              StarSphereInteractionStateChip(view: view),
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      final context = tester.element(fxKey('ix_ref_itx_P1'));
      final (label, color, icon) = starSphereInteractionStateLabel(
        context,
        view,
      )!;
      // The pill's entry is the same one in its compact wording.
      final (short, _, _) = starSphereInteractionStateLabel(
        context,
        view,
        compact: true,
      )!;
      expect(short, state == 'superseded' ? 'Replaced' : label);
      final chip = fxKey('ix_ref_itx_P1');
      final pillText = find.descendant(of: chip, matching: find.text(short));
      expect(pillText, findsOneWidget, reason: 'same label');
      expect(tester.widget<Text>(pillText).style?.color, color);
      final pillIcon = find.descendant(of: chip, matching: find.byIcon(icon));
      expect(pillIcon, findsOneWidget, reason: 'same icon');
      expect(tester.widget<Icon>(pillIcon).color, color);
      // And the body's line is that same entry.
      expect(tester.widget<Text>(fxKey('ix_state_label_itx_P1')).data, label);
    });
  }
}
