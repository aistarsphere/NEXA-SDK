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

  testWidgets('full-viewport layout: a page over the whole screen (no sheet), '
      'fading in; ✕ closes it; nothing is answered', (tester) async {
    expect(
      StarSphereActiveInteractionController.defaultLayout,
      StarSphereSurfaceLayout.fullViewport,
    );
    await openSnapshot(tester);
    expect(fxKey('ix_snapshot_page_itx_P1'), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    final page = tester.getRect(fxKey('ix_snapshot_page_itx_P1'));
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(page.height, moreOrLessEquals(screen.height, epsilon: 1));
    await tester.tap(fxKey('ix_snapshot_close'));
    await tester.pumpAndSettle();
    expect(fxKey('ix_snapshot_itx_P1'), findsNothing);
  });

  testWidgets('adaptive layout: the earlier 85 % sheet', (tester) async {
    StarSphereActiveInteractionController.defaultLayout =
        StarSphereSurfaceLayout.adaptive;
    addTearDown(
      () => StarSphereActiveInteractionController.defaultLayout =
          StarSphereSurfaceLayout.fullViewport,
    );
    await openSnapshot(tester);
    expect(find.byType(BottomSheet), findsOneWidget);
  });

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

  testWidgets('its header is the sheet\'s: title, the read-only lock tag '
      'and the state pill; nothing can be answered', (tester) async {
    await openSnapshot(tester);
    final header = fxKey('ix_snapshot_header');
    expect(header, findsOneWidget);
    // Design "Sheet header": no kind tile; the lock tag says view only.
    expect(
      find.descendant(
        of: header,
        matching: find.byIcon(Icons.lock_outline_rounded),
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
