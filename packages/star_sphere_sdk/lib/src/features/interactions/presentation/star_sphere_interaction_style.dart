import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_ix_kit.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// Builds an interaction image. The default is a plain `Image.network`
/// without cookies or authorization headers (handoff §5.5); a host may
/// route images through its own cache, still without credentials.
typedef StarSphereInteractionImageBuilder =
    Widget Function(
      BuildContext context,
      InteractionImage image, {
      required double? width,
      required double? height,
    });

/// Theming hooks of the interaction/v1 renderers. Colours default to the
/// active [ThemeData] / `NexaColors`; nothing here is brand specific.
@immutable
final class StarSphereInteractionStyle {
  const StarSphereInteractionStyle({
    this.cardColor,
    this.borderColor,
    this.highRiskColor,
    this.borderRadius = 20,
    this.padding = const EdgeInsets.all(16),
    this.headerImageHeight = 140,
    this.thumbnailSize = 44,
    this.imageCacheWidth = 1024,
    this.arabicIndicDigits = false,
    this.imageBuilder,
    this.surfaceRadius = 26,
    this.chipRadius = 16,
    this.rowThumbSize = 64,
    this.tileImageHeight = 96,
    this.peekMaxHeight = 0.4,
    this.sheetMaxHeight = 1.0,
    this.chipColor,
    this.surfaceColor,
  });

  /// Card background (default: `colorScheme.surfaceContainerLow`).
  final Color? cardColor;

  /// Card border (default: `colorScheme.outlineVariant`).
  final Color? borderColor;

  /// Border and banner of a `risk: high` review (default:
  /// `colorScheme.error`).
  final Color? highRiskColor;
  final double borderRadius;

  /// A card's inner padding (design "Card": 16).
  final EdgeInsetsGeometry padding;

  /// Height of a proposal's header images.
  final double headerImageHeight;

  /// Size of a line or option thumbnail.
  final double thumbnailSize;

  /// Decoded width cap of every image (memory bound), in physical pixels.
  final int imageCacheWidth;

  /// Show amounts with Arabic-Indic digits (only when the app's locale
  /// settings use them; off by default).
  final bool arabicIndicDigits;

  /// Replaces the default image loader (see
  /// [StarSphereInteractionImageBuilder]).
  final StarSphereInteractionImageBuilder? imageBuilder;

  /// Top corner radius of the Active Interaction Surface.
  final double surfaceRadius;

  /// Corner radius of a history reference chip.
  final double chipRadius;

  /// Thumbnail of a list row (design "List row": 64).
  final double rowThumbSize;

  /// Photo height of a grid tile (design "Grid tile": 96; a carousel
  /// card's is 4 more).
  final double tileImageHeight;

  /// Peek height cap, as a fraction of the available height.
  final double peekMaxHeight;

  /// Sheet height cap, as a fraction of the available height (the
  /// conversation viewport: from under the host's header down to the
  /// keyboard or the lower edge). 1.0 by default: a Sheet takes what its
  /// content needs, up to the whole viewport, and scrolls inside beyond
  /// that. A lower value (0.85 was the default before) always keeps a
  /// strip of the conversation visible above it.
  final double sheetMaxHeight;

  /// Reference chip fill (default: `colorScheme.surfaceContainerHigh`).
  final Color? chipColor;

  /// Surface fill (default: see [starSphereSurfaceColor]).
  final Color? surfaceColor;

  StarSphereInteractionStyle copyWith({
    Color? cardColor,
    Color? borderColor,
    Color? highRiskColor,
    double? borderRadius,
    EdgeInsetsGeometry? padding,
    double? headerImageHeight,
    double? thumbnailSize,
    int? imageCacheWidth,
    bool? arabicIndicDigits,
    StarSphereInteractionImageBuilder? imageBuilder,
    double? surfaceRadius,
    double? chipRadius,
    double? rowThumbSize,
    double? tileImageHeight,
    double? peekMaxHeight,
    double? sheetMaxHeight,
    Color? chipColor,
    Color? surfaceColor,
  }) => StarSphereInteractionStyle(
    cardColor: cardColor ?? this.cardColor,
    borderColor: borderColor ?? this.borderColor,
    highRiskColor: highRiskColor ?? this.highRiskColor,
    borderRadius: borderRadius ?? this.borderRadius,
    padding: padding ?? this.padding,
    headerImageHeight: headerImageHeight ?? this.headerImageHeight,
    thumbnailSize: thumbnailSize ?? this.thumbnailSize,
    imageCacheWidth: imageCacheWidth ?? this.imageCacheWidth,
    arabicIndicDigits: arabicIndicDigits ?? this.arabicIndicDigits,
    imageBuilder: imageBuilder ?? this.imageBuilder,
    surfaceRadius: surfaceRadius ?? this.surfaceRadius,
    chipRadius: chipRadius ?? this.chipRadius,
    rowThumbSize: rowThumbSize ?? this.rowThumbSize,
    tileImageHeight: tileImageHeight ?? this.tileImageHeight,
    peekMaxHeight: peekMaxHeight ?? this.peekMaxHeight,
    sheetMaxHeight: sheetMaxHeight ?? this.sheetMaxHeight,
    chipColor: chipColor ?? this.chipColor,
    surfaceColor: surfaceColor ?? this.surfaceColor,
  );
}

/// Provides a [StarSphereInteractionStyle] to the interaction widgets
/// below it.
class StarSphereInteractionTheme extends InheritedWidget {
  const StarSphereInteractionTheme({
    required this.style,
    required super.child,
    super.key,
  });

  final StarSphereInteractionStyle style;

  /// The nearest style, or the defaults.
  static StarSphereInteractionStyle of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<StarSphereInteractionTheme>()
          ?.style ??
      const StarSphereInteractionStyle();

  @override
  bool updateShouldNotify(StarSphereInteractionTheme oldWidget) =>
      style != oldWidget.style;
}

/// The Active Interaction Surface's fill: [StarSphereInteractionStyle
/// .surfaceColor], else one tone above the conversation. Dark themes are
/// separated by tone, never by an outline (design "EnglishDark": tone, not
/// borders), so the dark default sits a step higher than the light one.
Color starSphereSurfaceColor(BuildContext context) {
  final style = StarSphereInteractionTheme.of(context);
  final theme = Theme.of(context);
  return style.surfaceColor ??
      (theme.brightness == Brightness.dark
          ? theme.colorScheme.surfaceContainer
          : theme.colorScheme.surfaceContainerLow);
}

/// The surface's outline: light themes only (a hairline the soft shadow
/// needs on a light page); dark themes separate by tone.
BorderSide starSphereSurfaceSide(BuildContext context) {
  final theme = Theme.of(context);
  if (theme.brightness == Brightness.dark) return BorderSide.none;
  return BorderSide(
    color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
  );
}

/// The compact secondary pill of a list row's action (design "Item row":
/// 36 px, surface2 / ink, 14.5 / 600, 48 px target). Taller with large
/// text (never cut).
ButtonStyle starSphereRowPillStyle(BuildContext context) {
  final skin = StarSphereSkin.of(context);
  return FilledButton.styleFrom(
    backgroundColor: skin.surface2,
    foregroundColor: skin.ink,
    disabledBackgroundColor: skin.surface2,
    disabledForegroundColor: skin.muted,
    minimumSize: const Size(64, 36),
    padding: const EdgeInsets.symmetric(horizontal: 18),
    shape: const StadiumBorder(),
    elevation: 0,
    textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
      fontSize: 14.5,
      fontWeight: FontWeight.w600,
    ),
    tapTargetSize: MaterialTapTargetSize.padded,
  );
}

/// The card's primary pill (design: accent / onAccent, 48 px; Glass: the
/// `--acG` gradient). New code uses [starSphereIxPrimaryStyle] (52 in a
/// footer, 44 in a row).
ButtonStyle starSpherePrimaryPillStyle(BuildContext context) {
  final skin = StarSphereSkin.of(context);
  return starSpherePrimaryStyle(skin).merge(_primaryPillShape(context));
}

ButtonStyle _primaryPillShape(BuildContext context) {
  final skin = StarSphereSkin.of(context);
  return FilledButton.styleFrom(
    backgroundColor: skin.accent,
    foregroundColor: skin.onAccent,
    disabledBackgroundColor: skin.surface2,
    disabledForegroundColor: skin.muted,
    minimumSize: const Size(64, 48),
    padding: const EdgeInsets.symmetric(horizontal: 18),
    shape: const StadiumBorder(),
    elevation: 0,
    textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
      fontSize: 14.5,
      fontWeight: FontWeight.w600,
    ),
  );
}

/// The card's secondary pill (design: surface2 / ink, 48 px).
ButtonStyle starSphereSecondaryPillStyle(BuildContext context) {
  final skin = StarSphereSkin.of(context);
  return FilledButton.styleFrom(
    backgroundColor: skin.surface2,
    foregroundColor: skin.ink,
    disabledBackgroundColor: skin.surface2,
    disabledForegroundColor: skin.muted,
    minimumSize: const Size(64, 48),
    padding: const EdgeInsets.symmetric(horizontal: 18),
    shape: const StadiumBorder(),
    side: BorderSide.none,
    elevation: 0,
    textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
      fontSize: 14.5,
      fontWeight: FontWeight.w600,
    ),
  );
}

/// The card's quiet text action (design "Reject": accent ink, no fill).
ButtonStyle starSphereTextPillStyle(BuildContext context) {
  final skin = StarSphereSkin.of(context);
  return OutlinedButton.styleFrom(
    backgroundColor: Colors.transparent,
    side: BorderSide.none,
    foregroundColor: skin.accentInk,
    disabledForegroundColor: skin.muted,
    minimumSize: const Size(48, 48),
    padding: const EdgeInsets.symmetric(horizontal: 14),
    shape: const StadiumBorder(),
    textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
      fontSize: 14.5,
      fontWeight: FontWeight.w600,
    ),
  );
}

/// The header of a card (design "Card header"): a 36 px `--acS` icon tile
/// (radius 12, `--acI` icon), gap 10, the title (16 / 700), an optional
/// meta line under it (12.5 `--mut`), and at the end an optional count
/// chip ([count], 24 tall on `--sf2`) and/or a [trailing] widget.
class StarSphereCardHeader extends StatelessWidget {
  const StarSphereCardHeader({
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.count,
    this.countSemantics,
    this.titleKey,
    this.subtitleKey,
    this.subtitleMaxLines = 1,
    super.key,
  });

  final int subtitleMaxLines;

  final IconData icon;
  final String title;

  /// The meta line (provider, place, a selection's bounds).
  final String? subtitle;
  final Widget? trailing;

  /// The count chip's text, already formatted (host digits).
  final String? count;

  /// What a screen reader says for [count] ("18 results").
  final String? countSemantics;
  final Key? titleKey;
  final Key? subtitleKey;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final sub = subtitle;
    final n = count;
    return Row(
      children: [
        StarSphereIxIconTile(icon),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              StarSphereBidiText(
                title,
                key: titleKey,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: starSphereIxText(
                  context,
                  16,
                  FontWeight.w700,
                  skin.ink,
                  height: 22,
                ),
              ),
              if (sub != null && sub.isNotEmpty)
                StarSphereBidiText(
                  sub,
                  key: subtitleKey,
                  maxLines: subtitleMaxLines,
                  overflow: TextOverflow.ellipsis,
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
        if (n != null) ...[
          const SizedBox(width: 8),
          StarSphereIxCountChip(n, semanticsLabel: countSemantics),
        ],
        // Never wider than the title's share (large text: it ellipsizes).
        if (trailing != null) ...[
          const SizedBox(width: 8),
          Flexible(child: trailing!),
        ],
      ],
    );
  }
}

/// A small pill (design: 12 / 600, 3 × 9 padding) in [fill] / [ink].
class StarSpherePill extends StatelessWidget {
  const StarSpherePill({
    required this.label,
    required this.fill,
    required this.ink,
    this.icon,
    super.key,
  });

  final String label;
  final Color fill;
  final Color ink;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsetsDirectional.fromSTEB(icon == null ? 9 : 7, 3, 9, 3),
    decoration: BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 13, color: ink),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontSize: 12,
              height: 17 / 12,
              color: ink,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Marks interaction cards drawn in a typed conversation (the inline card
/// and its "Show all" sheet): their list rows take the compact look of the
/// chat boards (48 px tile, surface2 actions, the other rows dim on a
/// choice). Elsewhere (the call's surface) rows keep the surface look.
class StarSphereInlineCardScope extends InheritedWidget {
  const StarSphereInlineCardScope({required super.child, super.key});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StarSphereInlineCardScope>() !=
      null;

  @override
  bool updateShouldNotify(StarSphereInlineCardScope oldWidget) => false;
}
