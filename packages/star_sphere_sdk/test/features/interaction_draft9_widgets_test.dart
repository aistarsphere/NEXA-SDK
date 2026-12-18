// interaction/v1 Draft 9 renderers (contract §15, handoff "Draft 9"): typed
// values, status chips, struck prices, cards/2 (invoke, multi-selection,
// pager, expiry), detail over its list, the standalone form, the receipt
// card, token gating, display-only (voice), large text and RTL.
//
// Documents are the vendored contract fixtures (Engine commit e33936f) in
// their client VIEW shape (see `fxContractDoc`).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_inline_interaction.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_ix_kit.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'support/interaction_fixture.dart';

typedef _S = ({
  FxApi api,
  StarSphereInteractionController ix,
  StarSphereActiveInteractionController active,
});

/// Disposed by [_finish] inside the test (expiry and hold timers).
Future<_S> _start(
  WidgetTester tester, {
  Set<String> granted = fxGranted9,
  bool fromCall = false,
}) async {
  final api = FxApi();
  final ix = StarSphereInteractionController(
    api: api,
    presentArmingDelay: Duration.zero,
    fromCall: fromCall,
  );
  await tester.runAsync(
    () => ix.attachSession(fxSession, grantedTokens: granted),
  );
  final active = StarSphereActiveInteractionController(
    ix,
    selectHold: Duration.zero,
  );
  return (api: api, ix: ix, active: active);
}

Future<void> _finish(WidgetTester tester, _S s) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
  s.active.dispose();
  s.ix.dispose();
  starSphereDebugLocalTime = null;
}

void _present(
  _S s,
  String id,
  String kind,
  Map<String, Object?> document, {
  List<String> answerable = const [],
  Map<String, Object?>? outcome,
}) => s.ix.ingest(
  fxPresented(
    id,
    view: fxView9(
      id,
      kind: kind,
      document: document,
      answerable: answerable,
      outcome: outcome,
    ),
  ),
);

Map<String, Object?> _multi({
  String layout = 'grid',
  int? max = 3,
  DateTime? expiresAt,
}) => {
  ...fxContractDoc('cards-multi-select-paged', expiresAt: expiresAt),
  'layout': layout,
  'selection': {
    'mode': 'multiple',
    'min_selected': 1,
    'max_selected': ?max,
    'submit_label': {'en': 'Add', 'ar': 'أضف'},
  },
};

Map<String, Object?> _single({String layout = 'list'}) => {
  ..._multi(layout: layout),
  'selection': {'mode': 'single'},
};

Map<String, Object?> _form() => {
  'schema': 'interaction/v1',
  'kind': 'form',
  'title': {'en': 'Attendee', 'ar': 'الحاضر'},
  'fields': [
    {
      'id': 'name',
      'type': 'text',
      'label': {'en': 'Name', 'ar': 'الاسم'},
      'required': true,
      'min_length': 2,
    },
    {
      'id': 'contactless',
      'type': 'toggle',
      'label': {'en': 'Contactless', 'ar': 'بدون تلامس'},
    },
  ],
};

const _cardsAll = ['select', 'invoke', 'more'];

Widget _list(_S s, {Locale locale = const Locale('en'), double scale = 1}) =>
    fxApp(
      SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: StarSphereInteractionList(controller: s.ix, onOpenUrl: (_) {}),
        ),
      ),
      locale: locale,
      textScale: scale,
    );

double _luminance(Color c) => c.computeLuminance();

double _contrast(Color a, Color b) {
  final la = _luminance(a), lb = _luminance(b);
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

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
  group('typed values (values/1)', () {
    final typed = <Map<String, Object?>>[
      {
        'type': 'money',
        'amount': {'amount': '1234.50', 'currency': 'USD'},
      },
      {
        'type': 'price',
        'amount': {'amount': '90.00', 'currency': 'USD'},
        'original': {'amount': '120.00', 'currency': 'USD'},
        'discount_percent': '25',
        'unit': {'en': 'per night', 'ar': 'لليلة'},
      },
      {'type': 'date', 'date': '2026-12-02'},
      {'type': 'time', 'time': '14:05'},
      {'type': 'datetime', 'at': '2026-12-01T11:00:00Z'},
      {'type': 'duration', 'minutes': 45},
      {'type': 'duration', 'minutes': 150},
      {'type': 'duration', 'minutes': 2880},
      {
        'type': 'quantity',
        'value': 3,
        'unit': {'en': 'seats', 'ar': 'مقاعد'},
      },
      {
        'type': 'number',
        'value': '28.5',
        'unit': {'en': 'm²'},
      },
      {'type': 'percent', 'value': '10'},
      {'type': 'rating', 'value': '4.7', 'max': 5},
      {
        'type': 'status',
        'code': 'in_stock',
        'label': {'en': 'In stock', 'ar': 'متوفر'},
        'tone': 'positive',
      },
      {'type': 'boolean', 'value': true},
      {'type': 'boolean', 'value': false},
    ];

    Future<List<String>> labels(WidgetTester tester, Locale locale) async {
      // A fixed zone (UTC+3) instead of the machine's.
      starSphereDebugLocalTime = (utc) => utc.add(const Duration(hours: 3));
      addTearDown(() => starSphereDebugLocalTime = null);
      final out = <String>[];
      await tester.pumpWidget(
        fxApp(
          SingleChildScrollView(
            child: Builder(
              builder: (context) {
                out.clear();
                final values = [
                  for (final t in typed) InteractionTypedValue.tryParse(t)!,
                ];
                for (final v in values) {
                  out.add(starSphereTypedValueLabel(context, v));
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [for (final v in values) StarSphereTypedValue(v)],
                );
              },
            ),
          ),
          locale: locale,
        ),
      );
      expect(tester.takeException(), isNull);
      return out;
    }

    testWidgets('every type renders in English', (tester) async {
      final l = await labels(tester, const Locale('en'));
      expect(l, [
        '1,234.50 USD',
        '90.00 USD per night, was 120.00 USD · 25% off',
        'Dec 2, 2026',
        '2:05 PM',
        // 11:00 UTC shown in the (pinned) local zone.
        'Dec 1, 2026 2:00 PM',
        '45 min',
        '2 h 30 min',
        '2 days',
        '3 seats',
        '28.5 m²',
        '10%',
        '4.7 of 5',
        'In stock',
        'Yes',
        'No',
      ]);
      for (final type in [
        'money',
        'price',
        'date',
        'time',
        'datetime',
        'duration',
        'quantity',
        'number',
        'percent',
        'rating',
        'status',
        'boolean',
      ]) {
        expect(fxKey('ix_typed_$type'), findsWidgets, reason: type);
      }
      // Money keeps its Decimal string (grouped as text, never a double).
      expect(find.text('1,234.50 USD'), findsOneWidget);
      // The offer: the original amount struck through, the discount.
      final was = tester.widget<Text>(
        find.descendant(
          of: fxKey('ix_price_original'),
          matching: find.byType(Text),
        ),
      );
      expect(was.style!.decoration, TextDecoration.lineThrough);
      expect(find.text('25% off'), findsOneWidget);
      // A rating out of its max; a check and a cross with a text
      // alternative.
      expect(find.text('4.7 / 5'), findsOneWidget);
      expect(find.bySemanticsLabel('4.7 of 5'), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);
      expect(find.bySemanticsLabel('Yes'), findsOneWidget);
      expect(find.bySemanticsLabel('No'), findsOneWidget);
      expect(fxKey('ix_status_in_stock'), findsOneWidget);
    });

    testWidgets('every type renders in Arabic (host digits by default)', (
      tester,
    ) async {
      final l = await labels(tester, const Locale('ar'));
      expect(l[0], '1,234.50 USD');
      expect(l[1], '90.00 USD لليلة، السعر السابق 120.00 USD · خصم 25%');
      // Localized month name; the host's digits (Western unless the host
      // sets Arabic-Indic ones), never a mix.
      expect(l[2], contains('2026'));
      expect(l[2], contains('ديسمبر'));
      expect(l[4], contains('2026'));
      expect(l[4], contains('2:00'));
      expect(l[2], isNot(matches(RegExp('[٠-٩]'))));
      expect(l[5], '45 دقيقة');
      expect(l[6], 'ساعتان و30 دقيقة');
      expect(l[7], 'يومان');
      expect(l[8], '3 مقاعد');
      expect(l[10], '10%');
      expect(l[11], '4.7 من 5');
      expect(l[12], 'متوفر');
      expect(l[13], 'نعم');
      expect(l[14], 'لا');
    });

    testWidgets('Arabic-Indic digits when the host asks for them', (
      tester,
    ) async {
      late String date;
      late String duration;
      late String percent;
      await tester.pumpWidget(
        fxApp(
          Builder(
            builder: (context) {
              date = starSphereTypedValueLabel(
                context,
                const InteractionTypedDate('2026-12-02'),
              );
              duration = starSphereDurationLabel(context, 45);
              percent = starSphereTypedValueLabel(
                context,
                const InteractionTypedPercent('12.5'),
              );
              return const SizedBox();
            },
          ),
          locale: const Locale('ar'),
          style: const StarSphereInteractionStyle(arabicIndicDigits: true),
        ),
      );
      expect(date, contains('٢٠٢٦'));
      expect(duration, '٤٥ دقيقة');
      expect(percent, '١٢٫٥%');
    });

    testWidgets('a struck price says both prices to a screen reader', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        fxApp(
          const Center(
            child: StarSpherePriceText(
              InteractionMoney(amount: '4.00', currency: 'USD'),
              original: InteractionMoney(amount: '5.00', currency: 'USD'),
            ),
          ),
        ),
      );
      expect(find.bySemanticsLabel('4.00 USD, was 5.00 USD'), findsOneWidget);
      handle.dispose();
    });

    for (final brightness in Brightness.values) {
      testWidgets('status chips: colour from the tone only, readable in '
          '${brightness.name}', (tester) async {
        final dots = <InteractionTone, Color>{};
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            localizationsDelegates: NexaLocale.delegates,
            supportedLocales: NexaLocale.supported,
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  for (final t in InteractionTone.values) {
                    dots[t] = starSphereToneColor(context, t);
                    // The label is drawn in the tone's colour on its tint.
                    expect(
                      _contrast(
                        starSphereToneColor(context, t),
                        starSphereToneFill(context, t),
                      ),
                      greaterThanOrEqualTo(4.5),
                      reason: '${t.name} in ${brightness.name}',
                    );
                  }
                  return Column(
                    children: [
                      for (final t in InteractionTone.values)
                        StarSphereStatusChip(
                          InteractionStatus(
                            // The same code for every tone: the colour
                            // never comes from it.
                            code: 'same',
                            label: LText({'en': 'Label ${t.name}'}),
                            tone: t,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
        for (final t in InteractionTone.values) {
          expect(fxKey('ix_status_tone_${t.name}'), findsOneWidget);
          expect(
            find.bySemanticsLabel(RegExp('Label ${t.name}')),
            findsWidgets,
          );
        }
        // Five tones, five colours.
        expect(dots.values.toSet(), hasLength(5));
      });
    }

    testWidgets('without values/1 the fact shows the provider text, no '
        'status chip, no original price', (tester) async {
      final s = await _start(
        tester,
        granted: {...fxGranted9}..remove('interactions.values/1'),
      );
      _present(s, 'itx_D1', 'detail', fxContractDoc('detail-stay'));
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      expect(fxKey('ix_detail'), findsOneWidget);
      // The detail's facts are a chip line: "label value" as sent.
      expect(find.text('Check-in 1 Dec, 14:00'), findsOneWidget);
      expect(find.text('Stay 2 nights'), findsOneWidget);
      expect(fxKey('ix_typed_datetime'), findsNothing);
      expect(fxKey('ix_status_available'), findsNothing);
      expect(fxKey('ix_price_original'), findsNothing);
      expect(find.text('90.00 USD'), findsOneWidget);
      await _finish(tester, s);
    });

    testWidgets('with values/1 the same detail shows typed facts, the '
        'status chip and the struck original price', (tester) async {
      starSphereDebugLocalTime = (utc) => utc.add(const Duration(hours: 3));
      final s = await _start(tester);
      _present(s, 'itx_D1', 'detail', fxContractDoc('detail-stay'));
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      expect(find.text('1 Dec, 14:00'), findsNothing);
      expect(find.text('Dec 1, 2026 2:00 PM'), findsOneWidget);
      expect(find.text('2 days'), findsOneWidget);
      expect(find.text('28 m²'), findsOneWidget);
      expect(fxKey('ix_typed_boolean'), findsOneWidget);
      expect(fxKey('ix_status_available'), findsOneWidget);
      expect(fxKey('ix_price_original'), findsOneWidget);
      // Said in words inside the card's own semantics.
      expect(
        find.bySemanticsLabel(RegExp(r'90\.00 USD, was 120\.00 USD')),
        findsWidgets,
      );
      await _finish(tester, s);
    });
  });

  group('cards/2', () {
    testWidgets('a long multi-select grid in the chat: 4 tiles, then the '
        'Show all sheet states the bounds and pins the selection bar under '
        'the scrolling tiles (design "Menu")', (tester) async {
      tester.view
        ..physicalSize = const Size(400, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await _start(tester);
      final doc = _multi();
      final first = (doc['items']! as List).first as Map<String, Object?>;
      _present(s, 'itx_G1', 'cards', {
        ...doc,
        'items': [
          for (var n = 1; n <= 8; n++) {...first, 'id': 'p$n'},
        ],
      }, answerable: _cardsAll);
      await tester.pumpWidget(
        fxApp(
          SingleChildScrollView(
            child: StarSphereInlineInteraction(
              controller: s.ix,
              interactionId: 'itx_G1',
            ),
          ),
        ),
      );
      await fxSettle(tester);
      expect(fxKey('ix_item_p4'), findsOneWidget);
      expect(fxKey('ix_item_p5'), findsNothing);
      await tester.tap(fxKey('ix_inline_all_itx_G1'));
      await fxSettle(tester);
      final sheet = fxKey('ix_inline_sheet_itx_G1');
      expect(
        find.descendant(of: sheet, matching: find.text('Choose 1 to 3')),
        findsOneWidget,
      );
      final grid = tester.getRect(
        find.descendant(of: sheet, matching: fxKey('ix_lazy_grid')),
      );
      final bar = tester.getRect(
        find.descendant(of: sheet, matching: fxKey('ix_selection_itx_G1')),
      );
      expect(bar.top, greaterThanOrEqualTo(grid.bottom - 1));
      expect(bar.bottom, lessThanOrEqualTo(900));
      expect(tester.takeException(), isNull);
      await _finish(tester, s);
    });

    testWidgets('invoke: sends only the item and the action; a spinner on '
        'the tapped control while busy', (tester) async {
      final s = await _start(tester);
      final done = Completer<InteractionView>();
      s.api.onAnswer = (id, a) => done.future;
      _present(s, 'itx_L1', 'cards', _single(), answerable: _cardsAll);
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      // Item p1: "Pick" is the primary pill, "Details" (invoke) the quiet
      // text action beside it (design "List row").
      expect(fxKey('ix_more_p1'), findsNothing);
      await tester.tap(fxKey('ix_invoke_p1_details'));
      await fxSettle(tester);
      expect(s.api.answers, hasLength(1));
      expect(s.api.answers.single.$2.toJson(), {
        'action': 'invoke',
        'revision': 1,
        'item_id': 'p1',
        'action_id': 'details',
      });
      // Busy: the spinner sits on the tapped control; every control is
      // disabled.
      expect(
        find.descendant(
          of: fxKey('ix_invoke_p1_details'),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<FilledButton>(fxKey('ix_select_p1_pick')).onPressed,
        isNull,
      );
      done.complete(s.ix.interaction('itx_L1')!.view);
      await fxSettle(tester);
      expect(
        find.descendant(
          of: fxKey('ix_invoke_p1_details'),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsNothing,
      );
      await _finish(tester, s);
    });

    testWidgets('invoke as the first action: its own spinner keeps the '
        'name', (tester) async {
      final s = await _start(tester);
      final done = Completer<InteractionView>();
      s.api.onAnswer = (id, a) => done.future;
      // A multi-selection picks with checkboxes: "Details" is the pill.
      _present(s, 'itx_L1', 'cards', _multi(), answerable: _cardsAll);
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      final handle = tester.ensureSemantics();
      await tester.tap(fxKey('ix_invoke_p1_details'));
      await tester.pump();
      expect(
        find.descendant(
          of: fxKey('ix_invoke_p1_details'),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Details'), findsOneWidget);
      done.complete(s.ix.interaction('itx_L1')!.view);
      await fxSettle(tester);
      handle.dispose();
      await _finish(tester, s);
    });

    testWidgets('429: disabled with a short reason until retryAt, never '
        'resent', (tester) async {
      final s = await _start(tester);
      s.api.onAnswer = (id, a) => throw const StarSphereInteractionException(
        code: 'rate_limited',
        status: 429,
        retryAfterSeconds: 30,
      );
      _present(s, 'itx_L1', 'cards', _multi(), answerable: _cardsAll);
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      await tester.tap(fxKey('ix_invoke_p1_details'));
      await fxSettle(tester);
      expect(s.api.answers, hasLength(1));
      expect(find.text('Too many requests. Try again shortly.'), findsWidgets);
      expect(
        tester.widget<FilledButton>(fxKey('ix_invoke_p1_details')).onPressed,
        isNull,
      );
      expect(
        tester.widget<FilledButton>(fxKey('ix_page_more_itx_L1')).onPressed,
        isNull,
      );
      // The hold ends: enabled again, nothing was sent meanwhile.
      await tester.pump(const Duration(seconds: 31));
      await tester.pump();
      expect(
        tester.widget<FilledButton>(fxKey('ix_invoke_p1_details')).onPressed,
        isNotNull,
      );
      expect(s.api.answers, hasLength(1));
      await _finish(tester, s);
    });

    testWidgets('409 not_invokable is shown inline; the list stays usable', (
      tester,
    ) async {
      final s = await _start(tester);
      s.api.onAnswer = (id, a) => throw const StarSphereInteractionException(
        code: 'not_invokable',
        status: 409,
      );
      _present(s, 'itx_L1', 'cards', _multi(), answerable: _cardsAll);
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      await tester.tap(fxKey('ix_invoke_p1_details'));
      await fxSettle(tester);
      expect(find.text('Not available right now.'), findsOneWidget);
      expect(
        tester.widget<StarSphereIxPickButton>(fxKey('ix_pick_p2')).onChanged,
        isNotNull,
      );
      await _finish(tester, s);
    });

    group('an accepted invoke / more whose call presents nothing', () {
      /// The answer route's 200: the source list with `invoked`.
      InteractionView accepted(String? status, {String? interactionId}) =>
          InteractionView.tryParse({
            ...fxView9(
              'itx_L1',
              kind: 'cards',
              document: _multi(),
              answerable: _cardsAll,
            ),
            'invoked': {
              'tool_call_id': 'tc_new',
              'status': ?status,
              'interaction_id': interactionId,
            },
          })!;

      Future<_S> invoked(
        WidgetTester tester,
        InteractionView answer, {
        String control = 'ix_invoke_p1_details',
      }) async {
        final s = await _start(tester);
        s.api.onAnswer = (id, a) async => answer;
        _present(s, 'itx_L1', 'cards', _multi(), answerable: _cardsAll);
        await tester.pumpWidget(_list(s));
        await fxSettle(tester);
        await tester.tap(fxKey(control));
        await fxSettle(tester);
        expect(s.api.answers, hasLength(1));
        return s;
      }

      const nothing = 'Nothing to show for this.';
      const failed = "Couldn't send. Try again.";

      testWidgets('succeeded with no interaction: a neutral notice, the '
          'control usable again, nothing resent', (tester) async {
        final s = await invoked(tester, accepted('succeeded'));
        expect(find.text(nothing), findsOneWidget);
        expect(fxKey('ix_notice_itx_L1'), findsOneWidget);
        final skin = StarSphereSkin.of(
          tester.element(fxKey('ix_notice_itx_L1')),
        );
        expect(
          tester.widget<Text>(fxKey('ix_notice_itx_L1')).style!.color,
          skin.muted,
          reason: 'not an error: a quiet note',
        );
        expect(
          tester.widget<FilledButton>(fxKey('ix_invoke_p1_details')).onPressed,
          isNotNull,
        );
        await tester.pump(const Duration(seconds: 10));
        expect(s.api.answers, hasLength(1), reason: 'never retried');
        // The next tap starts clean.
        s.api.onAnswer = (id, a) async =>
            accepted('succeeded', interactionId: 'itx_N1');
        await tester.tap(fxKey('ix_invoke_p1_details'));
        await fxSettle(tester);
        expect(s.api.answers, hasLength(2));
        expect(find.text(nothing), findsNothing);
        await _finish(tester, s);
      });

      testWidgets('Arabic', (tester) async {
        final s = await _start(tester);
        s.api.onAnswer = (id, a) async => accepted('succeeded');
        _present(s, 'itx_L1', 'cards', _multi(), answerable: _cardsAll);
        await tester.pumpWidget(_list(s, locale: const Locale('ar')));
        await fxSettle(tester);
        await tester.tap(fxKey('ix_invoke_p1_details'));
        await fxSettle(tester);
        expect(find.text('لا يوجد ما يمكن عرضه.'), findsOneWidget);
        await _finish(tester, s);
      });

      testWidgets('failed: the failure notice, the control usable '
          'again', (tester) async {
        final s = await invoked(tester, accepted('failed'));
        expect(find.text(failed), findsOneWidget);
        expect(find.text(nothing), findsNothing);
        expect(
          tester.widget<FilledButton>(fxKey('ix_invoke_p1_details')).onPressed,
          isNotNull,
        );
        await tester.pump(const Duration(seconds: 10));
        expect(s.api.answers, hasLength(1), reason: 'never retried');
        await _finish(tester, s);
      });

      testWidgets('succeeded with an interaction id: no notice', (
        tester,
      ) async {
        final s = await invoked(
          tester,
          accepted('succeeded', interactionId: 'itx_N1'),
        );
        expect(fxKey('ix_notice_itx_L1'), findsNothing);
        await _finish(tester, s);
      });

      testWidgets('any other status (the set is open): no notice, the '
          'result may still arrive', (tester) async {
        for (final status in [null, 'running', 'pending', 'FAILED', 'done']) {
          final s = await invoked(tester, accepted(status));
          expect(
            fxKey('ix_notice_itx_L1'),
            findsNothing,
            reason: 'status $status',
          );
          await _finish(tester, s);
        }
      });

      testWidgets('more with no interaction: the same notices', (tester) async {
        var s = await invoked(
          tester,
          accepted('succeeded'),
          control: 'ix_page_more_itx_L1',
        );
        expect(s.api.answers.single.$2.action, InteractionAction.more);
        expect(find.text(nothing), findsOneWidget);
        expect(
          tester.widget<FilledButton>(fxKey('ix_page_more_itx_L1')).onPressed,
          isNotNull,
        );
        await _finish(tester, s);
        s = await invoked(
          tester,
          accepted('failed'),
          control: 'ix_page_more_itx_L1',
        );
        expect(find.text(failed), findsOneWidget);
        await _finish(tester, s);
      });

      testWidgets('the call presents something after all: the notice '
          'goes', (tester) async {
        final s = await invoked(tester, accepted('succeeded'));
        expect(find.text(nothing), findsOneWidget);
        // Another call's document leaves it.
        s.ix.ingest(
          fxPresented(
            'itx_O1',
            view: {
              ...fxView9(
                'itx_O1',
                kind: 'detail',
                document: fxContractDoc('detail-stay'),
              ),
              'tool_call_id': 'tc_other',
            },
          ),
        );
        await fxSettle(tester);
        expect(find.text(nothing), findsOneWidget);
        s.ix.ingest(
          fxPresented(
            'itx_N1',
            view: {
              ...fxView9(
                'itx_N1',
                kind: 'detail',
                document: fxContractDoc('detail-stay'),
              ),
              'tool_call_id': 'tc_new',
            },
          ),
        );
        await fxSettle(tester);
        expect(find.text(nothing), findsNothing);
        expect(fxKey('ix_notice_itx_L1'), findsNothing);
        await _finish(tester, s);
      });
    });

    testWidgets('multi-selection: bounds, a count, and ONE select with '
        'every picked id, only on the submit tap', (tester) async {
      final s = await _start(tester);
      s.api.onAnswer = (id, a) async => s.ix.interaction(id)!.view;
      _present(s, 'itx_L1', 'cards', _multi(max: 2), answerable: _cardsAll);
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      // No single-choice button on a multi-selection.
      expect(fxKey('ix_select_p1_pick'), findsNothing);
      FilledButton submit() =>
          tester.widget(fxKey('ix_selection_submit_itx_L1'));
      expect(find.text('Add'), findsOneWidget);
      expect(find.text('0 of 2 selected'), findsOneWidget);
      expect(find.text('Choose at least 1'), findsOneWidget);
      expect(submit().onPressed, isNull, reason: 'below min_selected');

      await tester.tap(fxKey('ix_pick_p1'));
      await tester.pump();
      expect(find.text('1 of 2 selected'), findsOneWidget);
      expect(
        tester.widget<StarSphereIxPickButton>(fxKey('ix_pick_p1')).value,
        isTrue,
      );
      expect(submit().onPressed, isNotNull);
      await tester.tap(fxKey('ix_pick_p2'));
      await tester.pump();
      expect(find.text('2 of 2 selected'), findsOneWidget);
      // Picking sends nothing.
      expect(s.api.answers, isEmpty);

      await tester.tap(fxKey('ix_selection_submit_itx_L1'));
      await fxSettle(tester);
      expect(s.api.answers, hasLength(1));
      expect(s.api.answers.single.$2.toJson(), {
        'action': 'select',
        'revision': 1,
        'item_ids': ['p1', 'p2'],
        'action_id': 'pick',
      });
      await _finish(tester, s);
    });

    testWidgets('multi-selection: max_selected stops further picks', (
      tester,
    ) async {
      final s = await _start(tester);
      _present(s, 'itx_L1', 'cards', _multi(max: 1), answerable: _cardsAll);
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      await tester.tap(fxKey('ix_pick_p1'));
      await tester.pump();
      expect(
        tester.widget<StarSphereIxPickButton>(fxKey('ix_pick_p2')).onChanged,
        isNull,
      );
      // The picked one can still be released.
      expect(
        tester.widget<StarSphereIxPickButton>(fxKey('ix_pick_p1')).onChanged,
        isNotNull,
      );
      await _finish(tester, s);
    });

    testWidgets('a recorded multi-selection marks every chosen item and '
        'has no controls', (tester) async {
      final s = await _start(tester);
      _present(
        s,
        'itx_L1',
        'cards',
        _multi(layout: 'list'),
        outcome: {
          'selected': {
            'item_ids': ['p1', 'p2'],
            'action_id': 'pick',
            'at': '2026-12-01T09:00:00Z',
          },
        },
      );
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      expect(fxKey('ix_chosen_p1'), findsOneWidget);
      expect(fxKey('ix_chosen_p2'), findsOneWidget);
      expect(find.byType(StarSphereIxPickButton), findsNothing);
      expect(fxKey('ix_selection_itx_L1'), findsNothing);
      expect(fxKey('ix_page_more_itx_L1'), findsNothing);
      await _finish(tester, s);
    });

    testWidgets('pager: the total, the labelled "more" control, a spinner '
        'while busy, only the action sent', (tester) async {
      final s = await _start(tester);
      final done = Completer<InteractionView>();
      s.api.onAnswer = (id, a) => done.future;
      _present(s, 'itx_L1', 'cards', _multi(), answerable: _cardsAll);
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      expect(find.text('2 of 24'), findsOneWidget);
      expect(find.text('More add-ons'), findsOneWidget);
      await tester.tap(fxKey('ix_page_more_itx_L1'));
      await tester.pump();
      expect(s.api.answers.single.$2.toJson(), {
        'action': 'more',
        'revision': 1,
      });
      expect(
        find.descendant(
          of: fxKey('ix_page_more_itx_L1'),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      done.complete(s.ix.interaction('itx_L1')!.view);
      await fxSettle(tester);
      await _finish(tester, s);
    });

    testWidgets('the pager falls back to the built-in label', (tester) async {
      final s = await _start(tester);
      _present(s, 'itx_L1', 'cards', {
        ..._multi(),
        'page': {'next': <String, Object?>{}},
      }, answerable: _cardsAll);
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      expect(find.text('Show more'), findsOneWidget);
      await _finish(tester, s);
    });

    testWidgets('expired on the device clock: greyed, a short note, no '
        'controls', (tester) async {
      final s = await _start(tester);
      _present(
        s,
        'itx_L1',
        'cards',
        _multi(expiresAt: DateTime.now().subtract(const Duration(minutes: 5))),
        answerable: _cardsAll,
      );
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      expect(fxKey('ix_greyed_itx_L1'), findsOneWidget);
      expect(fxKey('ix_expired_itx_L1'), findsOneWidget);
      expect(find.text('This list has expired'), findsOneWidget);
      expect(find.byType(StarSphereIxPickButton), findsNothing);
      expect(find.byType(FilledButton), findsNothing);
      expect(fxKey('ix_selection_itx_L1'), findsNothing);
      await _finish(tester, s);
    });

    testWidgets('the platform\'s `expired` greys a list that was live', (
      tester,
    ) async {
      final s = await _start(tester);
      _present(s, 'itx_L1', 'cards', _multi(), answerable: _cardsAll);
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      expect(find.byType(StarSphereIxPickButton), findsNWidgets(2));
      s.ix.ingest(fxUpdated('itx_L1', 'expired', reason: 'expired'));
      await fxSettle(tester);
      expect(fxKey('ix_greyed_itx_L1'), findsOneWidget);
      expect(fxKey('ix_expired_itx_L1'), findsOneWidget);
      expect(find.byType(StarSphereIxPickButton), findsNothing);
      expect(find.byType(FilledButton), findsNothing);
      await _finish(tester, s);
    });

    testWidgets('answerable: [] → display only: no select, no checkbox, no '
        'invoke, no "more" (no dead button)', (tester) async {
      final s = await _start(tester);
      _present(s, 'itx_L1', 'cards', _single());
      _present(s, 'itx_L2', 'cards', _multi());
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      expect(fxKey('ix_item_p1'), findsNWidgets(2));
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byType(StarSphereIxPickButton), findsNothing);
      expect(find.byType(PopupMenuButton<VoidCallback>), findsNothing);
      // The page total is information, not a control.
      expect(find.text('2 of 24'), findsWidgets);
      await _finish(tester, s);
    });

    testWidgets('each control only with its own action in answerable', (
      tester,
    ) async {
      final s = await _start(tester);
      _present(s, 'itx_L1', 'cards', _single(), answerable: ['select']);
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      expect(fxKey('ix_select_p1_pick'), findsOneWidget);
      expect(fxKey('ix_more_p1'), findsNothing, reason: 'invoke not listed');
      expect(fxKey('ix_page_more_itx_L1'), findsNothing);
      await _finish(tester, s);
    });

    testWidgets('without cards/2 a present multi-selection is never '
        'reduced to a single choice; no invoke, no pager', (tester) async {
      final s = await _start(tester, granted: fxGranted);
      _present(s, 'itx_L1', 'cards', _multi(), answerable: _cardsAll);
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      expect(fxKey('ix_item_p1'), findsOneWidget);
      expect(find.byType(StarSphereIxPickButton), findsNothing);
      expect(find.byType(FilledButton), findsNothing);
      expect(fxKey('ix_page_itx_L1'), findsNothing);
      expect(find.text('2 of 24'), findsNothing);
      // values/1 was not granted either.
      expect(fxKey('ix_status_in_stock'), findsNothing);
      expect(fxKey('ix_price_original'), findsNothing);
      await _finish(tester, s);
    });

    testWidgets('without cards/2 a single-choice list keeps its Draft 8 '
        'button', (tester) async {
      final s = await _start(tester, granted: fxGranted);
      s.api.onAnswer = (id, a) async => s.ix.interaction(id)!.view;
      _present(s, 'itx_L1', 'cards', _single(), answerable: ['select']);
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      expect(fxKey('ix_more_p1'), findsNothing);
      await tester.tap(fxKey('ix_select_p1_pick'));
      await fxSettle(tester);
      expect(s.api.answers.single.$2.toJson(), {
        'action': 'select',
        'revision': 1,
        'item_id': 'p1',
        'action_id': 'pick',
      });
      await _finish(tester, s);
    });
  });

  group('detail/1', () {
    testWidgets('opens over the list; back returns to the live list; '
        'nothing is sent', (tester) async {
      final s = await _start(tester);
      _present(s, 'itx_L1', 'cards', _single(), answerable: _cardsAll);
      await tester.pumpWidget(fxApp(fxHost(s.active)));
      await fxSettle(tester);
      expect(
        tester.widget<StarSphereBidiText>(fxKey('ix_surface_title')).text,
        'Add-ons',
      );
      expect(fxKey('ix_surface_back'), findsNothing);

      _present(
        s,
        'itx_D1',
        'detail',
        fxContractDoc('detail-stay'),
        answerable: ['select', 'invoke'],
      );
      await fxSettle(tester);
      expect(s.active.activeId, 'itx_D1');
      expect(s.active.detent, StarSphereSurfaceDetent.sheet);
      expect(
        tester.widget<StarSphereBidiText>(fxKey('ix_surface_title')).text,
        'Harbour Hotel',
      );
      expect(fxKey('ix_detail'), findsOneWidget);
      expect(find.text('Old town'), findsWidgets);
      expect(fxKey('ix_detail_image_0'), findsOneWidget);
      // The image's alt text is its semantics.
      expect(find.bySemanticsLabel(RegExp('Lobby')), findsWidgets);
      expect(find.text('Free cancellation'), findsOneWidget);
      expect(find.text('Room'), findsOneWidget);
      expect(find.text('Nearby'), findsOneWidget);
      // A section's sub-item, without any action.
      expect(fxKey('ix_item_n1'), findsOneWidget);
      expect(fxKey('ix_detail_select_choose'), findsOneWidget);
      expect(fxKey('ix_detail_invoke_reviews'), findsOneWidget);

      await tester.tap(fxKey('ix_surface_back'));
      await fxSettle(tester);
      await fxSettle(tester);
      expect(s.active.activeId, 'itx_L1');
      expect(
        tester.widget<StarSphereBidiText>(fxKey('ix_surface_title')).text,
        'Add-ons',
      );
      expect(s.api.answers, isEmpty);
      // The detail is still open on the platform: its chip opens it again.
      expect(s.active.open('itx_D1'), isTrue);
      await fxSettle(tester);
      expect(s.active.activeId, 'itx_D1');
      await _finish(tester, s);
    });

    testWidgets('an accepted invoke whose call presents nothing says so '
        'on the detail; its actions stay usable', (tester) async {
      final s = await _start(tester);
      final view = fxView9(
        'itx_D1',
        kind: 'detail',
        document: fxContractDoc('detail-stay'),
        answerable: ['select', 'invoke'],
      );
      s.api.onAnswer = (id, a) async => InteractionView.tryParse({
        ...view,
        'invoked': {'tool_call_id': 'tc_new', 'status': 'succeeded'},
      })!;
      s.ix.ingest(fxPresented('itx_D1', view: view));
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      await tester.ensureVisible(fxKey('ix_detail_invoke_reviews'));
      await tester.tap(fxKey('ix_detail_invoke_reviews'));
      await fxSettle(tester);
      expect(find.text('Nothing to show for this.'), findsOneWidget);
      expect(s.api.answers, hasLength(1));
      expect(
        s.ix.interaction('itx_D1')!.canAnswer(InteractionAction.invoke),
        isTrue,
      );
      await _finish(tester, s);
    });

    testWidgets('select names only the action id; invoke only the action', (
      tester,
    ) async {
      final s = await _start(tester);
      s.api.onAnswer = (id, a) async => s.ix.interaction(id)!.view;
      _present(
        s,
        'itx_D1',
        'detail',
        fxContractDoc('detail-stay'),
        answerable: ['select', 'invoke'],
      );
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      await tester.ensureVisible(fxKey('ix_detail_invoke_reviews'));
      await tester.tap(fxKey('ix_detail_invoke_reviews'));
      await fxSettle(tester);
      await tester.tap(fxKey('ix_detail_select_choose'));
      await fxSettle(tester);
      expect(
        [for (final a in s.api.answers) a.$2.toJson()],
        [
          {'action': 'invoke', 'revision': 1, 'action_id': 'reviews'},
          {'action': 'select', 'revision': 1, 'action_id': 'choose'},
        ],
      );
      await _finish(tester, s);
    });

    testWidgets('a recorded choice is marked; no action remains', (
      tester,
    ) async {
      final s = await _start(tester);
      _present(
        s,
        'itx_D1',
        'detail',
        fxContractDoc('detail-stay'),
        outcome: {
          'selected': {'action_id': 'choose', 'at': '2026-12-01T09:00:00Z'},
        },
      );
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      expect(fxKey('ix_detail_chosen_choose'), findsOneWidget);
      expect(fxKey('ix_detail_actions'), findsNothing);
      await _finish(tester, s);
    });

    testWidgets('open_url opens an https link; an expired detail is greyed '
        'without controls', (tester) async {
      final s = await _start(tester);
      final opened = <Uri>[];
      _present(
        s,
        'itx_D1',
        'detail',
        fxContractDoc('detail-story'),
        answerable: ['select', 'invoke'],
      );
      await tester.pumpWidget(
        fxApp(
          SingleChildScrollView(
            child: StarSphereInteractionList(
              controller: s.ix,
              onOpenUrl: opened.add,
            ),
          ),
        ),
      );
      await fxSettle(tester);
      final open = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('ix_detail_open_'),
      );
      expect(open, findsOneWidget);
      await tester.ensureVisible(open);
      await tester.tap(open);
      await tester.pump();
      expect(opened.single.scheme, 'https');

      s.ix.ingest(fxUpdated('itx_D1', 'expired', reason: 'expired'));
      await fxSettle(tester);
      expect(fxKey('ix_greyed_itx_D1'), findsOneWidget);
      expect(fxKey('ix_expired_itx_D1'), findsOneWidget);
      expect(fxKey('ix_detail_actions'), findsNothing);
      await _finish(tester, s);
    });
  });

  group('form/2 (standalone)', () {
    testWidgets('submit sends the values once; cancel closes it; it is not '
        'a review', (tester) async {
      final s = await _start(tester);
      s.api.onAnswer = (id, a) async => s.ix.interaction(id)!.view;
      _present(s, 'itx_F1', 'form', _form(), answerable: ['submit', 'cancel']);
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      expect(find.text('Send'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      // No review wording, nothing arms.
      expect(find.text('Confirm'), findsNothing);
      expect(find.text('Reject'), findsNothing);
      expect(s.ix.interaction('itx_F1')!.isArming(), isFalse);

      await tester.enterText(find.byType(TextField).first, 'Sara');
      await tester.pump();
      await tester.tap(fxKey('ix_form_submit'));
      await fxSettle(tester);
      expect(s.api.answers, hasLength(1));
      final body = s.api.answers.single.$2.toJson();
      expect(body['action'], 'submit');
      expect((body['values']! as Map)['name'], 'Sara');

      await tester.tap(fxKey('ix_form_cancel_itx_F1'));
      await fxSettle(tester);
      expect(s.api.answers.last.$2.toJson(), {
        'action': 'cancel',
        'revision': 1,
      });
      await _finish(tester, s);
    });

    testWidgets('the local check stops an empty required field: nothing '
        'is sent', (tester) async {
      final s = await _start(tester);
      _present(s, 'itx_F1', 'form', _form(), answerable: ['submit', 'cancel']);
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      await tester.tap(fxKey('ix_form_submit'));
      await fxSettle(tester);
      expect(s.api.answers, isEmpty);
      expect(fxKey('ix_form_issues'), findsOneWidget);
      await _finish(tester, s);
    });

    testWidgets('422 invalid_values: the issue shows on its field and the '
        'user\'s values stay', (tester) async {
      final s = await _start(tester);
      s.api.onAnswer = (id, a) => throw const StarSphereInteractionException(
        code: 'invalid_values',
        status: 422,
        issues: [InteractionIssue(field: 'name', code: 'too_long')],
      );
      _present(s, 'itx_F1', 'form', _form(), answerable: ['submit', 'cancel']);
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      await tester.enterText(find.byType(TextField).first, 'Sara');
      await tester.pump();
      await tester.tap(fxKey('ix_form_submit'));
      await fxSettle(tester);
      expect(find.text('Too long'), findsOneWidget);
      expect(find.text('Sara'), findsOneWidget);
      // Still answerable: the user corrects and sends again.
      expect(
        tester.widget<ButtonStyleButton>(fxKey('ix_form_submit')).onPressed,
        isNotNull,
      );
      await _finish(tester, s);
    });

    testWidgets('after submit: recorded, shows what was sent, no controls', (
      tester,
    ) async {
      final s = await _start(tester);
      _present(s, 'itx_F1', 'form', _form(), answerable: ['submit', 'cancel']);
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      s.ix.ingest(
        fxUpdated(
          'itx_F1',
          'presented',
          outcome: {
            'submitted': {
              'values': {'name': 'Sara', 'contactless': true},
              'at': '2026-12-01T09:00:00Z',
            },
          },
        ),
      );
      await fxSettle(tester);
      expect(fxKey('ix_form_sent_itx_F1'), findsOneWidget);
      expect(find.text('Sent'), findsOneWidget);
      expect(find.text('Sara'), findsOneWidget);
      expect(fxKey('ix_form_submit'), findsNothing);
      expect(fxKey('ix_form_cancel_itx_F1'), findsNothing);
      await _finish(tester, s);
    });

    testWidgets('opens in Focus in the chat surface; a submitted form '
        'leaves it', (tester) async {
      final s = await _start(tester);
      _present(s, 'itx_F1', 'form', _form(), answerable: ['submit', 'cancel']);
      await tester.pumpWidget(fxApp(fxHost(s.active)));
      await fxSettle(tester);
      expect(s.active.detent, StarSphereSurfaceDetent.focus);
      expect(
        tester.widget<StarSphereBidiText>(fxKey('ix_surface_title')).text,
        'Attendee',
      );
      expect(fxKey('ix_form_submit'), findsOneWidget);
      s.ix.ingest(
        fxUpdated(
          'itx_F1',
          'presented',
          outcome: {
            'submitted': {
              'values': {'name': 'Sara'},
              'at': '2026-12-01T09:00:00Z',
            },
          },
        ),
      );
      await fxSettle(tester);
      await fxSettle(tester);
      expect(s.active.activeId, isNull);
      await _finish(tester, s);
    });
  });

  group('receipt/1', () {
    testWidgets('the card: title, status, summary, reference with copy, '
        'local issue time, typed facts, lines, totals, a link; no answer '
        'control', (tester) async {
      starSphereDebugLocalTime = (utc) => utc.add(const Duration(hours: 3));
      final s = await _start(tester);
      final opened = <Uri>[];
      _present(s, 'itx_R1', 'receipt', fxContractDoc('receipt-order'));
      await tester.pumpWidget(
        fxApp(
          SingleChildScrollView(
            child: StarSphereInteractionList(
              controller: s.ix,
              onOpenUrl: opened.add,
            ),
          ),
        ),
      );
      await fxSettle(tester);
      expect(find.text('Order confirmed'), findsOneWidget);
      expect(fxKey('ix_status_confirmed'), findsOneWidget);
      expect(find.text('Two items, delivery on 2 Dec.'), findsOneWidget);
      expect(find.text('Order'), findsOneWidget);
      expect(
        tester.widget<SelectableText>(fxKey('ix_receipt_reference_value')).data,
        'ORD-42',
      );
      expect(fxKey('ix_receipt_copy'), findsOneWidget);
      // 20:00 UTC in the pinned zone (UTC+3).
      expect(find.text('Issued Nov 30, 2026 11:00 PM'), findsOneWidget);
      expect(find.text('Dec 2, 2026'), findsOneWidget);
      expect(find.text('10%'), findsOneWidget);
      expect(fxKey('ix_line_l1'), findsOneWidget);
      expect(fxKey('ix_total_0'), findsOneWidget);
      expect(find.text('8.00 USD'), findsWidgets);
      // The only control is the link.
      expect(find.byType(FilledButton), findsOneWidget);
      await tester.ensureVisible(fxKey('ix_receipt_open_invoice'));
      await tester.tap(fxKey('ix_receipt_open_invoice'));
      await tester.pump();
      expect(opened.single.scheme, 'https');
      expect(s.api.answers, isEmpty);
      await _finish(tester, s);
    });

    testWidgets('never the active surface; stays, ungreyed, through new '
        'interactions and the session end', (tester) async {
      final s = await _start(tester);
      _present(s, 'itx_R1', 'receipt', fxContractDoc('receipt-order'));
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      expect(s.active.activeId, isNull);
      expect(s.active.open('itx_R1'), isFalse);

      _present(s, 'itx_L1', 'cards', _single(), answerable: _cardsAll);
      s.ix.ingest(fxPresented('itx_P1'));
      await fxSettle(tester);
      expect(s.active.activeId, 'itx_P1');
      expect(fxKey('ix_receipt'), findsOneWidget);
      expect(fxKey('ix_greyed_itx_R1'), findsNothing);

      s.ix.sessionEnded();
      await fxSettle(tester);
      expect(fxKey('ix_receipt'), findsOneWidget);
      expect(fxKey('ix_greyed_itx_R1'), findsNothing);
      expect(find.text('Order confirmed'), findsOneWidget);
      await _finish(tester, s);
    });

    testWidgets('without receipt/1 a receipt document draws nothing', (
      tester,
    ) async {
      final s = await _start(
        tester,
        granted: {...fxGranted9}..remove('interactions.receipt/1'),
      );
      _present(s, 'itx_R1', 'receipt', fxContractDoc('receipt-order'));
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      expect(fxKey('ix_receipt'), findsNothing);
      await _finish(tester, s);
    });
  });

  group('voice: display only in the in-call panel', () {
    Widget panel(_S s) => fxApp(
      Align(
        alignment: Alignment.bottomCenter,
        child: StarSphereInteractionSurface(
          active: s.active,
          availableHeight: 600,
          voice: true,
        ),
      ),
    );

    testWidgets('a list, a detail and a form show without any control', (
      tester,
    ) async {
      final s = await _start(tester, fromCall: true);
      _present(s, 'itx_L1', 'cards', _multi());
      await tester.pumpWidget(panel(s));
      await fxSettle(tester);
      expect(fxKey('ix_item_p1'), findsOneWidget);
      expect(find.byType(StarSphereIxPickButton), findsNothing);
      expect(find.byType(FilledButton), findsNothing);

      _present(s, 'itx_D1', 'detail', fxContractDoc('detail-stay'));
      await fxSettle(tester);
      expect(s.active.activeId, 'itx_D1');
      expect(fxKey('ix_detail'), findsOneWidget);
      expect(fxKey('ix_detail_actions'), findsNothing);
      expect(
        tester.widget<StarSphereBidiText>(fxKey('ix_surface_meta')).text,
        contains('View only'),
      );
      // Back to the list is navigation, not an answer.
      expect(fxKey('ix_surface_back'), findsOneWidget);

      _present(s, 'itx_F1', 'form', _form());
      await fxSettle(tester);
      expect(s.active.activeId, 'itx_F1');
      expect(fxKey('ix_form'), findsOneWidget);
      expect(fxKey('ix_form_submit'), findsNothing);
      expect(find.text('Cancel'), findsNothing);
      expect(s.api.answers, isEmpty);
      expect(tester.takeException(), isNull);
      await _finish(tester, s);
    });
  });

  group('history: answered, superseded and expired stay as references', () {
    testWidgets('chips say Chosen / Sent / Replaced / Expired; the snapshot '
        'has no control', (tester) async {
      final s = await _start(tester);
      _present(
        s,
        'itx_D1',
        'detail',
        fxContractDoc('detail-stay'),
        outcome: {
          'selected': {'action_id': 'choose', 'at': '2026-12-01T09:00:00Z'},
        },
      );
      _present(
        s,
        'itx_F1',
        'form',
        _form(),
        outcome: {
          'submitted': {
            'values': {'name': 'Sara'},
            'at': '2026-12-01T09:00:00Z',
          },
        },
      );
      _present(s, 'itx_L1', 'cards', _single(), answerable: _cardsAll);
      s.ix.ingest(fxUpdated('itx_L1', 'expired', reason: 'expired'));
      await tester.pumpWidget(
        fxApp(
          Column(
            children: [
              for (final id in ['itx_D1', 'itx_F1', 'itx_L1'])
                StarSphereInteractionReference(
                  active: s.active,
                  interactionId: id,
                ),
            ],
          ),
        ),
      );
      await fxSettle(tester);
      expect(find.text('Harbour Hotel'), findsOneWidget);
      expect(find.text('Chosen'), findsOneWidget);
      expect(find.text('Attendee'), findsOneWidget);
      expect(find.text('Sent'), findsOneWidget);
      expect(find.text('Expired'), findsOneWidget);

      // A closed reference opens a read-only snapshot.
      await tester.tap(fxKey('ix_ref_itx_F1'));
      await fxSettle(tester);
      expect(fxKey('ix_snapshot_itx_F1'), findsOneWidget);
      expect(fxKey('ix_form'), findsOneWidget);
      expect(fxKey('ix_form_submit'), findsNothing);
      await _finish(tester, s);
    });

    testWidgets('a submitted form that is later superseded keeps its '
        'record', (tester) async {
      final s = await _start(tester);
      _present(s, 'itx_F1', 'form', _form(), answerable: ['submit', 'cancel']);
      s.ix
        ..ingest(
          fxUpdated(
            'itx_F1',
            'presented',
            outcome: {
              'submitted': {
                'values': {'name': 'Sara'},
                'at': '2026-12-01T09:00:00Z',
              },
            },
          ),
        )
        // The later update carries no outcome.
        ..ingest(
          ConversationEvent.tryParse({
            'type': 'interaction_updated',
            'event_id': 'evt_sup',
            'session_id': fxSession,
            'sequence': 100000,
            'occurred_at': DateTime.now().toUtc().toIso8601String(),
            'interaction_id': 'itx_F1',
            'tool_call_id': 'tc_itx_F1',
            'revision': 1,
            'state': 'superseded',
            'reason': 'new_proposal',
            'superseded_by': null,
            'outcome': null,
          })!,
        );
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      final v = s.ix.interaction('itx_F1')!.view;
      expect(v.state, InteractionState.superseded);
      expect(v.outcome?.submitted?.values, {'name': 'Sara'});
      expect(fxKey('ix_form_sent_itx_F1'), findsOneWidget);
      expect(find.text('Sara'), findsOneWidget);
      await _finish(tester, s);
    });
  });

  group('large text and RTL', () {
    Future<void> pumpAll(
      WidgetTester tester, {
      required Locale locale,
      required double scale,
    }) async {
      tester.view.physicalSize = const Size(320, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      starSphereDebugLocalTime = (utc) => utc.add(const Duration(hours: 3));
      final s = await _start(tester);
      _present(s, 'itx_L1', 'cards', _multi(), answerable: _cardsAll);
      _present(
        s,
        'itx_L2',
        'cards',
        _multi(layout: 'list'),
        answerable: _cardsAll,
      );
      _present(s, 'itx_L3', 'cards', _single(), answerable: _cardsAll);
      _present(
        s,
        'itx_D1',
        'detail',
        fxContractDoc('detail-stay'),
        answerable: ['select', 'invoke'],
      );
      _present(s, 'itx_F1', 'form', _form(), answerable: ['submit', 'cancel']);
      _present(s, 'itx_R1', 'receipt', fxContractDoc('receipt-order'));
      await tester.pumpWidget(_list(s, locale: locale, scale: scale));
      await fxSettle(tester);
      expect(tester.takeException(), isNull);
      for (final id in [
        'itx_L1',
        'itx_L2',
        'itx_L3',
        'itx_D1',
        'itx_F1',
        'itx_R1',
      ]) {
        expect(fxKey('ix_card_$id'), findsOneWidget, reason: id);
      }
      if (locale.languageCode == 'ar') {
        expect(
          Directionality.of(tester.element(fxKey('ix_receipt'))),
          TextDirection.rtl,
        );
        // The provider's Arabic where it gave one; built-in Arabic text.
        expect(find.text('إضافات'), findsWidgets);
        expect(find.text('أضف'), findsWidgets);
        expect(find.text('تم تأكيد الطلب'), findsOneWidget);
        expect(find.text('مؤكد'), findsOneWidget);
        expect(find.text('إرسال'), findsOneWidget);
      }
      // Minimum tap targets of the new controls.
      for (final key in [
        'ix_selection_submit_itx_L1',
        'ix_page_more_itx_L1',
        'ix_detail_select_choose',
        'ix_receipt_copy',
        'ix_receipt_open_invoice',
      ]) {
        final size = tester.getSize(fxKey(key));
        expect(size.height, greaterThanOrEqualTo(44), reason: key);
      }
      expect(
        tester.getSize(fxKey('ix_pick_p1').first).height,
        greaterThanOrEqualTo(48),
      );
      await _finish(tester, s);
    }

    testWidgets('no overflow at 320 dp, text scale 2.0 (English)', (
      tester,
    ) async {
      await pumpAll(tester, locale: const Locale('en'), scale: 2);
    });

    testWidgets('no overflow at 320 dp, text scale 2.0, RTL (Arabic)', (
      tester,
    ) async {
      await pumpAll(tester, locale: const Locale('ar'), scale: 2);
    });

    testWidgets('RTL at the ordinary text size', (tester) async {
      await pumpAll(tester, locale: const Locale('ar'), scale: 1);
    });

    testWidgets('the detail and the form in the surface at 320 dp, 2.0', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await _start(tester);
      _present(s, 'itx_L1', 'cards', _multi(), answerable: _cardsAll);
      await tester.pumpWidget(fxApp(fxHost(s.active), textScale: 2));
      await fxSettle(tester);
      expect(tester.takeException(), isNull);
      _present(
        s,
        'itx_D1',
        'detail',
        fxContractDoc('detail-stay'),
        answerable: ['select', 'invoke'],
      );
      await fxSettle(tester);
      expect(tester.takeException(), isNull);
      _present(s, 'itx_F1', 'form', _form(), answerable: ['submit', 'cancel']);
      await fxSettle(tester);
      await fxSettle(tester);
      expect(s.active.activeId, 'itx_F1');
      expect(tester.takeException(), isNull);
      await _finish(tester, s);
    });
  });

  group('cards/2 in the surface (a long list: Peek and Sheet)', () {
    Map<String, Object?> long() {
      final base = _multi(layout: 'list', max: 3);
      final item = (base['items']! as List).last as Map<String, Object?>;
      return {
        ...base,
        'items': [
          for (var n = 1; n <= 14; n++)
            {
              ...item,
              'id': 'p$n',
              'title': {'en': 'Add-on $n'},
            },
        ],
      };
    }

    for (final scale in [1.0, 2.0]) {
      testWidgets('Peek shows the count, the submit and the pager without '
          'overflow at text scale $scale; a pick survives "Show all"', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final s = await _start(tester);
        s.api.onAnswer = (id, a) async => s.ix.interaction(id)!.view;
        _present(s, 'itx_L1', 'cards', long(), answerable: _cardsAll);
        await tester.pumpWidget(fxApp(fxHost(s.active), textScale: scale));
        await fxSettle(tester);
        expect(tester.takeException(), isNull);
        expect(s.active.detent, StarSphereSurfaceDetent.peek);
        expect(fxKey('ix_lazy_list'), findsOneWidget);
        expect(fxKey('ix_selection_submit_itx_L1'), findsOneWidget);
        expect(fxKey('ix_page_more_itx_L1'), findsOneWidget);

        await tester.tap(fxKey('ix_pick_p1'));
        await tester.pump();
        expect(
          tester.widget<StarSphereIxPickButton>(fxKey('ix_pick_p1')).value,
          isTrue,
        );

        await tester.tap(fxKey('ix_surface_show_all'));
        await fxSettle(tester);
        await fxSettle(tester);
        expect(tester.takeException(), isNull);
        expect(s.active.detent, StarSphereSurfaceDetent.sheet);
        expect(
          tester.widget<StarSphereIxPickButton>(fxKey('ix_pick_p1')).value,
          isTrue,
        );
        expect(find.text('1 of 3 selected'), findsOneWidget);
        // The submit stays under the scrolling rows, reachable.
        await tester.tap(fxKey('ix_selection_submit_itx_L1'));
        await fxSettle(tester);
        expect(s.api.answers.single.$2.toJson(), {
          'action': 'select',
          'revision': 1,
          'item_ids': ['p1'],
          'action_id': 'pick',
        });
        await _finish(tester, s);
      });
    }
  });

  group('compatibility: Draft 8 rows and stored entries', () {
    Map<String, Object?> twoActions() => fxCardsDoc(
      items: [
        {
          ...fxItem('i1'),
          'actions': [
            {
              'id': 'choose',
              'label': {'en': 'Choose'},
              'kind': 'select',
            },
            {
              'id': 'site',
              'label': {'en': 'Site'},
              'kind': 'open_url',
              'url': 'https://media.example.com/x',
            },
          ],
        },
      ],
    );

    testWidgets('a Draft 8 row with two actions keeps both, under the text '
        'and full width at a large text size', (tester) async {
      final s = await _start(tester, granted: fxGranted);
      _present(s, 'itx_L1', 'cards', twoActions(), answerable: ['select']);
      await tester.pumpWidget(_list(s, scale: 2));
      await fxSettle(tester);
      expect(tester.takeException(), isNull);
      final title = tester.getRect(find.text('Item i1'));
      final pill = tester.getRect(fxKey('ix_select_i1_choose'));
      final other = tester.getRect(fxKey('ix_open_i1_site'));
      // Design "2× text": the actions go under the text, full width.
      expect(pill.top, greaterThanOrEqualTo(title.bottom));
      expect(other.top, greaterThanOrEqualTo(pill.bottom));
      expect(pill.width, closeTo(other.width, 1));
      await _finish(tester, s);
    });

    testWidgets('a stored single-choice list keeps its (disabled) select '
        'button; a stored receipt keeps its typed facts and status when '
        'the new session lacks values/1', (tester) async {
      starSphereDebugLocalTime = (utc) => utc.add(const Duration(hours: 3));
      final store = InMemoryInteractionSnapshotStore();
      final first = await _start(tester);
      first.ix
        ..snapshots = store
        ..conversation = () => 'conv_1';
      _present(first, 'itx_R1', 'receipt', fxContractDoc('receipt-order'));
      _present(first, 'itx_L1', 'cards', _single(), answerable: ['select']);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      first.active.dispose();
      first.ix.dispose();

      // The app restarts: a new session that negotiated Draft 8 only.
      final ix = StarSphereInteractionController(api: FxApi())
        ..snapshots = store
        ..conversation = () => 'conv_1';
      await tester.runAsync(
        () => ix.attachSession('ses_2', grantedTokens: fxGranted),
      );
      final r = ix.interaction('itx_R1');
      expect(r?.stored, isTrue);
      await tester.pumpWidget(
        fxApp(
          SingleChildScrollView(
            child: StarSphereInteractionList(controller: ix),
          ),
        ),
      );
      await fxSettle(tester);
      // Drawn as its document is: the platform filtered it for the
      // session that showed it.
      expect(fxKey('ix_receipt'), findsOneWidget);
      expect(fxKey('ix_status_confirmed'), findsOneWidget);
      expect(fxKey('ix_typed_date'), findsOneWidget);
      expect(find.text('Dec 2, 2026'), findsOneWidget);
      expect(fxKey('ix_greyed_itx_R1'), findsNothing);
      // The list ended with its session: greyed, its button disabled as
      // before Draft 9.
      expect(fxKey('ix_greyed_itx_L1'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(fxKey('ix_select_p1_pick')).onPressed,
        isNull,
      );
      expect(fxKey('ix_more_p1'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
      ix.dispose();
      starSphereDebugLocalTime = null;
    });

    testWidgets('a form that can only be cancelled keeps Cancel usable; an '
        'answered list past its time is a record, not "Expired"', (
      tester,
    ) async {
      final s = await _start(tester);
      s.api.onAnswer = (id, a) async => s.ix.interaction(id)!.view;
      _present(s, 'itx_F1', 'form', _form(), answerable: ['cancel']);
      _present(
        s,
        'itx_L1',
        'cards',
        _multi(
          layout: 'list',
          expiresAt: DateTime.now().subtract(const Duration(minutes: 5)),
        ),
        outcome: {
          'selected': {
            'item_ids': ['p1'],
            'action_id': 'pick',
            'at': '2026-12-01T09:00:00Z',
          },
        },
      );
      await tester.pumpWidget(_list(s));
      await fxSettle(tester);
      expect(fxKey('ix_form_submit'), findsNothing);
      await tester.tap(fxKey('ix_form_cancel_itx_F1'));
      await fxSettle(tester);
      expect(s.api.answers.single.$2.toJson()['action'], 'cancel');
      expect(fxKey('ix_chosen_p1'), findsOneWidget);
      expect(fxKey('ix_expired_itx_L1'), findsNothing);
      expect(fxKey('ix_greyed_itx_L1'), findsNothing);
      await _finish(tester, s);
    });
  });

  group('the active surface with detail and form (integration fixes)', () {
    testWidgets('a prompt makes a detail and a form step aside to the '
        'pill; a review never does', (tester) async {
      final s = await _start(tester);
      _present(s, 'itx_D1', 'detail', fxContractDoc('detail-stay'));
      expect(s.active.activeYields, isTrue);
      s.active.yieldToPrompt();
      expect(s.active.minimised, isTrue);
      s.active.restore();

      _present(s, 'itx_F1', 'form', _form(), answerable: ['submit']);
      expect(s.active.activeId, 'itx_F1');
      expect(s.active.activeYields, isTrue);
      s.active.yieldToPrompt();
      expect(s.active.minimised, isTrue);

      s.ix.ingest(fxPresented('itx_P1'));
      expect(s.active.activeId, 'itx_P1');
      expect(s.active.activeYields, isFalse);
      s.active.yieldToPrompt();
      expect(s.active.minimised, isFalse);
      await _finish(tester, s);
    });

    testWidgets('a message from the user shrinks an open detail to its '
        'pill; a form keeps its place', (tester) async {
      final s = await _start(tester);
      _present(s, 'itx_D1', 'detail', fxContractDoc('detail-stay'));
      s.active.noteUserMessage();
      expect(s.active.activeId, 'itx_D1');
      expect(s.active.minimised, isTrue);
      // Typing alone never hides what the user may be asking about.
      s.active.restore();
      s.active.noteUserTyping();
      expect(s.active.minimised, isFalse);

      _present(s, 'itx_F1', 'form', _form(), answerable: ['submit']);
      s.active.noteUserMessage();
      expect(s.active.activeId, 'itx_F1');
      expect(s.active.minimised, isFalse);
      await _finish(tester, s);
    });

    testWidgets('a detail opened from a pinned list takes the surface', (
      tester,
    ) async {
      final s = await _start(tester);
      _present(s, 'itx_L1', 'cards', _single(), answerable: _cardsAll);
      // The user opened the list from its chip (a pin).
      expect(s.active.open('itx_L1'), isTrue);
      _present(
        s,
        'itx_D1',
        'detail',
        fxContractDoc('detail-stay'),
        answerable: ['select'],
      );
      expect(s.active.activeId, 'itx_D1');
      expect(s.active.beneathId, 'itx_L1');
      await _finish(tester, s);
    });

    testWidgets('a review that must stay visible wins over a pinned '
        'detail', (tester) async {
      final s = await _start(tester);
      _present(s, 'itx_D1', 'detail', fxContractDoc('detail-stay'));
      s.ix.ingest(fxPresented('itx_P1'));
      // The review closes the detail on the platform; a stale pin must not
      // keep it. Here the detail is still open locally and pinned.
      expect(s.active.open('itx_D1'), isTrue);
      expect(s.active.activeId, 'itx_D1');
      s.ix.ingest(fxUpdated('itx_P1', 'approved'));
      expect(s.active.activeId, 'itx_P1');
      await _finish(tester, s);
    });

    testWidgets('dismiss: a detail over a live list goes back to it; alone '
        'it shrinks to its pill', (tester) async {
      final s = await _start(tester);
      _present(s, 'itx_D0', 'detail', fxContractDoc('detail-story'));
      s.active.dismiss();
      expect(s.active.activeId, 'itx_D0');
      expect(s.active.minimised, isTrue);

      _present(s, 'itx_L1', 'cards', _single(), answerable: _cardsAll);
      _present(s, 'itx_D1', 'detail', fxContractDoc('detail-stay'));
      expect(s.active.activeId, 'itx_D1');
      s.active.dismiss();
      expect(s.active.activeId, 'itx_L1');
      expect(s.active.minimised, isFalse);
      await _finish(tester, s);
    });
  });
}
