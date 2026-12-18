import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

// The shared interaction kit (design "Component kit" + "Component spec").
// Every size, radius and type value below is the spec's; every colour is a
// skin token (`StarSphereSkin`), so any accent works. Each component is
// drawn once here and placed by the lists, details, forms, reviews and
// receipts.

/// A text style of the kit: [size] / [weight] in [color], line height
/// 1.45 × size unless [height] (a line box in dp) is given. The font comes
/// from the theme (the skin's family).
TextStyle starSphereIxText(
  BuildContext context,
  double size,
  FontWeight weight,
  Color color, {
  double? height,
}) => (Theme.of(context).textTheme.bodyMedium ?? const TextStyle()).copyWith(
  fontSize: size,
  fontWeight: weight,
  color: color,
  height: height == null ? 1.45 : height / size,
  letterSpacing: 0,
);

/// The ink and the soft fill of [tone] (`--ok/--okS`, `--wa/--waS`,
/// `--er/--erS`, `--in/--inS`; neutral: `--mut` on `--sf2`).
({Color ink, Color fill}) starSphereIxTone(
  BuildContext context,
  InteractionTone tone,
) {
  final s = StarSphereSkin.of(context);
  return switch (tone) {
    InteractionTone.neutral => (ink: s.muted, fill: s.surface2),
    InteractionTone.positive => (ink: s.ok, fill: s.okSoft),
    InteractionTone.warning => (ink: s.warn, fill: s.warnSoft),
    InteractionTone.negative => (ink: s.error, fill: s.errorSoft),
    InteractionTone.info => (ink: s.info, fill: s.infoSoft),
  };
}

// ------------------------------------------------------------- Buttons

/// The primary (accent) pill: `--ac` / `--acT` (Glass: the `--acG`
/// gradient), 15.5 / 800, padding 0 20; 52 tall in a footer ([footer]),
/// 44 in a row. Disabled: `--sf2` / `--mut`.
ButtonStyle starSphereIxPrimaryStyle(
  BuildContext context, {
  bool footer = true,
}) {
  final skin = StarSphereSkin.of(context);
  return starSpherePrimaryStyle(skin).merge(
    ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(64, footer ? 52 : 44)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 20),
      ),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      elevation: const WidgetStatePropertyAll(0),
      textStyle: WidgetStatePropertyAll(
        starSphereIxText(context, 15.5, FontWeight.w800, skin.onAccent),
      ),
    ),
  );
}

/// The secondary pill: `--sf2` / `--ink`, 15 / 700, padding 0 20; 52 tall
/// in a footer, 44 in a row.
ButtonStyle starSphereIxSecondaryStyle(
  BuildContext context, {
  bool footer = true,
}) {
  final skin = StarSphereSkin.of(context);
  return FilledButton.styleFrom(
    backgroundColor: skin.surface2,
    foregroundColor: skin.ink,
    disabledBackgroundColor: skin.surface2,
    disabledForegroundColor: skin.muted,
    minimumSize: Size(64, footer ? 52 : 44),
    padding: const EdgeInsets.symmetric(horizontal: 20),
    shape: const StadiumBorder(),
    elevation: 0,
    textStyle: starSphereIxText(context, 15, FontWeight.w700, skin.ink),
  );
}

/// A row's quiet text action ("Details"): `--acI`, 14 / 700, no fill,
/// 44 tall, padding 0 8.
ButtonStyle starSphereIxTextActionStyle(BuildContext context) {
  final skin = StarSphereSkin.of(context);
  return TextButton.styleFrom(
    foregroundColor: skin.accentInk,
    disabledForegroundColor: skin.muted,
    minimumSize: const Size(44, 44),
    padding: const EdgeInsets.symmetric(horizontal: 8),
    shape: const StadiumBorder(),
    textStyle: starSphereIxText(context, 14, FontWeight.w700, skin.accentInk),
  );
}

// ------------------------------------------------------- Header pieces

/// The card header's icon tile: 36 × 36, radius 12, `--acI` icon (18) on
/// `--acS`.
class StarSphereIxIconTile extends StatelessWidget {
  const StarSphereIxIconTile(this.icon, {this.size = 36, super.key});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: skin.accentSoft,
          borderRadius: BorderRadius.circular(size / 3),
        ),
        child: Icon(icon, size: size / 2, color: skin.accentInk),
      ),
    );
  }
}

/// The card header's count chip: 24 tall (min 28 wide), padding 0 8,
/// `--sf2`, 12.5 / 700 ink. [text] is already formatted (host digits).
class StarSphereIxCountChip extends StatelessWidget {
  const StarSphereIxCountChip(this.text, {this.semanticsLabel, super.key});

  final String text;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 28, minHeight: 24),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: skin.surface2,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        semanticsLabel: semanticsLabel,
        textDirection: TextDirection.ltr,
        maxLines: 1,
        style: starSphereIxText(
          context,
          12.5,
          FontWeight.w700,
          skin.ink,
          height: 18,
        ),
      ),
    );
  }
}

// ------------------------------------------------------- Image tile

/// An item's picture, or its initial on a tinted tile (design "Image tile
/// and fallback"): 64 in a row (radius 16), 44 on an order line (12), full
/// width in a tile or gallery (12 / 18). The fallback letter is 42 % of
/// the height, 800, `--acI` on `--acS`. Without a picture or a name: a
/// `--sf2` placeholder. A picture that fails to load falls back the same
/// way. No picture is ever invented.
class StarSphereIxImageTile extends StatelessWidget {
  const StarSphereIxImageTile({
    required this.height,
    this.image,
    this.name,
    this.width,
    this.radius = 16,
    super.key,
  });

  final InteractionImage? image;

  /// Its initial is the fallback.
  final String? name;

  /// Null: as wide as the parent allows.
  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final fallback = _Fallback(
      name: name,
      width: width,
      height: height,
      radius: radius,
    );
    final img = image;
    if (img == null) return fallback;
    return StarSphereInteractionImage(
      img,
      width: width,
      height: height,
      borderRadius: radius,
      fallback: fallback,
    );
  }
}

class _Fallback extends StatelessWidget {
  const _Fallback({
    required this.name,
    required this.width,
    required this.height,
    required this.radius,
  });

  final String? name;
  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final n = name?.trim() ?? '';
    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: n.isEmpty ? skin.surface2 : skin.accentSoft,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: ExcludeSemantics(
        child: n.isEmpty
            ? Icon(Icons.image_outlined, size: 20, color: skin.muted)
            : Text(
                n.characters.first,
                textScaler: TextScaler.noScaling,
                style: starSphereIxText(
                  context,
                  height * 0.42,
                  FontWeight.w800,
                  skin.accentInk,
                  height: height * 0.42 * 1.2,
                ),
              ),
      ),
    );
  }
}

// ------------------------------------------------------- Pills

/// A status pill (design "Status pill"): 22 tall, padding 2 9, a 6 px dot
/// and the label (12 / 700) in the tone's colour on its soft fill. The
/// words carry the meaning; the colour only supports it.
class StarSphereIxStatusPill extends StatelessWidget {
  const StarSphereIxStatusPill({
    required this.label,
    this.tone = InteractionTone.neutral,
    this.icon,
    this.labelKey,
    super.key,
  });

  final String label;
  final InteractionTone tone;

  /// Replaces the dot (e.g. ✓ on "Chosen").
  final IconData? icon;
  final Key? labelKey;

  @override
  Widget build(BuildContext context) {
    final c = starSphereIxTone(context, tone);
    return Container(
      constraints: const BoxConstraints(minHeight: 22),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
      decoration: BoxDecoration(
        color: c.fill,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null)
            Icon(icon, size: 13, color: c.ink)
          else
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: c.ink, shape: BoxShape.circle),
            ),
          const SizedBox(width: 5),
          Flexible(
            child: StarSphereBidiText(
              label,
              key: labelKey,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: starSphereIxText(
                context,
                12,
                FontWeight.w700,
                c.ink,
                height: 18,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A badge (design "Badge"): 23 tall, padding 3 9, 12 / 600. Accent
/// (`--acI` on `--acS`, the default), a [tone] (its ink on its soft fill)
/// or [neutral] (`--mut` on `--sf2`).
class StarSphereIxBadge extends StatelessWidget {
  const StarSphereIxBadge(
    this.label, {
    this.tone,
    this.neutral = false,
    this.icon,
    super.key,
  });

  final String label;
  final InteractionTone? tone;
  final bool neutral;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final c = neutral
        ? (ink: skin.muted, fill: skin.surface2)
        : tone != null
        ? starSphereIxTone(context, tone!)
        : (ink: skin.accentInk, fill: skin.accentSoft);
    return Container(
      constraints: const BoxConstraints(minHeight: 23),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: c.fill,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: c.ink),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: StarSphereBidiText(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: starSphereIxText(
                context,
                12,
                FontWeight.w600,
                c.ink,
                height: 17,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------- Facts

/// One fact chip (design "Fact chip / typed value"): an optional 14 px
/// icon, a 4 px gap, the text 12.5 / 400 `--mut`. [strong] is the rating
/// look: 13 / 700 ink with the star in `--acL`.
class StarSphereIxFactChip extends StatelessWidget {
  const StarSphereIxFactChip({
    required this.text,
    this.icon,
    this.strong = false,
    this.semanticsLabel,
    super.key,
  });

  final String text;
  final IconData? icon;
  final bool strong;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final style = strong
        ? starSphereIxText(context, 13, FontWeight.w700, skin.ink, height: 18)
        : starSphereIxText(
            context,
            12.5,
            FontWeight.w400,
            skin.muted,
            height: 18,
          );
    return Semantics(
      label: semanticsLabel ?? text,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: strong ? skin.accentLine : skin.muted),
            SizedBox(width: strong ? 3 : 4),
          ],
          Flexible(child: StarSphereBidiText(text, style: style)),
        ],
      ),
    );
  }
}

/// A line of fact chips: 12 apart, wrapping (4 between lines).
class StarSphereIxFactLine extends StatelessWidget {
  const StarSphereIxFactLine({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 12,
    runSpacing: 4,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: children,
  );
}

/// A label / value fact row (design "Fact row"): padding 8 0, gap 16,
/// label 14 / 400 `--mut` at the start, value 14 / 500 ink at the end
/// (wraps, never clipped), an optional `--ln` divider under it.
class StarSphereIxFactRow extends StatelessWidget {
  const StarSphereIxFactRow({
    required this.label,
    required this.value,
    this.divider = false,
    super.key,
  });

  final String label;

  /// Drawn with the value style as its default text style, end-aligned.
  final Widget value;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        // The label's unused share goes between the two: the value keeps
        // to the end edge.
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: StarSphereBidiText(
              label,
              style: starSphereIxText(context, 14, FontWeight.w400, skin.muted),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.topEnd,
              child: DefaultTextStyle.merge(
                textAlign: TextAlign.end,
                style: starSphereIxText(context, 14, FontWeight.w500, skin.ink),
                child: value,
              ),
            ),
          ),
        ],
      ),
    );
    if (!divider) return row;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: skin.line)),
      ),
      child: row,
    );
  }
}

// ------------------------------------------------------- Money

/// A price (design "Money"): the price 15 / 700 ink (19 in a detail, 14 in
/// a grid tile: [size]) then, 6 apart on the baseline, the old price 12.5
/// struck through in `--mut` (its amount only). One semantics label says
/// both in words. Nothing is computed.
class StarSphereIxMoney extends StatelessWidget {
  const StarSphereIxMoney(
    this.price, {
    this.original,
    this.size = 15,
    super.key,
  });

  final InteractionMoney price;
  final InteractionMoney? original;
  final double size;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final l10n = NexaLocalizations.of(context);
    final indic = StarSphereInteractionTheme.of(context).arabicIndicDigits;
    final now = starSphereMoneyLabel(price, arabicIndicDigits: indic);
    final was = original;
    final wasAmount = was?.formatAmount(
      groupSeparator: indic ? '٬' : ',',
      decimalSeparator: indic ? '٫' : '.',
      arabicIndicDigits: indic,
    );
    return Semantics(
      label: was == null
          ? now
          : l10n.ixPriceWas(
              now,
              starSphereMoneyLabel(was, arabicIndicDigits: indic),
            ),
      excludeSemantics: true,
      child: Wrap(
        spacing: 6,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.end,
        children: [
          Text(
            now,
            textDirection: TextDirection.ltr,
            style: starSphereIxText(context, size, FontWeight.w700, skin.ink),
          ),
          if (wasAmount != null)
            Padding(
              padding: EdgeInsets.only(bottom: (size - 12.5) * 0.3),
              child: Text(
                wasAmount,
                key: const Key('ix_price_original'),
                textDirection: TextDirection.ltr,
                style: starSphereIxText(
                  context,
                  12.5,
                  FontWeight.w400,
                  skin.muted,
                ).copyWith(decoration: TextDecoration.lineThrough),
              ),
            ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------- Sections

/// A section header (design "Section header"): padding-top 6, the title
/// 14 / 700 ink and an optional link 13 / 700 `--acI` at the end.
class StarSphereIxSectionHeader extends StatelessWidget {
  const StarSphereIxSectionHeader({
    required this.title,
    this.linkLabel,
    this.onLink,
    super.key,
  });

  final String title;
  final String? linkLabel;
  final VoidCallback? onLink;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final link = linkLabel;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: StarSphereBidiText(
                title,
                style: starSphereIxText(context, 14, FontWeight.w700, skin.ink),
              ),
            ),
          ),
          if (link != null)
            TextButton(
              style: starSphereIxTextActionStyle(context).copyWith(
                textStyle: WidgetStatePropertyAll(
                  starSphereIxText(
                    context,
                    13,
                    FontWeight.w700,
                    skin.accentInk,
                  ),
                ),
              ),
              onPressed: onLink,
              child: StarSphereBidiText(link),
            ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------- Order & totals

/// An order line (design "Order line"): padding 10 0, gap 10; an optional
/// 44 px image (radius 12), the quantity chip (min 30 × 26, radius 9,
/// `--sf2`, 12.5 / 700), the name 14.5 / 600 with its detail 12.5 `--mut`,
/// and the amount 14 / 600 at the end. [divider] draws `--ln` above it.
class StarSphereIxOrderLine extends StatelessWidget {
  const StarSphereIxOrderLine({
    required this.name,
    this.quantity,
    this.detail,
    this.amount,
    this.image,
    this.showImage = false,
    this.divider = false,
    super.key,
  });

  final String name;

  /// Already formatted ("×2", host digits).
  final String? quantity;
  final String? detail;
  final InteractionMoney? amount;
  final InteractionImage? image;

  /// Draw the 44 px tile (the image, else the initial).
  final bool showImage;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final qty = quantity;
    final d = detail;
    final a = amount;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showImage || image != null) ...[
              StarSphereIxImageTile(
                image: image,
                name: name,
                width: 44,
                height: 44,
                radius: 12,
              ),
              const SizedBox(width: 10),
            ],
            if (qty != null) ...[
              Container(
                constraints: const BoxConstraints(minWidth: 30, minHeight: 26),
                padding: const EdgeInsets.symmetric(horizontal: 6),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: skin.surface2,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  qty,
                  textDirection: TextDirection.ltr,
                  style: starSphereIxText(
                    context,
                    12.5,
                    FontWeight.w700,
                    skin.ink,
                    height: 18,
                  ),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  StarSphereBidiText(
                    name,
                    style: starSphereIxText(
                      context,
                      14.5,
                      FontWeight.w600,
                      skin.ink,
                      height: 21,
                    ),
                  ),
                  if (d != null && d.isNotEmpty)
                    StarSphereBidiText(
                      d,
                      style: starSphereIxText(
                        context,
                        12.5,
                        FontWeight.w400,
                        skin.muted,
                        height: 18,
                      ),
                    ),
                ],
              ),
            ),
            if (a != null) ...[
              const SizedBox(width: 10),
              // At the end edge, on one line while it fits; a long amount
              // at a large text size wraps inside 60 % of the row, never
              // overflows.
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: _endShare(
                    box,
                    fixed:
                        (showImage || image != null ? 54 : 0) +
                        (qty == null ? 0 : _chipWidth(context, qty) + 10) +
                        10,
                  ),
                ),
                child: StarSphereMoneyText(
                  a,
                  style: starSphereIxText(
                    context,
                    14,
                    FontWeight.w600,
                    skin.ink,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
    if (!divider) return row;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: skin.line)),
      ),
      child: row,
    );
  }
}

/// One row of a [StarSphereIxTotals]: a label and its value (a
/// [StarSphereMoneyText] without a style takes the row's).
@immutable
final class StarSphereIxTotalRow {
  const StarSphereIxTotalRow({
    required this.label,
    required this.value,
    this.discount = false,
    this.key,
  });

  final String label;
  final Widget value;

  /// Drawn in `--ok` (a discount line).
  final bool discount;
  final Key? key;
}

/// A totals block (design "Totals block"): rows padding 3 0, 14 / 400 with
/// `--mut` labels (a discount's value in `--ok`), then the total 16 / 800
/// (17 when [pinned] in a footer) above a `--ln` divider (margin-top 6,
/// padding-top 10). The SDK never computes any of these values.
class StarSphereIxTotals extends StatelessWidget {
  const StarSphereIxTotals({
    this.rows = const [],
    this.totalLabel,
    this.total,
    this.pinned = false,
    this.totalKey,
    super.key,
  });

  final List<StarSphereIxTotalRow> rows;
  final String? totalLabel;
  final Widget? total;
  final bool pinned;
  final Key? totalKey;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    // The value at the end edge, on one line while it fits; a long one at
    // a large text size wraps inside 60 % of the row.
    Widget line(String label, Widget value, TextStyle style, {Key? key}) =>
        LayoutBuilder(
          key: key,
          builder: (context, box) => Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: StarSphereBidiText(label, style: style)),
              const SizedBox(width: 12),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: _endShare(box, fixed: 12),
                ),
                child: DefaultTextStyle.merge(
                  style: style,
                  textAlign: TextAlign.end,
                  child: value,
                ),
              ),
            ],
          ),
        );
    final t = total;
    final body = starSphereIxText(context, 14, FontWeight.w400, skin.ink);
    final strong = starSphereIxText(
      context,
      pinned ? 17 : 16,
      FontWeight.w800,
      skin.ink,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final r in rows)
          Padding(
            key: r.key,
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: line(
              r.label,
              DefaultTextStyle.merge(
                style: TextStyle(color: r.discount ? skin.ok : skin.ink),
                child: r.value,
              ),
              body.copyWith(color: skin.muted),
            ),
          ),
        if (t != null)
          Container(
            margin: EdgeInsets.only(top: rows.isEmpty ? 0 : 6),
            padding: EdgeInsets.only(top: rows.isEmpty ? 0 : 10),
            decoration: rows.isEmpty
                ? null
                : BoxDecoration(
                    border: Border(top: BorderSide(color: skin.line)),
                  ),
            child: line(totalLabel ?? '', t, strong, key: totalKey),
          ),
      ],
    );
  }
}

// ------------------------------------------------------- Notices

/// A warning / notice strip (design "Warning / notice strip"): padding
/// 10 12, radius 14, an 18 px icon, gap 10, the text 13.5 / 500 in the
/// tone's colour on its soft fill, and an optional underlined action
/// 13.5 / 700 at the end (a 44 px target).
class StarSphereIxNotice extends StatelessWidget {
  const StarSphereIxNotice({
    required this.text,
    this.tone = InteractionTone.warning,
    this.icon,
    this.actionLabel,
    this.onAction,
    this.actionKey,
    this.liveRegion = true,
    super.key,
  });

  final String text;
  final InteractionTone tone;

  /// Default by tone: ⚠ (warning, negative), ⓘ (info, neutral), ✓.
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Key? actionKey;
  final bool liveRegion;

  @override
  Widget build(BuildContext context) {
    final c = starSphereIxTone(context, tone);
    final style = starSphereIxText(
      context,
      13.5,
      FontWeight.w500,
      c.ink,
      height: 19,
    );
    final action = actionLabel;
    return Semantics(
      liveRegion: liveRegion,
      container: true,
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: c.fill,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(
              icon ??
                  switch (tone) {
                    InteractionTone.warning ||
                    InteractionTone.negative => Icons.warning_amber_rounded,
                    InteractionTone.positive => Icons.check_circle_outline,
                    _ => Icons.info_outline_rounded,
                  },
              size: 18,
              color: c.ink,
            ),
            const SizedBox(width: 10),
            Expanded(child: StarSphereBidiText(text, style: style)),
            if (action != null)
              InkWell(
                key: actionKey,
                onTap: onAction,
                borderRadius: BorderRadius.circular(8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(start: 10),
                    child: Center(
                      widthFactor: 1,
                      child: StarSphereBidiText(
                        action,
                        style: style.copyWith(
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.underline,
                          decorationColor: c.ink,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A quiet note (design "expired", "offline"): a 16 px icon and the text
/// 13 / 400 `--mut`, gap 8, no fill.
class StarSphereIxQuietNote extends StatelessWidget {
  const StarSphereIxQuietNote({
    required this.text,
    this.icon = Icons.schedule_rounded,
    super.key,
  });

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    return Row(
      children: [
        Icon(icon, size: 16, color: skin.muted),
        const SizedBox(width: 8),
        Expanded(
          child: StarSphereBidiText(
            text,
            style: starSphereIxText(
              context,
              13,
              FontWeight.w400,
              skin.muted,
              height: 19,
            ),
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------- Rows & chips

/// The "Show all (n)" row (design "Show all row"): full width, 48 tall,
/// radius 24, `--sf2`, 14.5 / 700 ink, a 16 px chevron towards the end.
class StarSphereIxShowAllRow extends StatelessWidget {
  const StarSphereIxShowAllRow({
    required this.label,
    required this.onPressed,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    return FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: skin.surface2,
        foregroundColor: skin.ink,
        minimumSize: const Size.fromHeight(48),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        shape: const StadiumBorder(),
        elevation: 0,
        textStyle: starSphereIxText(context, 14.5, FontWeight.w700, skin.ink),
      ),
      onPressed: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: Text(label, textAlign: TextAlign.center)),
          const SizedBox(width: 6),
          const Icon(Icons.chevron_right_rounded, size: 16),
        ],
      ),
    );
  }
}

/// A summary chip (design "Summary chip"): what a finished card folds
/// into. Min height 48, padding 8 14, radius 18 on `--chip`; an 18 px
/// `--acI` icon, gap 10, the title 14 / 700, an optional sub line 12
/// `--mut`, and the outcome pill by tone at the end.
class StarSphereIxSummaryChip extends StatelessWidget {
  const StarSphereIxSummaryChip({
    required this.icon,
    required this.title,
    this.sub,
    this.outcome,
    this.outcomeTone = InteractionTone.positive,
    this.outcomeIcon,
    this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? sub;
  final String? outcome;
  final InteractionTone outcomeTone;

  /// The outcome pill's icon (default: its dot).
  final IconData? outcomeIcon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final s = sub;
    final o = outcome;
    return Material(
      color: skin.chip,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              Icon(icon, size: 18, color: skin.accentInk),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    StarSphereBidiText(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: starSphereIxText(
                        context,
                        14,
                        FontWeight.w700,
                        skin.ink,
                        height: 20,
                      ),
                    ),
                    if (s != null && s.isNotEmpty)
                      StarSphereBidiText(
                        s,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: starSphereIxText(
                          context,
                          12,
                          FontWeight.w400,
                          skin.muted,
                        ),
                      ),
                  ],
                ),
              ),
              if (o != null) ...[
                const SizedBox(width: 10),
                StarSphereIxStatusPill(
                  label: o,
                  tone: outcomeTone,
                  icon: outcomeIcon,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------- Skeletons

/// One skeleton block in `--sk`: [width] in dp, or [widthFactor] of the
/// parent; the radius is half the height unless given.
class StarSphereIxSkeletonBox extends StatelessWidget {
  const StarSphereIxSkeletonBox({
    required this.height,
    this.width,
    this.widthFactor,
    this.radius,
    super.key,
  });

  final double height;
  final double? width;
  final double? widthFactor;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: StarSphereSkin.of(context).skeleton,
        borderRadius: BorderRadius.circular(radius ?? height / 2),
      ),
    );
    if (widthFactor == null) return box;
    return FractionallySizedBox(
      alignment: AlignmentDirectional.centerStart,
      widthFactor: widthFactor,
      child: box,
    );
  }
}

/// A skeleton shaped like a list row (design "Skeleton"): padding 12 0,
/// the 64 px tile (radius 16), then lines of 14 / 12 / 12 (58 %, 82 %,
/// 40 %), 9 apart. Excluded from semantics (the card says it is loading).
class StarSphereIxSkeletonRow extends StatelessWidget {
  const StarSphereIxSkeletonRow({this.divider = false, super.key});

  /// Draws `--ln` above it (a row after the first).
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: divider
            ? BoxDecoration(
                border: Border(top: BorderSide(color: skin.line)),
              )
            : null,
        child: const Row(
          children: [
            StarSphereIxSkeletonBox(width: 64, height: 64, radius: 16),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  StarSphereIxSkeletonBox(height: 14, widthFactor: 0.58),
                  SizedBox(height: 9),
                  StarSphereIxSkeletonBox(height: 12, widthFactor: 0.82),
                  SizedBox(height: 9),
                  StarSphereIxSkeletonBox(height: 12, widthFactor: 0.40),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------- Footers

/// The sticky footer's padding (design: 12 16 20).
const EdgeInsetsGeometry starSphereIxFooterPadding =
    EdgeInsetsDirectional.fromSTEB(16, 12, 16, 20);

/// A sticky footer (design "Sticky footer"): padding 12 16 20 ([padding]:
/// 0 at the sides inside an already padded card), gap 8, a `--ln` divider
/// on top; an optional total row (17 / 800) and note (12.5 `--mut`) above
/// the [actions] (one row, 8 apart, each sized by its own flex). It has no
/// fill of its own: it sits on the sheet's surface.
class StarSphereIxFooter extends StatelessWidget {
  const StarSphereIxFooter({
    required this.actions,
    this.totalLabel,
    this.total,
    this.note,
    this.padding = starSphereIxFooterPadding,
    super.key,
  });

  final List<Widget> actions;
  final String? totalLabel;
  final Widget? total;
  final String? note;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final t = total;
    final n = note;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: skin.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (t != null) ...[
            StarSphereIxTotals(totalLabel: totalLabel, total: t, pinned: true),
            const SizedBox(height: 8),
          ],
          if (n != null && n.isNotEmpty) ...[
            StarSphereBidiText(
              n,
              style: starSphereIxText(
                context,
                12.5,
                FontWeight.w400,
                skin.muted,
              ),
            ),
            const SizedBox(height: 8),
          ],
          // At a very large text size the buttons stack, full width.
          if (MediaQuery.textScalerOf(context).scale(10) > 15)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (i, a) in actions.indexed) ...[
                  if (i > 0) const SizedBox(height: 8),
                  a,
                ],
              ],
            )
          else
            Row(
              children: [
                for (final (i, a) in actions.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  a,
                ],
              ],
            ),
        ],
      ),
    );
  }
}

/// A multi-selection's pinned bar (design "Selection bar"): the footer's
/// box with the count (12.5 `--mut`) and an optional total (16 / 800) at
/// the start and the one submit control at the end. Below a large text
/// size the submit moves under the count instead of squeezing it.
class StarSphereIxSelectionBar extends StatelessWidget {
  const StarSphereIxSelectionBar({
    required this.count,
    required this.submit,
    this.total,
    this.hint,
    this.countKey,
    this.hintKey,
    this.padding = starSphereIxFooterPadding,
    super.key,
  });

  /// "2 selected" (formatted).
  final String count;

  /// The provider's total, when it sent one (never computed here).
  final Widget? total;

  /// A line under the count ("Choose at least 2").
  final String? hint;
  final Widget submit;
  final Key? countKey;
  final Key? hintKey;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final t = total;
    final h = hint;
    final info = Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            count,
            key: countKey,
            style: starSphereIxText(context, 12.5, FontWeight.w400, skin.muted),
          ),
          if (t != null)
            DefaultTextStyle.merge(
              style: starSphereIxText(context, 16, FontWeight.w800, skin.ink),
              child: t,
            ),
          if (h != null)
            Text(
              h,
              key: hintKey,
              style: starSphereIxText(
                context,
                12.5,
                FontWeight.w400,
                skin.muted,
              ),
            ),
        ],
      ),
    );
    final stacked = MediaQuery.textScalerOf(context).scale(10) > 15;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: skin.line)),
      ),
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [info, const SizedBox(height: 8), submit],
            )
          : Row(
              children: [
                Expanded(child: info),
                const SizedBox(width: 12),
                Flexible(child: submit),
              ],
            ),
    );
  }
}

// ------------------------------------------------------- Pick control

/// The look of a [StarSphereIxPickButton].
enum StarSphereIxPickLook {
  /// A grid tile's 44 px round add button: `+` on `--ac`, a check on
  /// `--ok` once picked.
  add,

  /// A row's 24 px round mark: a `--mut` ring, filled `--ac` with a check
  /// once picked.
  mark,
}

/// The control that picks an item of a multi-selection (design "Grid
/// tile" add button, "List row · minimal and selected" mark). A 48 px
/// target; a checkbox to a screen reader ([semanticLabel], checked or
/// not). [onChanged] null: disabled (45 %).
class StarSphereIxPickButton extends StatelessWidget {
  const StarSphereIxPickButton({
    required this.value,
    required this.onChanged,
    required this.semanticLabel,
    this.look = StarSphereIxPickLook.add,
    super.key,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String semanticLabel;
  final StarSphereIxPickLook look;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final on = onChanged;
    final add = look == StarSphereIxPickLook.add;
    final size = add ? 44.0 : 24.0;
    final Widget face = AnimatedContainer(
      duration: StarSphereIxMotion.tint,
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: value
            ? (add ? skin.ok : skin.accent)
            : (add ? skin.accent : Colors.transparent),
        border: !add && !value ? Border.all(color: skin.muted, width: 2) : null,
      ),
      alignment: Alignment.center,
      child: value
          ? Icon(
              Icons.check_rounded,
              size: add ? 22 : 16,
              color: add ? skin.bg : skin.onAccent,
            )
          : add
          ? Icon(Icons.add_rounded, size: 22, color: skin.onAccent)
          : null,
    );
    return Semantics(
      checked: value,
      enabled: on != null,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: on == null ? null : () => on(!value),
      child: Opacity(
        opacity: on == null ? 0.45 : 1,
        // Its own ink layer: it works on any surface.
        child: Material(
          type: MaterialType.transparency,
          child: InkResponse(
            onTap: on == null ? null : () => on(!value),
            radius: 24,
            child: SizedBox.square(dimension: 48, child: Center(child: face)),
          ),
        ),
      ),
    );
  }
}

/// Durations of the kit's moments (design "Motion"; reduced motion turns
/// each into `StarSphereMotion.reduced`).
abstract final class StarSphereIxMotion {
  /// A row's or tile's selection tint.
  static const tint = Duration(milliseconds: 120);
}

/// The most an end-edge value (an amount) may take of its row: 60 %, and
/// never so much that the [fixed] parts and 40 px of the start text no
/// longer fit (a narrow row at a large text size).
double _endShare(BoxConstraints box, {double fixed = 0}) {
  if (!box.maxWidth.isFinite) return double.infinity;
  final w = box.maxWidth;
  return math.max(0, math.min(w * 0.6, w - fixed - 40));
}

/// The quantity chip's width (min 30, padding 0 6) at the text size.
double _chipWidth(BuildContext context, String text) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: starSphereIxText(
        context,
        12.5,
        FontWeight.w700,
        StarSphereSkin.of(context).ink,
      ),
    ),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final w = painter.width;
  painter.dispose();
  return math.max(30, w + 12);
}
