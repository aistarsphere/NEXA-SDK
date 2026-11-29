import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// A cards document (handoff §5.3): `list` (vertical), `grid` (two
/// columns on phones) or `carousel` (horizontal). Items show image, title,
/// subtitle, price, badges, facts, body and actions. Cards are information
/// and choice only: they never approve anything.
class StarSphereCardsView extends StatelessWidget {
  const StarSphereCardsView({
    required this.document,
    this.selected,
    this.selectEnabled = true,
    this.sendingItemId,
    this.onSelect,
    this.onOpenUrl,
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = starSphereInteractionLocale(context);
    final d = document;
    Widget card(InteractionCardItem i) => _ItemCard(
      item: i,
      locale: loc,
      chosen: selected?.itemId == i.id,
      selectEnabled: selectEnabled && selected == null,
      sending: sendingItemId == i.id,
      onSelect: onSelect,
      onOpenUrl: onOpenUrl,
    );
    final Widget items = switch (d.layout) {
      InteractionCardsLayout.list => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final i in d.items)
            Padding(padding: const EdgeInsets.only(bottom: 8), child: card(i)),
        ],
      ),
      InteractionCardsLayout.grid => LayoutBuilder(
        builder: (context, c) {
          final cols = c.maxWidth >= 600 ? 3 : 2;
          final rows = <Widget>[];
          for (var r = 0; r < d.items.length; r += cols) {
            rows.add(
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var k = 0; k < cols; k++) ...[
                      if (k > 0) const SizedBox(width: 8),
                      Expanded(
                        child: r + k < d.items.length
                            ? card(d.items[r + k])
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
            for (final (n, i) in d.items.indexed) ...[
              if (n > 0) const SizedBox(width: 8),
              SizedBox(width: 240, child: card(i)),
            ],
          ],
        ),
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (d.title != null)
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

class _ItemCard extends StatelessWidget {
  const _ItemCard({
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
    final l10n = NexaLocalizations.of(context);
    final i = item;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    return Material(
      key: Key('ix_item_${i.id}'),
      color: chosen ? scheme.primaryContainer : scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: chosen ? scheme.primary : scheme.outlineVariant,
          width: chosen ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (i.image != null)
            StarSphereInteractionImage(
              i.image!,
              height: style.headerImageHeight * 0.8,
              borderRadius: 0,
            ),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (chosen)
                  Row(
                    key: Key('ix_chosen_${i.id}'),
                    children: [
                      Icon(
                        Icons.check_circle_rounded,
                        size: 16,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        l10n.ixChosen,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.primary,
                        ),
                      ),
                    ],
                  ),
                StarSphereBidiText(
                  i.title.pick(locale),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (i.subtitle != null)
                  StarSphereBidiText(i.subtitle!.pick(locale), style: muted),
                if (i.price != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: StarSphereMoneyText(
                        i.price!,
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                  ),
                if (i.badges.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (final b in i.badges)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: StarSphereBidiText(
                              b.pick(locale),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                for (final f in i.facts)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: StarSphereBidiText(
                            f.label.pick(locale),
                            style: muted,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: StarSphereBidiText(
                            f.value.pick(locale),
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (i.body != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: StarSphereBidiText(
                      i.body!.pick(locale),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                if (i.actions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final a in i.actions) _action(context, a),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _action(BuildContext context, InteractionCardAction a) {
    final label = StarSphereBidiText(a.label.pick(locale));
    switch (a.kind) {
      case InteractionCardActionKind.select:
        return FilledButton.tonal(
          key: Key('ix_select_${item.id}_${a.id}'),
          onPressed: selectEnabled && !sending && onSelect != null
              ? () => onSelect!(item, a)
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
          onPressed: ok && onOpenUrl != null ? () => onOpenUrl!(uri) : null,
          icon: const Icon(Icons.open_in_new_rounded, size: 16),
          label: label,
        );
    }
  }
}
