import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';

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
    this.padding = const EdgeInsets.all(14),
    this.headerImageHeight = 140,
    this.thumbnailSize = 44,
    this.imageCacheWidth = 1024,
    this.arabicIndicDigits = false,
    this.imageBuilder,
    this.surfaceRadius = 26,
    this.chipRadius = 16,
    this.rowThumbSize = 56,
    this.tileImageHeight = 92,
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

  /// Thumbnail of a list row.
  final double rowThumbSize;

  /// Image height of a grid / carousel tile.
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
