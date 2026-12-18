// The full-viewport interaction layer (StarSphereSurfaceLayout.fullViewport,
// the default): every interaction takes the whole conversation viewport,
// whatever its length; it fades in place (no rise) and fades out when it is
// dismissed; there is no half-height Peek and no drag-to-resize; dismissing
// never answers; one interaction replacing another leaves one surface; the
// call screen's panel takes the space above its controls.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'support/interaction_fixture.dart';
import 'support/viewport_fixture.dart';

const _surface = Key('ix_surface');

Rect _rect(WidgetTester tester, String key) => tester.getRect(vpKey(key));

void main() {
  test('the default layout is the full viewport', () {
    expect(
      StarSphereActiveInteractionController.defaultLayout,
      StarSphereSurfaceLayout.fullViewport,
    );
  });

  group('size: the whole conversation viewport', () {
    for (final (name, view) in [
      ('a short list (2 items)', vpListView('itx_L', 2)),
      ('a long list (40 items)', vpListView('itx_L', 40)),
      ('a short detail', vpDetailView('itx_D')),
      ('a light review', vpReviewView('itx_R', lines: 1)),
    ]) {
      testWidgets('$name fills it, from under the header to the lower edge', (
        tester,
      ) async {
        vpView(tester);
        final s = await vpStart(tester);
        expect(s.active.fullViewport, isTrue);
        await tester.pumpWidget(vpApp(VpPage(s.active)));
        vpPresent(s, view);
        await vpSettle(tester);
        final header = _rect(tester, 'vp_header');
        final r = tester.getRect(find.byKey(_surface).hitTestable());
        expect(s.active.detent, isNot(StarSphereSurfaceDetent.peek));
        expect(r.top, moreOrLessEquals(header.bottom, epsilon: 1));
        expect(r.bottom, moreOrLessEquals(844, epsilon: 1));
        // No half-height state to go to.
        expect(vpKey('ix_surface_expand'), findsNothing);
        expect(vpKey('ix_surface_collapse'), findsNothing);
        expect(tester.takeException(), isNull);
        await vpFinish(tester, s);
      });
    }

    testWidgets('a long list scrolls inside to its last row, which ends on '
        'screen', (tester) async {
      vpView(tester);
      final s = await vpStart(tester);
      await tester.pumpWidget(vpApp(VpPage(s.active)));
      vpPresent(s, vpListView('itx_L', 30));
      await vpSettle(tester);
      expect(find.text('Results i1'), findsOneWidget);
      await tester.dragUntilVisible(
        find.text('Results i30'),
        vpKey('ix_lazy_list'),
        const Offset(0, -300),
      );
      await vpSettle(tester, 4);
      expect(
        tester.getRect(find.text('Results i30')).bottom,
        lessThanOrEqualTo(844),
      );
      expect(find.text('Results i30').hitTestable(), findsOneWidget);
      await vpFinish(tester, s);
    });

    testWidgets('a review keeps its buttons at the lower edge of the layer '
        '(sticky footer), never in the middle', (tester) async {
      vpView(tester);
      final s = await vpStart(tester);
      await tester.pumpWidget(vpApp(VpPage(s.active)));
      vpPresent(s, vpReviewView('itx_R', lines: 1));
      await vpSettle(tester);
      final layer = tester.getRect(find.byKey(_surface).hitTestable());
      final approve = find.byKey(const Key('ix_confirm_itx_R'));
      expect(approve, findsOneWidget);
      expect(
        tester.getRect(approve).bottom,
        greaterThan(layer.bottom - 160),
        reason: 'the footer sits at the bottom of the full layer',
      );
      expect(vpHittable(approve), isTrue);
      await vpFinish(tester, s);
    });
  });

  testWidgets('a short heavy review (Focus) keeps its buttons at the lower '
      'edge too', (tester) async {
    vpView(tester);
    final s = await vpStart(tester);
    await tester.pumpWidget(vpApp(VpPage(s.active)));
    vpPresent(s, vpReviewView('itx_R', lines: 1, risk: 'high'));
    await vpSettle(tester);
    expect(s.active.detent, StarSphereSurfaceDetent.focus);
    final layer = tester.getRect(find.byKey(_surface).hitTestable());
    final confirm = find.byKey(const Key('ix_confirm_itx_R'));
    expect(tester.getRect(confirm).bottom, greaterThan(layer.bottom - 160));
    expect(vpHittable(confirm), isTrue);
    await vpFinish(tester, s);
  });

  testWidgets('200 % text at 320 dp: list row titles wrap instead of being '
      'cut to a few letters; the layer still fills the viewport', (
    tester,
  ) async {
    vpView(tester, size: const Size(320, 844), textScale: 2);
    final s = await vpStart(tester);
    await tester.pumpWidget(vpApp(VpPage(s.active)));
    vpPresent(s, vpListView('itx_L', 6));
    await vpSettle(tester);
    final title = tester.widget<StarSphereBidiText>(
      find.widgetWithText(StarSphereBidiText, 'Results i1'),
    );
    // Design "2× text": never clipped or ellipsized.
    expect(title.maxLines, isNull);
    expect(
      tester.getRect(find.byKey(_surface).hitTestable()).bottom,
      moreOrLessEquals(844, epsilon: 1),
    );
    expect(tester.takeException(), isNull);
    await vpFinish(tester, s);
  });

  group('motion: a fade in place', () {
    testWidgets('a list fades in without moving and fades out to its pill '
        'when dismissed; nothing is answered', (tester) async {
      vpView(tester);
      final s = await vpStart(tester);
      await tester.pumpWidget(vpApp(VpPage(s.active)));
      vpPresent(s, vpListView('itx_L', 6));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final early = tester.getRect(find.byKey(_surface).last);
      final mid = vpOpacity(tester, find.byKey(_surface).last);
      expect(mid, greaterThan(0));
      expect(mid, lessThan(1), reason: 'fading in');
      await tester.pump(const Duration(milliseconds: 80));
      final later = tester.getRect(find.byKey(_surface).last);
      expect(
        later.top,
        moreOrLessEquals(early.top, epsilon: 0.5),
        reason: 'it does not rise',
      );
      await vpSettle(tester);
      expect(vpOpacity(tester, find.byKey(_surface)), 1);

      await tester.tap(vpKey('ix_surface_close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final out = vpOpacity(tester, find.byKey(_surface).first);
      expect(out, greaterThan(0));
      expect(out, lessThan(1), reason: 'fading out');
      await vpSettle(tester);
      expect(find.byKey(_surface).hitTestable(), findsNothing);
      expect(vpKey('ix_surface_pill'), findsOneWidget);
      // The conversation is visible and takes taps again.
      expect(find.text('history message').hitTestable(), findsOneWidget);
      expect(s.api.answers, isEmpty);
      // The pill opens the same list again, full size.
      await tester.tap(vpKey('ix_surface_pill'));
      await vpSettle(tester);
      expect(
        tester.getRect(find.byKey(_surface).hitTestable()).bottom,
        moreOrLessEquals(844, epsilon: 1),
      );
      await vpFinish(tester, s);
    });

    for (final (name, act) in <(String, Future<void> Function(WidgetTester))>[
      (
        'system back',
        (t) async {
          await t.binding.handlePopRoute();
        },
      ),
      (
        'a swipe down on the header',
        (t) async {
          await t.fling(vpKey('ix_surface_title'), const Offset(0, 200), 1200);
        },
      ),
    ]) {
      testWidgets('$name dismisses a list to its pill (no Peek), never an '
          'answer', (tester) async {
        vpView(tester);
        final s = await vpStart(tester);
        await tester.pumpWidget(vpApp(VpPage(s.active)));
        vpPresent(s, vpListView('itx_L', 6));
        await vpSettle(tester);
        await act(tester);
        await vpSettle(tester);
        expect(s.active.minimised, isTrue);
        expect(vpKey('ix_surface_pill'), findsOneWidget);
        expect(s.active.detent, isNot(StarSphereSurfaceDetent.peek));
        expect(s.api.answers, isEmpty);
        expect(s.ix.interaction('itx_L')!.view.answerable, isNotEmpty);
        await vpFinish(tester, s);
      });
    }
  });

  group('replacing one interaction by another', () {
    testWidgets('list → detail → review: one surface takes taps at every '
        'frame, each fills the viewport, no stale layer at the end', (
      tester,
    ) async {
      vpView(tester);
      final s = await vpStart(tester);
      await tester.pumpWidget(vpApp(VpPage(s.active)));
      vpPresent(s, vpListView('itx_L', 4, title: 'First'));
      await vpSettle(tester);
      Future<void> watch() async {
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(
            find.byKey(_surface).hitTestable().evaluate().length,
            lessThanOrEqualTo(1),
          );
          expect(vpKey('ix_surface_pill'), findsNothing);
        }
      }

      s.ix.ingest(fxUpdated('itx_L', 'superseded'));
      vpPresent(s, vpDetailView('itx_D'));
      await watch();
      s.ix.ingest(fxUpdated('itx_D', 'superseded'));
      vpPresent(s, vpReviewView('itx_R', lines: 2));
      await watch();
      await vpSettle(tester);
      expect(find.byKey(_surface).hitTestable(), findsOneWidget);
      expect(vpKey('ix_scrim_out'), findsNothing);
      final header = _rect(tester, 'vp_header');
      final r = tester.getRect(find.byKey(_surface).hitTestable());
      expect(r.top, moreOrLessEquals(header.bottom, epsilon: 1));
      expect(vpOpacity(tester, find.byKey(_surface).hitTestable()), 1);
      expect(s.api.answers, isEmpty);
      await vpFinish(tester, s);
    });
  });

  testWidgets('a running review is still a compact strip (status, not a '
      'layer)', (tester) async {
    vpView(tester);
    final s = await vpStart(tester);
    await tester.pumpWidget(vpApp(VpPage(s.active)));
    vpPresent(s, vpReviewView('itx_R', lines: 1));
    await vpSettle(tester);
    s.ix.ingest(fxUpdated('itx_R', 'executing'));
    await vpSettle(tester, 40);
    expect(s.active.executingStrip, isTrue);
    expect(s.active.detent, StarSphereSurfaceDetent.peek);
    final strip = tester.getRect(vpKey('ix_executing_strip_itx_R'));
    expect(strip.height, lessThan(844 * 0.4));
    await vpFinish(tester, s);
  });
}
