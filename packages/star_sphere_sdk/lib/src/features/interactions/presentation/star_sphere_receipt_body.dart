import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_ix_kit.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_proposal_body.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_typed_value.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// A `receipt` document (contract §15.2, `interactions.receipt/1`): a
/// structured outcome that stays in the conversation (design "Receipt").
/// The header (icon tile by the status's tone, title, the provider's
/// status pill), the summary sentence, the reference row (label, value in
/// a mono face, selectable, the issue time in local time, a 44 px copy
/// action), facts, lines ("+ n items" past [collapseLinesAfter]), totals,
/// images, and up to three `open_url` links at the bottom (the first one
/// primary). It is history: it never has an answer control. A minimal
/// receipt (title and status only) is just its header.
class StarSphereReceiptBody extends StatefulWidget {
  const StarSphereReceiptBody({
    required this.document,
    this.onOpenUrl,
    this.collapseLinesAfter,
    super.key,
  });

  final ReceiptDocument document;

  /// `open_url` actions (https only). Null: the links are not drawn.
  final void Function(Uri url)? onOpenUrl;

  /// Show at most this many lines until "+ n" is tapped (null: all).
  final int? collapseLinesAfter;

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
    final skin = StarSphereSkin.of(context);
    final style = StarSphereInteractionTheme.of(context);
    final l10n = NexaLocalizations.of(context);
    final loc = starSphereInteractionLocale(context);
    final d = widget.document;
    final muted = starSphereIxText(
      context,
      12.5,
      FontWeight.w400,
      skin.muted,
      height: 18,
    );
    final ref = d.reference;
    final refValue = ref?.value.pick(loc) ?? '';
    final issued = d.issuedAt == null
        ? null
        : StarSphereBidiText(
            l10n.ixIssuedOn(starSphereDateTimeLabel(context, d.issuedAt!)),
            key: const Key('ix_receipt_issued'),
            style: muted,
          );
    final open = widget.onOpenUrl;
    final links = open == null
        ? const <InteractionCardAction>[]
        : [
            for (final a in d.actions.take(InteractionCaps.receiptActions))
              // A receipt takes `open_url` actions only.
              if (a.kind == InteractionCardActionKind.openUrl) a,
          ];
    final summary = d.summary?.pick(loc) ?? '';
    final tone = d.status?.tone;
    final children = <Widget>[
      // Design "Receipt header": the tile says the outcome with its icon,
      // the pill in words (the provider's status).
      StarSphereCardHeader(
        icon: switch (tone) {
          InteractionTone.positive => Icons.check_rounded,
          InteractionTone.negative ||
          InteractionTone.warning => Icons.warning_amber_rounded,
          _ => Icons.receipt_long_outlined,
        },
        title: d.title.pick(loc),
        titleKey: const Key('ix_receipt_title'),
        trailing: d.status == null ? null : StarSphereStatusChip(d.status!),
      ),
      if (summary.isNotEmpty)
        StarSphereBidiText(
          summary,
          key: const Key('ix_receipt_summary'),
          style: starSphereIxText(
            context,
            15,
            FontWeight.w700,
            skin.ink,
            height: 22,
          ),
        ),
      if (ref != null)
        // Design "Reference": its own `--sf2` row, the value in a mono
        // face, the issue time, a 44 px copy action.
        Container(
          key: const Key('ix_receipt_reference'),
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsetsDirectional.only(start: 14, end: 2),
          decoration: BoxDecoration(
            color: skin.surface2,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      StarSphereBidiText(
                        ref.label.pick(loc),
                        style: starSphereIxText(
                          context,
                          13,
                          FontWeight.w400,
                          skin.muted,
                        ),
                      ),
                      SelectableText(
                        refValue,
                        key: const Key('ix_receipt_reference_value'),
                        textDirection:
                            starSphereFirstStrongDirection(refValue) ??
                            Directionality.of(context),
                        style:
                            starSphereIxText(
                              context,
                              15,
                              FontWeight.w500,
                              skin.ink,
                            ).copyWith(
                              fontFamily: 'monospace',
                              fontFamilyFallback: const [
                                'Menlo',
                                'Courier New',
                                'Courier',
                              ],
                            ),
                      ),
                      ?issued,
                    ],
                  ),
                ),
              ),
              IconButton(
                key: const Key('ix_receipt_copy'),
                tooltip: _copied ? l10n.messageCopied : l10n.messageCopy,
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                color: skin.ink,
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: refValue));
                  if (mounted) setState(() => _copied = true);
                },
                icon: Icon(
                  _copied ? Icons.check_rounded : Icons.copy_rounded,
                  size: 18,
                ),
              ),
            ],
          ),
        )
      else
        ?issued,
      if (d.facts.isNotEmpty)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, f) in d.facts.indexed)
              StarSphereFactRow(
                f,
                key: Key('ix_receipt_fact_$i'),
                divider: i < d.facts.length - 1,
              ),
          ],
        ),
      if (d.lines.isNotEmpty || d.totals.isNotEmpty)
        StarSphereInteractionLines(
          lines: d.lines,
          totals: d.totals,
          collapseAfter: widget.collapseLinesAfter,
        ),
      if (d.images.isNotEmpty)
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
      if (links.isNotEmpty) _links(context, links, open!, loc),
    ];
    return Column(
      key: const Key('ix_receipt'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, c) in children.indexed) ...[
          if (i > 0) const SizedBox(height: 10),
          c,
        ],
      ],
    );
  }

  /// Design "Receipt links": at most three, the first one primary (the
  /// accent) and wide, the others secondary; stacked at a large text
  /// size.
  Widget _links(
    BuildContext context,
    List<InteractionCardAction> links,
    void Function(Uri url) open,
    String loc,
  ) {
    Widget button(int i, InteractionCardAction a) {
      final uri = _https(a);
      return FilledButton.icon(
        key: Key('ix_receipt_open_${a.id}'),
        style: i == 0
            ? starSphereIxPrimaryStyle(context, footer: false)
            : starSphereIxSecondaryStyle(context, footer: false),
        onPressed: uri == null ? null : () => open(uri),
        icon: const Icon(Icons.north_east_rounded, size: 16),
        label: StarSphereBidiText(
          a.label.pick(loc),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }

    if (MediaQuery.textScalerOf(context).scale(10) > 15) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, a) in links.indexed) ...[
            if (i > 0) const SizedBox(height: 8),
            button(i, a),
          ],
        ],
      );
    }
    return Row(
      children: [
        for (final (i, a) in links.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          if (i == 0)
            Expanded(child: button(i, a))
          else
            Flexible(child: button(i, a)),
        ],
      ],
    );
  }
}
