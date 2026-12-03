// UI-02: Sheet and Focus are modal for assistive technology. What lies
// under the scrim (the conversation, and under Focus the whole app) is not
// in the semantics tree; a scrim that minimises says so. Peek is docked
// and blocks nothing.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'support/interaction_fixture.dart';

/// Every node of the semantics tree.
List<SemanticsNode> _nodes(WidgetTester tester) {
  final out = <SemanticsNode>[];
  void visit(SemanticsNode n) {
    out.add(n);
    n.visitChildren((c) {
      visit(c);
      return true;
    });
  }

  visit(
    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
  );
  return out;
}

bool _has(WidgetTester tester, String label) =>
    _nodes(tester).any((n) => n.label.contains(label));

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
  Future<StarSphereActiveInteractionController> pump(
    WidgetTester tester,
    Map<String, Object?> view,
  ) async {
    final s = await fxStart(tester);
    await tester.pumpWidget(fxApp(fxHost(s.active)));
    s.ix.ingest(fxPresented(view['interaction_id']! as String, view: view));
    await fxSettle(tester);
    return s.active;
  }

  testWidgets('Peek (docked): the conversation stays reachable', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final active = await pump(tester, fxViewJson('itx_L1', kind: 'cards'));
    expect(active.detent, StarSphereSurfaceDetent.peek);
    expect(_has(tester, 'history message'), isTrue);
    handle.dispose();
  });

  testWidgets('Sheet: the conversation under the scrim is blocked; the '
      'scrim is a labelled "Minimize" tap; the review is reachable', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final active = await pump(tester, fxViewJson('itx_P1'));
    expect(active.detent, StarSphereSurfaceDetent.sheet);
    expect(fxKey('ix_scrim'), findsOneWidget);
    expect(_has(tester, 'history message'), isFalse);
    expect(_has(tester, 'Confirm'), isTrue);
    final scrim = tester.getSemantics(fxKey('ix_scrim'));
    expect(scrim.label, 'Minimize');
    expect(scrim.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    // The labelled tap does what the scrim does: minimise, nothing sent.
    tester.semantics.tap(find.semantics.byLabel('Minimize').first);
    await fxSettle(tester);
    expect(active.minimised, isTrue);
    expect(_has(tester, 'history message'), isTrue);
    handle.dispose();
  });

  testWidgets('Sheet: the block stops at the host; the page around it '
      'stays reachable', (tester) async {
    final handle = tester.ensureSemantics();
    final s = await fxStart(tester);
    await tester.pumpWidget(
      fxApp(
        Column(
          children: [
            TextButton(onPressed: () {}, child: const Text('page action')),
            Expanded(child: fxHost(s.active)),
          ],
        ),
      ),
    );
    s.ix.ingest(fxPresented('itx_P1'));
    await fxSettle(tester);
    expect(s.active.detent, StarSphereSurfaceDetent.sheet);
    expect(_has(tester, 'history message'), isFalse);
    expect(_has(tester, 'page action'), isTrue);
    handle.dispose();
  });

  testWidgets('Sheet of a running review: blocked, and the scrim offers no '
      'tap (it cannot be hidden)', (tester) async {
    final handle = tester.ensureSemantics();
    final s = await fxStart(tester);
    await tester.pumpWidget(fxApp(fxHost(s.active)));
    s.ix.ingest(fxPresented('itx_P1'));
    await fxSettle(tester);
    // The approval is on its way: locked, still the full review.
    s.api.onAnswer = (_, _) => Completer<InteractionView>().future;
    await tester.tap(fxKey('ix_confirm_itx_P1'));
    await tester.pump();
    expect(s.active.locked, isTrue);
    expect(fxKey('ix_scrim'), findsOneWidget);
    expect(_has(tester, 'history message'), isFalse);
    expect(_has(tester, 'Minimize'), isFalse);
    handle.dispose();
  });

  testWidgets('Focus (root overlay): everything under it is blocked; the '
      'scrim is not a button', (tester) async {
    final handle = tester.ensureSemantics();
    final active = await pump(
      tester,
      fxViewJson('itx_P1', document: fxProposalDoc(risk: 'high')),
    );
    expect(active.detent, StarSphereSurfaceDetent.focus);
    expect(fxKey('ix_focus_layer'), findsOneWidget);
    expect(_has(tester, 'history message'), isFalse);
    expect(_has(tester, 'Confirm'), isTrue);
    // Focus leaves through its own "⌄" (labelled "Minimize"), not the scrim.
    expect(
      tester
          .getSemantics(fxKey('ix_scrim'))
          .getSemanticsData()
          .hasAction(SemanticsAction.tap),
      isFalse,
    );
    handle.dispose();
  });
}
