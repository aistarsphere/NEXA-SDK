import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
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
    super.key,
  });

  final CardsDocument document;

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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = starSphereInteractionLocale(context);
    final d = document;
    final shown = maxItems == null ? d.items : d.items.take(maxItems!).toList();
    final enabled = selectEnabled && selected == null;
    Widget row(int n, InteractionCardItem i) => _ItemRow(
      item: i,
      locale: loc,
      ordinal: ordinals ? n + 1 : null,
      chosen: selected?.itemId == i.id,
      selectEnabled: enabled,
      sending: sendingItemId == i.id,
      onSelect: onSelect,
      onOpenUrl: onOpenUrl,
    );
    Widget tile(InteractionCardItem i) => _ItemTile(
      item: i,
      locale: loc,
      chosen: selected?.itemId == i.id,
      selectEnabled: enabled,
      sending: sendingItemId == i.id,
      onSelect: onSelect,
      onOpenUrl: onOpenUrl,
    );
    final divider = Divider(
      height: 1,
      thickness: 1,
      color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
    );
    final Widget items = switch (d.layout) {
      InteractionCardsLayout.list => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (n, i) in shown.indexed) ...[
            if (n > 0) divider,
            row(n, i),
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
        if (showTitle && d.title != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: StarSphereBidiText(
              d.title!.pick(loc),
              key: const Key('ix_cards_title'),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        items,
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
    if (image != null) {
      return StarSphereInteractionImage(
        image,
        width: width,
        height: height,
        borderRadius: 14,
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final title = item.title.pick(locale).trim();
    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: ExcludeSemantics(
        child: Text(
          title.isEmpty ? '•' : title.characters.first,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: scheme.onSecondaryContainer,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _Badges extends StatelessWidget {
  const _Badges({required this.badges, required this.locale});
  final List<LText> badges;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final b in badges)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(999),
            ),
            child: StarSphereBidiText(
              b.pick(locale),
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSecondaryContainer,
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
    final colors = NexaColors.of(context);
    return Row(
      key: Key('ix_chosen_$itemId'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.check_circle_rounded, size: 16, color: colors.success),
        const SizedBox(width: 4),
        Text(
          NexaLocalizations.of(context).ixChosen,
          style: theme.textTheme.labelSmall?.copyWith(
            color: colors.success,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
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
}) {
  final label = StarSphereBidiText(a.label.pick(locale));
  switch (a.kind) {
    case InteractionCardActionKind.select:
      return FilledButton.tonal(
        key: Key('ix_select_${item.id}_${a.id}'),
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 36),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
        onPressed: selectEnabled && !sending && onSelect != null
            ? () => onSelect(item, a)
            : null,
        child: sending
            ? const SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(strokeWidth: 1.6),
              )
            : label,
      );
    case InteractionCardActionKind.openUrl:
      final uri = Uri.tryParse(a.url ?? '');
      final ok = uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
      return TextButton.icon(
        key: Key('ix_open_${item.id}_${a.id}'),
        onPressed: ok && onOpenUrl != null ? () => onOpenUrl(uri) : null,
        icon: const Icon(Icons.open_in_new_rounded, size: 16),
        label: label,
      );
  }
}

/// A list row: thumbnail, text, one action column; no border. The chosen
/// row is tinted and marked.
class _ItemRow extends StatelessWidget {
  const _ItemRow({
    required this.item,
    required this.locale,
    required this.chosen,
    required this.selectEnabled,
    required this.sending,
    this.ordinal,
    this.onSelect,
    this.onOpenUrl,
  });

  final InteractionCardItem item;
  final String locale;
  final int? ordinal;
  final bool chosen;
  final bool selectEnabled;
  final bool sending;
  final void Function(InteractionCardItem, InteractionCardAction)? onSelect;
  final void Function(Uri url)? onOpenUrl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = NexaColors.of(context);
    final style = StarSphereInteractionTheme.of(context);
    final i = item;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    return Container(
      key: Key('ix_item_${i.id}'),
      color: chosen ? colors.success.withValues(alpha: 0.08) : null,
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (ordinal != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8, top: 2),
              child: Text(
                '$ordinal',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          _Thumb(
            item: i,
            locale: locale,
            width: style.rowThumbSize,
            height: style.rowThumbSize,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (chosen) _ChosenMark(itemId: i.id),
                StarSphereBidiText(
                  i.title.pick(locale),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (i.subtitle != null)
                  StarSphereBidiText(i.subtitle!.pick(locale), style: muted),
                if (i.facts.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 2,
                      children: [
                        for (final f in i.facts)
                          StarSphereBidiText(
                            '${f.label.pick(locale)} ${f.value.pick(locale)}',
                            style: muted,
                          ),
                      ],
                    ),
                  ),
                if (i.price != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: StarSphereMoneyText(
                      i.price!,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                if (i.badges.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: _Badges(badges: i.badges, locale: locale),
                  ),
                if (i.body != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: StarSphereBidiText(
                      i.body!.pick(locale),
                      style: muted,
                      maxLines: 2,
                    ),
                  ),
              ],
            ),
          ),
          if (i.actions.isNotEmpty) ...[
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final a in i.actions)
                  _action(
                    context,
                    item: i,
                    a: a,
                    locale: locale,
                    selectEnabled: selectEnabled,
                    sending: sending,
                    onSelect: onSelect,
                    onOpenUrl: onOpenUrl,
                  ),
              ],
            ),
          ],
        ],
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
    this.onSelect,
    this.onOpenUrl,
  });

  final InteractionCardItem item;
  final String locale;
  final bool chosen;
  final bool selectEnabled;
  final bool sending;
  final void Function(InteractionCardItem, InteractionCardAction)? onSelect;
  final void Function(Uri url)? onOpenUrl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = StarSphereInteractionTheme.of(context);
    final i = item;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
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
          StarSphereMoneyText(
            i.price!,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        if (i.badges.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: _Badges(badges: i.badges, locale: locale),
          ),
        if (i.actions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final a in i.actions)
                  _action(
                    context,
                    item: i,
                    a: a,
                    locale: locale,
                    selectEnabled: selectEnabled,
                    sending: sending,
                    onSelect: onSelect,
                    onOpenUrl: onOpenUrl,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
