// UI-18: the read-only snapshot of a closed interaction looks like the
// surface it came from: the host's surface colour and the surface's header
// (kind badge, title, state pill).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'support/interaction_fixture.dart';

void main() {
  const custom = Color(0xFF123456);

  Future<void> openSnapshot(
    WidgetTester tester, {
    StarSphereInteractionStyle? style,
  }) async {
    final s = await fxStart(tester);
    s.ix.ingest(
      fxPresented('itx_P1', view: fxViewJson('itx_P1', state: 'succeeded')),
    );
    await tester.pumpWidget(
      fxApp(
        Column(
          children: [
            StarSphereInteractionReference(
              active: s.active,
              interactionId: 'itx_P1',
            ),
          ],
        ),
        style: style,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(fxKey('ix_ref_itx_P1'));
    await tester.pumpAndSettle();
    expect(fxKey('ix_snapshot_itx_P1'), findsOneWidget);
  }

  Color? sheetColor(WidgetTester tester) => tester
      .widget<Material>(
        find
            .ancestor(
              of: fxKey('ix_snapshot_itx_P1'),
              matching: find.byType(Material),
            )
            .first,
      )
      .color;

  testWidgets('the sheet takes StarSphereInteractionStyle.surfaceColor', (
    tester,
  ) async {
    await openSnapshot(
      tester,
      style: const StarSphereInteractionStyle(surfaceColor: custom),
    );
    expect(sheetColor(tester), custom);
  });

  testWidgets('without a style it is the surface\'s default tone', (
    tester,
  ) async {
    await openSnapshot(tester);
    final context = tester.element(fxKey('ix_ref_itx_P1'));
    expect(sheetColor(tester), starSphereSurfaceColor(context));
  });

  testWidgets('its header is the surface\'s: kind badge, title, read-only '
      'line and the state pill; nothing can be answered', (tester) async {
    await openSnapshot(tester);
    final header = fxKey('ix_snapshot_header');
    expect(header, findsOneWidget);
    expect(
      find.descendant(
        of: header,
        matching: find.byIcon(Icons.receipt_long_outlined),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: header, matching: find.text('Request')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: header, matching: fxKey('ix_snapshot_label')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: fxKey('ix_snapshot_state'),
        matching: find.text('Done'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: fxKey('ix_snapshot_itx_P1'),
        matching: find.byType(ButtonStyleButton),
      ),
      findsNothing,
    );
  });
}
