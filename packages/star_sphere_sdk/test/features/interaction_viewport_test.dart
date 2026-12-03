// The Active Interaction Surface may use the whole conversation viewport:
// sizing (content decides), fade transitions, replacing one interaction by
// another, dismissal that never answers, view state that belongs to the
// conversation, restore after a reconnect, and the ids-only diagnostics of
// what is on screen.
//
// Documents are the vendored contract fixtures where one exists.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'support/interaction_fixture.dart';
import 'support/viewport_fixture.dart';

const _surface = Key('ix_surface');

Rect _rect(WidgetTester tester, String key) => tester.getRect(vpKey(key));

/// The text of the surface's title that takes taps (the arriving one).
String _title(WidgetTester tester) => tester
    .widget<Text>(
      find.descendant(
        of: vpKey('ix_surface_title').hitTestable(),
        matching: find.byType(Text),
      ),
    )
    .data!;

/// [f] inside the surface (the history keeps a chip with the title).
Finder _inSurface(Finder f) =>
    find.descendant(of: find.byKey(_surface), matching: f);

String _picked(WidgetTester tester, String id) =>
    tester.widget<Text>(vpKey('ix_selection_count_$id')).data!;

InteractionView _answered(Map<String, Object?> view, String state) =>
    InteractionView.tryParse({
      ...view,
      'state': state,
      'answerable': <String>[],
    })!;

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
  group('height: the conversation viewport', () {
    testWidgets('a long list opens partial (Peek) and expands to the whole '
        'viewport under the header; it scrolls inside', (tester) async {
      vpView(tester);
      final s = await vpStart(tester);
      await tester.pumpWidget(vpApp(VpPage(s.active)));
      vpPresent(s, vpListView('itx_L', 30));
      await vpSettle(tester);
      final header = _rect(tester, 'vp_header');
      final composer = _rect(tester, 'vp_composer');
      final peek = tester.getRect(find.byKey(_surface));
      expect(s.active.detent, StarSphereSurfaceDetent.peek);
      expect(peek.height, lessThan(844 * 0.5), reason: 'partial');
      expect(peek.bottom, lessThanOrEqualTo(composer.top));

      await tester.tap(vpKey('ix_surface_expand'));
      await vpSettle(tester);
      final sheet = tester.getRect(find.byKey(_surface));
      expect(s.active.detent, StarSphereSurfaceDetent.sheet);
      expect(sheet.top, moreOrLessEquals(header.bottom, epsilon: 1));
      expect(sheet.bottom, moreOrLessEquals(844, epsilon: 1));
      // Inside: the first row is there, the last one is reached by
      // scrolling the surface, not the page.
      expect(find.text('Results i1'), findsOneWidget);
      expect(find.text('Results i30'), findsNothing);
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
      expect(tester.takeException(), isNull);
      await vpFinish(tester, s);
    });

    testWidgets('a long detail takes the viewport and scrolls inside; a '
        'short one keeps its own height', (tester) async {
      vpView(tester);
      final s = await vpStart(tester);
      await tester.pumpWidget(vpApp(VpPage(s.active)));
      vpPresent(s, vpDetailView('itx_D', sections: 14));
      await vpSettle(tester);
      final header = _rect(tester, 'vp_header');
      final long = tester.getRect(find.byKey(_surface));
      expect(s.active.detent, StarSphereSurfaceDetent.sheet);
      expect(long.top, moreOrLessEquals(header.bottom, epsilon: 1));
      expect(long.bottom, moreOrLessEquals(844, epsilon: 1));
      final scroll = tester.state<ScrollableState>(
        find
            .descendant(
              of: vpKey('ix_surface_scroll_itx_D'),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(scroll.position.maxScrollExtent, greaterThan(0));
      await vpFinish(tester, s);

      final t = await vpStart(tester);
      await tester.pumpWidget(vpApp(VpPage(t.active)));
      vpPresent(
        t,
        fxView9(
          'itx_D2',
          kind: 'detail',
          answerable: const ['invoke'],
          document: fxContractDoc('detail-story'),
        ),
      );
      await vpSettle(tester);
      final short = tester.getRect(find.byKey(_surface));
      expect(short.height, lessThan(long.height - 100), reason: 'no stretch');
      expect(short.bottom, moreOrLessEquals(844, epsilon: 1));
      // The conversation above it stays visible (and closes it on a tap).
      expect(vpKey('ix_scrim'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await vpFinish(tester, t);
    });

    testWidgets('a light review opens as tall as its content: totals and '
        'both buttons without scrolling', (tester) async {
      vpView(tester);
      final s = await vpStart(tester);
      await tester.pumpWidget(vpApp(VpPage(s.active)));
      vpPresent(s, vpReviewView('itx_R', lines: 3));
      await vpSettle(tester);
      expect(s.active.detent, StarSphereSurfaceDetent.sheet);
      final surface = tester.getRect(find.byKey(_surface));
      expect(surface.height, lessThan(600));
      for (final k in ['ix_confirm_itx_R', 'ix_reject_itx_R']) {
        expect(vpHittable(vpKey(k)), isTrue, reason: k);
      }
      expect(find.text('Total').hitTestable(), findsOneWidget);
      await vpFinish(tester, s);
    });

    testWidgets('a long review (Focus) fills the screen below the status '
        'bar; its lines scroll above the sticky buttons', (tester) async {
      vpView(tester, top: 44);
      final s = await vpStart(tester);
      await tester.pumpWidget(vpApp(VpPage(s.active)));
      vpPresent(s, vpReviewView('itx_R', lines: 30, risk: 'high'));
      await vpSettle(tester);
      expect(s.active.detent, StarSphereSurfaceDetent.focus);
      final surface = tester.getRect(find.byKey(_surface));
      expect(surface.top, moreOrLessEquals(44, epsilon: 1));
      expect(surface.bottom, moreOrLessEquals(844, epsilon: 1));
      for (final k in ['ix_confirm_itx_R', 'ix_reject_itx_R']) {
        expect(vpHittable(vpKey(k)), isTrue, reason: k);
        expect(_rect(tester, k).bottom, lessThanOrEqualTo(844));
      }
      expect(tester.takeException(), isNull);
      await vpFinish(tester, s);
    });

    testWidgets('a Sheet over a page that reaches under the status bar '
        'stays below it', (tester) async {
      vpView(tester, top: 44);
      final s = await vpStart(tester);
      await tester.pumpWidget(vpApp(VpPage(s.active, header: 0)));
      vpPresent(s, vpDetailView('itx_D', sections: 14));
      await vpSettle(tester);
      final surface = tester.getRect(find.byKey(_surface));
      expect(surface.top, greaterThanOrEqualTo(44 - 0.5));
      expect(surface.top, lessThan(44 + 8), reason: 'the whole viewport');
      expect(vpHittable(vpKey('ix_surface_close')), isTrue);
      await vpFinish(tester, s);
    });

    for (final resize in [true, false]) {
      testWidgets('keyboard: a form field and Submit stay above it '
          '(${resize ? 'the page resizes' : 'the page keeps its size'})', (
        tester,
      ) async {
        vpView(tester, keyboard: 300);
        final s = await vpStart(tester);
        await tester.pumpWidget(
          vpApp(VpPage(s.active, focusOverApp: false), resize: resize),
        );
        vpPresent(s, vpFormView('itx_F'));
        await vpSettle(tester);
        expect(s.active.detent, StarSphereSurfaceDetent.focus);
        final surface = tester.getRect(find.byKey(_surface));
        expect(surface.bottom, lessThanOrEqualTo(844 - 300 + 0.5));
        expect(surface.top, greaterThanOrEqualTo(56 - 0.5));
        final submit = vpKey('ix_form_submit');
        await tester.ensureVisible(submit);
        await vpSettle(tester, 4);
        expect(vpHittable(submit), isTrue);
        expect(tester.getRect(submit).bottom, lessThanOrEqualTo(844 - 300));
        expect(tester.takeException(), isNull);
        await vpFinish(tester, s);
      });
    }

    testWidgets('text scale 2.0 at 320 dp, Arabic: Peek, Sheet and Focus '
        'do not overflow', (tester) async {
      vpView(tester, size: const Size(320, 640), textScale: 2);
      final s = await vpStart(tester);
      await tester.pumpWidget(
        vpApp(VpPage(s.active), locale: const Locale('ar')),
      );
      vpPresent(s, vpMultiView('itx_M', items: 14));
      await vpSettle(tester);
      expect(tester.takeException(), isNull);
      s.active.expand();
      await vpSettle(tester);
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(find.byKey(_surface)).top,
        greaterThanOrEqualTo(56 - 0.5),
      );
      vpPresent(s, vpDetailView('itx_D', sections: 6));
      await vpSettle(tester);
      expect(tester.takeException(), isNull);
      vpPresent(s, vpReviewView('itx_R', lines: 8, risk: 'high'));
      await vpSettle(tester);
      expect(tester.takeException(), isNull);
      expect(vpHittable(vpKey('ix_confirm_itx_R')), isTrue);
      await vpFinish(tester, s);
    });
  });

  group('transitions', () {
    testWidgets('a docked list fades in while it rises', (tester) async {
      vpView(tester);
      final s = await vpStart(tester);
      await tester.pumpWidget(vpApp(VpPage(s.active)));
      vpPresent(s, vpListView('itx_L', 3));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final mid = vpOpacity(tester, find.byKey(_surface));
      expect(mid, greaterThan(0));
      expect(mid, lessThan(1), reason: 'fading in');
      await vpSettle(tester);
      expect(vpOpacity(tester, find.byKey(_surface)), 1);
      await vpFinish(tester, s);
    });

    testWidgets('a Sheet fades in while it rises and fades out when it is '
        'minimised', (tester) async {
      vpView(tester);
      final s = await vpStart(tester);
      await tester.pumpWidget(vpApp(VpPage(s.active)));
      vpPresent(s, vpDetailView('itx_D'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final mid = vpOpacity(tester, find.byKey(_surface));
      expect(mid, greaterThan(0));
      expect(mid, lessThan(1), reason: 'fading in');
      await vpSettle(tester);
      expect(vpOpacity(tester, find.byKey(_surface)), 1);

      await tester.tap(vpKey('ix_surface_close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final out = vpOpacity(tester, find.byKey(_surface));
      expect(out, greaterThan(0));
      expect(out, lessThan(1), reason: 'fading out');
      await vpSettle(tester);
      expect(find.byKey(_surface).hitTestable(), findsNothing);
      expect(vpKey('ix_surface_pill'), findsOneWidget);
      await vpFinish(tester, s);
    });

    testWidgets('reduced motion: 120 ms fades, nothing slides', (tester) async {
      vpView(tester, reduceMotion: true);
      final s = await vpStart(tester);
      await tester.pumpWidget(vpApp(VpPage(s.active)));
      vpPresent(s, vpDetailView('itx_D'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      final first = tester.getRect(find.byKey(_surface));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump();
      expect(tester.getRect(find.byKey(_surface)), first, reason: 'no slide');
      expect(vpOpacity(tester, find.byKey(_surface)), 1);
      expect(first.bottom, moreOrLessEquals(844, epsilon: 1));

      vpPresent(s, vpReviewView('itx_R', lines: 2));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 140));
      await tester.pump();
      expect(find.byKey(_surface), findsOneWidget);
      expect(_title(tester), contains('Request'));
      await vpFinish(tester, s);
    });

    testWidgets('N: list → detail → review → newer review: one surface '
        'takes taps at every frame, each change cross-fades, nothing of '
        'the previous one is left', (tester) async {
      vpView(tester);
      final s = await vpStart(tester);
      await tester.pumpWidget(vpApp(VpPage(s.active)));

      // At most one surface takes taps, and never more than the leaving
      // and the arriving one are in the tree.
      Future<double> frames(int n) async {
        var lowest = 1.0;
        for (var i = 0; i < n; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          final all = find.byKey(_surface);
          expect(all.evaluate().length, lessThanOrEqualTo(2));
          expect(all.hitTestable().evaluate().length, lessThanOrEqualTo(1));
          expect(
            vpKey('ix_surface_title').hitTestable().evaluate().length,
            lessThanOrEqualTo(1),
          );
          for (final e in all.evaluate()) {
            final o = vpOpacity(tester, find.byWidget(e.widget));
            if (o < lowest) lowest = o;
          }
        }
        return lowest;
      }

      String title() => _title(tester);

      vpPresent(s, vpMultiView('itx_L', items: 14));
      await frames(40);
      expect(find.byKey(_surface), findsOneWidget);
      expect(title(), 'Add-ons');
      // Picks and a scroll position on the list.
      await tester.tap(vpKey('ix_surface_expand'));
      await frames(40);
      await tester.tap(vpKey('ix_pick_p1'));
      await tester.tap(vpKey('ix_pick_p2'));
      await frames(4);
      expect(_picked(tester, 'itx_L'), startsWith('2 '));
      await tester.drag(vpKey('ix_lazy_list'), const Offset(0, -400));
      await frames(10);

      vpPresent(s, vpDetailView('itx_D'));
      expect(await frames(8), lessThan(1), reason: 'fades');
      await frames(40);
      expect(find.byKey(_surface), findsOneWidget);
      expect(title(), 'Harbour Hotel');
      expect(_inSurface(find.text('Add-on 1')), findsNothing);
      expect(vpKey('ix_selection_count_itx_L'), findsNothing);

      vpPresent(s, vpReviewView('itx_R1', lines: 6, title: 'First'));
      expect(await frames(8), lessThan(1), reason: 'cross-fades');
      await frames(40);
      expect(find.byKey(_surface), findsOneWidget);
      expect(title(), 'First');
      expect(_inSurface(find.text('Harbour Hotel')), findsNothing);
      // Scrolled, then replaced by a newer revision under a new id.
      await tester.drag(
        vpKey('ix_review_scroll_itx_R1'),
        const Offset(0, -200),
      );
      await frames(4);

      s.ix.ingest(fxUpdated('itx_R1', 'superseded'));
      vpPresent(
        s,
        vpReviewView(
          'itx_R2',
          revision: 2,
          lines: 6,
          title: 'Second',
          supersedes: 'itx_R1',
        ),
      );
      expect(await frames(8), lessThan(1), reason: 'cross-fades');
      await frames(40);
      expect(find.byKey(_surface), findsOneWidget);
      expect(title(), 'Second');
      expect(_inSurface(find.textContaining('First')), findsNothing);
      expect(find.text('Second line 1').hitTestable(), findsOneWidget);
      expect(s.active.activeId, 'itx_R2');

      // The same id with a newer revision: the same surface, new content.
      vpPresent(
        s,
        vpReviewView('itx_R2', revision: 3, lines: 2, title: 'Third'),
      );
      await frames(40);
      expect(find.byKey(_surface), findsOneWidget);
      expect(title(), 'Third');
      expect(_inSurface(find.textContaining('Second')), findsNothing);
      expect(s.active.active!.view.revision, 3);

      // Back at the list (the review and the detail are put away): the
      // picks the user made there are the list's own.
      s.ix.ingest(fxUpdated('itx_R2', 'rejected'));
      await frames(40);
      expect(s.api.answers, isEmpty);
      expect(tester.takeException(), isNull);
      await vpFinish(tester, s);
    });

    testWidgets('a list replaced by a newer list starts clean: no picks, '
        'scrolled to its first row', (tester) async {
      vpView(tester);
      final s = await vpStart(tester);
      await tester.pumpWidget(vpApp(VpPage(s.active)));
      vpPresent(s, vpMultiView('itx_A', items: 14));
      await vpSettle(tester);
      await tester.tap(vpKey('ix_surface_expand'));
      await vpSettle(tester);
      await tester.tap(vpKey('ix_pick_p1'));
      await tester.pump();
      await tester.drag(vpKey('ix_lazy_list'), const Offset(0, -500));
      await vpSettle(tester, 4);
      expect(_picked(tester, 'itx_A'), startsWith('1 '));

      s.ix.ingest(fxUpdated('itx_A', 'superseded'));
      vpPresent(s, {...vpMultiView('itx_B', items: 14), 'supersedes': 'itx_A'});
      await vpSettle(tester);
      s.active.expand();
      await vpSettle(tester);
      expect(find.byKey(_surface), findsOneWidget);
      expect(_picked(tester, 'itx_B'), startsWith('0 '));
      expect(vpKey('ix_selection_count_itx_A'), findsNothing);
      expect(find.text('Add-on 1').hitTestable(), findsOneWidget);
      await vpFinish(tester, s);
    });

    testWidgets('a Sheet replaced by a docked list: one surface at every '
        'frame, the scrim fades out, nothing of the detail is left', (
      tester,
    ) async {
      vpView(tester);
      final s = await vpStart(tester);
      await tester.pumpWidget(vpApp(VpPage(s.active)));
      vpPresent(s, vpDetailView('itx_D'));
      await vpSettle(tester);
      expect(vpKey('ix_scrim'), findsOneWidget);

      s.ix.ingest(fxUpdated('itx_D', 'superseded'));
      vpPresent(s, vpListView('itx_L', 4, title: 'Fresh'));
      var faded = false;
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final all = find.byKey(_surface);
        expect(all.evaluate().length, lessThanOrEqualTo(2));
        expect(all.hitTestable().evaluate().length, lessThanOrEqualTo(1));
        expect(vpKey('ix_surface_pill'), findsNothing);
        expect(_inSurface(find.text('Harbour Hotel')), findsNothing);
        if (tester.any(vpKey('ix_scrim_out'))) {
          final c = tester.widget<ColoredBox>(vpKey('ix_scrim_out')).color;
          if (c.a > 0 && c.a < 0.36) faded = true;
        }
      }
      expect(faded, isTrue, reason: 'the scrim fades, it is not cut');
      await vpSettle(tester);
      expect(vpKey('ix_scrim_out'), findsNothing);
      expect(vpKey('ix_scrim'), findsNothing);
      expect(find.byKey(_surface), findsOneWidget);
      expect(_title(tester), 'Fresh');
      expect(s.active.detent, StarSphereSurfaceDetent.peek);
      expect(vpOpacity(tester, find.byKey(_surface)), 1);
      // The history takes taps again.
      expect(find.text('history message').hitTestable(), findsOneWidget);
      await vpFinish(tester, s);
    });

    testWidgets('a newer revision under the same id updates the surface in '
        'place: new content, the reader keeps their place, Confirm is the '
        'new revision\'s', (tester) async {
      vpView(tester);
      final s = await vpStart(tester);
      await tester.pumpWidget(vpApp(VpPage(s.active)));
      vpPresent(s, vpReviewView('itx_R', lines: 30, risk: 'high'));
      await vpSettle(tester);
      ScrollPosition position() => tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: vpKey('ix_review_scroll_itx_R'),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      position().jumpTo(300);
      await tester.pump();
      final view = vpReviewView(
        'itx_R',
        revision: 2,
        lines: 30,
        risk: 'high',
        title: 'Changed',
      );
      vpPresent(s, view);
      await vpSettle(tester);
      expect(find.byKey(_surface), findsOneWidget);
      expect(_title(tester), 'Changed');
      expect(_inSurface(find.textContaining('Request line')), findsNothing);
      // The same document, updated: the scroll offset is kept on purpose.
      expect(position().pixels, 300);
      s.api.onAnswer = (_, _) async => _answered(view, 'approved');
      await tester.tap(vpKey('ix_confirm_itx_R'));
      await vpSettle(tester);
      expect(s.api.answers.single.$2.revision, 2);
      expect(s.api.answers.single.$2.payloadVersion, 'pv_2');
      await vpFinish(tester, s);
    });

    testWidgets('an ended interaction leaves: nothing of it stays on the '
        'surface', (tester) async {
      vpView(tester);
      final s = await vpStart(tester);
      await tester.pumpWidget(vpApp(VpPage(s.active)));
      vpPresent(s, vpReviewView('itx_R', lines: 2));
      await vpSettle(tester);
      s.ix.ingest(fxUpdated('itx_R', 'cancelled'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(_surface).hitTestable(), findsNothing);
      await vpSettle(tester);
      expect(find.byKey(_surface), findsNothing);
      expect(vpKey('ix_scrim'), findsNothing);
      expect(vpKey('ix_ref_itx_R'), findsOneWidget);
      await vpFinish(tester, s);
    });
  });

  group('dismissal never answers', () {
    Future<VpState> open(
      WidgetTester tester,
      Map<String, Object?> view, {
      bool reduceMotion = false,
    }) async {
      vpView(tester, reduceMotion: reduceMotion);
      final s = await vpStart(tester);
      await tester.pumpWidget(vpApp(VpPage(s.active)));
      vpPresent(s, view);
      await vpSettle(tester);
      expect(find.byKey(_surface).hitTestable(), findsOneWidget);
      return s;
    }

    /// Still open, nothing sent; reopened it is answered once, with the
    /// revision the user saw.
    Future<void> stillAnswerable(WidgetTester tester, VpState s) async {
      await vpSettle(tester);
      expect(s.api.answers, isEmpty, reason: 'dismissal sent an answer');
      final e = s.ix.interaction('itx_R')!;
      expect(e.view.state, InteractionState.presented);
      expect(e.view.revision, 1);
      expect(e.closedLocally, isFalse);
      expect(find.byKey(_surface).hitTestable(), findsNothing);
      await tester.tap(vpKey('ix_surface_pill'));
      await vpSettle(tester);
      final view = vpReviewView('itx_R', lines: 2);
      s.api.onAnswer = (_, _) async => _answered(view, 'approved');
      await tester.tap(vpKey('ix_confirm_itx_R'));
      await vpSettle(tester);
      expect(s.api.answers, hasLength(1));
      final (id, answer) = s.api.answers.single;
      expect(id, 'itx_R');
      expect(answer.action, InteractionAction.approve);
      expect(answer.revision, 1);
      expect(answer.payloadVersion, 'pv_1');
    }

    final light = vpReviewView('itx_R', lines: 2);
    final heavy = vpReviewView('itx_R', lines: 2, risk: 'high');

    testWidgets('✕ on a Sheet', (tester) async {
      final s = await open(tester, light);
      await tester.tap(vpKey('ix_surface_close'));
      await stillAnswerable(tester, s);
      await vpFinish(tester, s);
    });

    testWidgets('a swipe down on the header', (tester) async {
      final s = await open(tester, light);
      await tester.fling(vpKey('ix_surface_title'), const Offset(0, 200), 1200);
      await stillAnswerable(tester, s);
      await vpFinish(tester, s);
    });

    testWidgets('a tap on the scrim', (tester) async {
      final s = await open(tester, light);
      await tester.tapAt(const Offset(195, 80));
      await stillAnswerable(tester, s);
      await vpFinish(tester, s);
    });

    testWidgets('system back on a Sheet', (tester) async {
      final s = await open(tester, light);
      await tester.binding.handlePopRoute();
      await stillAnswerable(tester, s);
      await vpFinish(tester, s);
    });

    testWidgets('⌄ on Focus', (tester) async {
      final s = await open(tester, heavy);
      expect(s.active.detent, StarSphereSurfaceDetent.focus);
      await tester.tap(vpKey('ix_surface_close'));
      await stillAnswerable(tester, s);
      await vpFinish(tester, s);
    });

    testWidgets('system back on Focus', (tester) async {
      final s = await open(tester, heavy);
      await tester.binding.handlePopRoute();
      await stillAnswerable(tester, s);
      await vpFinish(tester, s);
    });

    testWidgets('reduced motion: ✕', (tester) async {
      final s = await open(tester, light, reduceMotion: true);
      await tester.tap(vpKey('ix_surface_close'));
      await stillAnswerable(tester, s);
      await vpFinish(tester, s);
    });

    testWidgets('leaving the conversation while the review is on screen', (
      tester,
    ) async {
      final s = await open(tester, heavy);
      await tester.pumpWidget(vpApp(const SizedBox()));
      await vpSettle(tester);
      expect(s.api.answers, isEmpty);
      expect(s.ix.interaction('itx_R')!.view.state, InteractionState.presented);
      await tester.pumpWidget(vpApp(VpPage(s.active)));
      await vpSettle(tester);
      expect(find.byKey(_surface), findsOneWidget);
      s.active.minimise();
      await stillAnswerable(tester, s);
      await vpFinish(tester, s);
    });

    testWidgets('a detail: back to its list, then ✕ on the list; a '
        'standalone form: ⌄ keeps what was typed', (tester) async {
      vpView(tester);
      final s = await vpStart(tester);
      await tester.pumpWidget(vpApp(VpPage(s.active)));
      vpPresent(s, vpListView('itx_L', 4));
      await vpSettle(tester);
      vpPresent(s, vpDetailView('itx_D'));
      await vpSettle(tester);
      await tester.tap(vpKey('ix_surface_back'));
      await vpSettle(tester);
      expect(s.active.activeId, 'itx_L');
      await tester.tap(vpKey('ix_surface_close'));
      await vpSettle(tester);
      expect(vpKey('ix_surface_pill'), findsOneWidget);
      for (final id in ['itx_L', 'itx_D']) {
        expect(s.ix.interaction(id)!.view.state, InteractionState.presented);
        expect(s.active.isOpen(id), isTrue);
      }
      vpPresent(s, vpFormView('itx_F'));
      await vpSettle(tester);
      expect(s.active.activeId, 'itx_F');
      await tester.tap(vpKey('ix_surface_close'));
      await vpSettle(tester);
      await tester.binding.handlePopRoute();
      await vpSettle(tester);
      expect(s.active.isOpen('itx_F'), isTrue);
      expect(s.api.answers, isEmpty);
      await vpFinish(tester, s);
    });

    testWidgets('a running review cannot be hidden, keeps running while '
        'the conversation is left, and shows its result', (tester) async {
      final s = await open(tester, light);
      s.api.onAnswer = (_, _) async => _answered(light, 'approved');
      await tester.tap(vpKey('ix_confirm_itx_R'));
      await vpSettle(tester);
      expect(s.api.answers, hasLength(1));
      expect(s.active.locked, isTrue);
      await tester.binding.handlePopRoute();
      s.active
        ..minimise()
        ..dismiss();
      await vpSettle(tester);
      expect(s.active.minimised, isFalse);
      expect(vpKey('ix_executing_strip_itx_R'), findsOneWidget);
      // Leave and come back while it runs.
      await tester.pumpWidget(vpApp(const SizedBox()));
      await vpSettle(tester);
      s.ix.ingest(fxUpdated('itx_R', 'executing'));
      await tester.pumpWidget(vpApp(VpPage(s.active)));
      await vpSettle(tester);
      expect(vpKey('ix_executing_strip_itx_R'), findsOneWidget);
      s.ix.ingest(fxUpdated('itx_R', 'succeeded'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(vpKey('ix_state_label_itx_R'), findsWidgets);
      expect(s.ix.interaction('itx_R')!.view.state, InteractionState.succeeded);
      expect(s.api.answers, hasLength(1), reason: 'answered once');
      await vpFinish(tester, s);
    });
  });

  group('state belongs to the conversation', () {
    testWidgets('F: a view built again for the same conversation shows the '
        'same thing once: minimised stays minimised, the expanded list '
        'stays expanded, picks are kept', (tester) async {
      vpView(tester);
      final s = await vpStart(tester);
      StarSphereActiveInteractionController view() =>
          StarSphereActiveInteractionController(
            s.ix,
            selectHold: Duration.zero,
            keepViewState: true,
          );
      var active = view();
      await tester.pumpWidget(vpApp(VpPage(active)));
      vpPresent(s, vpMultiView('itx_L', items: 14));
      await vpSettle(tester);
      await tester.tap(vpKey('ix_surface_expand'));
      await vpSettle(tester);
      await tester.tap(vpKey('ix_pick_p1'));
      await tester.tap(vpKey('ix_pick_p2'));
      await tester.pump();
      expect(_picked(tester, 'itx_L'), startsWith('2 '));

      // Leave (the view and its controller go) and come back.
      Future<void> leaveAndReturn() async {
        await tester.pumpWidget(vpApp(const SizedBox()));
        await vpSettle(tester);
        active.dispose();
        active = view();
        await tester.pumpWidget(vpApp(VpPage(active)));
        await vpSettle(tester);
      }

      await leaveAndReturn();
      expect(find.byKey(_surface), findsOneWidget);
      expect(active.detent, StarSphereSurfaceDetent.sheet);
      expect(_picked(tester, 'itx_L'), startsWith('2 '));
      expect(vpKey('ix_ref_itx_L'), findsOneWidget);

      await tester.tap(vpKey('ix_surface_close'));
      await vpSettle(tester);
      active.minimise();
      await vpSettle(tester);
      expect(vpKey('ix_surface_pill'), findsOneWidget);
      await leaveAndReturn();
      expect(vpKey('ix_surface_pill'), findsOneWidget);
      expect(find.byKey(_surface).hitTestable(), findsNothing);
      expect(vpKey('ix_ref_itx_L'), findsOneWidget);
      await tester.tap(vpKey('ix_surface_pill'));
      await vpSettle(tester);
      active.expand();
      await vpSettle(tester);
      expect(_picked(tester, 'itx_L'), startsWith('2 '));

      // A review minimised, then answered after coming back: once, with
      // the revision that was shown.
      final review = vpReviewView('itx_R', lines: 2, risk: 'high');
      vpPresent(s, review);
      await vpSettle(tester);
      await tester.tap(vpKey('ix_surface_close'));
      await vpSettle(tester);
      await leaveAndReturn();
      expect(active.activeId, 'itx_R');
      expect(active.minimised, isTrue);
      expect(s.api.answers, isEmpty);
      await tester.tap(vpKey('ix_surface_pill'));
      await vpSettle(tester);
      expect(find.byKey(_surface), findsOneWidget);
      s.api.onAnswer = (_, _) async => _answered(review, 'approved');
      await tester.tap(vpKey('ix_confirm_itx_R'));
      await vpSettle(tester);
      expect(s.api.answers, hasLength(1));
      expect(s.api.answers.single.$2.revision, 1);
      expect(s.api.answers.single.$2.payloadVersion, 'pv_1');
      active.dispose();
      await vpFinish(tester, s);
    });

    testWidgets('a detail the user closed stays closed; the chip they '
        'opened stays the one on screen', (tester) async {
      vpView(tester);
      final s = await vpStart(tester);
      StarSphereActiveInteractionController view() =>
          StarSphereActiveInteractionController(s.ix, keepViewState: true);
      var active = view();
      vpPresent(s, vpListView('itx_L', 4));
      vpPresent(s, vpDetailView('itx_D'));
      expect(active.activeId, 'itx_D');
      active.closeDetail();
      expect(active.activeId, 'itx_L');
      active.dispose();
      active = view();
      expect(active.activeId, 'itx_L', reason: 'the detail stays closed');
      expect(active.open('itx_D'), isTrue);
      active.dispose();
      active = view();
      expect(active.activeId, 'itx_D', reason: 'the opened chip stays');
      active.dispose();
      // Without it (the default) a new controller starts fresh.
      final fresh = StarSphereActiveInteractionController(s.ix);
      expect(fresh.activeId, 'itx_D');
      expect(fresh.minimised, isFalse);
      fresh.dispose();
      await vpFinish(tester, s);
    });

    testWidgets('a new session starts with nothing remembered', (tester) async {
      final s = await vpStart(tester);
      var active = StarSphereActiveInteractionController(
        s.ix,
        keepViewState: true,
      );
      vpPresent(s, vpListView('itx_L', 4));
      active.minimise();
      expect(active.minimised, isTrue);
      active.dispose();
      await tester.runAsync(
        () => s.ix.attachSession('ses_2', grantedTokens: fxGranted9),
      );
      active = StarSphereActiveInteractionController(s.ix, keepViewState: true);
      s.ix.ingest(
        ConversationEvent.tryParse({
          'type': 'interaction_presented',
          'event_id': 'evt_other',
          'session_id': 'ses_2',
          'sequence': 1,
          'occurred_at': DateTime.utc(2026, 12, 2).toIso8601String(),
          ...vpListView('itx_N', 4),
        })!,
      );
      expect(active.activeId, 'itx_N');
      expect(active.minimised, isFalse);
      active.dispose();
      await vpFinish(tester, s);
    });

    testWidgets('L: after the connection drops and comes back the open '
        'interactions are there once, and nothing was answered', (
      tester,
    ) async {
      vpView(tester);
      final online = ValueNotifier(true);
      addTearDown(online.dispose);
      final s = await vpStart(tester, online: online);
      await tester.pumpWidget(vpApp(VpPage(s.active)));
      final list = vpListView('itx_L', 4);
      final review = vpReviewView('itx_R', lines: 2);
      vpPresent(s, list);
      vpPresent(s, review);
      await vpSettle(tester);
      expect(s.active.activeId, 'itx_R');

      online.value = false;
      await vpSettle(tester, 4);
      expect(s.ix.answersAvailable, isFalse);
      expect(find.byKey(_surface), findsOneWidget);
      s.api.open = [list, review];
      await tester.runAsync(() async {
        online.value = true;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await vpSettle(tester);
      expect(s.api.openCalls, greaterThan(0));
      expect(s.ix.answersAvailable, isTrue);
      expect(find.byKey(_surface), findsOneWidget);
      expect(s.active.activeId, 'itx_R');
      expect(vpKey('ix_ref_itx_R'), findsOneWidget);
      expect(vpKey('ix_ref_itx_L'), findsOneWidget);
      expect(s.ix.interactions.where((e) => !e.stored), hasLength(2));
      expect(s.api.answers, isEmpty);
      expect(s.ix.interaction('itx_R')!.view.state, InteractionState.presented);
      await vpFinish(tester, s);
    });

    testWidgets('L: a restore (`GET …?open=true`) shows each open '
        'interaction once', (tester) async {
      vpView(tester);
      final s = await vpStart(tester);
      await tester.pumpWidget(vpApp(VpPage(s.active)));
      s.api.open = [vpListView('itx_L', 4), vpReviewView('itx_R', lines: 2)];
      for (var i = 0; i < 2; i++) {
        await tester.runAsync(s.ix.restore);
        await vpSettle(tester);
        expect(find.byKey(_surface), findsOneWidget);
        expect(s.active.activeId, 'itx_R');
        expect(vpKey('ix_ref_itx_R'), findsOneWidget);
        expect(vpKey('ix_ref_itx_L'), findsOneWidget);
        expect(s.ix.interactions, hasLength(2));
      }
      // Restored: the review waits to be opened; nothing is pre-armed.
      expect(vpKey('ix_restored_open_itx_R'), findsOneWidget);
      expect(vpKey('ix_confirm_itx_R').hitTestable(), findsNothing);
      expect(s.api.answers, isEmpty);
      await vpFinish(tester, s);
    });
  });

  group('diagnostics: what is on screen (ids only)', () {
    List<Map<String, Object?>> shown(VpState s) =>
        s.diagnostics.of('interaction.surface_shown').toList();
    List<Map<String, Object?>> hidden(VpState s) =>
        s.diagnostics.of('interaction.surface_hidden').toList();

    testWidgets('shown / hidden with the reason; a presented interaction '
        'that is not on screen has no surface_shown', (tester) async {
      vpView(tester);
      final s = await vpStart(tester);
      // Received while no view shows it.
      vpPresent(s, vpListView('itx_L', 14));
      await tester.pump();
      expect(s.diagnostics.of('chat.interaction_presented'), hasLength(1));
      expect(shown(s), isEmpty);

      await tester.pumpWidget(vpApp(VpPage(s.active)));
      await vpSettle(tester);
      expect(shown(s), [
        {
          'interaction_id': 'itx_L',
          'kind': 'cards',
          'detent': 'peek',
          'surface': 'chat',
        },
      ]);
      await vpSettle(tester);
      expect(shown(s), hasLength(1), reason: 'once');

      await tester.tap(vpKey('ix_surface_expand'));
      await vpSettle(tester);
      expect(shown(s).last['detent'], 'sheet');
      expect(shown(s), hasLength(2));

      await tester.tap(vpKey('ix_surface_close'));
      await vpSettle(tester);
      s.active.minimise();
      await vpSettle(tester);
      expect(hidden(s), [
        {'interaction_id': 'itx_L', 'reason': 'minimised'},
      ]);
      await tester.tap(vpKey('ix_surface_pill'));
      await vpSettle(tester);
      expect(shown(s), hasLength(3));

      vpPresent(s, vpReviewView('itx_R', lines: 2, risk: 'high'));
      await vpSettle(tester);
      expect(hidden(s).last, {'interaction_id': 'itx_L', 'reason': 'replaced'});
      expect(shown(s).last, {
        'interaction_id': 'itx_R',
        'kind': 'proposal',
        'detent': 'focus',
        'surface': 'chat',
      });

      s.ix.ingest(fxUpdated('itx_L', 'expired'));
      s.ix.ingest(fxUpdated('itx_R', 'cancelled'));
      await vpSettle(tester);
      expect(hidden(s).last, {'interaction_id': 'itx_R', 'reason': 'ended'});

      vpPresent(s, vpDetailView('itx_D'));
      await vpSettle(tester);
      final before = hidden(s).length;
      await tester.pumpWidget(vpApp(const SizedBox()));
      await vpSettle(tester);
      expect(hidden(s), hasLength(before + 1));
      expect(hidden(s).last, {
        'interaction_id': 'itx_D',
        'reason': 'navigation',
      });
      // Ids, kinds and states only.
      for (final e in s.diagnostics.events) {
        if (!e.$1.startsWith('interaction.surface_')) continue;
        expect(
          e.$2.keys.toSet().difference({
            'interaction_id',
            'kind',
            'detent',
            'surface',
            'reason',
          }),
          isEmpty,
        );
      }
      await vpFinish(tester, s);
    });

    testWidgets('"shown" means visible: a chat covered by another route '
        '(the call page over it) is hidden; uncovered, it is shown again', (
      tester,
    ) async {
      vpView(tester);
      final s = await vpStart(tester);
      vpPresent(s, vpListView('itx_L', 14));
      await tester.pumpWidget(vpApp(VpPage(s.active)));
      await vpSettle(tester);
      expect(shown(s), hasLength(1));
      expect(hidden(s), isEmpty);

      // An opaque route covers the chat, which stays mounted under it.
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('call page')),
          ),
        ),
      );
      await vpSettle(tester, 30);
      expect(find.byType(VpPage, skipOffstage: false), findsOneWidget);
      expect(hidden(s), [
        {'interaction_id': 'itx_L', 'reason': 'navigation'},
      ]);
      // An interaction that arrives while the chat is covered is not shown.
      vpPresent(s, vpReviewView('itx_R', lines: 2));
      await vpSettle(tester);
      expect(shown(s), hasLength(1), reason: 'nothing is on screen');
      expect(hidden(s), hasLength(1));
      // Hiding answered nothing.
      expect(s.api.answers, isEmpty);
      expect(s.ix.interaction('itx_R')!.view.state, InteractionState.presented);

      nav.pop();
      await vpSettle(tester, 30);
      expect(shown(s), hasLength(2));
      expect(shown(s).last['interaction_id'], 'itx_R');
      expect(shown(s).last['surface'], 'chat');
      await vpFinish(tester, s);
    });

    testWidgets('the call screen reports surface: call', (tester) async {
      vpView(tester);
      final s = await vpStart(tester, fromCall: true);
      await tester.pumpWidget(
        vpApp(
          Column(
            children: [
              const Spacer(),
              StarSphereInteractionSurface(
                active: s.active,
                availableHeight: 844,
                voice: true,
              ),
            ],
          ),
        ),
      );
      vpPresent(s, vpReviewView('itx_R', lines: 2));
      await vpSettle(tester);
      expect(shown(s).single['surface'], 'call');
      expect(shown(s).single['interaction_id'], 'itx_R');
      await tester.tap(vpKey('ix_surface_close'));
      await vpSettle(tester);
      expect(hidden(s).single, {
        'interaction_id': 'itx_R',
        'reason': 'minimised',
      });
      expect(s.api.answers, isEmpty);
      await vpFinish(tester, s);
    });
  });
}
