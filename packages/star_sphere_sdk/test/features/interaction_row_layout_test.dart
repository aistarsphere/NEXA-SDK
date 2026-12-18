// UI-04: a list row's meta line (price, up to two badges, facts) never
// overflows sideways in Peek or in a call panel, and a row that fits is
// laid out as before.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'support/interaction_fixture.dart';

void main() {
  // These tests describe the adaptive detents (Peek, drag-to-resize, the
  // call's 42 % list share); the full-viewport default has its own tests.
  setUp(
    () => StarSphereActiveInteractionController.defaultLayout =
        StarSphereSurfaceLayout.adaptive,
  );
  tearDown(
    () => StarSphereActiveInteractionController.defaultLayout =
        StarSphereSurfaceLayout.fullViewport,
  );
  Future<void> pumpRow(
    WidgetTester tester,
    Map<String, Object?> item, {
    double width = 360,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = await fxStart(tester);
    s.ix.ingest(
      fxPresented(
        'itx_L1',
        view: fxViewJson(
          'itx_L1',
          kind: 'cards',
          // More than three items: Peek shows rows, not tiles.
          document: fxCardsDoc(
            items: [item, fxItem('i2'), fxItem('i3'), fxItem('i4')],
          ),
        ),
      ),
    );
    await tester.pumpWidget(fxApp(fxHost(s.active)));
    await fxSettle(tester);
    expect(s.active.detent, StarSphereSurfaceDetent.peek);
  }

  testWidgets('price + two long badges + facts on a 360 dp phone: no '
      'overflow; the price stays whole', (tester) async {
    await pumpRow(
      tester,
      fxItem(
        'i1',
        price: '1250000',
        badges: ['Available this week only', 'Free delivery over 10,000'],
        fact: '25 min',
      ),
    );
    expect(tester.takeException(), isNull);
    final row = tester.getRect(fxKey('ix_item_i1'));
    final price = find.descendant(
      of: fxKey('ix_item_i1'),
      matching: find.textContaining('1,250,000'),
    );
    expect(price, findsOneWidget);
    expect(tester.getRect(price).right, lessThanOrEqualTo(row.right));
    // The action is still on screen and inside the row.
    final select = tester.getRect(fxKey('ix_select_i1_choose'));
    expect(select.right, lessThanOrEqualTo(row.right));
  });

  testWidgets('a meta line that fits is unchanged: badges whole, facts '
      'take the rest', (tester) async {
    await pumpRow(
      tester,
      fxItem('i1', price: '5000', badges: ['New', 'Top'], fact: '25 min'),
      width: 600,
    );
    expect(tester.takeException(), isNull);
    final item = fxKey('ix_item_i1');
    Rect of(String text) =>
        tester.getRect(find.descendant(of: item, matching: find.text(text)));
    final price = tester.getRect(
      find.descendant(of: item, matching: find.textContaining('5,000')),
    );
    // Order and the design's gaps: price, 8 + badge, 8 + badge, 10, facts.
    // (A badge's text sits 9 px inside its pill: design "Item row".)
    expect(of('New').left - price.right, 17);
    expect(of('Top').left - of('New').right, 26);
    expect(of('25 min').left - of('Top').right, 19);
    final newText = tester.renderObject<RenderBox>(
      find.descendant(of: item, matching: find.text('New')),
    );
    expect(
      newText.size.width,
      newText.getMaxIntrinsicWidth(double.infinity),
      reason: 'not squeezed',
    );
  });
}
