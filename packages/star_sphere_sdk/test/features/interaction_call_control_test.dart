// The call control and the Active Interaction Surface never cover each
// other: with the host's floating control (`StarSphereCallOverlay`) over
// the chat, with the chat's own call pill, and on the call screen above
// its control row. Every answer button, the totals row and the last list
// row are visible and take taps; so do mute and hang-up. Also: the call
// screen's surface may take the space above the controls, and a chat
// built again for the same conversation restores its surface once.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/src/features/chat/presentation/nexa_chat_view.dart';
import 'package:star_sphere_sdk/src/features/voice/presentation/nexa_voice_view.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'support/call_host.dart';
import 'support/interaction_fixture.dart';
import 'support/viewport_fixture.dart';

const _surface = Key('ix_surface');
const _pill = Key('star_sphere_call_pill');
const _pillEnd = Key('star_sphere_call_pill_end');
const _pillMute = Key('star_sphere_call_pill_mute');

typedef _Config = ({double width, double scale, String lang});

const _configs = <_Config>[
  (width: 320, scale: 1, lang: 'en'),
  (width: 320, scale: 2, lang: 'en'),
  (width: 320, scale: 1, lang: 'ar'),
  (width: 320, scale: 2, lang: 'ar'),
  (width: 412, scale: 1, lang: 'en'),
  (width: 412, scale: 2, lang: 'en'),
  (width: 412, scale: 1, lang: 'ar'),
  (width: 412, scale: 2, lang: 'ar'),
];

const _height = 844.0;

/// The layout the current run of the suite uses.
StarSphereSurfaceLayout _layout = StarSphereSurfaceLayout.fullViewport;
bool get _adaptive => _layout == StarSphereSurfaceLayout.adaptive;

void main() {
  for (final layout in StarSphereSurfaceLayout.values) {
    group(layout.name, () {
      setUp(() {
        _layout = layout;
        StarSphereActiveInteractionController.defaultLayout = layout;
      });
      tearDown(
        () => StarSphereActiveInteractionController.defaultLayout =
            StarSphereSurfaceLayout.fullViewport,
      );
      _suite(layout);
    });
  }
}

void _suite(StarSphereSurfaceLayout layout) {
  final host = CallHost();

  Future<void> startCall(WidgetTester tester) async {
    unawaited(host.voice.start());
    await settle(tester);
    expect(host.voice.state.value.isActive, isTrue);
  }

  /// The chat on an interaction controller of the test. [ownPill]: the
  /// chat shows the call pill itself (it was given the voice controller).
  Widget chat(VpState s, {required bool ownPill, Key? key}) {
    final base = host.client.chatView() as NexaChatView;
    return NexaChatView(
      key: key,
      createBloc: base.createBloc,
      settings: base.settings,
      media: base.media,
      toolCalls: base.toolCalls,
      interactions: s.ix,
      voice: ownPill ? host.voice : null,
    );
  }

  Widget callView(VpState s) => NexaVoiceView(
    controller: host.voice,
    settings: host.client.uiSettings,
    tools: host.client.toolCalls,
    interactions: s.active,
  );

  /// [control] and every one of [buttons] take taps at their centres, are
  /// on screen, and no button's rect meets the control's.
  void clear(
    WidgetTester tester,
    Finder control,
    List<Finder> controlButtons,
    List<Finder> buttons,
    String where,
  ) {
    final c = tester.getRect(control);
    final screen = Offset.zero & tester.view.physicalSize;
    for (final b in controlButtons) {
      expect(vpHittable(b), isTrue, reason: '$where: call control $b');
    }
    for (final b in buttons) {
      expect(b, findsOneWidget, reason: '$where: $b');
      final r = tester.getRect(b);
      expect(vpHittable(b), isTrue, reason: '$where: $b is covered');
      expect(r.overlaps(c), isFalse, reason: '$where: $b under the control');
      expect(
        screen.contains(r.topLeft) && r.bottom <= screen.bottom + 0.5,
        isTrue,
        reason: '$where: $b off screen ($r)',
      );
    }
    final surface = tester.getRect(find.byKey(_surface).hitTestable());
    expect(
      surface.overlaps(c.deflate(0.5)),
      isFalse,
      reason: '$where: the surface ($surface) meets the control ($c)',
    );
    expect(tester.takeException(), isNull, reason: where);
  }

  /// Scrolls the surface's own scrollable until [target] is on screen.
  Future<void> reveal(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await settle(tester, 4);
  }

  /// Focuses the form's first text field that takes taps; returns it.
  Future<Finder> focusField(WidgetTester tester) async {
    final fields = find.descendant(
      of: find.byKey(_surface),
      matching: find.byType(TextField),
    );
    for (var i = 0; i < fields.evaluate().length; i++) {
      final field = fields.at(i);
      await tester.ensureVisible(field);
      await settle(tester, 4);
      if (!vpHittable(field)) continue;
      await tester.tap(field);
      // A scroll view takes no taps while it brings the field into view.
      await settle(tester);
      expect(
        tester.widget<TextField>(field).focusNode?.hasFocus ??
            FocusManager.instance.primaryFocus != null,
        isTrue,
      );
      return field;
    }
    fail('no text field takes taps');
  }

  /// One pass over every kind in the chat. [control]: the call control.
  Future<void> chatKinds(
    WidgetTester tester,
    VpState s,
    Finder control,
    String where,
  ) async {
    final controls = [find.byKey(_pillEnd), find.byKey(_pillMute)];
    Finder total() => find.descendant(
      of: find.byKey(_surface),
      matching: find.text(
        tester.any(find.text('المجموع')) ? 'المجموع' : 'Total',
      ),
    );
    // A heavy review: Focus.
    vpPresent(s, vpReviewView('itx_H', lines: 9, risk: 'high'));
    await settle(tester);
    clear(tester, control, controls, [
      vpKey('ix_confirm_itx_H'),
      vpKey('ix_reject_itx_H'),
    ], '$where · review in Focus');
    // The totals row is the end of the review's own scroll.
    await reveal(tester, total());
    clear(tester, control, controls, [
      total(),
      vpKey('ix_confirm_itx_H'),
    ], '$where · review in Focus, totals');
    s.ix.ingest(fxUpdated('itx_H', 'cancelled'));
    await settle(tester);

    // A light review: Sheet.
    vpPresent(s, vpReviewView('itx_S', lines: 2));
    await settle(tester);
    await reveal(tester, total());
    clear(tester, control, controls, [
      vpKey('ix_confirm_itx_S'),
      vpKey('ix_reject_itx_S'),
      total(),
    ], '$where · review in Sheet');
    s.ix.ingest(fxUpdated('itx_S', 'cancelled'));
    await settle(tester);

    // A multi-selection list with a pager: Peek, then Sheet.
    vpPresent(s, vpMultiView('itx_M', items: 14));
    await settle(tester);
    if (_adaptive) {
      clear(tester, control, controls, [
        vpKey('ix_surface_expand'),
        vpKey('ix_surface_show_all'),
      ], '$where · list in Peek');
      await tester.tap(vpKey('ix_surface_expand'));
      await settle(tester);
    }
    clear(tester, control, controls, [
      vpKey('ix_selection_submit_itx_M'),
    ], '$where · list in Sheet');
    await tester.dragUntilVisible(
      vpKey('ix_page_more_itx_M'),
      vpKey('ix_lazy_list'),
      const Offset(0, -400),
      maxIteration: 80,
    );
    await reveal(tester, vpKey('ix_page_more_itx_M'));
    clear(tester, control, controls, [
      vpKey('ix_page_more_itx_M'),
      vpKey('ix_selection_submit_itx_M'),
    ], '$where · list end');
    await reveal(tester, vpKey('ix_item_p14'));
    clear(tester, control, controls, [
      vpKey('ix_item_p14'),
    ], '$where · last row');
    s.ix.ingest(fxUpdated('itx_M', 'expired'));
    await settle(tester);

    // A detail: Sheet.
    vpPresent(s, vpDetailView('itx_D', sections: 8));
    await settle(tester);
    await reveal(tester, vpKey('ix_detail_select_choose'));
    clear(tester, control, controls, [
      vpKey('ix_detail_select_choose'),
    ], '$where · detail');
    s.ix.ingest(fxUpdated('itx_D', 'expired'));
    await settle(tester);

    // A standalone form: Focus.
    vpPresent(s, vpFormView('itx_F'));
    await settle(tester);
    await reveal(tester, vpKey('ix_form_submit'));
    clear(tester, control, controls, [
      vpKey('ix_form_submit'),
      vpKey('ix_form_cancel_itx_F'),
    ], '$where · form');
    expect(s.api.answers, isEmpty);
  }

  group('M: the call control and the surface', () {
    for (final ownPill in [false, true]) {
      testWidgets('chat, ${ownPill ? "its own call pill" : "the host's "
                    "floating control"}: every button visible and '
          'tappable, no overlap (320 / 412 dp, text 1.0 / 2.0, LTR / RTL)', (
        tester,
      ) async {
        await host.init(tester);
        vpView(tester, size: const Size(412, _height));
        final states = <VpState>[];
        var first = true;
        for (final c in _configs) {
          vpView(tester, size: Size(c.width, _height), textScale: c.scale);
          host.client.setLanguage(c.lang);
          final s = await vpStart(tester);
          states.add(s);
          await tester.pumpWidget(
            vpApp(
              chat(s, ownPill: ownPill, key: ValueKey(c)),
              locale: Locale(c.lang),
              callOverlay: host.client,
            ),
          );
          await settle(tester);
          if (first) {
            await startCall(tester);
            first = false;
          }
          await settle(tester);
          expect(find.byKey(_pill), findsOneWidget, reason: '$c');
          // The composer is clear of the control too.
          final composer = vpKey('nexa_composer_field');
          expect(
            tester
                .getRect(composer)
                .overlaps(tester.getRect(find.byKey(_pill))),
            isFalse,
            reason: '$c: the composer is under the call control',
          );
          expect(vpHittable(composer), isTrue, reason: '$c: composer');
          await chatKinds(tester, s, find.byKey(_pill), '$c');
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 5));
        for (final s in states) {
          s.active.dispose();
          s.ix.dispose();
        }
        await host.finish(tester);
      });
    }

    testWidgets('call screen: the surface above the control row; every '
        'button and the last row visible and tappable (320 / 412 dp, text '
        '1.0 / 2.0, LTR / RTL)', (tester) async {
      await host.init(tester);
      vpView(tester, size: const Size(412, _height));
      final states = <VpState>[];
      var first = true;
      final controls = [vpKey('nexa_voice_end'), vpKey('nexa_voice_mute')];
      for (final c in _configs) {
        vpView(tester, size: Size(c.width, _height), textScale: c.scale);
        host.client.setLanguage(c.lang);
        final s = await vpStart(tester, fromCall: true);
        states.add(s);
        await tester.pumpWidget(
          vpApp(
            KeyedSubtree(key: ValueKey(c), child: callView(s)),
            locale: Locale(c.lang),
          ),
        );
        await settle(tester);
        if (first) {
          await startCall(tester);
          first = false;
        }
        final row = vpKey('nexa_voice_end');
        vpPresent(s, vpReviewView('itx_H', lines: 9, risk: 'high'));
        await settle(tester);
        // With very large text the footer itself scrolls above the
        // controls; the buttons are its last row.
        await reveal(tester, vpKey('ix_confirm_itx_H'));
        clear(tester, row, controls, [
          vpKey('ix_confirm_itx_H'),
          vpKey('ix_reject_itx_H'),
        ], '$c · call review');
        expect(
          tester.getRect(find.byKey(_surface)).bottom,
          lessThanOrEqualTo(tester.getRect(vpKey('nexa_voice_mute')).top),
        );
        s.ix.ingest(fxUpdated('itx_H', 'cancelled'));
        await settle(tester);

        vpPresent(s, vpListView('itx_L', 14));
        await settle(tester);
        if (tester.takeException() case final e?) {
          fail('$c · call list: $e\n${(e as FlutterError).toStringDeep()}');
        }
        if (_adaptive) {
          clear(tester, row, controls, [
            vpKey('ix_surface_expand'),
          ], '$c · call list');
          await tester.tap(vpKey('ix_surface_expand'));
          await settle(tester);
        }
        await reveal(tester, vpKey('ix_item_i14'));
        clear(tester, row, controls, [
          vpKey('ix_item_i14'),
        ], '$c · call list, last row');
        s.ix.ingest(fxUpdated('itx_L', 'expired'));
        await settle(tester);

        vpPresent(s, vpDetailView('itx_D', sections: 8));
        await settle(tester);
        clear(tester, row, controls, [
          vpKey('ix_surface_close'),
        ], '$c · call detail');
        s.ix.ingest(fxUpdated('itx_D', 'expired'));
        await settle(tester);

        vpPresent(s, vpFormView('itx_F'));
        await settle(tester);
        clear(tester, row, controls, [
          vpKey('ix_surface_close'),
        ], '$c · call form');
        expect(s.api.answers, isEmpty);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
      for (final s in states) {
        s.active.dispose();
        s.ix.dispose();
      }
      await host.finish(tester);
    });

    testWidgets('a tap on Confirm reaches Confirm and a tap on hang-up '
        'reaches hang-up', (tester) async {
      await host.init(tester);
      vpView(tester, size: const Size(320, _height), textScale: 2);
      final s = await vpStart(tester);
      await tester.pumpWidget(
        vpApp(chat(s, ownPill: false), callOverlay: host.client),
      );
      await settle(tester);
      await startCall(tester);
      final view = vpReviewView('itx_H', lines: 9, risk: 'high');
      vpPresent(s, view);
      await settle(tester);
      s.api.onAnswer = (_, _) async => InteractionView.tryParse({
        ...view,
        'state': 'approved',
        'answerable': <String>[],
      })!;
      await tester.tap(vpKey('ix_confirm_itx_H'));
      await settle(tester);
      expect(s.api.answers.single.$2.action, InteractionAction.approve);
      expect(host.voice.state.value.isActive, isTrue, reason: 'not hung up');
      await tester.tap(find.byKey(_pillEnd));
      await settle(tester);
      expect(host.voice.state.value.isActive, isFalse);
      expect(s.api.answers, hasLength(1), reason: 'hang-up answers nothing');
      await vpFinish(tester, s);
      await host.finish(tester);
    });

    for (final resize in [true, false]) {
      testWidgets('keyboard + form with the floating control: the focused '
          'field and Submit above the control, the control above the '
          'keyboard (${resize ? 'page resizes' : 'page keeps its size'})', (
        tester,
      ) async {
        await host.init(tester);
        vpView(tester, size: const Size(390, _height), keyboard: 300);
        final s = await vpStart(tester);
        // Focus over the page's own area (not the whole app).
        await tester.pumpWidget(
          vpApp(
            VpPage(s.active, focusOverApp: false),
            resize: resize,
            callOverlay: host.client,
          ),
        );
        await settle(tester);
        await startCall(tester);
        vpPresent(s, vpFormView('itx_F'));
        await settle(tester);
        final control = tester.getRect(find.byKey(_pill));
        expect(control.bottom, lessThanOrEqualTo(_height - 300 + 0.5));
        final field = await focusField(tester);
        final controls = [find.byKey(_pillEnd), find.byKey(_pillMute)];
        clear(tester, find.byKey(_pill), controls, [field], 'field');
        await reveal(tester, vpKey('ix_form_submit'));
        clear(tester, find.byKey(_pill), controls, [
          vpKey('ix_form_submit'),
        ], 'submit');
        expect(
          tester.getRect(find.byKey(_surface)).bottom,
          lessThanOrEqualTo(control.top + 0.5),
        );
        await vpFinish(tester, s);
        await host.finish(tester);
      });
    }

    testWidgets('keyboard + form over the whole app (Focus) with the '
        'floating control', (tester) async {
      await host.init(tester);
      vpView(tester, size: const Size(390, _height), keyboard: 300);
      final s = await vpStart(tester);
      await tester.pumpWidget(
        vpApp(chat(s, ownPill: false), callOverlay: host.client),
      );
      await settle(tester);
      await startCall(tester);
      vpPresent(s, vpFormView('itx_F'));
      await settle(tester);
      final controls = [find.byKey(_pillEnd), find.byKey(_pillMute)];
      final field = await focusField(tester);
      clear(tester, find.byKey(_pill), controls, [field], 'field');
      await reveal(tester, vpKey('ix_form_submit'));
      clear(tester, find.byKey(_pill), controls, [
        vpKey('ix_form_submit'),
      ], 'submit');
      await vpFinish(tester, s);
      await host.finish(tester);
    });
  });

  group(
    'call screen, full viewport: the panel takes the space above the controls',
    skip: layout != StarSphereSurfaceLayout.fullViewport,
    () {
      for (final (name, view) in [
        ('a short list (2 items)', vpListView('itx_L', 2)),
        ('a light review', vpReviewView('itx_R', lines: 1)),
      ]) {
        testWidgets('$name fills it (no ⤢, no overflow), ends above the '
            'controls; mute and hang-up take taps', (tester) async {
          await host.init(tester);
          vpView(tester, size: const Size(390, _height));
          final s = await vpStart(tester, fromCall: true);
          await tester.pumpWidget(vpApp(callView(s)));
          await settle(tester);
          await startCall(tester);
          vpPresent(s, view);
          await settle(tester);
          expect(tester.takeException(), isNull);
          final panel = tester.getRect(find.byKey(_surface).hitTestable());
          final mute = tester.getRect(vpKey('nexa_voice_mute'));
          expect(panel.bottom, lessThanOrEqualTo(mute.top));
          expect(
            panel.height,
            greaterThan(_height * 0.5),
            reason: 'it fills the slot instead of taking its content',
          );
          expect(vpKey('ix_surface_expand'), findsNothing);
          expect(vpHittable(vpKey('nexa_voice_mute')), isTrue);
          expect(vpHittable(vpKey('nexa_voice_end')), isTrue);
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 5));
          s.active.dispose();
          s.ix.dispose();
          await host.finish(tester);
        });
      }
    },
  );

  group(
    'call screen: the space above the controls',
    skip: layout != StarSphereSurfaceLayout.adaptive,
    () {
      testWidgets('a long review is taller than the old 42 % / 70 % caps and '
          'scrolls inside; a short one keeps its own height; a list opens '
          'partial and expands', (tester) async {
        await host.init(tester);
        vpView(tester, size: const Size(390, _height));
        final s = await vpStart(tester, fromCall: true);
        await tester.pumpWidget(vpApp(callView(s)));
        await settle(tester);
        await startCall(tester);
        final mute = vpKey('nexa_voice_mute');

        vpPresent(s, vpReviewView('itx_H', lines: 30, risk: 'high'));
        await settle(tester);
        final long = tester.getRect(find.byKey(_surface));
        final above = tester.getRect(mute).top;
        expect(long.height, greaterThan(_height * 0.42 + 40));
        expect(long.bottom, lessThanOrEqualTo(above));
        // Nearly all the space the call screen has above its controls (the
        // design's call screen keeps only its top for the orb).
        expect(long.top, lessThan(_height * 0.2));
        expect(vpHittable(vpKey('ix_confirm_itx_H')), isTrue);
        // Every line shown: the review scrolls inside, Confirm stays.
        if (tester.any(vpKey('ix_lines_more'))) {
          await tester.ensureVisible(vpKey('ix_lines_more'));
          await tester.tap(vpKey('ix_lines_more'));
          await settle(tester);
        }
        expect(vpHittable(vpKey('ix_confirm_itx_H')), isTrue);
        final scroll = tester.state<ScrollableState>(
          find
              .descendant(
                of: vpKey('ix_review_scroll_itx_H'),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(scroll.position.maxScrollExtent, greaterThan(0));
        s.ix.ingest(fxUpdated('itx_H', 'cancelled'));
        await settle(tester);

        vpPresent(s, vpReviewView('itx_S', lines: 1));
        await settle(tester);
        final short = tester.getRect(find.byKey(_surface));
        expect(short.height, lessThan(long.height - 100), reason: 'no stretch');
        expect(vpHittable(vpKey('ix_confirm_itx_S')), isTrue);
        expect(find.text('Total').hitTestable(), findsOneWidget);
        s.ix.ingest(fxUpdated('itx_S', 'cancelled'));
        await settle(tester);

        vpPresent(s, vpListView('itx_L', 30));
        await settle(tester);
        final partial = tester.getRect(find.byKey(_surface));
        expect(partial.height, lessThanOrEqualTo(_height * 0.42 + 1));
        await tester.tap(vpKey('ix_surface_expand'));
        await settle(tester);
        final full = tester.getRect(find.byKey(_surface));
        expect(full.height, greaterThan(_height * 0.42 + 40));
        expect(full.top, lessThan(_height * 0.2));
        expect(full.bottom, lessThanOrEqualTo(tester.getRect(mute).top));
        await tester.tap(vpKey('ix_surface_collapse'));
        await settle(tester);
        expect(
          tester.getRect(find.byKey(_surface)).height,
          lessThanOrEqualTo(_height * 0.42 + 1),
        );
        expect(tester.takeException(), isNull);
        await vpFinish(tester, s);
        await host.finish(tester);
      });
    },
  );

  group('F: the call screen left and opened again', () {
    testWidgets('the call\'s surface is there once, minimised stays '
        'minimised, a pending review is answered once', (tester) async {
      await host.init(tester);
      vpView(tester, size: const Size(390, _height));
      host.client.setLanguage('en');
      // The call's controller lives with the client, not with the view.
      final s = await vpStart(tester, fromCall: true);
      await tester.pumpWidget(vpApp(callView(s)));
      await settle(tester);
      await startCall(tester);
      final review = vpReviewView('itx_R', lines: 2);
      vpPresent(s, review);
      await settle(tester);
      expect(find.byKey(_surface).hitTestable(), findsOneWidget);

      await tester.pumpWidget(vpApp(const SizedBox()));
      await settle(tester);
      expect(host.voice.state.value.isActive, isTrue);
      expect(s.api.answers, isEmpty);
      await tester.pumpWidget(vpApp(callView(s)));
      await settle(tester);
      expect(find.byKey(_surface).hitTestable(), findsOneWidget);

      await tester.tap(vpKey('ix_surface_close'));
      await settle(tester);
      expect(vpKey('ix_surface_pill'), findsOneWidget);
      await tester.pumpWidget(vpApp(const SizedBox()));
      await settle(tester);
      await tester.pumpWidget(vpApp(callView(s)));
      await settle(tester);
      expect(vpKey('ix_surface_pill'), findsOneWidget);
      expect(find.byKey(_surface).hitTestable(), findsNothing);
      expect(s.api.answers, isEmpty);
      expect(s.ix.interaction('itx_R')!.view.state, InteractionState.presented);

      await tester.tap(vpKey('ix_surface_pill'));
      await settle(tester);
      s.api.onAnswer = (_, _) async => InteractionView.tryParse({
        ...review,
        'state': 'approved',
        'answerable': <String>[],
      })!;
      await tester.tap(vpKey('ix_confirm_itx_R'));
      await settle(tester);
      expect(s.api.answers, hasLength(1));
      expect(s.api.answers.single.$2.revision, 1);
      await vpFinish(tester, s);
      await host.finish(tester);
    });
  });

  group('F: the chat built again for the same conversation', () {
    testWidgets('restores the surface once: the expanded list with its '
        'picks, the minimised pill, one chip; a pending review is '
        'answered once with the revision that was shown', (tester) async {
      await host.init(tester);
      vpView(tester, size: const Size(390, _height));
      host.client.setLanguage('en');
      final s = await vpStart(tester);
      Future<void> open() async {
        await tester.pumpWidget(vpApp(chat(s, ownPill: false)));
        await settle(tester);
      }

      Future<void> leave() async {
        await tester.pumpWidget(vpApp(const SizedBox()));
        await settle(tester);
      }

      String picked() =>
          tester.widget<Text>(vpKey('ix_selection_count_itx_L')).data!;

      await open();
      vpPresent(s, vpMultiView('itx_L', items: 14));
      await settle(tester);
      if (_adaptive) {
        await tester.tap(vpKey('ix_surface_expand'));
        await settle(tester);
      }
      await tester.tap(vpKey('ix_pick_p1'));
      await tester.tap(vpKey('ix_pick_p2'));
      await tester.pump();
      expect(picked(), startsWith('2 '));

      await leave();
      expect(s.api.answers, isEmpty);
      await open();
      expect(find.byKey(_surface), findsOneWidget);
      if (_adaptive) {
        expect(vpKey('ix_surface_collapse'), findsOneWidget, reason: 'Sheet');
      } else {
        expect(s.active.detent, StarSphereSurfaceDetent.sheet);
      }
      expect(picked(), startsWith('2 '));
      expect(vpKey('ix_ref_itx_L'), findsOneWidget);

      // Minimised stays minimised.
      await tester.tap(vpKey('ix_surface_close'));
      await settle(tester);
      if (!tester.any(vpKey('ix_surface_pill'))) {
        // ✕ on a list Sheet goes to Peek first.
        await tester.tap(vpKey('ix_surface_close'));
        await settle(tester);
      }
      expect(vpKey('ix_surface_pill'), findsOneWidget);
      await leave();
      await open();
      expect(vpKey('ix_surface_pill'), findsOneWidget);
      expect(find.byKey(_surface).hitTestable(), findsNothing);
      expect(vpKey('ix_ref_itx_L'), findsOneWidget);

      // A pending review, left on screen.
      final review = vpReviewView('itx_R', lines: 2, risk: 'high');
      vpPresent(s, review);
      await settle(tester);
      expect(vpHittable(vpKey('ix_confirm_itx_R')), isTrue);
      await leave();
      expect(s.api.answers, isEmpty);
      expect(s.ix.interaction('itx_R')!.view.state, InteractionState.presented);
      await open();
      expect(find.byKey(_surface).hitTestable(), findsOneWidget);
      expect(vpKey('ix_ref_itx_R'), findsOneWidget);
      expect(vpKey('ix_ref_itx_L'), findsOneWidget);
      s.api.onAnswer = (_, _) async => InteractionView.tryParse({
        ...review,
        'state': 'approved',
        'answerable': <String>[],
      })!;
      await tester.tap(vpKey('ix_confirm_itx_R'));
      await settle(tester);
      expect(s.api.answers, hasLength(1));
      final answer = s.api.answers.single.$2;
      expect(answer.action, InteractionAction.approve);
      expect(answer.revision, 1);
      expect(answer.payloadVersion, 'pv_1');
      await vpFinish(tester, s);
      await host.finish(tester);
    });
  });
}
