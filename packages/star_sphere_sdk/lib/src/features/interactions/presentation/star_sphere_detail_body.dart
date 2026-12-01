import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_cards_view.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_typed_value.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// A `detail` document (contract §15.2, `interactions.detail/1`): one
/// entity in full. Top to bottom: gallery (≤ 8), title, subtitle, status
/// and badges, price (with its struck-through original), body, facts,
/// sections (title, body, facts, action-less items), then the actions.
///
/// Display and callbacks only: a `select` names its action id, an `invoke`
/// names only its action (the platform owns what runs), `open_url` opens
/// an https link. An action whose callback is null is not drawn, so a
/// display-only detail (a voice call, a closed one) has no dead button.
class StarSphereDetailBody extends StatelessWidget {
  const StarSphereDetailBody({
    required this.document,
    this.showTitle = true,
    this.chosenActionId,
    this.onSelect,
    this.selectEnabled = true,
    this.busyActionId,
    this.onInvoke,
    this.invokeEnabled = true,
    this.invokeDisabledReason,
    this.onOpenUrl,
    super.key,
  });

  final DetailDocument document;

  /// Show the title (off when a surface header carries it).
  final bool showTitle;

  /// The recorded choice (`outcome.selected.action_id`): marked, and no
  /// action is drawn any more.
  final String? chosenActionId;

  final void Function(InteractionCardAction action)? onSelect;
  final bool selectEnabled;

  /// The action on its way (a `select` or an `invoke`): its spinner.
  final String? busyActionId;

  final void Function(InteractionCardAction action)? onInvoke;
  final bool invokeEnabled;

  /// Why `invoke` is disabled (after a 429).
  final String? invokeDisabledReason;

  final void Function(Uri url)? onOpenUrl;

  static Uri? _https(InteractionCardAction a) {
    final uri = Uri.tryParse(a.url ?? '');
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty
        ? uri
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = StarSphereInteractionTheme.of(context);
    final loc = starSphereInteractionLocale(context);
    final d = document;
    final values = StarSphereTypedValuesScope.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    const gap = SizedBox(height: 10);
    final images = d.images.take(InteractionCaps.detailImages).toList();
    final chosen = chosenActionId == null ? null : d.action(chosenActionId!);

    Widget spinner(String name) => SizedBox.square(
      dimension: 16,
      child: CircularProgressIndicator(strokeWidth: 2, semanticsLabel: name),
    );
    final shape = FilledButton.styleFrom(
      minimumSize: const Size(64, 44),
      shape: const StadiumBorder(),
    );
    final actions = <Widget>[];
    if (chosenActionId == null) {
      for (final a in d.actions.take(InteractionCaps.detailActions)) {
        final name = a.label.pick(loc);
        final busy = busyActionId == a.id;
        switch (a.kind) {
          case InteractionCardActionKind.select:
            if (onSelect == null) continue;
            actions.add(
              FilledButton(
                key: Key('ix_detail_select_${a.id}'),
                style: shape,
                onPressed: selectEnabled && busyActionId == null
                    ? () => onSelect!(a)
                    : null,
                child: busy ? spinner(name) : StarSphereBidiText(name),
              ),
            );
          case InteractionCardActionKind.invoke:
            if (onInvoke == null) continue;
            final on = invokeEnabled && busyActionId == null;
            final reason = invokeDisabledReason;
            final button = FilledButton.tonal(
              key: Key('ix_detail_invoke_${a.id}'),
              style: shape,
              onPressed: on ? () => onInvoke!(a) : null,
              child: busy ? spinner(name) : StarSphereBidiText(name),
            );
            actions.add(
              reason == null || on || busy
                  ? button
                  : Tooltip(
                      message: reason,
                      child: Semantics(hint: reason, child: button),
                    ),
            );
          case InteractionCardActionKind.openUrl:
            final uri = _https(a);
            if (onOpenUrl == null) continue;
            actions.add(
              FilledButton.tonalIcon(
                key: Key('ix_detail_open_${a.id}'),
                style: shape,
                onPressed: uri == null ? null : () => onOpenUrl!(uri),
                icon: const Icon(Icons.north_east_rounded, size: 16),
                label: StarSphereBidiText(name),
              ),
            );
        }
      }
    }

    return Column(
      key: const Key('ix_detail'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (images.length == 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: StarSphereInteractionImage(
              images.first,
              key: const Key('ix_detail_image_0'),
              height: style.headerImageHeight,
              width: double.infinity,
            ),
          )
        else if (images.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SizedBox(
              height: style.headerImageHeight,
              child: ListView.separated(
                key: const Key('ix_detail_gallery'),
                scrollDirection: Axis.horizontal,
                itemCount: images.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, i) => StarSphereInteractionImage(
                  images[i],
                  key: Key('ix_detail_image_$i'),
                  width: style.headerImageHeight * 1.4,
                  height: style.headerImageHeight,
                ),
              ),
            ),
          ),
        if (showTitle)
          StarSphereBidiText(
            d.title.pick(loc),
            key: const Key('ix_detail_title'),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        if (d.subtitle != null)
          StarSphereBidiText(
            d.subtitle!.pick(loc),
            key: const Key('ix_detail_subtitle'),
            style: muted,
          ),
        if (d.badges.isNotEmpty || (values && d.status != null))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: StarSphereItemBadges(
              badges: d.badges.take(InteractionCaps.cardBadges).toList(),
              status: d.status,
            ),
          ),
        if (d.price != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: values && d.originalPrice != null
                ? StarSpherePriceText(
                    d.price!,
                    key: const Key('ix_detail_price'),
                    original: d.originalPrice,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  )
                : StarSphereMoneyText(
                    d.price!,
                    key: const Key('ix_detail_price'),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
        if (d.body != null) ...[
          gap,
          StarSphereBidiText(
            d.body!.pick(loc),
            key: const Key('ix_detail_body'),
            style: theme.textTheme.bodyMedium,
          ),
        ],
        if (d.facts.isNotEmpty) ...[
          gap,
          for (final (i, f) in d.facts.indexed)
            StarSphereFactRow(f, key: Key('ix_detail_fact_$i')),
        ],
        for (final (n, s)
            in d.sections.take(InteractionCaps.detailSections).indexed)
          Padding(
            key: Key('ix_detail_section_$n'),
            padding: const EdgeInsets.only(top: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (s.title != null)
                  Semantics(
                    header: true,
                    child: StarSphereBidiText(
                      s.title!.pick(loc),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                if (s.body != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: StarSphereBidiText(
                      s.body!.pick(loc),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                if (s.facts.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [for (final f in s.facts) StarSphereFactRow(f)],
                    ),
                  ),
                // Sub-items never have actions (contract §15.2).
                for (final (k, i) in s.items.indexed) ...[
                  if (k > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: scheme.outlineVariant.withValues(alpha: 0.5),
                    ),
                  StarSphereCardItemRow(i),
                ],
              ],
            ),
          ),
        if (chosen != null)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Row(
              key: Key('ix_detail_chosen_${chosen.id}'),
              children: [
                Icon(
                  Icons.check_rounded,
                  size: 18,
                  color: NexaColors.of(context).success,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: StarSphereBidiText(
                    chosen.label.pick(loc),
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: NexaColors.of(context).success,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (actions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Wrap(
              key: const Key('ix_detail_actions'),
              spacing: 8,
              runSpacing: 8,
              children: actions,
            ),
          ),
      ],
    );
  }
}
