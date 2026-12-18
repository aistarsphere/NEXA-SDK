import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_ix_kit.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_surface_motion.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_typed_value.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// A cards document (handoff §5.3): `list` (flat rows with one divider),
/// `grid` (two columns on phones) or `carousel` (horizontal tiles). Items
/// show image, title, subtitle, price, badges, facts, body and actions,
/// without per-item borders (design: "Item row & tile"). Cards are
/// information and choice only: they never approve anything.
class StarSphereCardsView extends StatelessWidget {
  const StarSphereCardsView({
    required this.document,
    this.selected,
    this.selectEnabled = true,
    this.sendingItemId,
    this.onSelect,
    this.onOpenUrl,
    this.maxItems,
    this.showTitle = true,
    this.ordinals = false,
    this.dense = false,
    this.readOnly = false,
    this.itemFilter,
    this.hideActions = false,
    this.viewOnlyLabel,
    this.viewOnlyReason,
    this.lazy = false,
    this.lazyShrinkWrap = false,
    this.horizontalTiles = false,
    this.itemNotice,
    this.showSelect = true,
    this.onInvoke,
    this.invokeEnabled = true,
    this.invokeBusy,
    this.invokeDisabledReason,
    this.picked,
    this.onTogglePick,
    this.pickEnabled = true,
    this.canPickMore = true,
    this.trailing,
    super.key,
  });

  final CardsDocument document;

  /// Shown after the last item, as part of the list (a long list scrolls
  /// to it): the pager of a paged list.
  final Widget? trailing;

  /// False: no `select` button is drawn (Draft 9: `select` is not in the
  /// view's `answerable`, so there is nothing to tap). A recorded choice
  /// keeps its mark.
  final bool showSelect;

  /// Draft 9 `invoke` actions (`interactions.cards/2`). Null (default):
  /// they are not drawn. The handler names only the item and the action;
  /// the platform owns what runs.
  final void Function(InteractionCardItem item, InteractionCardAction action)?
  onInvoke;

  /// Whether `invoke` buttons may be pressed now.
  final bool invokeEnabled;

  /// The `invoke` on its way: that button shows a spinner.
  final ({String itemId, String actionId})? invokeBusy;

  /// Why `invoke` is disabled (after a 429): the buttons' tooltip and
  /// semantics hint.
  final String? invokeDisabledReason;

  /// Draft 9 multi-selection (`selection.mode: multiple`): the picked item
  /// ids. Non-null draws a checkbox per selectable item instead of its
  /// `select` button; nothing is sent until the host's one submit control.
  final Set<String>? picked;

  /// Toggles an item of [picked].
  final void Function(InteractionCardItem item)? onTogglePick;

  /// Whether the checkboxes may be changed now.
  final bool pickEnabled;

  /// False once `max_selected` is reached: unpicked items cannot be added.
  final bool canPickMore;

  /// A long list in the surface: rows are built as they scroll into view
  /// (a [ListView.builder]); needs a bounded height. [lazyShrinkWrap]
  /// (Peek's two rows) sizes it to its rows instead of filling the space.
  /// The same scrollable in both, so the card keeps its state across
  /// detents. `list` layout only.
  final bool lazy;
  final bool lazyShrinkWrap;

  /// Every item as a horizontal tile, whatever the layout (design
  /// "Presentation decision": a carousel or ≤ 3 items in Peek).
  final bool horizontalTiles;

  /// A message about one item (a failed `select`): shown under that row
  /// or tile, or under the list when the item is not shown.
  final ({String itemId, Widget notice})? itemNotice;

  /// Shows only the items it accepts (the surface's local filter). Answers
  /// still carry the item's own id.
  final bool Function(InteractionCardItem item)? itemFilter;

  /// The recorded choice (`outcome.selected`): that item is marked and the
  /// other select buttons are disabled.
  final InteractionSelection? selected;

  /// Whether `select` buttons may be pressed now.
  final bool selectEnabled;

  /// The item whose `select` is on its way.
  final String? sendingItemId;

  final void Function(InteractionCardItem item, InteractionCardAction action)?
  onSelect;

  /// `open_url` actions (https only; the host restricted the URL host).
  final void Function(Uri url)? onOpenUrl;

  /// Show only the first items (Peek); null shows all.
  final int? maxItems;

  /// Show the document's title (off when a surface header carries it).
  final bool showTitle;

  /// Number the rows (1, 2, 3…) so a caller can say "the second" (voice).
  final bool ordinals;

  /// Peek: rows without their description, so two rows fit.
  final bool dense;

  /// View only (a voice call): rows without actions (design "Results during
  /// a call"); the platform would answer `select` with 409 anyway.
  final bool readOnly;

  /// Full content without any action button, in every layout (a read-only
  /// snapshot).
  final bool hideActions;

  /// A list shown where it cannot be answered (a call's list in the chat):
  /// each item's `select` actions become one disabled button with this
  /// label, whose tooltip and semantics say [viewOnlyReason]. Links still
  /// open.
  final String? viewOnlyLabel;
  final String? viewOnlyReason;

  ({String label, String reason})? get _viewOnly =>
      _viewOnlyOf(viewOnlyLabel, viewOnlyReason);

  @override
  Widget build(BuildContext context) {
    final loc = starSphereInteractionLocale(context);
    final d = document;
    final filter = itemFilter;
    final all = filter == null ? d.items : d.items.where(filter).toList();
    final shown = maxItems == null ? all : all.take(maxItems!).toList();
    final enabled = selectEnabled && selected == null;
    // An item without a `select` among items that have one cannot be
    // chosen (design: a closed place dims and loses its actions). Never
    // read from a status code or tone.
    final anySelectable =
        selected == null && picked == null && d.items.any(_selectable);
    bool closed(InteractionCardItem i) => anySelectable && !_selectable(i);
    final d9 = _Draft9(
      showSelect: showSelect,
      onInvoke: onInvoke,
      invokeEnabled: invokeEnabled,
      invokeBusy: invokeBusy,
      invokeDisabledReason: invokeDisabledReason,
      picked: selected == null ? picked : null,
      onTogglePick: onTogglePick,
      pickEnabled: pickEnabled,
      canPickMore: canPickMore,
    );
    Widget row(int n, InteractionCardItem i) => _ItemRow(
      item: i,
      locale: loc,
      ordinal: ordinals ? n + 1 : null,
      dense: dense,
      readOnly: readOnly,
      hideActions: hideActions,
      viewOnly: _viewOnly,
      chosen: selected?.itemIds.contains(i.id) ?? false,
      dimmed: selected != null && !selected!.itemIds.contains(i.id),
      closed: closed(i),
      selectEnabled: enabled,
      sending: sendingItemId == i.id,
      onSelect: onSelect,
      onOpenUrl: onOpenUrl,
      d9: d9,
    );
    Widget tile(InteractionCardItem i, {double? photoHeight}) => _ItemTile(
      item: i,
      locale: loc,
      photoHeight: photoHeight,
      closed: closed(i),
      hideActions: hideActions,
      viewOnly: _viewOnly,
      chosen: selected?.itemIds.contains(i.id) ?? false,
      selectEnabled: enabled,
      sending: sendingItemId == i.id,
      onSelect: onSelect,
      onOpenUrl: onOpenUrl,
      d9: d9,
    );
    final divider = Divider(
      height: 1,
      thickness: 1,
      color: StarSphereSkin.of(context).line,
    );
    final layout = horizontalTiles ? InteractionCardsLayout.carousel : d.layout;
    final note = itemNotice;
    // Design "Card header": icon tile, title, the count chip; a
    // multi-selection states its bounds under the title.
    Widget header() {
      final l10n = NexaLocalizations.of(context);
      String digits(int v) => starSphereDigits(context, '$v');
      final total = d.page?.total ?? d.items.length;
      final sel = d.selection;
      final min = sel?.minSelected;
      final max = sel?.maxSelected;
      final bounds = sel == null || !sel.isMultiple || max == null
          ? null
          : min != null && min > 0
          ? l10n.ixSelectRange(digits(min), digits(max))
          : l10n.ixSelectUpTo(digits(max));
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: StarSphereCardHeader(
          icon: switch (d.layout) {
            InteractionCardsLayout.grid => Icons.grid_view_rounded,
            InteractionCardsLayout.carousel => Icons.view_carousel_outlined,
            InteractionCardsLayout.list => Icons.format_list_bulleted_rounded,
          },
          title: d.title!.pick(loc),
          titleKey: const Key('ix_cards_title'),
          subtitle: bounds,
          subtitleKey: const Key('ix_cards_bounds'),
          count: digits(total),
          countSemantics: starSphereDigits(context, l10n.ixRefCount(total)),
        ),
      );
    }

    // Under its row in a list; under the whole list for tiles (too narrow
    // for the message and its retry) or a row that is not shown.
    final rows = layout == InteractionCardsLayout.list;
    final strayNotice =
        note != null && (!rows || !shown.any((i) => i.id == note.itemId))
        ? note.notice
        : null;
    Widget withNotice(InteractionCardItem i, Widget child) =>
        rows && note != null && note.itemId == i.id
        ? Column(
            key: Key('ix_item_notice_${i.id}'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [child, note.notice],
          )
        : child;
    if (lazy && layout == InteractionCardsLayout.list) {
      final list = ListView.builder(
        key: const Key('ix_lazy_list'),
        shrinkWrap: lazyShrinkWrap,
        physics: lazyShrinkWrap ? const NeverScrollableScrollPhysics() : null,
        padding: EdgeInsets.zero,
        itemCount:
            shown.length +
            (strayNotice != null ? 1 : 0) +
            (trailing != null ? 1 : 0),
        itemBuilder: (context, n) {
          if (n == shown.length && strayNotice != null) return strayNotice;
          if (n >= shown.length) return trailing;
          final i = shown[n];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [if (n > 0) divider, withNotice(i, row(n, i))],
          );
        },
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showTitle && d.title != null) header(),
          if (lazyShrinkWrap) list else Flexible(child: list),
        ],
      );
    }
    final Widget items = _items(
      context,
      layout,
      shown,
      row,
      tile,
      divider,
      withNotice,
    );
    // A grid in a bounded sheet (lazy): its tiles scroll, whatever comes
    // after the list (the selection bar) stays pinned under them.
    if (lazy && layout == InteractionCardsLayout.grid) {
      final scroll = SingleChildScrollView(
        key: const Key('ix_lazy_grid'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [items, ?strayNotice, ?trailing],
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showTitle && d.title != null) header(),
          if (lazyShrinkWrap) scroll else Flexible(child: scroll),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showTitle && d.title != null) header(),
        items,
        ?strayNotice,
        ?trailing,
      ],
    );
  }

  Widget _items(
    BuildContext context,
    InteractionCardsLayout layout,
    List<InteractionCardItem> shown,
    Widget Function(int, InteractionCardItem) row,
    Widget Function(InteractionCardItem, {double? photoHeight}) tile,
    Widget divider,
    Widget Function(InteractionCardItem, Widget) withNotice,
  ) => switch (layout) {
    InteractionCardsLayout.list => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (n, i) in shown.indexed) ...[
          if (n > 0) divider,
          withNotice(i, row(n, i)),
        ],
      ],
    ),
    InteractionCardsLayout.grid => LayoutBuilder(
      builder: (context, c) {
        final cols = c.maxWidth >= 600 ? 3 : 2;
        final rows = <Widget>[];
        for (var r = 0; r < shown.length; r += cols) {
          rows.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var k = 0; k < cols; k++) ...[
                      if (k > 0) const SizedBox(width: 10),
                      Expanded(
                        child: r + k < shown.length
                            ? tile(shown[r + k])
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }
        return Column(
          key: Key('ix_grid_$cols'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        );
      },
    ),
    // Design "Carousel card": 200 wide, 10 apart, photo 100; the row
    // runs 16 past the end edge (to the card's edge) to show there is
    // more.
    InteractionCardsLayout.carousel => _EndBleed(
      bleed: 16,
      child: SingleChildScrollView(
        key: const Key('ix_carousel'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsetsDirectional.only(end: 16),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (n, i) in shown.indexed) ...[
                if (n > 0) const SizedBox(width: 10),
                SizedBox(
                  width: 200,
                  // Peek's tiles keep the surface short.
                  child: tile(i, photoHeight: horizontalTiles ? 80 : 100),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  };
}

/// Whether [item] can be chosen (it carries a `select` action).
bool _selectable(InteractionCardItem item) =>
    item.actions.any((a) => a.kind == InteractionCardActionKind.select);

/// The item's badges (design "Badge": accent), at most [max].
Widget _badges(BuildContext context, List<LText> badges, String locale) => Wrap(
  spacing: 6,
  runSpacing: 4,
  children: [for (final b in badges) StarSphereIxBadge(b.pick(locale))],
);

class _Badges extends StatelessWidget {
  const _Badges({required this.badges, required this.locale, this.status});
  final List<LText> badges;
  final String locale;

  /// Draft 9 (`interactions.values/1`): the item's status pill, first.
  final InteractionStatus? status;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 4,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      if (status != null) StarSphereStatusChip(status!),
      for (final b in badges) StarSphereIxBadge(b.pick(locale)),
    ],
  );
}

/// "✓ Chosen" (design "Selected"): an ok-toned pill with a check, never
/// colour alone.
class _ChosenMark extends StatelessWidget {
  const _ChosenMark({required this.itemId});
  final String itemId;

  @override
  Widget build(BuildContext context) => StarSphereIxStatusPill(
    key: Key('ix_chosen_$itemId'),
    label: NexaLocalizations.of(context).ixChosen,
    tone: InteractionTone.positive,
    icon: Icons.check_rounded,
  );
}

/// The Draft 9 controls of an item (`interactions.cards/2`); the default
/// draws exactly the Draft 8 item.
final class _Draft9 {
  const _Draft9({
    this.showSelect = true,
    this.onInvoke,
    this.invokeEnabled = true,
    this.invokeBusy,
    this.invokeDisabledReason,
    this.picked,
    this.onTogglePick,
    this.pickEnabled = true,
    this.canPickMore = true,
  });

  static const none = _Draft9();

  final bool showSelect;
  final void Function(InteractionCardItem, InteractionCardAction)? onInvoke;
  final bool invokeEnabled;
  final ({String itemId, String actionId})? invokeBusy;
  final String? invokeDisabledReason;
  final Set<String>? picked;
  final void Function(InteractionCardItem)? onTogglePick;
  final bool pickEnabled;
  final bool canPickMore;

  bool get multi => picked != null;

  bool isPicked(InteractionCardItem i) => picked?.contains(i.id) ?? false;

  bool isBusy(InteractionCardItem item, InteractionCardAction a) =>
      invokeBusy?.itemId == item.id && invokeBusy?.actionId == a.id;

  /// The pick control of a selectable item of a multi-selection, or null:
  /// a row's round mark or a tile's add button.
  Widget? pickBox(
    InteractionCardItem i,
    String title, {
    StarSphereIxPickLook look = StarSphereIxPickLook.mark,
  }) {
    final set = picked;
    if (set == null || !_selectable(i)) return null;
    final on = set.contains(i.id);
    return StarSphereIxPickButton(
      key: Key('ix_pick_${i.id}'),
      value: on,
      semanticLabel: title,
      look: look,
      onChanged: pickEnabled && (on || canPickMore) && onTogglePick != null
          ? (_) => onTogglePick!(i)
          : null,
    );
  }
}

/// The item's status pill where `interactions.values/1` is drawn.
InteractionStatus? _status(BuildContext context, InteractionCardItem i) =>
    StarSphereTypedValuesScope.of(context) ? i.status : null;

/// The item's price (design "Money"): with its struck-through original
/// price where `interactions.values/1` is drawn.
Widget _price(
  BuildContext context,
  InteractionCardItem i, {
  double size = 15,
}) => StarSphereIxMoney(
  i.price!,
  original: StarSphereTypedValuesScope.of(context) ? i.originalPrice : null,
  size: size,
);

({String label, String reason})? _viewOnlyOf(String? label, String? reason) =>
    label == null ? null : (label: label, reason: reason ?? label);

/// The actions of an item, sorted for the design's actions row: the
/// [primary] (its first `select`, or the view-only button standing for
/// every `select`: null entry), the [quiet] text actions after it (one at
/// most) and the [menu] (⋯) with the rest.
({
  bool hasPrimary,
  InteractionCardAction? primary,
  List<InteractionCardAction> quiet,
  List<InteractionCardAction?> menu,
})
_sortActions(
  InteractionCardItem item,
  ({String label, String reason})? viewOnly,
  _Draft9 d9,
) {
  // null = the one view-only button standing for every `select`.
  final entries = <InteractionCardAction?>[];
  var viewOnlyShown = false;
  for (final a in item.actions) {
    switch (a.kind) {
      case InteractionCardActionKind.invoke:
        // Drawn only where the host handles it (Draft 9, answerable).
        if (d9.onInvoke == null) continue;
      case InteractionCardActionKind.select:
        // A multi-selection picks with its own control; a list whose
        // `select` is not answerable has no button for it.
        if (d9.multi || !d9.showSelect) continue;
        if (viewOnly != null) {
          if (!viewOnlyShown) entries.add(null);
          viewOnlyShown = true;
          continue;
        }
      case InteractionCardActionKind.openUrl:
        break;
    }
    entries.add(a);
  }
  final pi = entries.indexWhere(
    (a) => a == null || a.kind == InteractionCardActionKind.select,
  );
  final rest = [
    for (final (n, a) in entries.indexed)
      if (n != pi) a,
  ];
  return (
    hasPrimary: pi >= 0,
    primary: pi >= 0 ? entries[pi] : null,
    quiet: [for (final a in rest.take(1)) a!],
    menu: rest.skip(1).toList(),
  );
}

Widget _viewOnlyButton(
  BuildContext context,
  InteractionCardItem item,
  ({String label, String reason}) viewOnly,
) => Tooltip(
  message: viewOnly.reason,
  child: Semantics(
    label: viewOnly.reason,
    child: FilledButton(
      key: Key('ix_view_only_${item.id}'),
      style: starSphereIxSecondaryStyle(context, footer: false),
      onPressed: null,
      child: Text(viewOnly.label),
    ),
  ),
);

/// An https link the host may open, or null.
Uri? _httpsUrl(InteractionCardAction a) {
  final uri = Uri.tryParse(a.url ?? '');
  return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty
      ? uri
      : null;
}

Widget _spinner(String name, Color color) => SizedBox.square(
  dimension: 16,
  child: CircularProgressIndicator(
    strokeWidth: 1.8,
    color: color,
    semanticsLabel: name,
  ),
);

/// One action button. [primary]: the accent pill (44, `--acG` in Glass);
/// otherwise the quiet `--acI` text action. Both are [FilledButton]s (the
/// quiet one without a fill) so every action answers the same way.
Widget _action(
  BuildContext context, {
  required InteractionCardItem item,
  required InteractionCardAction a,
  required String locale,
  required bool primary,
  required bool selectEnabled,
  required bool sending,
  required void Function(InteractionCardItem, InteractionCardAction)? onSelect,
  required void Function(Uri url)? onOpenUrl,
  _Draft9 d9 = _Draft9.none,
}) {
  final skin = StarSphereSkin.of(context);
  final name = a.label.pick(locale);
  final label = StarSphereBidiText(name);
  // Design "List row" (List.html): the row's pill is 44 tall, padding
  // 0 16, 14 / 700.
  final style = primary
      ? starSphereIxPrimaryStyle(context, footer: false).copyWith(
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 16),
          ),
          textStyle: WidgetStatePropertyAll(
            starSphereIxText(context, 14, FontWeight.w700, skin.onAccent),
          ),
          tapTargetSize: MaterialTapTargetSize.padded,
        )
      : FilledButton.styleFrom(
          backgroundColor: Colors.transparent,
          disabledBackgroundColor: Colors.transparent,
          foregroundColor: skin.accentInk,
          disabledForegroundColor: skin.muted,
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          shape: const StadiumBorder(),
          elevation: 0,
          textStyle: starSphereIxText(
            context,
            14,
            FontWeight.w700,
            skin.accentInk,
          ),
        );
  final spin = primary ? skin.onAccent : skin.accentInk;
  switch (a.kind) {
    case InteractionCardActionKind.invoke:
      // Draft 9 (`interactions.cards/2`): the platform runs the provider's
      // read; only the item and the action are named.
      final busy = d9.isBusy(item, a);
      final on = d9.invokeEnabled && !busy && d9.onInvoke != null;
      final reason = d9.invokeDisabledReason;
      final button = FilledButton(
        key: Key('ix_invoke_${item.id}_${a.id}'),
        style: style,
        onPressed: on ? () => d9.onInvoke!(item, a) : null,
        child: busy ? _spinner(name, spin) : label,
      );
      return reason == null || on || busy
          ? button
          : Tooltip(
              message: reason,
              child: Semantics(hint: reason, child: button),
            );
    case InteractionCardActionKind.select:
      return FilledButton(
        key: Key('ix_select_${item.id}_${a.id}'),
        style: style,
        onPressed: selectEnabled && !sending && onSelect != null
            ? () => onSelect(item, a)
            : null,
        // Sending: the spinner keeps the button's name.
        child: sending ? _spinner(name, spin) : label,
      );
    case InteractionCardActionKind.openUrl:
      final uri = _httpsUrl(a);
      return FilledButton.icon(
        key: Key('ix_open_${item.id}_${a.id}'),
        style: style,
        onPressed: uri != null && onOpenUrl != null
            ? () => onOpenUrl(uri)
            : null,
        icon: const Icon(Icons.north_east_rounded, size: 16),
        label: label,
      );
  }
}

/// The actions row of [item] (design "List row"): the quiet text action,
/// the ⋯ menu for any further ones, then the primary pill at the end
/// edge. Empty when there is nothing to draw.
List<Widget> _actionWidgets(
  BuildContext context, {
  required InteractionCardItem item,
  required ({String label, String reason})? viewOnly,
  required String locale,
  required bool selectEnabled,
  required bool sending,
  required void Function(InteractionCardItem, InteractionCardAction)? onSelect,
  required void Function(Uri url)? onOpenUrl,
  _Draft9 d9 = _Draft9.none,
  bool withPrimary = true,
}) {
  final sorted = _sortActions(item, viewOnly, d9);
  Widget one(InteractionCardAction a, {required bool primary}) => _action(
    context,
    item: item,
    a: a,
    locale: locale,
    primary: primary,
    selectEnabled: selectEnabled,
    sending: sending,
    onSelect: onSelect,
    onOpenUrl: onOpenUrl,
    d9: d9,
  );
  return [
    if (sorted.menu.isNotEmpty)
      _OverflowMenu(
        item: item,
        actions: sorted.menu,
        viewOnly: viewOnly,
        locale: locale,
        selectEnabled: selectEnabled && !sending,
        onSelect: onSelect,
        onOpenUrl: onOpenUrl,
        d9: d9,
      ),
    for (final a in sorted.quiet) one(a, primary: false),
    if (withPrimary && sorted.hasPrimary)
      if (sorted.primary == null)
        _viewOnlyButton(context, item, viewOnly!)
      else
        one(sorted.primary!, primary: true),
  ];
}

/// "⋯": the item's actions after the primary and the first quiet one.
/// Each keeps its key (`ix_select_*` / `ix_open_*` / `ix_invoke_*`); a
/// link shows ↗.
class _OverflowMenu extends StatelessWidget {
  const _OverflowMenu({
    required this.item,
    required this.actions,
    required this.viewOnly,
    required this.locale,
    required this.selectEnabled,
    required this.onSelect,
    required this.onOpenUrl,
    this.d9 = _Draft9.none,
  });

  final InteractionCardItem item;
  final _Draft9 d9;

  /// The actions in the menu (null: the view-only button).
  final List<InteractionCardAction?> actions;
  final ({String label, String reason})? viewOnly;
  final String locale;
  final bool selectEnabled;
  final void Function(InteractionCardItem, InteractionCardAction)? onSelect;
  final void Function(Uri url)? onOpenUrl;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    return PopupMenuButton<VoidCallback>(
      key: Key('ix_more_${item.id}'),
      tooltip: l10n.ixMoreActions,
      iconColor: skin.accentInk,
      // An `invoke` of the menu on its way: the spinner is on the menu.
      icon: actions.any((a) => a != null && d9.isBusy(item, a))
          ? const SizedBox.square(
              key: Key('ix_more_busy'),
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 1.6),
            )
          : const Icon(Icons.more_horiz_rounded, size: 20),
      padding: EdgeInsets.zero,
      onSelected: (f) => f(),
      itemBuilder: (context) => [
        for (final a in actions)
          if (a == null)
            PopupMenuItem<VoidCallback>(
              key: Key('ix_view_only_${item.id}'),
              enabled: false,
              child: Text(viewOnly!.reason),
            )
          else if (a.kind == InteractionCardActionKind.select)
            PopupMenuItem<VoidCallback>(
              key: Key('ix_select_${item.id}_${a.id}'),
              enabled: selectEnabled && onSelect != null,
              value: () => onSelect?.call(item, a),
              child: StarSphereBidiText(a.label.pick(locale)),
            )
          else if (a.kind == InteractionCardActionKind.invoke)
            PopupMenuItem<VoidCallback>(
              key: Key('ix_invoke_${item.id}_${a.id}'),
              enabled:
                  d9.invokeEnabled &&
                  d9.onInvoke != null &&
                  !d9.isBusy(item, a),
              value: () => d9.onInvoke?.call(item, a),
              child: StarSphereBidiText(a.label.pick(locale)),
            )
          else
            PopupMenuItem<VoidCallback>(
              key: Key('ix_open_${item.id}_${a.id}'),
              enabled: _httpsUrl(a) != null && onOpenUrl != null,
              value: () {
                final uri = _httpsUrl(a);
                if (uri != null) onOpenUrl?.call(uri);
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: StarSphereBidiText(a.label.pick(locale))),
                  const SizedBox(width: 8),
                  const Icon(Icons.north_east_rounded, size: 16),
                ],
              ),
            ),
      ],
    );
  }
}

/// A list row (design "List row"): padding 12 0; a 64 px image (radius
/// 16; the initial on a tinted tile when it has none, dropped from a
/// title-only row), gap 12; the name 15.5 / 700 with its status pill on
/// the same line, the subtitle 13 `--mut`, the price, one fact line
/// (rating, time, …), the badges; then the actions row at the end edge
/// (the quiet text action, the primary pill). Text blocks are 3 apart.
///
/// The chosen row (and a picked one) is tinted `--acS` and its actions
/// become "✓ Chosen". After a choice the other rows dim (in the chat they
/// also lose their actions); an item that cannot be chosen while the
/// others can ([closed]) dims and has no actions. [dense] (Peek) drops
/// the body. [readOnly] (a voice call) drops the actions; [ordinal]
/// numbers the row ("1 ·") so the caller can say it. With very large text
/// the image moves above the text and the actions take the full width.
class _ItemRow extends StatelessWidget {
  const _ItemRow({
    required this.item,
    required this.locale,
    required this.chosen,
    required this.selectEnabled,
    required this.sending,
    this.ordinal,
    this.dense = false,
    this.readOnly = false,
    this.hideActions = false,
    this.viewOnly,
    this.onSelect,
    this.onOpenUrl,
    this.d9 = _Draft9.none,
    this.factLines = 1,
    this.dimmed = false,
    this.closed = false,
  });

  /// Another row of the list was chosen: this one steps back.
  final bool dimmed;

  /// This item cannot be chosen while the others can (design: closed
  /// places dim and lose their actions).
  final bool closed;

  final InteractionCardItem item;
  final _Draft9 d9;

  /// Kept for the detail's sub-items; facts always wrap now.
  final int factLines;
  final String locale;
  final bool hideActions;
  final ({String label, String reason})? viewOnly;
  final int? ordinal;
  final bool chosen;
  final bool selectEnabled;
  final bool sending;
  final bool dense;
  final bool readOnly;
  final void Function(InteractionCardItem, InteractionCardAction)? onSelect;
  final void Function(Uri url)? onOpenUrl;

  @override
  Widget build(BuildContext context) {
    final style = StarSphereInteractionTheme.of(context);
    final skin = StarSphereSkin.of(context);
    final compact = StarSphereInlineCardScope.of(context);
    final reduce = StarSphereMotion.reduce(context);
    // Very large text (design "2× text"): the image moves above, the
    // actions take the full width. Peek keeps its compact rows.
    final big = !dense && MediaQuery.textScalerOf(context).scale(10) > 16;
    final i = item;
    final title = i.title.pick(locale);
    final status = _status(context, i);
    final facts = [for (final f in i.facts) starSphereIxFactChip(context, f)];
    final rich =
        i.image != null ||
        i.subtitle != null ||
        i.price != null ||
        facts.isNotEmpty ||
        status != null ||
        i.badges.isNotEmpty;
    final pick = readOnly || hideActions ? null : d9.pickBox(i, title);
    final picked = d9.isPicked(i);
    // A closed item has no `select`; its other actions (a link) stay.
    final actions = chosen || readOnly || hideActions
        ? const <Widget>[]
        : (dimmed && compact)
        ? const <Widget>[]
        : _actionWidgets(
            context,
            item: i,
            viewOnly: viewOnly,
            locale: locale,
            selectEnabled: selectEnabled,
            sending: sending,
            onSelect: onSelect,
            onOpenUrl: onOpenUrl,
            d9: d9,
          );
    final muted = starSphereIxText(
      context,
      13,
      FontWeight.w400,
      skin.muted,
      height: 19,
    );
    final n = ordinal;
    final nameLine = Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (n != null)
              // "1 ·": the number the caller can say (host digits).
              DefaultTextStyle.merge(
                key: Key('ix_ordinal_$n'),
                style: starSphereIxText(
                  context,
                  15.5,
                  FontWeight.w700,
                  skin.muted,
                  height: 22,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      starSphereDigits(context, '$n'),
                      textDirection: TextDirection.ltr,
                    ),
                    const ExcludeSemantics(child: Text(' · ')),
                  ],
                ),
              ),
            Flexible(
              child: StarSphereBidiText(
                title,
                // Never clipped at a large text size; Peek keeps its rows.
                maxLines: dense ? 1 : (big ? null : 2),
                overflow: dense || !big ? TextOverflow.ellipsis : null,
                style: starSphereIxText(
                  context,
                  15.5,
                  FontWeight.w700,
                  skin.ink,
                  height: 22,
                ),
              ),
            ),
          ],
        ),
        ?(status == null ? null : StarSphereStatusChip(status)),
      ],
    );
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        nameLine,
        if (i.subtitle != null) ...[
          const SizedBox(height: 3),
          StarSphereBidiText(
            i.subtitle!.pick(locale),
            maxLines: big ? null : (dense ? 1 : 2),
            overflow: big ? null : TextOverflow.ellipsis,
            style: muted,
          ),
        ],
        // Peek (dense): the price, the facts and the badges share one
        // line, clipped at its end (never drawn over the action), so two
        // rows fit.
        if (dense &&
            (i.price != null || facts.isNotEmpty || i.badges.isNotEmpty)) ...[
          const SizedBox(height: 3),
          ClipRect(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              child: Row(
                children: [
                  for (final (k, w) in [
                    if (i.price != null) _price(context, i, size: 14),
                    ...facts,
                    for (final b in i.badges.take(2))
                      StarSphereIxBadge(b.pick(locale)),
                  ].indexed) ...[if (k > 0) const SizedBox(width: 12), w],
                ],
              ),
            ),
          ),
        ],
        if (!dense && i.price != null) ...[
          const SizedBox(height: 3),
          _price(context, i),
        ],
        if (!dense && facts.isNotEmpty) ...[
          const SizedBox(height: 3),
          StarSphereIxFactLine(children: facts),
        ],
        if (!dense && i.badges.isNotEmpty) ...[
          const SizedBox(height: 5),
          _badges(context, i.badges.take(4).toList(), locale),
        ],
        if (i.body != null && !dense && !readOnly) ...[
          const SizedBox(height: 3),
          StarSphereBidiText(
            i.body!.pick(locale),
            style: muted,
            maxLines: big ? null : 2,
            overflow: big ? null : TextOverflow.ellipsis,
          ),
        ],
      ],
    );
    // Peek keeps two rows on screen: a smaller tile there.
    final thumbSize = dense ? 56.0 : style.rowThumbSize;
    final thumb = rich
        ? StarSphereIxImageTile(
            image: i.image,
            name: title,
            width: big ? null : thumbSize,
            height: thumbSize,
            radius: 16,
          )
        : null;
    final Widget? end = chosen
        ? _ChosenMark(itemId: i.id)
        : actions.isEmpty
        ? null
        : big
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (k, a) in actions.reversed.indexed) ...[
                if (k > 0) const SizedBox(height: 8),
                a,
              ],
            ],
          )
        : Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: actions,
          );
    // Peek (dense): two rows must fit, so the actions stay beside the
    // text at the end of the row instead of under it.
    // At a large text size there is no room beside it: under the text.
    final beside =
        dense &&
        end != null &&
        MediaQuery.textScalerOf(context).scale(10) <= 13;
    final Widget top = big
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (thumb != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: SizedBox(width: thumbSize, child: thumb),
                ),
              if (thumb != null) const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (pick != null) ...[pick, const SizedBox(width: 4)],
                  Expanded(child: text),
                ],
              ),
            ],
          )
        : Row(
            crossAxisAlignment: pick != null && !rich
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              if (pick != null) ...[pick, const SizedBox(width: 4)],
              if (thumb != null) ...[thumb, const SizedBox(width: 12)],
              Expanded(child: text),
              if (beside) ...[
                const SizedBox(width: 8),
                if (chosen)
                  end
                else
                  Row(mainAxisSize: MainAxisSize.min, children: actions),
              ],
            ],
          );
    final tinted = chosen || picked;
    final row = Stack(
      key: Key('ix_item_${i.id}'),
      clipBehavior: Clip.none,
      children: [
        // The selection tint reaches a little past the text on both
        // sides, without moving it (design "Select a row": --acS, 120 ms).
        PositionedDirectional(
          top: 2,
          bottom: 2,
          start: -8,
          end: -8,
          child: IgnorePointer(
            child: AnimatedContainer(
              duration: reduce
                  ? StarSphereMotion.reduced
                  : StarSphereIxMotion.tint,
              decoration: BoxDecoration(
                color: tinted
                    ? skin.accentSoft
                    : skin.accentSoft.withValues(alpha: 0),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(vertical: dense ? 10 : 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              top,
              if (end != null && !beside) ...[
                const SizedBox(height: 8),
                if (big)
                  end
                else
                  Align(alignment: AlignmentDirectional.centerEnd, child: end),
              ],
            ],
          ),
        ),
      ],
    );
    final dim = closed || (dimmed && compact);
    return AnimatedOpacity(
      opacity: dim ? 0.5 : 1,
      duration: reduce ? StarSphereMotion.reduced : StarSphereIxMotion.tint,
      child: row,
    );
  }
}

/// A grid / carousel tile (design "Grid tile", "Carousel card"): radius
/// 18 on `--sf2`, padding 8, gap 8; the photo (96 tall, 100 in a
/// carousel; radius 12; the initial on a tinted tile without one) with
/// one badge over its start corner, the name 14.5 / 700 and the
/// description 12.5 `--mut`, then the price 14 / 700 (with the old one
/// struck) and the 44 px round add button at the end. A picked or chosen
/// tile wears a 2 px `--acL` ring and its button turns into an `--ok`
/// check.
class _ItemTile extends StatelessWidget {
  const _ItemTile({
    required this.item,
    required this.locale,
    required this.chosen,
    required this.selectEnabled,
    required this.sending,
    this.hideActions = false,
    this.viewOnly,
    this.onSelect,
    this.onOpenUrl,
    this.d9 = _Draft9.none,
    this.photoHeight,
    this.closed = false,
  });

  final InteractionCardItem item;
  final _Draft9 d9;
  final String locale;
  final bool hideActions;
  final ({String label, String reason})? viewOnly;
  final bool chosen;
  final bool selectEnabled;
  final bool sending;
  final void Function(InteractionCardItem, InteractionCardAction)? onSelect;
  final void Function(Uri url)? onOpenUrl;
  final double? photoHeight;
  final bool closed;

  @override
  Widget build(BuildContext context) {
    final style = StarSphereInteractionTheme.of(context);
    final skin = StarSphereSkin.of(context);
    final reduce = StarSphereMotion.reduce(context);
    final i = item;
    final title = i.title.pick(locale);
    final status = _status(context, i);
    final picked = d9.isPicked(i);
    final on = chosen || picked;
    final pick = hideActions
        ? null
        : d9.pickBox(i, title, look: StarSphereIxPickLook.add);
    final sorted = _sortActions(i, viewOnly, d9);
    final showActions = !hideActions && !(chosen && d9.multi);
    // The tile's own button: the add button of a multi-selection, the
    // check of a chosen item, or the item's `select` as a round "+".
    Widget? button;
    if (pick != null) {
      button = pick;
    } else if (chosen) {
      button = Semantics(
        key: Key('ix_chosen_${i.id}'),
        label: NexaLocalizations.of(context).ixChosen,
        excludeSemantics: true,
        child: SizedBox.square(
          dimension: 48,
          child: Center(
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: skin.ok, shape: BoxShape.circle),
              child: Icon(Icons.check_rounded, size: 22, color: skin.bg),
            ),
          ),
        ),
      );
    } else if (showActions && sorted.hasPrimary && sorted.primary != null) {
      final a = sorted.primary!;
      final name = a.label.pick(locale);
      button = Tooltip(
        message: name,
        child: FilledButton(
          key: Key('ix_select_${i.id}_${a.id}'),
          style: starSpherePrimaryStyle(skin).merge(
            FilledButton.styleFrom(
              fixedSize: const Size(44, 44),
              minimumSize: const Size(44, 44),
              padding: EdgeInsets.zero,
              shape: const CircleBorder(),
              elevation: 0,
            ),
          ),
          onPressed: selectEnabled && !sending && onSelect != null
              ? () => onSelect!(i, a)
              : null,
          child: sending
              ? _spinner(name, skin.onAccent)
              : Semantics(
                  label: name,
                  excludeSemantics: true,
                  child: const Icon(Icons.add_rounded, size: 22),
                ),
        ),
      );
    }
    final others = showActions
        ? _actionWidgets(
            context,
            item: i,
            viewOnly: viewOnly,
            locale: locale,
            selectEnabled: selectEnabled,
            sending: sending,
            onSelect: onSelect,
            onOpenUrl: onOpenUrl,
            d9: d9,
            // The `select` is the round button; a view-only list keeps
            // its disabled button here.
            withPrimary: sorted.hasPrimary && sorted.primary == null,
          )
        : const <Widget>[];
    // One badge over the photo's start corner: the status, else the
    // first badge (design "Grid tile").
    final Widget? overlay = status != null
        ? StarSphereStatusChip(status)
        : i.badges.isNotEmpty
        ? StarSphereIxBadge(i.badges.first.pick(locale))
        : null;
    final muted = starSphereIxText(
      context,
      12.5,
      FontWeight.w400,
      skin.muted,
      height: 18,
    );
    final tile = AnimatedContainer(
      key: Key('ix_item_${i.id}'),
      duration: reduce ? StarSphereMotion.reduced : StarSphereIxMotion.tint,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: skin.surface2,
        borderRadius: BorderRadius.circular(18),
      ),
      // The ring is drawn over the tile: it never moves the content.
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: on ? skin.accentLine : skin.accentLine.withValues(alpha: 0),
          width: 2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            children: [
              StarSphereIxImageTile(
                image: i.image,
                name: title,
                height: photoHeight ?? style.tileImageHeight,
                radius: 12,
              ),
              if (overlay != null)
                PositionedDirectional(
                  top: 6,
                  start: 6,
                  end: 6,
                  child: Align(
                    alignment: AlignmentDirectional.topStart,
                    child: overlay,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                StarSphereBidiText(
                  title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: starSphereIxText(
                    context,
                    14.5,
                    FontWeight.w700,
                    skin.ink,
                    height: 20,
                  ),
                ),
                if (i.subtitle != null) ...[
                  const SizedBox(height: 2),
                  StarSphereBidiText(
                    i.subtitle!.pick(locale),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: muted,
                  ),
                ],
                if (i.facts.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  StarSphereIxFactLine(
                    children: [
                      for (final f in i.facts.take(3))
                        starSphereIxFactChip(context, f),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (i.price != null || button != null) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(4, 0, 0, 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: i.price == null
                        ? const SizedBox.shrink()
                        : _price(context, i, size: 14),
                  ),
                  ?button,
                ],
              ),
            ),
          ],
          // A tile is narrow: its other actions get their own line.
          if (others.isNotEmpty)
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              runSpacing: 4,
              children: others,
            ),
        ],
      ),
    );
    return AnimatedOpacity(
      opacity: closed ? 0.5 : 1,
      duration: reduce ? StarSphereMotion.reduced : StarSphereIxMotion.tint,
      child: tile,
    );
  }
}

/// Lays its child out wider than itself by [bleed] at the end edge (a
/// carousel that runs off the card's edge, design "Carousel card": it
/// bleeds 16 past the end edge so the user sees there is more).
class _EndBleed extends SingleChildRenderObjectWidget {
  const _EndBleed({required this.bleed, required super.child});

  final double bleed;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEndBleed(bleed, Directionality.of(context));

  @override
  void updateRenderObject(BuildContext context, _RenderEndBleed r) => r
    ..bleed = bleed
    ..direction = Directionality.of(context);
}

class _RenderEndBleed extends RenderProxyBox {
  _RenderEndBleed(this._bleed, this._direction);

  double _bleed;
  set bleed(double v) {
    if (v == _bleed) return;
    _bleed = v;
    markNeedsLayout();
  }

  TextDirection _direction;
  set direction(TextDirection v) {
    if (v == _direction) return;
    _direction = v;
    markNeedsPaint();
  }

  Offset get _shift =>
      _direction == TextDirection.rtl ? Offset(-_bleed, 0) : Offset.zero;

  @override
  void performLayout() {
    final c = child!;
    final w = constraints.maxWidth;
    c.layout(
      BoxConstraints(
        minWidth: w.isFinite ? w + _bleed : 0,
        maxWidth: w.isFinite ? w + _bleed : double.infinity,
        maxHeight: constraints.maxHeight,
      ),
      parentUsesSize: true,
    );
    size = constraints.constrain(
      Size(w.isFinite ? w : c.size.width, c.size.height),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      context.paintChild(child!, offset + _shift);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(
        offset: _shift,
        position: position,
        hitTest: (r, p) => child!.hitTest(r, position: p),
      );

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.translateByDouble(_shift.dx, _shift.dy, 0, 1);

  @override
  Rect? describeApproximatePaintClip(RenderObject child) => null;

  @override
  Rect get paintBounds => (_shift & Size(size.width + _bleed, size.height));
}

/// The design's `--acS`: a soft accent fill (tonal actions, badges, kind
/// badges) derived from the host's primary colour.
Color starSphereAccentSoft(BuildContext context) =>
    StarSphereSkin.of(context).accentSoft;

/// The design's `--acI`: accent ink on [starSphereAccentSoft].
Color starSphereAccentInk(BuildContext context) =>
    StarSphereSkin.of(context).accentInk;

/// One item as a list row without actions: the sub-items of a detail's
/// section (contract §15.2: items without actions).
class StarSphereCardItemRow extends StatelessWidget {
  const StarSphereCardItemRow(this.item, {super.key});

  final InteractionCardItem item;

  @override
  Widget build(BuildContext context) => _ItemRow(
    item: item,
    locale: starSphereInteractionLocale(context),
    chosen: false,
    selectEnabled: false,
    sending: false,
    hideActions: true,
    factLines: 3,
  );
}

/// An item's or a detail's chips: its status (where
/// `interactions.values/1` is drawn) and its badges.
class StarSphereItemBadges extends StatelessWidget {
  const StarSphereItemBadges({this.badges = const [], this.status, super.key});

  final List<LText> badges;
  final InteractionStatus? status;

  @override
  Widget build(BuildContext context) => _Badges(
    badges: badges,
    locale: starSphereInteractionLocale(context),
    status: StarSphereTypedValuesScope.of(context) ? status : null,
  );
}
