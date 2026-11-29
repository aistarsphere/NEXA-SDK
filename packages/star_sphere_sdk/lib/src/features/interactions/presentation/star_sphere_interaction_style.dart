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
