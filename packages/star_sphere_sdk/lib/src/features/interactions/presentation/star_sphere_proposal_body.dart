import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_surface_motion.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_typed_value.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// The read-only part of a proposal (design "Review block"), top to
/// bottom: the high-risk banner, title (off in the surface), the summary
/// sentence first, then lines, totals (the emphasised one larger), facts,
/// warnings and images (≤ 4). The form and the buttons are added by the
/// card. Every string is its own bidi isolate; amounts are the provider's,
/// never computed.
///
/// With [collapseLinesAfter] (outside Focus) only that many lines show,
/// followed by "+ n items", which shows the rest. A line that changed in
/// this revision is never hidden: the block opens by itself.
class StarSphereProposalBody extends StatefulWidget {
  const StarSphereProposalBody({
    required this.document,
    this.compact = false,
    this.showTitle = true,
    this.changed = const {},
    this.flashToken,
    this.collapseLinesAfter,
    this.headerTrailing,
    super.key,
  });

  final ProposalDocument document;

  /// With [showTitle]: the pill at the end of the card header (the
  /// revision, or the review's state).
  final Widget? headerTrailing;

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

  /// Show at most this many lines until "+ n" is tapped (null: all).
  final int? collapseLinesAfter;

  /// The design's line limit outside Focus.
  static const linesBeforeCollapse = 4;

  @override
  State<StarSphereProposalBody> createState() => _StarSphereProposalBodyState();
}

class _StarSphereProposalBodyState extends State<StarSphereProposalBody> {
  bool _allLines = false;

  static String _lineKey(InteractionLine l, int i) =>
      l.id.isEmpty ? 'line:#$i' : 'line:${l.id}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final skin = StarSphereSkin.of(context);
    final style = StarSphereInteractionTheme.of(context);
    final loc = starSphereInteractionLocale(context);
    final l10n = NexaLocalizations.of(context);
    final d = widget.document;
    final changed = widget.changed;
    final flashToken = widget.flashToken;
    final showTitle = widget.showTitle;
    final compact = widget.compact;
    final high = d.risk == InteractionRisk.high;
    final riskColor = style.highRiskColor ?? skin.error;
    const gap = SizedBox(height: 10);
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    Widget flash(String key, Widget child) =>
        reduce || flashToken == null || !changed.contains(key)
        ? child
        : StarSphereValueFlash(on: true, token: flashToken, child: child);
    String lineKey(InteractionLine l, int i) => _lineKey(l, i);

    // Lines beyond the limit stay hidden unless one of them changed in
    // this revision (never confirm a value the user cannot see).
    final limit = widget.collapseLinesAfter;
    final hiddenChanged =
        limit != null &&
        d.lines.indexed
            .skip(limit)
            .any((e) => changed.contains(lineKey(e.$2, e.$1)));
    final collapsed =
        limit != null && !_allLines && !hiddenChanged && d.lines.length > limit;
    final lines = collapsed ? d.lines.take(limit).toList() : d.lines;

    final children = <Widget>[
      if (high)
        Container(
          key: const Key('ix_high_risk'),
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: skin.errorSoft,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Icon(Icons.warning_amber_rounded, size: 18, color: riskColor),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  NexaLocalizations.of(context).ixHighRisk,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 13.5,
                    height: 19 / 13.5,
                    color: riskColor,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      if (showTitle) ...[
        // Design "Order review" header: icon tile, title, revision pill.
        StarSphereCardHeader(
          icon: d.form != null
              ? Icons.edit_note_rounded
              : Icons.receipt_long_outlined,
          title: d.title.pick(loc),
          titleKey: const Key('ix_title'),
          trailing: widget.headerTrailing,
        ),
        const SizedBox(height: 10),
      ],
      flash(
        'summary',
        StarSphereBidiText(
          d.summary.pick(loc),
          key: const Key('ix_summary'),
          style: showTitle
              ? theme.textTheme.bodyMedium?.copyWith(
                  fontSize: 14.5,
                  height: 22 / 14.5,
                  fontWeight: FontWeight.w600,
                  color: skin.ink,
                )
              : theme.textTheme.titleMedium?.copyWith(
                  fontSize: 17,
                  height: 26 / 17,
                  fontWeight: FontWeight.w600,
                ),
        ),
      ),
      if (lines.isNotEmpty) ...[
        gap,
        for (final (i, l) in lines.indexed)
          flash(
            lineKey(l, i),
            _Hairline(
              top: i > 0,
              child: _LineRow(line: l, locale: loc),
            ),
          ),
        if (collapsed)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const Key('ix_lines_more'),
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: () => setState(() => _allLines = true),
              child: Text(l10n.ixMoreLines(d.lines.length - limit)),
            ),
          ),
      ],
      if (d.totals.isNotEmpty) ...[
        if (lines.isEmpty) const SizedBox(height: 6),
        for (final (i, t) in d.totals.indexed)
          flash(
            'total:$i',
            _Hairline(
              top: lines.isNotEmpty || i > 0,
              child: Padding(
                key: Key('ix_total_$i'),
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: _AmountRow(
                  start: StarSphereBidiText(
                    t.label.pick(loc),
                    style: _totalLabelStyle(context, t),
                  ),
                  amount: StarSphereMoneyText(
                    t.amount,
                    style: _totalAmountStyle(context, t),
                  ),
                ),
              ),
            ),
          ),
      ],
      if (d.facts.isNotEmpty) ...[
        gap,
        for (final (i, f) in d.facts.indexed)
          _FactRow(key: Key('ix_fact_$i'), fact: f, locale: loc),
      ],
      if (d.warnings.isNotEmpty) ...[
        gap,
        for (final (i, w) in d.warnings.indexed)
          Container(
            key: Key('ix_warning_$i'),
            margin: const EdgeInsets.only(bottom: 6),
            // Design warning strip: icon and words (never colour alone).
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: skin.warnSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.warning_amber_rounded, size: 18, color: skin.warn),
                const SizedBox(width: 10),
                Expanded(
                  child: StarSphereBidiText(
                    w.pick(loc),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13.5,
                      height: 19 / 13.5,
                      color: skin.warn,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
      if (d.images.isNotEmpty) ...[
        gap,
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
                color: StarSphereSkin.of(context).muted,
              ),
            ),
          ),
          const SizedBox(width: 12),
          // Typed (`interactions.values/1`) when drawn here, else the
          // provider's own text.
          Expanded(flex: 3, child: StarSphereFactValue(fact)),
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
    final skin = StarSphereSkin.of(context);
    final style = StarSphereInteractionTheme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: skin.muted);
    // Design "Order review" line: the label muted, the amount in ink.
    final text = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 14,
      height: 20 / 14,
    );
    final l = line;
    return Padding(
      key: Key('ix_line_${l.id}'),
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: _AmountRow(
        crossAxisAlignment: CrossAxisAlignment.start,
        leading: l.image == null
            ? null
            : StarSphereInteractionImage(
                l.image!,
                width: style.thumbnailSize,
                height: style.thumbnailSize,
                borderRadius: 8,
              ),
        amount: l.amount == null
            ? null
            : StarSphereMoneyText(
                l.amount!,
                style: text?.copyWith(color: skin.ink),
              ),
        start: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StarSphereBidiText(
              l.label.pick(locale),
              style: text?.copyWith(color: skin.muted),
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
    );
  }
}

/// A row of the review block: [start] takes the width, [amount] sits at
/// the end. The amount never takes more than [_amountShare] of the row: a
/// long amount at a large text size in a narrow card wraps inside that
/// share instead of overflowing the row (at ordinary sizes it fits and the
/// row is unchanged).
class _AmountRow extends StatelessWidget {
  const _AmountRow({
    required this.start,
    this.amount,
    this.leading,
    this.crossAxisAlignment = CrossAxisAlignment.center,
  });

  final Widget start;
  final Widget? amount;
  final Widget? leading;
  final CrossAxisAlignment crossAxisAlignment;

  static const _amountShare = 0.6;

  @override
  Widget build(BuildContext context) {
    final amount = this.amount;
    Widget row(Widget? end) => Row(
      crossAxisAlignment: crossAxisAlignment,
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: 10)],
        Expanded(child: start),
        if (end != null) ...[const SizedBox(width: 12), end],
      ],
    );
    if (amount == null) return row(null);
    return LayoutBuilder(
      builder: (context, box) => row(
        box.maxWidth.isFinite
            ? ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: box.maxWidth * _amountShare,
                ),
                child: amount,
              )
            : amount,
      ),
    );
  }
}

/// Lines and totals as a review shows them (label, detail, quantity ×
/// unit price, amount; the `emphasis` total larger). Shared with receipts.
/// Never computes: only the provider's Money values are shown.
class StarSphereInteractionLines extends StatelessWidget {
  const StarSphereInteractionLines({
    this.lines = const [],
    this.totals = const [],
    super.key,
  });

  final List<InteractionLine> lines;
  final List<InteractionTotal> totals;

  @override
  Widget build(BuildContext context) {
    final loc = starSphereInteractionLocale(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, l) in lines.indexed)
          _Hairline(
            top: i > 0,
            child: _LineRow(line: l, locale: loc),
          ),
        for (final (i, t) in totals.indexed)
          _Hairline(
            top: lines.isNotEmpty || i > 0,
            child: Padding(
              key: Key('ix_total_$i'),
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: _AmountRow(
                start: StarSphereBidiText(
                  t.label.pick(loc),
                  style: _totalLabelStyle(context, t),
                ),
                amount: StarSphereMoneyText(
                  t.amount,
                  style: _totalAmountStyle(context, t),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A row of lines and totals with the design's one hairline above it
/// (none above the first).
class _Hairline extends StatelessWidget {
  const _Hairline({required this.top, required this.child});

  final bool top;
  final Widget child;

  @override
  Widget build(BuildContext context) => top
      ? DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: StarSphereSkin.of(context).line),
            ),
          ),
          child: child,
        )
      : child;
}

/// A total's label: the emphasised one bold in ink, the others muted.
TextStyle? _totalLabelStyle(BuildContext context, InteractionTotal t) {
  final skin = StarSphereSkin.of(context);
  final base = Theme.of(
    context,
  ).textTheme.bodyMedium?.copyWith(fontSize: 14, height: 20 / 14);
  return t.emphasis
      ? base?.copyWith(fontWeight: FontWeight.w700, color: skin.ink)
      : base?.copyWith(color: skin.muted);
}

/// A total's amount: in ink, the emphasised one bold.
TextStyle? _totalAmountStyle(BuildContext context, InteractionTotal t) {
  final base = Theme.of(context).textTheme.bodyMedium?.copyWith(
    fontSize: 14,
    height: 20 / 14,
    color: StarSphereSkin.of(context).ink,
  );
  return t.emphasis ? base?.copyWith(fontWeight: FontWeight.w700) : base;
}
