// The shared interaction kit (design "Component kit" / "Component spec")
// and the list it draws: sizes from the spec, fact icons from the typed
// value only, closed items, the empty search, the carousel's bleed.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_ix_kit.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'support/interaction_fixture.dart';

CardsDocument _doc({
  String layout = 'list',
  List<Map<String, Object?>>? items,
}) =>
    InteractionDocument.parse({
          'schema': 'interaction/v1',
          'kind': 'cards',
          'layout': layout,
          'title': {'en': 'Nearby', 'ar': 'مطاعم قريبة'},
          'items':
              items ??
              [
                {
                  'id': 'a',
                  'title': {'en': 'Bab Baghdad', 'ar': 'مشويات باب بغداد'},
                  'subtitle': {'en': 'Grills', 'ar': 'مشاوي'},
                  'status': {
                    'code': 'open',
                    'label': {'en': 'Open', 'ar': 'مفتوح'},
                    'tone': 'positive',
                  },
                  'facts': [
                    {
                      'label': {'en': 'Rating', 'ar': 'التقييم'},
                      'value': {'en': '4.6', 'ar': '4.6'},
                      'typed': {'type': 'rating', 'value': '4.6', 'max': 5},
                    },
                    {
                      'label': {'en': 'Time', 'ar': 'الوقت'},
                      'value': {'en': '30 min', 'ar': '30 د'},
                      'typed': {'type': 'duration', 'minutes': 30},
                    },
                    {
                      'label': {'en': 'Delivery', 'ar': 'توصيل'},
                      'value': {'en': '1,000', 'ar': '1,000'},
                    },
                  ],
                  'badges': [
                    {'en': 'Popular', 'ar': 'الأكثر طلبًا'},
                  ],
                  'actions': [
                    {
                      'id': 'details',
                      'label': {'en': 'Details', 'ar': 'التفاصيل'},
                      'kind': 'open_url',
                      'url': 'https://example.com/a',
                    },
                    {
                      'id': 'pick',
                      'label': {'en': 'Choose', 'ar': 'اختيار'},
                      'kind': 'select',
                    },
                  ],
                },
                {
                  'id': 'b',
                  'title': {'en': 'Closed place', 'ar': 'تنور كربلاء'},
                  'subtitle': {'en': 'Bakery', 'ar': 'مخبوزات'},
                },
              ],
        })
        as CardsDocument;

Widget _app(
  Widget child, {
  double scale = 1,
  Locale locale = const Locale('en'),
}) => fxApp(
  StarSphereTypedValuesScope(
    enabled: true,
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: child,
    ),
  ),
  textScale: scale,
  locale: locale,
);

void main() {
  testWidgets('kit sizes follow the spec', (tester) async {
    await tester.pumpWidget(
      _app(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const StarSphereCardHeader(
              key: Key('h'),
              icon: Icons.storefront_outlined,
              title: 'Nearby',
              count: '18',
            ),
            const StarSphereIxStatusPill(key: Key('s'), label: 'Open'),
            const Align(
              alignment: AlignmentDirectional.centerStart,
              child: StarSphereIxBadge('New', key: Key('b')),
            ),
            StarSphereIxShowAllRow(
              key: const Key('all'),
              label: 'Show all (18)',
              onPressed: () {},
            ),
            const Align(
              alignment: AlignmentDirectional.centerStart,
              child: StarSphereIxImageTile(
                key: Key('t'),
                name: 'Bab',
                width: 64,
                height: 64,
              ),
            ),
            const StarSphereIxSkeletonRow(key: Key('sk')),
          ],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byType(StarSphereIxIconTile)),
      const Size(36, 36),
    );
    expect(tester.getSize(find.byType(StarSphereIxCountChip)).height, 24);
    expect(tester.getSize(fxKey('s')).height, greaterThanOrEqualTo(22));
    expect(tester.getSize(fxKey('b')).height, greaterThanOrEqualTo(23));
    expect(tester.getSize(fxKey('all')).height, 48);
    expect(tester.getSize(fxKey('t')), const Size(64, 64));
    // The fallback is the name's initial.
    expect(
      find.descendant(of: fxKey('t'), matching: find.text('B')),
      findsOneWidget,
    );
    expect(tester.getSize(fxKey('sk')).height, 64 + 24);
  });

  testWidgets('a list row: name and status on one line, fact icons from the '
      'typed value, the select is the primary pill, the link a quiet text '
      'action; an item without select among selectable ones is dimmed and '
      'has no actions', (tester) async {
    await tester.pumpWidget(
      _app(StarSphereCardsView(document: _doc(), onSelect: (_, _) {})),
    );
    expect(tester.takeException(), isNull);
    final row = fxKey('ix_item_a');
    // Rating: the star; duration: the clock; a plain fact: no icon.
    expect(
      find.descendant(of: row, matching: find.byIcon(Icons.star_rounded)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.byIcon(Icons.schedule_rounded)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.text('Delivery 1,000')),
      findsOneWidget,
    );
    // Name and status on the same line.
    final name = tester.getRect(find.text('Bab Baghdad'));
    final status = tester.getRect(find.text('Open'));
    expect(status.center.dy, closeTo(name.center.dy, 2));
    // Actions: the primary 44 px pill at the end, the link before it.
    final pick = tester.getRect(fxKey('ix_select_a_pick'));
    final link = tester.getRect(fxKey('ix_open_a_details'));
    // The pill is 44 (its tap target 48).
    expect(
      tester
          .getSize(
            find
                .descendant(
                  of: fxKey('ix_select_a_pick'),
                  matching: find.byType(Material),
                )
                .first,
          )
          .height,
      44,
    );
    expect(link.right, lessThanOrEqualTo(pick.left));
    expect(pick.top, greaterThan(name.bottom));
    // The closed item: dimmed, no actions.
    final dim = tester.widget<AnimatedOpacity>(
      find
          .ancestor(
            of: fxKey('ix_item_b'),
            matching: find.byType(AnimatedOpacity),
          )
          .first,
    );
    expect(dim.opacity, 0.5);
  });

  testWidgets('the chosen row is tinted and carries "Chosen"', (tester) async {
    await tester.pumpWidget(
      _app(
        StarSphereCardsView(
          document: _doc(),
          selected: const InteractionSelection(itemId: 'a', actionId: 'pick'),
        ),
      ),
    );
    expect(fxKey('ix_chosen_a'), findsOneWidget);
    expect(fxKey('ix_select_a_pick'), findsNothing);
  });

  testWidgets('a carousel: 200 px cards that run 16 past the end edge', (
    tester,
  ) async {
    final items = [
      for (final id in ['a', 'b', 'c'])
        {
          'id': id,
          'title': {'en': 'Item $id'},
        },
    ];
    await tester.pumpWidget(
      _app(
        StarSphereCardsView(
          document: _doc(layout: 'carousel', items: items),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(fxKey('ix_item_a')).width, 200);
    final carousel = tester.getRect(fxKey('ix_carousel'));
    final title = tester.getRect(fxKey('ix_cards_title'));
    // LTR: the carousel's end (right) runs 16 past the content's edge.
    expect(carousel.right, closeTo(800 - 16 + 16, 0.5));
    expect(carousel.left, closeTo(16, 0.5));
    expect(title.left, greaterThanOrEqualTo(16));
  });

  testWidgets('2× Arabic: nothing overflows in a 320 dp list, grid and '
      'carousel', (tester) async {
    tester.view
      ..physicalSize = const Size(320, 3000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final layout in ['list', 'grid', 'carousel']) {
      await tester.pumpWidget(
        _app(
          StarSphereCardsView(
            document: _doc(layout: layout),
            onSelect: (_, _) {},
          ),
          scale: 2,
          locale: const Locale('ar'),
        ),
      );
      expect(tester.takeException(), isNull, reason: layout);
    }
  });

  testWidgets('empty search names the query and clears it', (tester) async {
    var cleared = false;
    await tester.pumpWidget(
      _app(
        StarSphereIxEmptySearch(query: 'sushi', onClear: () => cleared = true),
      ),
    );
    expect(find.text('No results for “sushi”'), findsOneWidget);
    await tester.tap(fxKey('ix_filter_empty_clear'));
    expect(cleared, isTrue);
  });

  testWidgets('the add button is a checkbox to a screen reader', (
    tester,
  ) async {
    var value = false;
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, set) => StarSphereIxPickButton(
            key: const Key('p'),
            value: value,
            semanticLabel: 'Kebab',
            onChanged: (v) => set(() => value = v),
          ),
        ),
      ),
    );
    expect(tester.getSize(fxKey('p')), const Size(48, 48));
    await tester.tap(fxKey('p'));
    await tester.pump();
    expect(value, isTrue);
    expect(
      tester.getSemantics(fxKey('p')),
      matchesSemantics(
        label: 'Kebab',
        hasCheckedState: true,
        isChecked: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
  });

  testWidgets('2× at 320 dp: order line, totals and footer wrap or stack, '
      'never overflow', (tester) async {
    tester.view
      ..physicalSize = const Size(320, 2000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const big = InteractionMoney(amount: '1250000', currency: 'IQD');
    await tester.pumpWidget(
      _app(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const StarSphereIxOrderLine(
              name: 'Kebab with extra bread',
              quantity: '×2',
              detail: 'Large',
              amount: big,
              showImage: true,
            ),
            const StarSphereIxTotals(
              rows: [
                StarSphereIxTotalRow(
                  label: 'Subtotal',
                  value: StarSphereMoneyText(big),
                ),
                StarSphereIxTotalRow(
                  label: 'Discount',
                  value: StarSphereMoneyText(big),
                  discount: true,
                ),
              ],
              totalLabel: 'Total',
              total: StarSphereMoneyText(big),
            ),
            StarSphereIxFooter(
              totalLabel: 'Total',
              total: const StarSphereMoneyText(big),
              note: 'Paid on delivery',
              actions: [
                FilledButton(
                  onPressed: () {},
                  child: const Text('Confirm order'),
                ),
                FilledButton(onPressed: () {}, child: const Text('Cancel')),
              ],
            ),
          ],
        ),
        scale: 2,
        locale: const Locale('ar'),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
