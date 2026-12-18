import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_ix_kit.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_surface_motion.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_typed_value.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// The read-only part of a proposal (design "Review"), top to bottom: the
/// high-risk strip (with the total), the header (off in the surface, whose
/// header names the review), the summary sentence, the facts (delivery
/// to, payment), the order lines, the warnings, the totals and the images
/// (≤ 4). The form and the buttons are added by the card. Every string is
/// its own bidi isolate; amounts are the provider's, never computed.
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
    this.pinTotal = false,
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
  /// the review: the summary sentence comes first.
  final bool showTitle;

  /// Voice panel: smaller header images.
  final bool compact;

  /// Show at most this many lines until "+ n" is tapped (null: all).
  final int? collapseLinesAfter;

  /// The total ([pinnedTotalIndex]) is drawn by the sticky footer (design
  /// "in a sheet the total is pinned with the footer"), not here.
  final bool pinTotal;

  /// The design's line limit in a sheet outside Focus.
  static const linesBeforeCollapse = 4;

  /// The design's line limit of a review card in the conversation.
  static const linesBeforeCollapseInline = 2;

  /// The total the review leads with: the first `emphasis` one. Null when
  /// the provider marked none (every total is then a quiet row).
  static int? pinnedTotalIndex(ProposalDocument d) {
    for (final (i, t) in d.totals.indexed) {
      if (t.emphasis) return i;
    }
    return null;
  }

  @override
  State<StarSphereProposalBody> createState() => _StarSphereProposalBodyState();
}

class _StarSphereProposalBodyState extends State<StarSphereProposalBody> {
  bool _allLines = false;

  static String _lineKey(InteractionLine l, int i) =>
      l.id.isEmpty ? 'line:#$i' : 'line:${l.id}';

  @override
  Widget build(BuildContext context) {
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
    const gap = SizedBox(height: 10);
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    Widget flash(String key, Widget child) =>
        reduce || flashToken == null || !changed.contains(key)
        ? child
        : StarSphereValueFlash(on: true, token: flashToken, child: child);

    // Lines beyond the limit stay hidden unless one of them changed in
    // this revision (never confirm a value the user cannot see).
    final limit = widget.collapseLinesAfter;
    final hiddenChanged =
        limit != null &&
        d.lines.indexed
            .skip(limit)
            .any((e) => changed.contains(_lineKey(e.$2, e.$1)));
    final collapsed =
        limit != null && !_allLines && !hiddenChanged && d.lines.length > limit;
    final pinned = StarSphereProposalBody.pinnedTotalIndex(d);
    final total = pinned == null ? null : d.totals[pinned];

    final children = <Widget>[
      // Design "High risk": an error strip that says the amount.
      if (high)
        StarSphereIxNotice(
          key: const Key('ix_high_risk'),
          tone: InteractionTone.negative,
          liveRegion: false,
          text: total == null
              ? l10n.ixHighRisk
              // The amount stays one LTR run inside the sentence.
              : l10n.ixHighRiskAmount(
                  '\u2066${starSphereMoneyLabel(total.amount, arabicIndicDigits: style.arabicIndicDigits)}\u2069',
                ),
        ),
      if (showTitle)
        // Design "Review" header: icon tile, title, revision pill.
        StarSphereCardHeader(
          icon: d.form != null
              ? Icons.edit_note_rounded
              : Icons.receipt_long_outlined,
          title: d.title.pick(loc),
          titleKey: const Key('ix_title'),
          trailing: widget.headerTrailing,
        ),
      flash(
        'summary',
        StarSphereBidiText(
          d.summary.pick(loc),
          key: const Key('ix_summary'),
          style: starSphereIxText(
            context,
            15,
            FontWeight.w700,
            skin.ink,
            height: 22,
          ),
        ),
      ),
      if (d.facts.isNotEmpty)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, f) in d.facts.indexed)
              StarSphereFactRow(
                f,
                key: Key('ix_fact_$i'),
                divider: i < d.facts.length - 1,
              ),
          ],
        ),
      if (d.lines.isNotEmpty)
        StarSphereOrderLines(
          lines: d.lines,
          collapseAfter: collapsed ? limit : null,
          onShowAll: () => setState(() => _allLines = true),
          wrap: (l, i, child) => flash(_lineKey(l, i), child),
        ),
      // Design: the warnings sit between the lines and the totals, each
      // with its icon and words.
      for (final (i, w) in d.warnings.indexed)
        StarSphereIxNotice(
          key: Key('ix_warning_$i'),
          text: w.pick(loc),
          liveRegion: false,
        ),
      if (d.totals.isNotEmpty &&
          !(widget.pinTotal && pinned != null && d.totals.length == 1))
        _totals(
          context,
          d.totals,
          skipTotal: widget.pinTotal,
          wrap: (i, child) => flash('total:$i', child),
        ),
      if (d.images.isNotEmpty)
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
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, c) in children.indexed) ...[if (i > 0) gap, c],
      ],
    );
  }
}

/// The order lines of a review or a receipt (design "Order line"): the
/// 44 px image (every line has its tile when one has a picture), the
/// quantity chip, the name with its detail (and the provider's unit
/// price), the amount at the end; a `--ln` divider between lines. With
/// [collapseAfter] only that many show, then "+ n items" ([onShowAll]).
class StarSphereOrderLines extends StatelessWidget {
  const StarSphereOrderLines({
    required this.lines,
    this.collapseAfter,
    this.onShowAll,
    this.wrap,
    super.key,
  });

  final List<InteractionLine> lines;
  final int? collapseAfter;
  final VoidCallback? onShowAll;

  /// Wraps line [i]'s row (the review's change flash).
  final Widget Function(InteractionLine line, int i, Widget child)? wrap;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final l10n = NexaLocalizations.of(context);
    final loc = starSphereInteractionLocale(context);
    final indic = StarSphereInteractionTheme.of(context).arabicIndicDigits;
    final limit = collapseAfter;
    final shown = limit == null ? lines : lines.take(limit).toList();
    final tiles = lines.any((l) => l.image != null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, l) in shown.indexed)
          (wrap ?? (_, _, c) => c)(
            l,
            i,
            StarSphereIxOrderLine(
              key: Key('ix_line_${l.id}'),
              name: l.label.pick(loc),
              quantity: l.quantity == null
                  ? null
                  : '×${starSphereDigits(context, '${l.quantity}')}',
              // The provider's unit price stays with the line's detail.
              detail: [
                if (l.detail != null) l.detail!.pick(loc),
                if (l.unitPrice != null)
                  starSphereMoneyLabel(l.unitPrice!, arabicIndicDigits: indic),
              ].where((t) => t.isNotEmpty).join(' · '),
              amount: l.amount,
              image: l.image,
              showImage: tiles,
              divider: i > 0,
            ),
          ),
        if (limit != null && lines.length > limit)
          // Design: "+n أصناف أخرى", centred, `--acI`, on the divider.
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: skin.line)),
            ),
            child: TextButton(
              key: const Key('ix_lines_more'),
              style: TextButton.styleFrom(
                foregroundColor: skin.accentInk,
                minimumSize: const Size.fromHeight(44),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                shape: const RoundedRectangleBorder(),
                textStyle: starSphereIxText(
                  context,
                  13.5,
                  FontWeight.w700,
                  skin.accentInk,
                ),
              ),
              onPressed: onShowAll,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      starSphereDigits(
                        context,
                        l10n.ixMoreLines(lines.length - limit),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Icon(Icons.keyboard_arrow_down_rounded, size: 16),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Whether [m] is a deduction (a discount line): only from its sign, never
/// from its words.
bool _negative(InteractionMoney m) {
  final a = m.amount.trimLeft();
  return a.startsWith('-') || a.startsWith('−');
}

/// The totals block (design "Totals block"): the quiet rows (a discount in
/// `--ok`), then the first `emphasis` total (16 / 800) above a divider.
/// [skipTotal]: that total is pinned in the footer instead. Each row keeps
/// `ix_total_<index>`.
Widget _totals(
  BuildContext context,
  List<InteractionTotal> totals, {
  bool skipTotal = false,
  Widget Function(int i, Widget child)? wrap,
}) {
  final loc = starSphereInteractionLocale(context);
  Widget w(int i, Widget c) => wrap == null ? c : wrap(i, c);
  int? pinned;
  for (final (i, t) in totals.indexed) {
    if (t.emphasis) {
      pinned = i;
      break;
    }
  }
  final total = pinned == null ? null : totals[pinned];
  return StarSphereIxTotals(
    rows: [
      for (final (i, t) in totals.indexed)
        if (i != pinned)
          StarSphereIxTotalRow(
            key: Key('ix_total_$i'),
            label: t.label.pick(loc),
            value: w(i, StarSphereMoneyText(t.amount)),
            discount: _negative(t.amount),
          ),
    ],
    totalLabel: skipTotal ? null : total?.label.pick(loc),
    total: skipTotal || total == null
        ? null
        : w(pinned!, StarSphereMoneyText(total.amount)),
    totalKey: pinned == null ? null : Key('ix_total_$pinned'),
  );
}

/// The pinned total of a review's sticky footer (design: 17 / 800 above
/// the buttons), keyed `ix_total_<index>` like the body's.
class StarSpherePinnedTotal extends StatelessWidget {
  const StarSpherePinnedTotal({
    required this.document,
    this.changed = false,
    this.flashToken,
    super.key,
  });

  final ProposalDocument document;

  /// The total changed in this revision: it flashes once.
  final bool changed;
  final Object? flashToken;

  @override
  Widget build(BuildContext context) {
    final i = StarSphereProposalBody.pinnedTotalIndex(document);
    if (i == null) return const SizedBox.shrink();
    final t = document.totals[i];
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final Widget amount = StarSphereMoneyText(t.amount);
    return StarSphereIxTotals(
      pinned: true,
      totalKey: Key('ix_total_$i'),
      totalLabel: t.label.pick(starSphereInteractionLocale(context)),
      total: reduce || !changed || flashToken == null
          ? amount
          : StarSphereValueFlash(on: true, token: flashToken!, child: amount),
    );
  }
}

/// Lines and totals as a review shows them (the order lines, then the
/// totals block). Shared with receipts; [collapseAfter] shows that many
/// lines and "+ n items". Never computes: only the provider's Money
/// values are shown.
class StarSphereInteractionLines extends StatefulWidget {
  const StarSphereInteractionLines({
    this.lines = const [],
    this.totals = const [],
    this.collapseAfter,
    super.key,
  });

  final List<InteractionLine> lines;
  final List<InteractionTotal> totals;
  final int? collapseAfter;

  @override
  State<StarSphereInteractionLines> createState() =>
      _StarSphereInteractionLinesState();
}

class _StarSphereInteractionLinesState
    extends State<StarSphereInteractionLines> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final limit = widget.collapseAfter;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.lines.isNotEmpty)
          StarSphereOrderLines(
            lines: widget.lines,
            collapseAfter: _all ? null : limit,
            onShowAll: () => setState(() => _all = true),
          ),
        if (widget.lines.isNotEmpty && widget.totals.isNotEmpty)
          const SizedBox(height: 10),
        if (widget.totals.isNotEmpty) _totals(context, widget.totals),
      ],
    );
  }
}
