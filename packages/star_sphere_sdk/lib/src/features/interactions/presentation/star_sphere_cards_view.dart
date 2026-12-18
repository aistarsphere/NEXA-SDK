import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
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
      selectEnabled: enabled,
      sending: sendingItemId == i.id,
      onSelect: onSelect,
      onOpenUrl: onOpenUrl,
      d9: d9,
    );
    Widget tile(InteractionCardItem i) => _ItemTile(
      item: i,
      locale: loc,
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
    // Design "Card header": icon tile, title, the count under it.
    Widget header() => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: StarSphereCardHeader(
        icon: switch (d.layout) {
          InteractionCardsLayout.grid => Icons.grid_view_rounded,
          InteractionCardsLayout.carousel => Icons.view_carousel_outlined,
          InteractionCardsLayout.list => Icons.format_list_bulleted_rounded,
        },
        title: d.title!.pick(loc),
        titleKey: const Key('ix_cards_title'),
        subtitle: starSphereDigits(
          context,
          NexaLocalizations.of(
            context,
          ).ixRefCount(d.page?.total ?? d.items.length),
        ),
      ),
    );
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
    final Widget items = switch (layout) {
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
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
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
            );
          }
          return Column(
            key: Key('ix_grid_$cols'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rows,
          );
        },
      ),
      InteractionCardsLayout.carousel => SingleChildScrollView(
        key: const Key('ix_carousel'),
        scrollDirection: Axis.horizontal,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (n, i) in shown.indexed) ...[
              if (n > 0) const SizedBox(width: 10),
              SizedBox(width: 148, child: tile(i)),
            ],
          ],
        ),
      ),
    };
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
}

/// The item's picture, or its initial on a tonal square.
class _Thumb extends StatelessWidget {
  const _Thumb({
    required this.item,
    required this.locale,
    required this.width,
    required this.height,
  });

  final InteractionCardItem item;
  final String locale;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final image = item.image;
    final compact = StarSphereInlineCardScope.of(context);
    final radius = compact || height <= 48 ? 12.0 : 14.0;
    if (image != null) {
      return StarSphereInteractionImage(
        image,
        width: width,
        height: height,
        borderRadius: radius,
      );
    }
    // No picture is ever invented: the item's initial on a tile. In the
    // chat a quiet surface2 tile in muted ink (design "Item row"); in the
    // surface an accent-soft tile in accent ink (design "Result states").
    final skin = StarSphereSkin.of(context);
    final title = item.title.pick(locale).trim();
    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: compact ? skin.surface2 : skin.accentSoft,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: ExcludeSemantics(
        child: Text(
          title.isEmpty ? '•' : title.characters.first,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontSize: height <= 48 ? 16 : 18,
            color: compact ? skin.muted : skin.accentInk,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _Badges extends StatelessWidget {
  const _Badges({required this.badges, required this.locale, this.status});
  final List<LText> badges;
  final String locale;

  /// Draft 9 (`interactions.values/1`): the item's status chip, first.
  final InteractionStatus? status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (status != null) StarSphereStatusChip(status!),
        for (final b in badges)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: starSphereAccentSoft(context),
              borderRadius: BorderRadius.circular(999),
            ),
            child: StarSphereBidiText(
              b.pick(locale),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 12,
                height: 17 / 12,
                color: starSphereAccentInk(context),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }
}

class _ChosenMark extends StatelessWidget {
  const _ChosenMark({required this.itemId});
  final String itemId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final skin = StarSphereSkin.of(context);
    final compact = StarSphereInlineCardScope.of(context);
    // Design "Selected": a success pill with ✓ (never colour alone); in
    // the surface it is as tall as the action it replaces.
    return Container(
      key: Key('ix_chosen_$itemId'),
      constraints: BoxConstraints(minHeight: compact ? 0 : 36),
      padding: compact
          ? const EdgeInsetsDirectional.fromSTEB(8, 3, 10, 3)
          : const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: skin.okSoft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(Icons.check_rounded, size: compact ? 14 : 16, color: skin.ok),
          SizedBox(width: compact ? 5 : 4),
          Flexible(
            child: Text(
              NexaLocalizations.of(context).ixChosen,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: compact ? 12 : 14,
                height: compact ? 17 / 12 : 18 / 14,
                color: skin.ok,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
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

  bool isBusy(InteractionCardItem item, InteractionCardAction a) =>
      invokeBusy?.itemId == item.id && invokeBusy?.actionId == a.id;

  /// The checkbox of a selectable item of a multi-selection, or null.
  Widget? pickBox(InteractionCardItem i, String title) {
    final set = picked;
    if (set == null ||
        !i.actions.any((a) => a.kind == InteractionCardActionKind.select)) {
      return null;
    }
    final on = set.contains(i.id);
    return Checkbox(
      key: Key('ix_pick_${i.id}'),
      value: on,
      semanticLabel: title,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      // Design "Pick everything": a 24 px rounded square, accent when on.
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      onChanged: pickEnabled && (on || canPickMore) && onTogglePick != null
          ? (_) => onTogglePick!(i)
          : null,
    );
  }
}

/// The item's price: with its struck-through original price where
/// `interactions.values/1` is drawn, else the plain amount.
Widget _price(
  BuildContext context,
  InteractionCardItem i,
  TextStyle? style, {
  bool inline = false,
}) => i.originalPrice != null && StarSphereTypedValuesScope.of(context)
    ? StarSpherePriceText(
        i.price!,
        original: i.originalPrice,
        style: style,
        inline: inline,
      )
    : StarSphereMoneyText(i.price!, style: style);

/// The item's status chip where `interactions.values/1` is drawn.
InteractionStatus? _status(BuildContext context, InteractionCardItem i) =>
    StarSphereTypedValuesScope.of(context) ? i.status : null;

({String label, String reason})? _viewOnlyOf(String? label, String? reason) =>
    label == null ? null : (label: label, reason: reason ?? label);

/// The actions of [item] (design "Item row & tile"): the first one as a
/// tonal pill, any others in a ⋯ menu; `open_url` carries ↗ in both.
/// View only: the `select` actions become one disabled button with the
/// reason.
List<Widget> _actions(
  BuildContext context, {
  required InteractionCardItem item,
  required ({String label, String reason})? viewOnly,
  required String locale,
  required bool selectEnabled,
  required bool sending,
  required void Function(InteractionCardItem, InteractionCardAction)? onSelect,
  required void Function(Uri url)? onOpenUrl,
  _Draft9 d9 = _Draft9.none,
}) {
  // null = the one view-only button standing for every `select`.
  final entries = <InteractionCardAction?>[];
  var viewOnlyShown = false;
  for (final a in item.actions) {
    switch (a.kind) {
      case InteractionCardActionKind.invoke:
        // Drawn only where the host handles it (Draft 9, answerable).
        if (d9.onInvoke == null) continue;
      case InteractionCardActionKind.select:
        // A multi-selection picks with the row's checkbox; a list whose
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
  if (entries.isEmpty) return const [];
  final first = entries.first;
  final rest = entries.skip(1).toList();
  return [
    if (first == null)
      _viewOnlyButton(context, item, viewOnly!)
    else
      _action(
        context,
        item: item,
        a: first,
        locale: locale,
        selectEnabled: selectEnabled,
        sending: sending,
        onSelect: onSelect,
        onOpenUrl: onOpenUrl,
        d9: d9,
      ),
    if (rest.isNotEmpty)
      _OverflowMenu(
        item: item,
        actions: rest,
        viewOnly: viewOnly,
        locale: locale,
        selectEnabled: selectEnabled && !sending,
        onSelect: onSelect,
        onOpenUrl: onOpenUrl,
        d9: d9,
      ),
  ];
}

Widget _viewOnlyButton(
  BuildContext context,
  InteractionCardItem item,
  ({String label, String reason}) viewOnly,
) => Tooltip(
  message: viewOnly.reason,
  child: Semantics(
    label: viewOnly.reason,
    child: FilledButton.tonal(
      key: Key('ix_view_only_${item.id}'),
      style: FilledButton.styleFrom(
        // At least 36 px; taller with large text (never cut).
        minimumSize: const Size(64, 36),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        shape: const StadiumBorder(),
        textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
        ),
      ),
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

Widget _action(
  BuildContext context, {
  required InteractionCardItem item,
  required InteractionCardAction a,
  required String locale,
  required bool selectEnabled,
  required bool sending,
  required void Function(InteractionCardItem, InteractionCardAction)? onSelect,
  required void Function(Uri url)? onOpenUrl,
  _Draft9 d9 = _Draft9.none,
}) {
  final name = a.label.pick(locale);
  final label = StarSphereBidiText(name);
  // Design "Item row": one compact pill (36 px, 48 px target); taller
  // with large text (never cut). In the chat a secondary surface2 / ink
  // pill; in the surface an accent-soft one (design "Result states").
  final pill = StarSphereInlineCardScope.of(context)
      ? starSphereRowPillStyle(context)
      : FilledButton.styleFrom(
          backgroundColor: starSphereAccentSoft(context),
          foregroundColor: starSphereAccentInk(context),
          disabledBackgroundColor: StarSphereSkin.of(context).surface2,
          disabledForegroundColor: StarSphereSkin.of(context).muted,
          minimumSize: const Size(64, 36),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          shape: const StadiumBorder(),
          textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
          tapTargetSize: MaterialTapTargetSize.padded,
        );
  switch (a.kind) {
    case InteractionCardActionKind.invoke:
      // Draft 9 (`interactions.cards/2`): the platform runs the provider's
      // read; only the item and the action are named.
      final busy = d9.isBusy(item, a);
      final on = d9.invokeEnabled && !busy && d9.onInvoke != null;
      final reason = d9.invokeDisabledReason;
      final button = FilledButton.tonal(
        key: Key('ix_invoke_${item.id}_${a.id}'),
        style: pill,
        onPressed: on ? () => d9.onInvoke!(item, a) : null,
        child: busy
            ? SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 1.6,
                  semanticsLabel: name,
                ),
              )
            : label,
      );
      return reason == null || on || busy
          ? button
          : Tooltip(
              message: reason,
              child: Semantics(hint: reason, child: button),
            );
    case InteractionCardActionKind.select:
      return FilledButton.tonal(
        key: Key('ix_select_${item.id}_${a.id}'),
        style: pill,
        onPressed: selectEnabled && !sending && onSelect != null
            ? () => onSelect(item, a)
            : null,
        child: sending
            // Sending: the spinner keeps the button's name.
            ? SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 1.6,
                  semanticsLabel: name,
                ),
              )
            : label,
      );
    case InteractionCardActionKind.openUrl:
      final uri = _httpsUrl(a);
      return FilledButton.tonalIcon(
        key: Key('ix_open_${item.id}_${a.id}'),
        style: pill.copyWith(
          padding: const WidgetStatePropertyAll(
            EdgeInsetsDirectional.only(start: 12, end: 16),
          ),
        ),
        onPressed: uri != null && onOpenUrl != null
            ? () => onOpenUrl(uri)
            : null,
        icon: const Icon(Icons.north_east_rounded, size: 16),
        label: label,
      );
  }
}

/// "⋯": the item's actions after the first (design "Item row & tile").
/// Each keeps its key (`ix_select_*` / `ix_open_*`); a link shows ↗.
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

  /// The actions after the first (null: the view-only button).
  final List<InteractionCardAction?> actions;
  final ({String label, String reason})? viewOnly;
  final String locale;
  final bool selectEnabled;
  final void Function(InteractionCardItem, InteractionCardAction)? onSelect;
  final void Function(Uri url)? onOpenUrl;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    return PopupMenuButton<VoidCallback>(
      key: Key('ix_more_${item.id}'),
      tooltip: l10n.ixMoreActions,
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

/// A list row (design "InteractionItemRow"): 56 px thumbnail, 12 px gap,
/// title 15/600, one subtitle line, one meta line (price first, then the
/// facts), badges as pills, one compact tonal action at the end; no border.
/// The chosen row is tinted and its action becomes "✓ Chosen".
///
/// [dense] (Peek) drops the description so two rows fit. [readOnly] (a
/// voice call) drops the actions and the subtitle and shows a 28 px ordinal
/// badge and a 44 px thumbnail (design "Results during a call").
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
  });

  /// Another row of the list was chosen: this one steps back (design
  /// "Selected": the other rows dim).
  final bool dimmed;

  final InteractionCardItem item;
  final _Draft9 d9;

  /// Lines the facts may take: one in a list row (fixed row height), more
  /// for an item shown inside a detail section, where nothing else tells
  /// the user the rest.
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
    final theme = Theme.of(context);
    final style = StarSphereInteractionTheme.of(context);
    final skin = StarSphereSkin.of(context);
    // The chat's compact row (design "A list card in the conversation")
    // or the surface's (design "Result states").
    final compact = StarSphereInlineCardScope.of(context);
    final i = item;
    final muted = theme.textTheme.bodySmall?.copyWith(
      fontSize: 12.5,
      height: 18 / 12.5,
      color: skin.muted,
    );
    final facts = [
      for (final f in i.facts)
        [
          f.label.pick(locale).trim(),
          starSphereFactValueLabel(context, f).trim(),
        ].where((t) => t.isNotEmpty).join(' '),
    ].where((t) => t.isNotEmpty).join(' · ');
    // Peek and voice rows keep the badges on the meta line (design
    // "Results during a call"), so a row stays ~86 px.
    final inline = dense || readOnly;
    final status = _status(context, i);
    final hasMeta =
        i.price != null ||
        facts.isNotEmpty ||
        (inline && (i.badges.isNotEmpty || status != null));
    final thumb = readOnly
        ? 44.0
        : compact
        ? 48.0
        : style.rowThumbSize;
    final pick = readOnly || hideActions
        ? null
        : d9.pickBox(i, i.title.pick(locale));
    // In the chat the other rows of a choice lose their actions (design
    // "Selected": they dim and their actions go away).
    final actions = chosen || readOnly || hideActions || (dimmed && compact)
        ? const <Widget>[]
        : _actions(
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
    // Draft 9 only (a Draft 8 row is laid out as ever): a multi-selection
    // row leads with its checkbox, and with `invoke` drawn two controls (a
    // pill and the ⋯ menu) at a large text size leave the text no room.
    // The actions then go under the text, so the row fits a narrow
    // surface.
    final below =
        pick != null ||
        (d9.onInvoke != null &&
            actions.length > 1 &&
            MediaQuery.textScalerOf(context).scale(100) > 130);
    // Select (design "Selected"): the chosen row carries a success pill
    // with ✓ and the other rows dim; a picked row of a multi-selection is
    // marked by its checkbox. Rows are flat: no fill, no border.
    final row = AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      key: Key('ix_item_${i.id}'),
      // The surface tints the chosen row; in the chat it stays clear (the
      // whole row still takes hits, a tap between its texts).
      color: chosen && !compact ? skin.okSoft : Colors.transparent,
      padding: EdgeInsets.symmetric(vertical: compact || readOnly ? 10 : 12),
      child: Row(
        children: [
          ?pick,
          if (ordinal != null) ...[
            _Ordinal(ordinal!),
            const SizedBox(width: 12),
          ],
          _Thumb(item: i, locale: locale, width: thumb, height: thumb),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                StarSphereBidiText(
                  i.title.pick(locale),
                  // Design rows: one title line; the subtitle carries the
                  // rest. With large system text one line holds only a few
                  // letters of a name: a full row wraps (up to 3 lines);
                  // dense rows (Peek, the call panel) keep their height.
                  maxLines:
                      !dense && MediaQuery.textScalerOf(context).scale(10) > 13
                      ? 3
                      : 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: compact ? 14.5 : 15,
                    height: compact ? 20 / 14.5 : 21 / 15,
                    fontWeight: FontWeight.w600,
                    color: skin.ink,
                  ),
                ),
                if (i.subtitle != null && !readOnly)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: StarSphereBidiText(
                      i.subtitle!.pick(locale),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: compact ? muted : muted?.copyWith(fontSize: 13),
                    ),
                  ),
                if (hasMeta)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final lead =
                            i.price != null ||
                            (inline && (i.badges.isNotEmpty || status != null));
                        final gap = lead && facts.isNotEmpty ? 10.0 : 0.0;
                        return Row(
                          children: [
                            // Price and badges keep their own width up to
                            // the line's; beyond it they are clipped (a
                            // narrow Peek or call panel), never drawn
                            // over the action.
                            if (lead)
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: (box.maxWidth - gap).clamp(
                                    0.0,
                                    double.infinity,
                                  ),
                                ),
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  physics: const NeverScrollableScrollPhysics(),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (i.price != null)
                                        _price(
                                          context,
                                          i,
                                          theme.textTheme.titleSmall?.copyWith(
                                            fontSize: 14,
                                            height: 18 / 14,
                                            fontWeight: FontWeight.w700,
                                            color: skin.ink,
                                          ),
                                          inline: true,
                                        ),
                                      if (inline && status != null)
                                        Padding(
                                          padding: EdgeInsetsDirectional.only(
                                            start: i.price == null ? 0 : 8,
                                          ),
                                          child: StarSphereStatusChip(status),
                                        ),
                                      if (inline)
                                        for (final (k, b)
                                            in i.badges.take(2).indexed)
                                          Padding(
                                            padding: EdgeInsetsDirectional.only(
                                              start:
                                                  i.price == null &&
                                                      status == null &&
                                                      k == 0
                                                  ? 0
                                                  : 8,
                                            ),
                                            child: _Badges(
                                              badges: [b],
                                              locale: locale,
                                            ),
                                          ),
                                    ],
                                  ),
                                ),
                              ),
                            if (gap > 0) SizedBox(width: gap),
                            if (facts.isNotEmpty)
                              Flexible(
                                child: StarSphereBidiText(
                                  facts,
                                  maxLines: factLines,
                                  overflow: TextOverflow.ellipsis,
                                  style: muted,
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                if ((i.badges.isNotEmpty || status != null) && !inline)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: _Badges(
                      badges: i.badges.take(4).toList(),
                      locale: locale,
                      status: status,
                    ),
                  ),
                if (i.body != null && !dense && !readOnly)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: StarSphereBidiText(
                      i.body!.pick(locale),
                      style: muted,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (actions.isNotEmpty && below)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(
                      spacing: 2,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: actions,
                    ),
                  ),
              ],
            ),
          ),
          if (chosen) ...[
            const SizedBox(width: 8),
            _ChosenMark(itemId: i.id),
          ] else if (actions.isNotEmpty && !below) ...[
            const SizedBox(width: 8),
            Row(mainAxisSize: MainAxisSize.min, children: actions),
          ],
        ],
      ),
    );
    return AnimatedOpacity(
      // The chat dims the other rows of a choice (design "Selected").
      opacity: dimmed && compact ? 0.5 : 1,
      duration: const Duration(milliseconds: 120),
      child: row,
    );
  }
}

/// The 28 px number badge of a voice row ("say the second one").
class _Ordinal extends StatelessWidget {
  const _Ordinal(this.n);
  final int n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      key: Key('ix_ordinal_$n'),
      // 28 px round at the design size; grows with large text.
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      decoration: BoxDecoration(
        color: StarSphereSkin.of(context).surface2,
        borderRadius: BorderRadius.circular(999),
      ),
      // The host's digit setting (١، ٢، ٣ or 1, 2, 3).
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          starSphereDigits(context, '$n'),
          textDirection: TextDirection.ltr,
          style: theme.textTheme.labelLarge?.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// A grid / carousel tile: image on top, text below; no border.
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = StarSphereInteractionTheme.of(context);
    final i = item;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: StarSphereSkin.of(context).muted,
    );
    final status = _status(context, i);
    final pick = hideActions ? null : d9.pickBox(i, i.title.pick(locale));
    final actions = hideActions || chosen && d9.multi
        ? const <Widget>[]
        : _actions(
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
    return Column(
      key: Key('ix_item_${i.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        LayoutBuilder(
          builder: (context, c) => _Thumb(
            item: i,
            locale: locale,
            width: c.maxWidth,
            height: style.tileImageHeight,
          ),
        ),
        const SizedBox(height: 8),
        if (chosen) _ChosenMark(itemId: i.id),
        StarSphereBidiText(
          i.title.pick(locale),
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
          maxLines: 2,
        ),
        if (i.subtitle != null)
          StarSphereBidiText(
            i.subtitle!.pick(locale),
            style: muted,
            maxLines: 1,
          ),
        if (i.price != null)
          _price(
            context,
            i,
            theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
        if (i.badges.isNotEmpty || status != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: _Badges(badges: i.badges, locale: locale, status: status),
          ),
        if (pick != null || actions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(
              spacing: 2,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [?pick, ...actions],
            ),
          ),
      ],
    );
  }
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
