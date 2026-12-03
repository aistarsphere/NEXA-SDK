import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_card.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_interaction_controller.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_receipt_entities.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// Where one receipt stands among the receipts of its entity in a
/// conversation (see [StarSphereReceiptEntities]).
@immutable
final class StarSphereEntityPlace {
  const StarSphereEntityPlace({
    required this.ref,
    required this.latest,
    required this.seenAt,
  });

  /// The entity (its terminal flag is the latest receipt's).
  final StarSphereEntityRef ref;

  /// This receipt is the latest one of its entity: it is the entity's card.
  final bool latest;

  /// When this receipt was seen (its status was read then).
  final DateTime? seenAt;
}

/// Places [receipts] (every receipt of one conversation, chat and call)
/// by entity: for each receipt whose entity is known, whether it is the
/// latest of its entity. The latest is the one seen last (ties: the later
/// in [receipts]). Receipts without a known entity are not in the map.
Map<String, StarSphereEntityPlace> starSpherePlaceReceipts(
  Iterable<StarSphereInteraction> receipts,
  StarSphereReceiptEntities? entities,
) {
  if (entities == null) return const {};
  final byKey = <String, List<(StarSphereInteraction, StarSphereEntityRef)>>{};
  for (final e in receipts) {
    if (e.view.kind != InteractionKind.receipt) continue;
    final ref = entities.ofCall(e.view.toolCallId);
    if (ref == null) continue;
    (byKey[ref.key] ??= []).add((e, ref));
  }
  final out = <String, StarSphereEntityPlace>{};
  for (final list in byKey.values) {
    var last = 0;
    for (var i = 1; i < list.length; i++) {
      final a = list[last].$1.firstSeenAt;
      final b = list[i].$1.firstSeenAt;
      if (a == null || b == null || !b.isBefore(a)) last = i;
    }
    final terminal = list[last].$2.terminal;
    for (final (i, (e, ref)) in list.indexed) {
      out[e.id] = StarSphereEntityPlace(
        ref: StarSphereEntityRef(key: ref.key, terminal: terminal),
        latest: i == last,
        seenAt: e.firstSeenAt,
      );
    }
  }
  return out;
}

String _when(BuildContext context, DateTime? at) {
  if (at == null) return '';
  final local = at.toLocal();
  final m = MaterialLocalizations.of(context);
  final time = m.formatTimeOfDay(TimeOfDay.fromDateTime(local));
  final now = DateTime.now();
  final today =
      now.year == local.year &&
      now.month == local.month &&
      now.day == local.day;
  return today ? time : '${m.formatShortDate(local)} $time';
}

/// The latest receipt of an entity, as the conversation's card for it: an
/// active entity shows its last authoritative status in full with when it
/// was read ("not live"); a terminal one is read-only history, compact
/// until its details are opened. Receipts carry no answers: nothing here
/// sends anything.
class StarSphereEntityCard extends StatefulWidget {
  const StarSphereEntityCard({
    required this.controller,
    required this.interactionId,
    required this.place,
    this.onOpenUrl,
    super.key,
  });

  final StarSphereInteractionController controller;
  final String interactionId;
  final StarSphereEntityPlace place;
  final StarSphereInteractionUrlOpener? onOpenUrl;

  @override
  State<StarSphereEntityCard> createState() => _StarSphereEntityCardState();
}

class _StarSphereEntityCardState extends State<StarSphereEntityCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final terminal = widget.place.ref.terminal;
    final id = widget.interactionId;
    final card = StarSphereInteractionCard(
      key: ValueKey('ix_receipt_card_$id'),
      controller: widget.controller,
      interactionId: id,
      onOpenUrl: widget.onOpenUrl,
    );
    final badge = Container(
      key: Key('ix_entity_badge_$id'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: terminal
            ? scheme.surfaceContainerHighest
            : scheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        terminal ? l10n.entityFinal : l10n.entityActive,
        style: theme.textTheme.labelMedium?.copyWith(
          color: terminal ? scheme.onSurfaceVariant : scheme.onPrimaryContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    final when = _when(context, widget.place.seenAt);
    final head = Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          badge,
          if (when.isNotEmpty)
            Text(
              l10n.entityUpdated(when),
              key: Key('ix_entity_updated_$id'),
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          if (!terminal)
            Text(
              '· ${l10n.entityNotLive}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
    if (!terminal) {
      return Semantics(
        container: true,
        child: Column(
          key: Key('ix_entity_card_$id'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [head, card],
        ),
      );
    }
    // Terminal: history. Compact (title, status, reference) until opened.
    return Semantics(
      container: true,
      child: Column(
        key: Key('ix_entity_card_$id'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          head,
          if (_open)
            card
          else
            _Compact(controller: widget.controller, interactionId: id),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: Key('ix_entity_details_$id'),
              onPressed: () => setState(() => _open = !_open),
              child: Text(
                _open ? l10n.entityHideDetails : l10n.entityShowDetails,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// An earlier receipt of an entity whose latest receipt is further down:
/// one line with the status it had then; a tap shows it as it was.
class StarSphereEntityHistoryLine extends StatefulWidget {
  const StarSphereEntityHistoryLine({
    required this.controller,
    required this.interactionId,
    required this.place,
    this.onOpenUrl,
    super.key,
  });

  final StarSphereInteractionController controller;
  final String interactionId;
  final StarSphereEntityPlace place;
  final StarSphereInteractionUrlOpener? onOpenUrl;

  @override
  State<StarSphereEntityHistoryLine> createState() =>
      _StarSphereEntityHistoryLineState();
}

class _StarSphereEntityHistoryLineState
    extends State<StarSphereEntityHistoryLine> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = StarSphereInteractionTheme.of(context);
    final id = widget.interactionId;
    final loc = starSphereInteractionLocale(context);
    final doc = widget.controller.interaction(id)?.view.document;
    final receipt = doc is ReceiptDocument ? doc : null;
    final status = receipt?.status?.label.pick(loc) ?? '';
    final ref = receipt?.reference?.value.pick(loc);
    final title = [
      if (ref != null && ref.isNotEmpty)
        ref
      else
        receipt?.title.pick(loc) ?? '',
    ].join();
    final line = l10n.entityEarlier(
      status,
      _when(context, widget.place.seenAt),
    );
    return Column(
      key: Key('ix_entity_history_$id'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: style.chipColor ?? scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(style.chipRadius),
          child: InkWell(
            borderRadius: BorderRadius.circular(style.chipRadius),
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    Icons.history_rounded,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title.isEmpty ? line : '$title · $line',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Icon(
                    _open
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_open)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: StarSphereInteractionCard(
              key: ValueKey('ix_receipt_card_$id'),
              controller: widget.controller,
              interactionId: id,
              onOpenUrl: widget.onOpenUrl,
            ),
          ),
      ],
    );
  }
}

/// A terminal entity's compact summary: title, status chip and reference.
class _Compact extends StatelessWidget {
  const _Compact({required this.controller, required this.interactionId});

  final StarSphereInteractionController controller;
  final String interactionId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = StarSphereInteractionTheme.of(context);
    final loc = starSphereInteractionLocale(context);
    final doc = controller.interaction(interactionId)?.view.document;
    final receipt = doc is ReceiptDocument ? doc : null;
    if (receipt == null) return const SizedBox.shrink();
    final status = receipt.status?.label.pick(loc);
    final ref = receipt.reference;
    return Container(
      key: Key('ix_entity_compact_$interactionId'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: style.cardColor ?? scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(style.borderRadius),
        border: Border.all(color: style.borderColor ?? scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            receipt.title.pick(loc),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (status != null && status.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(status, style: theme.textTheme.bodyMedium),
          ],
          if (ref != null) ...[
            const SizedBox(height: 4),
            Text(
              '${ref.label.pick(loc)} ${ref.value.pick(loc)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
