import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_surface_motion.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// The read-only part of a proposal (handoff §5.1), top to bottom: images
/// (≤ 4), title, summary, facts, lines, totals (the emphasised one larger)
/// and warnings. The form and the buttons are added by the card. Every
/// string is its own bidi isolate; amounts are the provider's, never
/// computed.
class StarSphereProposalBody extends StatelessWidget {
  const StarSphereProposalBody({
    required this.document,
    this.compact = false,
    this.showTitle = true,
    this.changed = const {},
    this.flashToken,
    super.key,
  });

  final ProposalDocument document;

  /// Values that changed in this revision (`summary`, `line:<id>`,
  /// `total:<index>`): they flash once per [flashToken].
  final Set<String> changed;

  /// Identifies the revision whose [changed] values flash.
  final Object? flashToken;

  /// Off inside the Active Interaction Surface, whose header already names
  /// the review: the summary sentence comes first (design "Review block").
  final bool showTitle;

  /// Voice panel: smaller header images.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = NexaColors.of(context);
    final style = StarSphereInteractionTheme.of(context);
    final loc = starSphereInteractionLocale(context);
    final d = document;
    final high = d.risk == InteractionRisk.high;
    final riskColor = style.highRiskColor ?? scheme.error;
    const gap = SizedBox(height: 10);
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    Widget flash(String key, Widget child) =>
        reduce || flashToken == null || !changed.contains(key)
        ? child
        : StarSphereValueFlash(on: true, token: flashToken!, child: child);
    String lineKey(InteractionLine l, int i) =>
        l.id.isEmpty ? 'line:#$i' : 'line:${l.id}';

    final children = <Widget>[
      if (d.images.isNotEmpty) ...[
        SizedBox(
          height: compact
              ? style.headerImageHeight * 0.6
              : style.headerImageHeight,
          child: Row(
            children: [
              for (final (i, img) in d.images.take(4).indexed) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: StarSphereInteractionImage(
                    img,
                    key: Key('ix_image_$i'),
                    height: double.infinity,
                  ),
                ),
              ],
            ],
          ),
        ),
        gap,
      ],
      if (high)
        Container(
          key: const Key('ix_high_risk'),
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: scheme.errorContainer,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Icon(Icons.shield_outlined, size: 18, color: riskColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  NexaLocalizations.of(context).ixHighRisk,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onErrorContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      if (showTitle) ...[
        StarSphereBidiText(
          d.title.pick(loc),
          key: const Key('ix_title'),
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
      ],
      flash(
        'summary',
        StarSphereBidiText(
          d.summary.pick(loc),
          key: const Key('ix_summary'),
          style: showTitle
              ? theme.textTheme.bodyMedium
              : theme.textTheme.titleMedium?.copyWith(
                  fontSize: 17,
                  height: 26 / 17,
                  fontWeight: FontWeight.w600,
                ),
        ),
      ),
      if (d.facts.isNotEmpty) ...[
        gap,
        for (final (i, f) in d.facts.indexed)
          _FactRow(key: Key('ix_fact_$i'), fact: f, locale: loc),
      ],
      if (d.lines.isNotEmpty) ...[
        gap,
        for (final (i, l) in d.lines.indexed)
          flash(lineKey(l, i), _LineRow(line: l, locale: loc)),
      ],
      if (d.totals.isNotEmpty) ...[
        Divider(height: 20, color: scheme.outlineVariant),
        for (final (i, t) in d.totals.indexed)
          flash(
            'total:$i',
            Padding(
              key: Key('ix_total_$i'),
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(
                    child: StarSphereBidiText(
                      t.label.pick(loc),
                      style: t.emphasis
                          ? theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            )
                          : theme.textTheme.bodyMedium,
                    ),
                  ),
                  const SizedBox(width: 12),
                  StarSphereMoneyText(
                    t.amount,
                    style: t.emphasis
                        ? theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          )
                        : theme.textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          ),
      ],
      if (d.warnings.isNotEmpty) ...[
        gap,
        for (final (i, w) in d.warnings.indexed)
          Container(
            key: Key('ix_warning_$i'),
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: colors.warningContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 18,
                  color: colors.warning,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StarSphereBidiText(
                    w.pick(loc),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }
}

class _FactRow extends StatelessWidget {
  const _FactRow({required this.fact, required this.locale, super.key});

  final InteractionFact fact;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: StarSphereBidiText(
              fact.label.pick(locale),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: StarSphereBidiText(
              fact.value.pick(locale),
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}

class _LineRow extends StatelessWidget {
  const _LineRow({required this.line, required this.locale});

  final InteractionLine line;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = StarSphereInteractionTheme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final l = line;
    return Padding(
      key: Key('ix_line_${l.id}'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (l.image != null) ...[
            StarSphereInteractionImage(
              l.image!,
              width: style.thumbnailSize,
              height: style.thumbnailSize,
              borderRadius: 8,
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StarSphereBidiText(
                  l.label.pick(locale),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (l.detail != null)
                  StarSphereBidiText(l.detail!.pick(locale), style: muted),
                if (l.quantity != null || l.unitPrice != null)
                  Wrap(
                    spacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (l.quantity != null)
                        StarSphereNumberText('${l.quantity}', style: muted),
                      if (l.quantity != null && l.unitPrice != null)
                        Text('×', style: muted),
                      if (l.unitPrice != null)
                        StarSphereMoneyText(l.unitPrice!, style: muted),
                    ],
                  ),
              ],
            ),
          ),
          if (l.amount != null) ...[
            const SizedBox(width: 12),
            StarSphereMoneyText(l.amount!, style: theme.textTheme.bodyMedium),
          ],
        ],
      ),
    );
  }
}
