// UI-05: large text in the interaction surface. The action pill, the
// call's "View" button and the voice ordinal badge grow with their text
// (min heights, not fixed ones); at 100 % they keep the design's sizes.
// Peek and a review footer lay out without overflow on a 360 dp phone at
// 200 %. The test font's line is exactly its font size, shorter than a
// real Latin or Arabic line, so "the box contains its label" is checked at
// 300 % as well (a real 200 % Arabic line is about that tall).
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'support/interaction_fixture.dart';

enum _Where { chat, fromCall, voice }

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
  Future<StarSphereActiveInteractionController> pumpList(
    WidgetTester tester, {
    required double scale,
    _Where where = _Where.chat,
  }) async {
    // 300 %: a wide view, so only the heights are under test (the test
    // font is also much wider than a real one).
    tester.view.physicalSize = Size(scale > 2 ? 800 : 360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = await fxStart(tester);
    s.ix.ingest(
      fxPresented(
        'itx_L1',
        view: fxViewJson(
          'itx_L1',
          kind: 'cards',
          // More than three items: rows, not tiles.
          document: fxCardsDoc(
            items: [
              fxItem('i1', price: '5000', badges: ['New'], fact: '25 min'),
              fxItem('i2'),
              fxItem('i3'),
              fxItem('i4'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpWidget(
      fxApp(switch (where) {
        _Where.chat => fxHost(s.active),
        _Where.fromCall => Align(
          alignment: Alignment.bottomCenter,
          child: StarSphereInteractionSurface(
            active: s.active,
            availableHeight: 600,
            fromCall: true,
          ),
        ),
        _Where.voice => Align(
          alignment: Alignment.bottomCenter,
          child: StarSphereInteractionSurface(
            active: s.active,
            availableHeight: 600,
            voice: true,
          ),
        ),
      }, textScale: scale),
    );
    await fxSettle(tester);
    return s.active;
  }

  /// The button's drawn pill (its tap target may be larger).
  Rect pillOf(WidgetTester tester, Finder button) => tester.getRect(
    find.descendant(of: button, matching: find.byType(Material)).first,
  );

  Rect labelOf(WidgetTester tester, Finder within, String text) =>
      tester.getRect(find.descendant(of: within, matching: find.text(text)));

  void expectInside(Rect inner, Rect outer, String what) {
    expect(inner.top, greaterThanOrEqualTo(outer.top), reason: what);
    expect(inner.bottom, lessThanOrEqualTo(outer.bottom), reason: what);
  }

  /// The text got the height its (scaled) line needs: nothing is cut.
  void expectWhole(WidgetTester tester, Finder within, String text) {
    final box = tester.renderObject<RenderBox>(
      find.descendant(of: within, matching: find.text(text)),
    );
    expect(
      box.size.height,
      greaterThanOrEqualTo(box.getMaxIntrinsicHeight(box.size.width)),
      reason: '"$text" is not cut',
    );
  }

  group('100 %: the design sizes are unchanged', () {
    // Design spec "Primary / secondary button": 44 in a row.
    testWidgets('select pill 44 px', (tester) async {
      await pumpList(tester, scale: 1);
      expect(pillOf(tester, fxKey('ix_select_i1_choose')).height, 44);
    });

    testWidgets('"View" button 44 px', (tester) async {
      await pumpList(tester, scale: 1, where: _Where.fromCall);
      expect(pillOf(tester, fxKey('ix_view_only_i1')).height, 44);
    });

    // Design "Call": rows are numbered "1 ·" before the name.
    testWidgets('the ordinal "1 ·" leads the name', (tester) async {
      await pumpList(tester, scale: 1, where: _Where.voice);
      final number = tester.getRect(
        find.descendant(of: fxKey('ix_ordinal_1'), matching: find.text('1')),
      );
      expect(number.height, greaterThan(0));
    });
  });

  for (final scale in [2.0, 3.0]) {
    group('${(scale * 100).round()} %', () {
      testWidgets('Peek: the select pill contains its label; no overflow', (
        tester,
      ) async {
        final active = await pumpList(tester, scale: scale);
        expect(active.detent, StarSphereSurfaceDetent.peek);
        expect(tester.takeException(), isNull);
        final button = fxKey('ix_select_i1_choose');
        expectInside(
          labelOf(tester, button, 'Choose'),
          pillOf(tester, button),
          'select label inside its pill',
        );
        expectWhole(tester, button, 'Choose');
      });

      testWidgets('the call\'s list over the chat: "View" contains its '
          'label', (tester) async {
        await pumpList(tester, scale: scale, where: _Where.fromCall);
        expect(tester.takeException(), isNull);
        final button = fxKey('ix_view_only_i1');
        expectInside(
          labelOf(tester, button, 'View'),
          pillOf(tester, button),
          '"View" label inside its pill',
        );
        expectWhole(tester, button, 'View');
      });

      testWidgets('call panel: the ordinal badge contains its number', (
        tester,
      ) async {
        await pumpList(tester, scale: scale, where: _Where.voice);
        expect(tester.takeException(), isNull);
        final badge = fxKey('ix_ordinal_1');
        final number = tester.getRect(
          find.descendant(of: badge, matching: find.text('1')),
        );
        final box = tester.getRect(badge);
        expectInside(number, box, 'ordinal inside its badge');
        expect(number.left, greaterThanOrEqualTo(box.left));
        expect(number.right, lessThanOrEqualTo(box.right));
        expectWhole(tester, badge, '1');
      });
    });
  }

  group('200 % review', () {
    testWidgets('review footer: hint, countdown, Reject and Confirm lay out '
        'without overflow; the buttons contain their labels and Confirm '
        'still answers the shown revision', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await fxStart(tester);
      s.api.onAnswer = (id, a) async =>
          InteractionView.tryParse(fxViewJson('itx_P1', state: 'approved'))!;
      s.ix.ingest(
        fxPresented(
          'itx_P1',
          view: fxViewJson(
            'itx_P1',
            expiresAt: clock.now().toUtc().add(const Duration(minutes: 5)),
          ),
        ),
      );
      await tester.pumpWidget(
        fxApp(
          StarSphereInteractionHost(
            active: s.active,
            dockedHeight: 640,
            overlayHeight: 760,
            builder: (context, docked) => Column(
              children: [
                const Expanded(child: SizedBox.expand()),
                ?docked,
              ],
            ),
          ),
          textScale: 2,
        ),
      );
      await fxSettle(tester);
      expect(tester.takeException(), isNull);
      expect(fxKey('ix_sticky_footer_itx_P1'), findsOneWidget);
      final screen = tester.getRect(find.byType(Scaffold));
      for (final (key, text) in [
        ('ix_reject_itx_P1', 'Reject'),
        ('ix_confirm_itx_P1', 'Confirm'),
      ]) {
        final button = fxKey(key);
        expectInside(
          labelOf(tester, button, text),
          pillOf(tester, button),
          '$text label inside its button',
        );
        expectWhole(tester, button, text);
        expect(tester.getRect(button).bottom, lessThanOrEqualTo(screen.bottom));
      }
      expect(fxKey('ix_countdown_itx_P1'), findsOneWidget);
      await tester.tap(fxKey('ix_confirm_itx_P1'));
      await tester.pump();
      expect(s.api.answers, hasLength(1));
      expect(s.api.answers.single.$2.revision, 1);
      expect(s.api.answers.single.$2.payloadVersion, 'pv_1');
      // Run the review's own timers out.
      await tester.pump(const Duration(minutes: 6));
      await tester.pump(const Duration(seconds: 2));
    });
  });

  group('FX-09: review amounts in a narrow card', () {
    ProposalDocument doc() =>
        InteractionDocument.parse({
              'schema': 'interaction/v1',
              'kind': 'proposal',
              'title': {'en': 'Order'},
              'summary': {'en': 'Two items.'},
              'risk': 'normal',
              'lines': [
                {
                  'id': 'l1',
                  'label': {'en': 'Line one'},
                  'quantity': 2,
                  'amount': {'amount': '1250000', 'currency': 'IQD'},
                },
              ],
              'totals': [
                {
                  'label': {'en': 'Delivery'},
                  'amount': {'amount': '5000', 'currency': 'IQD'},
                },
                {
                  'label': {'en': 'Total'},
                  'amount': {'amount': '1255000', 'currency': 'IQD'},
                  'emphasis': true,
                },
              ],
            })
            as ProposalDocument;

    Future<void> pumpBody(
      WidgetTester tester, {
      required double width,
      required double scale,
    }) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        fxApp(
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              key: const Key('card'),
              width: width,
              child: SingleChildScrollView(
                child: StarSphereProposalBody(document: doc()),
              ),
            ),
          ),
          textScale: scale,
        ),
      );
      await tester.pump();
    }

    /// The amount's text inside [row].
    Finder amountIn(String row) => find.descendant(
      of: fxKey(row),
      matching: find.byType(StarSphereMoneyText),
    );

    testWidgets('200 % in a 200 dp card: the totals and line amounts do '
        'not overflow and stay inside the card', (tester) async {
      await pumpBody(tester, width: 200, scale: 2);
      expect(tester.takeException(), isNull);
      final card = tester.getRect(fxKey('card'));
      for (final row in ['ix_total_0', 'ix_total_1', 'ix_line_l1']) {
        final amount = tester.getRect(amountIn(row));
        expect(amount.left, greaterThanOrEqualTo(card.left), reason: row);
        expect(amount.right, lessThanOrEqualTo(card.right), reason: row);
        expect(amount.width, greaterThan(0), reason: row);
      }
      expect(find.text('Total'), findsOneWidget);
      expect(find.text('Delivery'), findsOneWidget);
    });

    testWidgets('100 %: an amount stays on one line at the end of its row', (
      tester,
    ) async {
      await pumpBody(tester, width: 360, scale: 1);
      expect(tester.takeException(), isNull);
      final card = tester.getRect(fxKey('card'));
      for (final row in ['ix_total_0', 'ix_total_1', 'ix_line_l1']) {
        final amount = tester.getRect(amountIn(row));
        expect(amount.right, card.right, reason: row);
        final box = tester.renderObject<RenderBox>(amountIn(row));
        expect(
          box.size.width,
          box.getMaxIntrinsicWidth(double.infinity),
          reason: '$row: not wrapped',
        );
      }
    });
  });

  group('FX-09: Peek rows and the "Show all" bar', () {
    // A phone: 360 × 800 with 600 dp above the composer (the shared
    // fixture's 440 dp is too short for two rows even at 100 %).
    Future<void> pumpPhone(WidgetTester tester, double scale) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await fxStart(tester);
      s.ix.ingest(
        fxPresented(
          'itx_L1',
          view: fxViewJson(
            'itx_L1',
            kind: 'cards',
            document: fxCardsDoc(
              items: [
                fxItem('i1', price: '5000', badges: ['New'], fact: '25 min'),
                fxItem('i2', price: '7000', fact: '30 min'),
                fxItem('i3'),
                fxItem('i4'),
              ],
            ),
          ),
        ),
      );
      await tester.pumpWidget(
        fxApp(
          StarSphereInteractionHost(
            active: s.active,
            dockedHeight: 600,
            overlayHeight: 720,
            builder: (context, docked) => Column(
              children: [
                const Expanded(child: SizedBox.expand()),
                ?docked,
              ],
            ),
          ),
          textScale: scale,
        ),
      );
      await fxSettle(tester);
      expect(s.active.detent, StarSphereSurfaceDetent.peek);
    }

    for (final scale in [1.0, 2.0]) {
      testWidgets('${(scale * 100).round()} %: the second row ends above '
          '"Show all"', (tester) async {
        await pumpPhone(tester, scale);
        expect(tester.takeException(), isNull);
        final second = tester.getRect(fxKey('ix_item_i2'));
        final bar = tester.getRect(fxKey('ix_surface_show_all'));
        expect(
          second.bottom,
          lessThanOrEqualTo(bar.top),
          reason: 'the second row is not cut by the bar',
        );
        // Still a Peek: the conversation keeps part of the screen.
        expect(
          tester.getRect(fxKey('ix_surface')).height,
          lessThanOrEqualTo(600 * 0.85),
        );
      });
    }
  });
}
