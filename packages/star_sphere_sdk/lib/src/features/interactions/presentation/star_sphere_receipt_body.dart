import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_proposal_body.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_typed_value.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// A `receipt` document (contract §15.2, `interactions.receipt/1`): a
/// structured outcome that stays in the conversation. Title and status
/// chip, summary, reference (selectable, with a copy button), the issue
/// time in local time, facts, lines, totals, images, and `open_url`
/// actions only. It is history: it never has an answer control.
class StarSphereReceiptBody extends StatefulWidget {
  const StarSphereReceiptBody({
    required this.document,
    this.onOpenUrl,
    super.key,
  });

  final ReceiptDocument document;

  /// `open_url` actions (https only). Null: the links are not drawn.
  final void Function(Uri url)? onOpenUrl;

  @override
  State<StarSphereReceiptBody> createState() => _StarSphereReceiptBodyState();
}

class _StarSphereReceiptBodyState extends State<StarSphereReceiptBody> {
  bool _copied = false;

  static Uri? _https(InteractionCardAction a) {
    final uri = Uri.tryParse(a.url ?? '');
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty
        ? uri
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final skin = StarSphereSkin.of(context);
    final style = StarSphereInteractionTheme.of(context);
    final l10n = NexaLocalizations.of(context);
    final loc = starSphereInteractionLocale(context);
    final d = widget.document;
    final muted = theme.textTheme.bodySmall?.copyWith(
      fontSize: 12.5,
      color: skin.muted,
    );
    const gap = SizedBox(height: 10);
    final ref = d.reference;
    final refValue = ref?.value.pick(loc) ?? '';
    final open = widget.onOpenUrl;
    final links = open == null
        ? const <InteractionCardAction>[]
        : [
            for (final a in d.actions.take(InteractionCaps.receiptActions))
              // A receipt takes `open_url` actions only.
              if (a.kind == InteractionCardActionKind.openUrl) a,
          ];
    return Column(
      key: const Key('ix_receipt'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Design "Order card" header: bag tile, title, the summary under
        // it, the status pill at the end.
        StarSphereCardHeader(
          icon: Icons.shopping_bag_outlined,
          title: d.title.pick(loc),
          titleKey: const Key('ix_receipt_title'),
          subtitle: d.summary?.pick(loc),
          subtitleKey: const Key('ix_receipt_summary'),
          subtitleMaxLines: 3,
          trailing: d.status == null ? null : StarSphereStatusChip(d.status!),
        ),
        if (ref != null) ...[
          gap,
          // The reference: label, value (selectable) and copy on one line.
          Row(
            key: const Key('ix_receipt_reference'),
            children: [
              Flexible(
                child: StarSphereBidiText(
                  ref.label.pick(loc),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: muted,
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                flex: 2,
                child: SelectableText(
                  refValue,
                  key: const Key('ix_receipt_reference_value'),
                  maxLines: 1,
                  textDirection:
                      starSphereFirstStrongDirection(refValue) ??
                      Directionality.of(context),
                  textAlign: starSphereLayoutAlign(context),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: skin.ink,
                  ),
                ),
              ),
              IconButton(
                key: const Key('ix_receipt_copy'),
                tooltip: _copied ? l10n.messageCopied : l10n.messageCopy,
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                color: skin.muted,
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: refValue));
                  if (mounted) setState(() => _copied = true);
                },
                icon: Icon(
                  _copied ? Icons.check_rounded : Icons.copy_rounded,
                  size: 16,
                ),
              ),
            ],
          ),
        ],
        if (d.issuedAt != null)
          Padding(
            padding: EdgeInsets.only(top: ref == null ? 6 : 0),
            child: StarSphereBidiText(
              l10n.ixIssuedOn(starSphereDateTimeLabel(context, d.issuedAt!)),
              key: const Key('ix_receipt_issued'),
              style: muted,
            ),
          ),
        if (d.facts.isNotEmpty) ...[
          gap,
          for (final (i, f) in d.facts.indexed)
            StarSphereFactRow(f, key: Key('ix_receipt_fact_$i')),
        ],
        if (d.lines.isNotEmpty || d.totals.isNotEmpty) ...[
          gap,
          StarSphereInteractionLines(lines: d.lines, totals: d.totals),
        ],
        if (d.images.isNotEmpty) ...[
          gap,
          SizedBox(
            height: style.headerImageHeight * 0.6,
            child: Row(
              children: [
                for (final (i, img)
                    in d.images.take(InteractionCaps.images).indexed) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(
                    child: StarSphereInteractionImage(
                      img,
                      key: Key('ix_receipt_image_$i'),
                      height: double.infinity,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (links.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final a in links)
                  FilledButton.tonalIcon(
                    key: Key('ix_receipt_open_${a.id}'),
                    style: starSphereSecondaryPillStyle(context).copyWith(
                      minimumSize: const WidgetStatePropertyAll(Size(64, 44)),
                    ),
                    onPressed: _https(a) == null
                        ? null
                        : () => open!(_https(a)!),
                    icon: const Icon(Icons.north_east_rounded, size: 16),
                    label: StarSphereBidiText(a.label.pick(loc)),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
