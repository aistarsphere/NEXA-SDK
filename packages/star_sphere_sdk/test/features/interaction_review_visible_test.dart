// UI-03: a review that runs, failed or has an unknown outcome stays
// visible; a list the user opened from its chip never hides it.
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
  Map<String, Object?> list() => fxViewJson('itx_L1', kind: 'cards');

  testWidgets('executing: a list chip tapped meanwhile does not hide the '
      'review; the failure stays until read', (tester) async {
    final s = await fxStart(tester);
    s.ix
      ..ingest(fxPresented('itx_L1', view: list()))
      ..ingest(fxPresented('itx_P1'))
      ..ingest(fxUpdated('itx_P1', 'executing'));
    expect(s.active.activeId, 'itx_P1');
    expect(s.active.executingStrip, isTrue);

    s.active.open('itx_L1');
    expect(s.active.activeId, 'itx_P1', reason: 'the running review stays');
    expect(s.active.executingStrip, isTrue);

    s.ix.ingest(fxUpdated('itx_P1', 'failed'));
    expect(s.active.activeId, 'itx_P1', reason: 'the failure is shown');
    expect(s.active.locked, isFalse);

    // "Return to conversation": read; the open list takes the surface in
    // Peek (the refused tap left nothing expanded).
    s.active.minimise();
    expect(s.active.activeId, 'itx_L1');
    expect(s.active.detent, StarSphereSurfaceDetent.peek);
  });

  testWidgets('executing behind a pinned list: an unknown outcome is shown '
      'until acknowledged', (tester) async {
    final s = await fxStart(tester);
    s.ix
      ..ingest(fxPresented('itx_L1', view: list()))
      ..ingest(fxPresented('itx_P1'))
      ..ingest(fxUpdated('itx_P1', 'approved'));
    s.active.open('itx_L1');
    s.ix.ingest(fxUpdated('itx_P1', 'outcome_unknown'));
    expect(s.active.activeId, 'itx_P1');
    s.active.minimise();
    expect(s.active.activeId, 'itx_L1');
  });

  testWidgets('a list pinned while the review still waited: the review '
      'takes the surface when it is approved, and its failure stays', (
    tester,
  ) async {
    final s = await fxStart(tester);
    s.ix
      ..ingest(fxPresented('itx_L1', view: list()))
      ..ingest(fxPresented('itx_P1'));
    // Allowed: nothing runs yet, the user may look at the list.
    expect(s.active.open('itx_L1'), isTrue);
    expect(s.active.activeId, 'itx_L1');

    s.ix.ingest(fxUpdated('itx_P1', 'approved'));
    expect(s.active.activeId, 'itx_P1');
    expect(s.active.locked, isTrue);
    s.ix.ingest(fxUpdated('itx_P1', 'failed'));
    expect(s.active.activeId, 'itx_P1');

    // While the failure is unread a list chip cannot replace it either.
    s.active.open('itx_L1');
    expect(s.active.activeId, 'itx_P1');
    s.active.minimise();
    expect(s.active.activeId, 'itx_L1');
  });

  testWidgets('a waiting review does not block the list chip', (tester) async {
    final s = await fxStart(tester);
    s.ix
      ..ingest(fxPresented('itx_L1', view: list()))
      ..ingest(fxPresented('itx_P1'));
    s.active.open('itx_L1');
    expect(s.active.activeId, 'itx_L1');
    expect(s.active.detent, StarSphereSurfaceDetent.sheet);
  });

  group('FX-09: a list chip tapped while a review holds the surface', () {
    Future<
      ({
        FxApi api,
        StarSphereInteractionController ix,
        StarSphereActiveInteractionController active,
      })
    >
    pumpChip(WidgetTester tester) async {
      final s = await fxStart(tester);
      s.ix
        ..ingest(fxPresented('itx_L1', view: list()))
        ..ingest(fxPresented('itx_P1'));
      await tester.pumpWidget(
        fxApp(
          Center(
            child: StarSphereInteractionReference(
              active: s.active,
              interactionId: 'itx_L1',
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      return s;
    }

    Future<void> tapChip(WidgetTester tester) async {
      await tester.tap(fxKey('ix_ref_itx_L1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> letHintGo(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    }

    testWidgets('a running review: the tap says "Working on it…"', (
      tester,
    ) async {
      final s = await pumpChip(tester);
      s.ix.ingest(fxUpdated('itx_P1', 'executing'));
      await tester.pump();
      expect(find.text('Working on it…'), findsNothing);
      await tapChip(tester);
      expect(s.active.activeId, 'itx_P1', reason: 'the review stays');
      expect(find.text('Working on it…'), findsOneWidget);
      await letHintGo(tester);
      expect(find.text('Working on it…'), findsNothing);
    });

    testWidgets('an unread failure: the tap says it did not go through', (
      tester,
    ) async {
      final s = await pumpChip(tester);
      s.ix
        ..ingest(fxUpdated('itx_P1', 'approved'))
        ..ingest(fxUpdated('itx_P1', 'failed'));
      await tester.pump();
      await tapChip(tester);
      expect(s.active.activeId, 'itx_P1');
      expect(find.text("This didn't go through"), findsOneWidget);
      await letHintGo(tester);
    });

    testWidgets('a waiting review: the chip opens the list, no hint', (
      tester,
    ) async {
      final s = await pumpChip(tester);
      await tapChip(tester);
      expect(s.active.activeId, 'itx_L1');
      expect(find.text('Working on it…'), findsNothing);
      await letHintGo(tester);
    });
  });
}
