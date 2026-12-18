import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:star_sphere_ui/src/theme/nexa_colors.dart';

/// The two AMEER design styles. Both share one layout; a style changes only
/// the skin (colours, surfaces, blur, glow, font).
enum StarSphereDesignStyle {
  /// Liquid glass: translucent blurred surfaces, a warm glow at the bottom.
  glass,

  /// Flat pastel: solid surfaces, no borders, no blur, no glow.
  pastel,
}

/// The design tokens of one style in one brightness (`tokens.json` of the
/// AMEER designs, 2026-12-18). Every SDK and app surface reads its colours
/// from here (or from the [ColorScheme] / [NexaColors] built from it by
/// [theme]), so switching the style never touches a layout.
@immutable
final class StarSphereSkin extends ThemeExtension<StarSphereSkin> {
  const StarSphereSkin({
    required this.style,
    required this.brightness,
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.chip,
    required this.sheet,
    required this.ink,
    required this.muted,
    required this.line,
    required this.border,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.accentInk,
    required this.accentLine,
    required this.userBubble,
    required this.onUserBubble,
    required this.ok,
    required this.okSoft,
    required this.error,
    required this.errorSoft,
    required this.warn,
    required this.warnSoft,
    required this.info,
    required this.infoSoft,
    required this.scrim,
    required this.skeleton,
    required this.call,
    required this.shadow,
    required this.blurSigma,
    required this.fontFamily,
    this.glow = const [],
    this.glowStops = const [],
    this.topGlow = const Color(0x00000000),
    this.accentGradient = const [],
    this.surfaceGradient = const [],
    this.sheetGradient = const [],
    this.userBubbleGradient = const [],
    this.rimLight = const Color(0x00000000),
    this.rimEdge = const Color(0x00000000),
    this.rimAccent = const Color(0x00000000),
    this.cardShadow = const Color(0x00000000),
    this.saturation = 1,
  });

  final StarSphereDesignStyle style;
  final Brightness brightness;

  /// Page background (`--bg`).
  final Color bg;

  /// Card surface (`--sf`).
  final Color surface;

  /// Fields and quiet buttons (`--sf2`).
  final Color surface2;

  /// Chips and small pills (`--chip`).
  final Color chip;

  /// Bottom sheets, dialogs, menus (`--sheet`).
  final Color sheet;

  /// Primary text (`--ink`).
  final Color ink;

  /// Secondary text (`--mut`).
  final Color muted;

  /// Dividers (`--ln`).
  final Color line;

  /// Card outline (`--bd`).
  final Color border;

  /// Action fill: primary buttons, Talk live (`--ac`).
  final Color accent;

  /// Text on [accent] (`--acT`).
  final Color onAccent;

  /// Soft accent surface: icon tiles (`--acS`).
  final Color accentSoft;

  /// Accent for text and icons on the page (`--acI`).
  final Color accentInk;

  /// Accent for lines and indicators: spinner, tracker, progress, selected
  /// ring (`--acL`).
  final Color accentLine;

  /// User bubble fill and text (`--ub`, `--ubT`).
  final Color userBubble;
  final Color onUserBubble;

  /// Status colours and their surfaces (`--ok` … `--inS`).
  final Color ok;
  final Color okSoft;
  final Color error;
  final Color errorSoft;
  final Color warn;
  final Color warnSoft;
  final Color info;
  final Color infoSoft;

  /// Behind sheets and dialogs (`--scrim`).
  final Color scrim;

  /// Skeleton loading (`--sk`).
  final Color skeleton;

  /// Call-accept green, the same in every theme (`--call`).
  final Color call;

  /// Sheet shadow colour (`--sh`).
  final Color shadow;

  /// Backdrop blur of surfaces (`--bf`); 0 draws them solid.
  final double blurSigma;

  /// Font family (`--ff`), bundled with `star_sphere_ui`.
  final String fontFamily;

  /// The page glow (`--pg`): colours and stops of an ellipse centred below
  /// the bottom edge. Empty: no glow.
  final List<Color> glow;
  final List<double> glowStops;

  /// Glass: the second, fainter light from the top corner (`--pg`'s first
  /// ellipse, 95 % × 34 % at 88 % -6 %). Transparent: none.
  final Color topGlow;

  /// Glass (`--acG`): the primary fill as the logo's copper gradient,
  /// light → main → deep at 135°. Empty: the solid [accent].
  final List<Color> accentGradient;

  /// Glass (`--sf`): the card pane, a white gradient at 160° (stops 0,
  /// 0.45, 1 for three colours). Empty: the solid [surface].
  final List<Color> surfaceGradient;

  /// Glass (`--sheet`): sheets and panels, top → bottom. Empty: [sheet].
  final List<Color> sheetGradient;

  /// Glass (`--ub`): the user's bubble at 135°. Empty: [userBubble].
  final List<Color> userBubbleGradient;

  /// Glass (`--rim`): the 1 px light along the top inside edge, the faint
  /// 1 px ring inside the edge, the accent light along the bottom inside
  /// edge, and the soft shadow outside the card (0 14 36). Transparent:
  /// none.
  final Color rimLight;
  final Color rimEdge;
  final Color rimAccent;
  final Color cardShadow;

  /// Glass (`--bf` saturate): the backdrop's saturation under the blur.
  final double saturation;

  bool get blurs => blurSigma > 0;

  /// The primary fill: [accentGradient] when the style has one.
  Gradient? get accentFill => accentGradient.length < 2
      ? null
      : LinearGradient(
          begin: AlignmentDirectional.topStart.resolve(TextDirection.ltr),
          end: AlignmentDirectional.bottomEnd.resolve(TextDirection.ltr),
          colors: accentGradient,
        );

  static const glassDark = StarSphereSkin(
    style: StarSphereDesignStyle.glass,
    brightness: Brightness.dark,
    // AMEER's logo copper: #EDB489 light, #D29671 main, #A96A4B deep.
    bg: Color(0xFF090706),
    surface: Color(0x17FFFFFF),
    surface2: Color(0x17FFFFFF),
    chip: Color(0x14FFFFFF),
    sheet: Color(0xD6221813),
    ink: Color(0xFFFFF6EF),
    muted: Color(0xFFBCA99C),
    line: Color(0x17FFFFFF),
    border: Color(0x12FFFFFF),
    accent: Color(0xFFDFA47D),
    onAccent: Color(0xFF2A150B),
    accentSoft: Color(0x29E2A77F),
    accentInk: Color(0xFFEDB489),
    accentLine: Color(0xFFE2A77F),
    userBubble: Color(0x47BB815F),
    onUserBubble: Color(0xFFFFF6EF),
    ok: Color(0xFF8EDBAE),
    okSoft: Color(0x246ED296),
    error: Color(0xFFFF8F85),
    errorSoft: Color(0x29FF786E),
    warn: Color(0xFFFFC978),
    warnSoft: Color(0x24FFB45A),
    info: Color(0xFF9CC4FF),
    infoSoft: Color(0x2478AAFF),
    scrim: Color(0x80000000),
    skeleton: Color(0x17FFFFFF),
    call: Color(0xFF1E8E3E),
    shadow: Color(0x80000000),
    glow: [Color(0x80D29671), Color(0x4D945B40), Color(0x00090706)],
    glowStops: [0.0, 0.40, 0.76],
    topGlow: Color(0x38E2A77F),
    accentGradient: [Color(0xFFEDB489), Color(0xFFD29671), Color(0xFFA96A4B)],
    surfaceGradient: [Color(0x21FFFFFF), Color(0x0DFFFFFF), Color(0x14FFFFFF)],
    sheetGradient: [Color(0xC72E2019), Color(0xE016100D)],
    userBubbleGradient: [Color(0x4DE2A77F), Color(0x42945B40)],
    rimLight: Color(0x4DFFFFFF),
    rimEdge: Color(0x12FFFFFF),
    rimAccent: Color(0x1AEDB489),
    cardShadow: Color(0x5C000000),
    blurSigma: 30.0,
    saturation: 1.8,
    fontFamily: 'Tajawal',
  );

  static const glassLight = StarSphereSkin(
    style: StarSphereDesignStyle.glass,
    brightness: Brightness.light,
    bg: Color(0xFFF8F3EF),
    surface: Color(0xA6FFFFFF),
    surface2: Color(0x0F5A3018),
    chip: Color(0x0D5A3018),
    sheet: Color(0xE0FEFAF6),
    ink: Color(0xFF241710),
    muted: Color(0xFF6E5B50),
    line: Color(0x1A5A3018),
    border: Color(0xB3FFFFFF),
    accent: Color(0xFFC98560),
    onAccent: Color(0xFF2A150B),
    accentSoft: Color(0x29C98560),
    accentInk: Color(0xFF8A4E2E),
    accentLine: Color(0xFFB8734F),
    userBubble: Color(0x48D69670),
    onUserBubble: Color(0xFF241710),
    ok: Color(0xFF1E6E45),
    okSoft: Color(0xFFE2F1E7),
    error: Color(0xFFB0261E),
    errorSoft: Color(0xFFFBE8E6),
    warn: Color(0xFF7A5100),
    warnSoft: Color(0xFFFBF0D6),
    info: Color(0xFF24519B),
    infoSoft: Color(0xFFE5EDFA),
    scrim: Color(0x57241710),
    skeleton: Color(0x145A3018),
    call: Color(0xFF1E8E3E),
    shadow: Color(0x245A3018),
    glow: [Color(0x75D29671), Color(0x33EDB489), Color(0x00F8F3EF)],
    glowStops: [0.0, 0.42, 0.76],
    topGlow: Color(0x5CE2A77F),
    accentGradient: [Color(0xFFE2A77F), Color(0xFFC98560), Color(0xFFA96A4B)],
    surfaceGradient: [Color(0xCCFFFFFF), Color(0x80FFFFFF)],
    sheetGradient: [Color(0xE6FFFDFB), Color(0xDBFCF6F1)],
    userBubbleGradient: [Color(0x57E2A77F), Color(0x38C98560)],
    rimLight: Color(0xF2FFFFFF),
    rimEdge: Color(0x8CFFFFFF),
    cardShadow: Color(0x1A5A3018),
    blurSigma: 30.0,
    saturation: 1.8,
    fontFamily: 'Tajawal',
  );

  static const pastelDark = StarSphereSkin(
    style: StarSphereDesignStyle.pastel,
    brightness: Brightness.dark,
    bg: Color(0xFF1C1A22),
    surface: Color(0xFF2E2C34),
    surface2: Color(0xFF3A3840),
    chip: Color(0xFF34323A),
    sheet: Color(0xFF2E2C34),
    ink: Color(0xFFFFFFFF),
    muted: Color(0xFFB5ADB8),
    line: Color(0x17FFFFFF),
    border: Color(0x00FFFFFF),
    accent: Color(0xFFFBD1EA),
    onAccent: Color(0xFF1C1A22),
    accentSoft: Color(0xFF3F3C46),
    accentInk: Color(0xFFFBD1EA),
    accentLine: Color(0xFFFBD1EA),
    userBubble: Color(0xFFFBD1EA),
    onUserBubble: Color(0xFF1C1A22),
    ok: Color(0xFFBDEDF7),
    okSoft: Color(0xFF2F3D45),
    error: Color(0xFFFF9CA8),
    errorSoft: Color(0xFF4A2A32),
    warn: Color(0xFFF7FACD),
    warnSoft: Color(0xFF44452F),
    info: Color(0xFFC1C7F8),
    infoSoft: Color(0xFF353852),
    scrim: Color(0x99000000),
    skeleton: Color(0xFF3A3840),
    call: Color(0xFF1E8E3E),
    shadow: Color(0x59000000),
    blurSigma: 0.0,
    fontFamily: 'Almarai',
  );

  static const pastelLight = StarSphereSkin(
    style: StarSphereDesignStyle.pastel,
    brightness: Brightness.light,
    bg: Color(0xFFF7F5F9),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFEFECF3),
    chip: Color(0xFFF1EEF5),
    sheet: Color(0xFFFFFFFF),
    ink: Color(0xFF1C1A22),
    muted: Color(0xFF625C69),
    line: Color(0x1A1C1A22),
    border: Color(0x001C1A22),
    accent: Color(0xFFFBD1EA),
    onAccent: Color(0xFF1C1A22),
    accentSoft: Color(0xFFFBE6F2),
    accentInk: Color(0xFFA2337A),
    accentLine: Color(0xFFD9609F),
    userBubble: Color(0xFFFBD1EA),
    onUserBubble: Color(0xFF1C1A22),
    ok: Color(0xFF0F6B7A),
    okSoft: Color(0xFFDDF4F8),
    error: Color(0xFFB3263A),
    errorSoft: Color(0xFFFCE4E8),
    warn: Color(0xFF6B6400),
    warnSoft: Color(0xFFF7FACD),
    info: Color(0xFF3D47A8),
    infoSoft: Color(0xFFE3E6FC),
    scrim: Color(0x661C1A22),
    skeleton: Color(0xFFECE9F0),
    call: Color(0xFF1E8E3E),
    shadow: Color(0x1F1C1A22),
    blurSigma: 0.0,
    fontFamily: 'Almarai',
  );

  /// The skin of [style] in [brightness].
  static StarSphereSkin forStyle(
    StarSphereDesignStyle style,
    Brightness brightness,
  ) => switch ((style, brightness)) {
    (StarSphereDesignStyle.glass, Brightness.dark) => glassDark,
    (StarSphereDesignStyle.glass, Brightness.light) => glassLight,
    (StarSphereDesignStyle.pastel, Brightness.dark) => pastelDark,
    (StarSphereDesignStyle.pastel, Brightness.light) => pastelLight,
  };

  /// The skin in [context], or the Glass skin of the theme's brightness.
  static StarSphereSkin of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<StarSphereSkin>() ??
        forStyle(StarSphereDesignStyle.glass, theme.brightness);
  }

  /// The same skin drawn without blur (weak phones, battery saver, reduce
  /// transparency): translucent surfaces become solid, close to the look of
  /// the blurred ones over the page.
  StarSphereSkin withoutBlur() {
    if (!blurs) return this;
    Color solid(Color c) => Color.alphaBlend(c, bg);
    return copyWith(
      blurSigma: 0,
      surface: solid(surface),
      surface2: solid(Color.alphaBlend(surface2, surface)),
      chip: solid(chip),
      sheet: solid(sheet),
    );
  }

  /// The skin with another accent (the six colour themes). The style's own
  /// accent is kept for its default palette; status colours never change.
  StarSphereSkin withAccent(Color color) {
    final dark = brightness == Brightness.dark;
    final c = style == StarSphereDesignStyle.pastel
        ? Color.lerp(color, Colors.white, dark ? 0.62 : 0.7)!
        : (dark ? Color.lerp(color, Colors.white, 0.18)! : color);
    final onC = ThemeData.estimateBrightnessForColor(c) == Brightness.dark
        ? Colors.white
        : const Color(0xFF1C1A22);
    final ink = dark
        ? Color.lerp(c, Colors.white, 0.3)!
        : Color.lerp(color, Colors.black, 0.25)!;
    final line = style == StarSphereDesignStyle.pastel && !dark
        ? Color.lerp(color, Colors.white, 0.2)!
        : c;
    return switch (style) {
      StarSphereDesignStyle.glass => copyWith(
        accent: c,
        onAccent: onC,
        accentSoft: c.withValues(alpha: dark ? 0.18 : 0.14),
        accentInk: ink,
        accentLine: line,
        userBubble: c.withValues(alpha: dark ? 0.22 : 0.16),
        glow: _glowOf(c),
        topGlow: _topGlowOf(c),
        accentGradient: _gradientOf(c),
        userBubbleGradient: _bubbleOf(c),
        rimAccent: _rimAccentOf(c),
      ),
      StarSphereDesignStyle.pastel => copyWith(
        accent: c,
        onAccent: onC,
        accentSoft: dark
            ? Color.lerp(surface2, c, 0.12)!
            : Color.lerp(Colors.white, c, 0.45)!,
        accentInk: dark ? c : ink,
        accentLine: line,
        userBubble: c,
        onUserBubble: onC,
      ),
    };
  }

  /// The skin with the accent of [other] (another style's own colour:
  /// Pastel pink inside Glass, Glass orange inside Pastel), drawn the way
  /// this style draws an accent.
  StarSphereSkin withAccentOf(StarSphereSkin other) {
    final dark = brightness == Brightness.dark;
    final c = other.accent;
    return switch (style) {
      StarSphereDesignStyle.glass => copyWith(
        accent: c,
        onAccent: other.onAccent,
        accentSoft: c.withValues(alpha: dark ? 0.18 : 0.2),
        accentInk: other.style == StarSphereDesignStyle.glass
            ? other.accentInk
            : (dark ? c : other.accentInk),
        accentLine: other.accentLine,
        userBubble: c.withValues(alpha: dark ? 0.22 : 0.3),
        glow: _glowOf(c),
        topGlow: _topGlowOf(c),
        accentGradient: _gradientOf(c),
        userBubbleGradient: _bubbleOf(c),
        rimAccent: _rimAccentOf(c),
      ),
      StarSphereDesignStyle.pastel => copyWith(
        accent: c,
        onAccent: other.onAccent,
        accentSoft: dark
            ? Color.lerp(surface2, c, 0.16)!
            : Color.lerp(Colors.white, c, 0.3)!,
        accentInk: dark ? Color.lerp(c, Colors.white, 0.2)! : other.accentInk,
        accentLine: other.accentLine,
        userBubble: c,
        onUserBubble: other.onAccent,
      ),
    };
  }

  /// The page glow in [c] (the chosen colour), with this style's strength:
  /// the light at the bottom of the page is never another colour's. No
  /// glow stays none.
  List<Color> _glowOf(Color c) {
    if (glow.isEmpty) return glow;
    final dark = brightness == Brightness.dark;
    return [
      c.withValues(alpha: dark ? 0.5 : 0.28),
      Color.lerp(
        c,
        dark ? bg : Colors.white,
        0.5,
      )!.withValues(alpha: dark ? 0.3 : 0.18),
      bg.withValues(alpha: 0),
    ];
  }

  /// The chosen colour as the copper gradient's shape: lighter → it →
  /// deeper. A style without a gradient keeps none.
  List<Color> _gradientOf(Color c) => accentGradient.isEmpty
      ? accentGradient
      : [
          Color.lerp(c, Colors.white, 0.22)!,
          c,
          Color.lerp(c, Colors.black, 0.28)!,
        ];

  List<Color> _bubbleOf(Color c) => userBubbleGradient.isEmpty
      ? userBubbleGradient
      : brightness == Brightness.dark
      ? [
          c.withValues(alpha: 0.30),
          Color.lerp(c, Colors.black, 0.4)!.withValues(alpha: 0.26),
        ]
      : [c.withValues(alpha: 0.34), c.withValues(alpha: 0.22)];

  Color _topGlowOf(Color c) => topGlow.a == 0
      ? topGlow
      : c.withValues(alpha: brightness == Brightness.dark ? 0.22 : 0.36);

  Color _rimAccentOf(Color c) =>
      rimAccent.a == 0 ? rimAccent : c.withValues(alpha: 0.10);

  /// Corner radii read from the boards.
  static const double cardRadius = 20;
  static const double fieldRadius = 22;
  static const double buttonRadius = 24;
  static const double sheetRadius = 26;

  /// The SDK [NexaColors] roles of this skin.
  NexaColors get colors => NexaColors(
    userBubble: userBubble,
    onUserBubble: onUserBubble,
    assistantBubble: surface,
    onAssistantBubble: ink,
    success: ok,
    onSuccess: bg,
    warning: warn,
    onWarning: bg,
    voiceActive: accent,
    successContainer: okSoft,
    warningContainer: warnSoft,
    info: info,
    infoContainer: infoSoft,
  );

  /// The Material colour scheme of this skin.
  ColorScheme get scheme => ColorScheme(
    brightness: brightness,
    primary: accent,
    onPrimary: onAccent,
    primaryContainer: accentSoft,
    onPrimaryContainer: accentInk,
    secondary: accentInk,
    onSecondary: bg,
    secondaryContainer: surface2,
    onSecondaryContainer: ink,
    // Every accent role follows the chosen colour; info stays a status
    // colour (skin.info), never an accent.
    tertiary: accentLine,
    onTertiary: onAccent,
    tertiaryContainer: accentSoft,
    onTertiaryContainer: accentInk,
    error: error,
    onError: bg,
    errorContainer: errorSoft,
    onErrorContainer: ink,
    surface: bg,
    onSurface: ink,
    onSurfaceVariant: muted,
    outline: muted,
    outlineVariant: line,
    surfaceContainerLowest: bg,
    surfaceContainerLow: surface,
    surfaceContainer: surface,
    surfaceContainerHigh: surface2,
    surfaceContainerHighest: surface2,
    inverseSurface: ink,
    onInverseSurface: bg,
    inversePrimary: accentInk,
    shadow: shadow,
    scrim: scrim,
    surfaceTint: Colors.transparent,
  );

  /// The whole app theme of this skin for [locale]. Pages paint their own
  /// background ([StarSphereSkinBackdrop]), so scaffolds are transparent.
  ThemeData theme(Locale locale) {
    final s = scheme;
    final arabic = locale.languageCode == 'ar';
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: s,
      brightness: brightness,
      fontFamily: fontFamily,
      package: 'star_sphere_ui',
    );
    final t0 = base.textTheme.apply(bodyColor: ink, displayColor: ink);
    final t = arabic
        ? t0.copyWith(
            bodyLarge: t0.bodyLarge?.copyWith(height: 1.6),
            bodyMedium: t0.bodyMedium?.copyWith(height: 1.6),
            bodySmall: t0.bodySmall?.copyWith(height: 1.5),
            labelLarge: t0.labelLarge?.copyWith(height: 1.4),
          )
        : t0;
    RoundedRectangleBorder rounded(double r) =>
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(r));
    final pill = rounded(999);
    final label = t.labelLarge?.copyWith(fontWeight: FontWeight.w700);
    // Menus, dialogs and sheets opened by Material have no blur behind
    // them: their translucent sheet colour is laid on the page colour so
    // the screen under them never reads through.
    final solidSheet = Color.alphaBlend(sheet, bg);
    return base.copyWith(
      textTheme: t,
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: bg,
      extensions: [this, colors],
      splashFactory: InkSparkle.splashFactory,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: StarSphereSkinPageTransitions(),
          TargetPlatform.iOS: StarSphereSkinPageTransitions(
            inner: CupertinoPageTransitionsBuilder(),
          ),
          TargetPlatform.macOS: StarSphereSkinPageTransitions(
            inner: CupertinoPageTransitionsBuilder(),
          ),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: t.titleLarge?.copyWith(
          color: ink,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          side: BorderSide(color: border),
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: ink,
        textColor: ink,
        subtitleTextStyle: t.bodySmall?.copyWith(color: muted),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: chip,
        selectedColor: accent,
        secondarySelectedColor: accent,
        checkmarkColor: onAccent,
        shape: pill,
        side: BorderSide.none,
        labelStyle: t.labelLarge?.copyWith(color: ink),
        secondaryLabelStyle: t.labelLarge?.copyWith(color: onAccent),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: onAccent,
          disabledBackgroundColor: surface2,
          disabledForegroundColor: muted,
          shape: pill,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          textStyle: label,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: onAccent,
          elevation: 0,
          shape: pill,
          minimumSize: const Size(48, 48),
          textStyle: label,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: surface2,
          foregroundColor: ink,
          shape: pill,
          minimumSize: const Size(48, 48),
          side: BorderSide.none,
          textStyle: label,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accentInk,
          shape: pill,
          minimumSize: const Size(48, 40),
          textStyle: label,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: ink,
          minimumSize: const Size(48, 48),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: accent,
        foregroundColor: onAccent,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: rounded(buttonRadius + 4),
        extendedTextStyle: label,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface2,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(fieldRadius),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(fieldRadius),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(fieldRadius),
          borderSide: BorderSide(color: accentLine, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(fieldRadius),
          borderSide: BorderSide(color: error, width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(fieldRadius),
          borderSide: BorderSide(color: error, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 14,
        ),
        hintStyle: t.bodyLarge?.copyWith(color: muted),
        errorStyle: t.bodySmall?.copyWith(color: error),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? onAccent : ink,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? accent : surface2,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? accent : surface2,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? onAccent : ink,
          ),
          side: const WidgetStatePropertyAll(BorderSide.none),
          shape: WidgetStatePropertyAll(pill),
          textStyle: WidgetStatePropertyAll(label),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: solidSheet,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: line),
        ),
        textStyle: t.bodyMedium?.copyWith(color: ink),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(solidSheet),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(rounded(18)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: solidSheet,
        surfaceTintColor: Colors.transparent,
        barrierColor: scrim,
        shape: rounded(sheetRadius),
        titleTextStyle: t.titleLarge?.copyWith(
          color: ink,
          fontWeight: FontWeight.w700,
        ),
        contentTextStyle: t.bodyMedium?.copyWith(color: muted),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: solidSheet,
        modalBackgroundColor: solidSheet,
        surfaceTintColor: Colors.transparent,
        modalBarrierColor: scrim,
        dragHandleColor: muted.withValues(alpha: 0.5),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(sheetRadius),
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: ink,
        contentTextStyle: t.bodyMedium?.copyWith(color: bg),
        actionTextColor: accentLine,
        shape: rounded(16),
      ),
      dividerTheme: DividerThemeData(color: line, space: 1, thickness: 1),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: accentLine,
        linearTrackColor: surface2,
        circularTrackColor: Colors.transparent,
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? accent : Colors.transparent,
        ),
        checkColor: WidgetStatePropertyAll(onAccent),
        side: BorderSide(color: muted, width: 1.5),
        shape: rounded(6),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? accentLine : muted,
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: onAccent,
        unselectedLabelColor: ink,
        indicator: BoxDecoration(
          color: accent,
          borderRadius: BorderRadius.circular(999),
        ),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        labelStyle: label,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: ink,
          borderRadius: BorderRadius.circular(10),
        ),
        textStyle: t.bodySmall?.copyWith(color: bg),
      ),
    );
  }

  @override
  StarSphereSkin copyWith({
    Color? surface,
    Color? surface2,
    Color? chip,
    Color? sheet,
    Color? accent,
    Color? onAccent,
    Color? accentSoft,
    Color? accentInk,
    Color? accentLine,
    Color? userBubble,
    Color? onUserBubble,
    double? blurSigma,
    List<Color>? glow,
    Color? topGlow,
    List<Color>? accentGradient,
    List<Color>? userBubbleGradient,
    Color? rimAccent,
    List<Color>? surfaceGradient,
    List<Color>? sheetGradient,
  }) => StarSphereSkin(
    style: style,
    brightness: brightness,
    bg: bg,
    surface: surface ?? this.surface,
    surface2: surface2 ?? this.surface2,
    chip: chip ?? this.chip,
    sheet: sheet ?? this.sheet,
    ink: ink,
    muted: muted,
    line: line,
    border: border,
    accent: accent ?? this.accent,
    onAccent: onAccent ?? this.onAccent,
    accentSoft: accentSoft ?? this.accentSoft,
    accentInk: accentInk ?? this.accentInk,
    accentLine: accentLine ?? this.accentLine,
    userBubble: userBubble ?? this.userBubble,
    onUserBubble: onUserBubble ?? this.onUserBubble,
    ok: ok,
    okSoft: okSoft,
    error: error,
    errorSoft: errorSoft,
    warn: warn,
    warnSoft: warnSoft,
    info: info,
    infoSoft: infoSoft,
    scrim: scrim,
    skeleton: skeleton,
    call: call,
    shadow: shadow,
    blurSigma: blurSigma ?? this.blurSigma,
    fontFamily: fontFamily,
    glow: glow ?? this.glow,
    glowStops: glowStops,
    topGlow: topGlow ?? this.topGlow,
    accentGradient: accentGradient ?? this.accentGradient,
    surfaceGradient: surfaceGradient ?? this.surfaceGradient,
    sheetGradient: sheetGradient ?? this.sheetGradient,
    userBubbleGradient: userBubbleGradient ?? this.userBubbleGradient,
    rimLight: rimLight,
    rimEdge: rimEdge,
    rimAccent: rimAccent ?? this.rimAccent,
    cardShadow: cardShadow,
    saturation: saturation,
  );

  @override
  StarSphereSkin lerp(StarSphereSkin? other, double t) =>
      other == null || t < 0.5 ? this : other;
}

/// A primary (accent) button's style with Glass's copper gradient
/// (`--acG`) as its fill: `FilledButton(style: starSpherePrimaryStyle(skin)
/// .merge(...))`. A style without a gradient gets the solid accent. Only for
/// buttons whose fill is the accent (a theme-wide builder would also paint
/// over buttons given their own colour).
ButtonStyle starSpherePrimaryStyle(StarSphereSkin skin) {
  final fill = skin.accentFill;
  return ButtonStyle(
    backgroundColor: WidgetStateProperty.resolveWith(
      (s) => s.contains(WidgetState.disabled)
          ? skin.surface2
          : fill == null
          ? skin.accent
          : const Color(0x00000000),
    ),
    foregroundColor: WidgetStateProperty.resolveWith(
      (s) => s.contains(WidgetState.disabled) ? skin.muted : skin.onAccent,
    ),
    backgroundBuilder: fill == null
        ? null
        : (context, states, child) => states.contains(WidgetState.disabled)
              ? child ?? const SizedBox()
              : DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: const StadiumBorder(),
                    gradient: fill,
                  ),
                  child: child,
                ),
  );
}

/// The page under every route: the skin's background and, in Glass, the
/// warm glow at the bottom. Surfaces above it that blur share one backdrop.
class StarSphereSkinBackdrop extends StatelessWidget {
  const StarSphereSkinBackdrop({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    return CustomPaint(
      painter: _GlowPainter(skin),
      child: skin.blurs ? BackdropGroup(child: child) : child,
    );
  }
}

class _GlowPainter extends CustomPainter {
  _GlowPainter(this.skin);

  final StarSphereSkin skin;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = skin.bg);
    if (skin.glow.isEmpty || size.isEmpty) return;
    // CSS: radial-gradient(130% 42% at 50% 110%, …): an ellipse 1.3 × the
    // width and 0.42 × the height, centred below the bottom edge.
    void ellipse(
      Offset centre,
      double rx,
      double ry,
      List<Color> colors,
      List<double> stops,
    ) {
      canvas
        ..save()
        ..clipRect(Offset.zero & size)
        ..translate(centre.dx, centre.dy)
        ..scale(rx, ry);
      canvas
        ..drawCircle(
          Offset.zero,
          1,
          Paint()..shader = ui.Gradient.radial(Offset.zero, 1, colors, stops),
        )
        ..restore();
    }

    ellipse(
      Offset(size.width * 0.5, size.height * 1.10),
      size.width * 1.3,
      size.height * 0.42,
      skin.glow,
      skin.glowStops,
    );
    // The second light at the top corner (95 % × 34 % at 88 % -6 %): glass
    // needs something to bend, so cards high on the page read as glass.
    if (skin.topGlow.a > 0) {
      ellipse(
        Offset(size.width * 0.88, -size.height * 0.06),
        size.width * 0.95,
        size.height * 0.34,
        [skin.topGlow, skin.topGlow.withValues(alpha: 0)],
        const [0, 0.70],
      );
    }
  }

  @override
  bool shouldRepaint(_GlowPainter old) => old.skin != skin;
}

/// Page transitions that move each page with its own backdrop (pages are
/// transparent, so a page never shows through the one above it).
class StarSphereSkinPageTransitions extends PageTransitionsBuilder {
  const StarSphereSkinPageTransitions({
    this.inner = const FadeForwardsPageTransitionsBuilder(),
  });

  final PageTransitionsBuilder inner;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => inner.buildTransitions(
    route,
    context,
    animation,
    secondaryAnimation,
    StarSphereSkinBackdrop(child: child),
  );
}

/// A surface of the skin: a card (default), a sheet or a chip. Glass draws it
/// translucent over a blur of the page; Pastel draws it solid.
class StarSphereSkinSurface extends StatelessWidget {
  const StarSphereSkinSurface({
    required this.child,
    this.radius,
    this.color,
    this.padding,
    this.border = true,
    this.sheet = false,
    super.key,
  });

  final Widget child;
  final BorderRadiusGeometry? radius;

  /// Overrides the fill (default: the skin's card surface).
  final Color? color;
  final EdgeInsetsGeometry? padding;

  /// Draws the skin's card outline (Glass: its rim and shadow).
  final bool border;

  /// A sheet or panel (`--sheet`, `--rimS`): darker and less clear than a
  /// card so text reads over anything, its shadow cast upward.
  final bool sheet;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final r =
        (radius ??
                BorderRadius.circular(
                  sheet
                      ? StarSphereSkin.sheetRadius
                      : StarSphereSkin.cardRadius,
                ))
            .resolve(Directionality.of(context));
    final fill = color ?? (sheet ? skin.sheet : skin.surface);
    final colors = color != null
        ? const <Color>[]
        : sheet
        ? skin.sheetGradient
        : skin.surfaceGradient;
    final glass = skin.blurs;
    Widget box = DecoratedBox(
      decoration: BoxDecoration(
        color: glass && colors.length >= 2 ? null : fill,
        gradient: glass && colors.length >= 2
            ? LinearGradient(
                // CSS 160° (cards) / 180° (sheets): top towards bottom,
                // cards leaning a little to the end.
                begin: sheet ? Alignment.topCenter : const Alignment(-0.34, -1),
                end: sheet ? Alignment.bottomCenter : const Alignment(0.34, 1),
                colors: colors,
                stops: colors.length == 3 ? const [0, 0.45, 1] : null,
              )
            : null,
        borderRadius: r,
        border: !border || glass
            ? null
            : skin.border.a > 0
            ? Border.all(color: skin.border)
            : null,
      ),
      position: DecorationPosition.background,
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
    if (!glass) return box;
    if (border) {
      box = CustomPaint(
        foregroundPainter: _RimPainter(
          radius: r,
          light: skin.rimLight,
          edge: skin.rimEdge,
          accent: sheet ? const Color(0x00000000) : skin.rimAccent,
        ),
        child: box,
      );
    }
    final s = skin.saturation;
    final filter = s == 1
        ? ui.ImageFilter.blur(sigmaX: skin.blurSigma, sigmaY: skin.blurSigma)
        : ui.ImageFilter.compose(
            outer: ColorFilter.matrix(_saturate(s)),
            inner: ui.ImageFilter.blur(
              sigmaX: skin.blurSigma,
              sigmaY: skin.blurSigma,
            ),
          );
    box = ClipRRect(
      borderRadius: r,
      child: BackdropFilter.grouped(filter: filter, child: box),
    );
    if (!border || skin.cardShadow.a == 0) return box;
    // The shadow lies only outside the pane (as CSS draws a box-shadow), so
    // it never darkens what shows through the glass.
    return CustomPaint(
      painter: _OuterShadowPainter(
        radius: r,
        color: sheet ? skin.shadow : skin.cardShadow,
        dy: sheet ? -12 : 14,
        blur: sheet ? 40 : 36,
      ),
      child: box,
    );
  }

  static List<double> _saturate(double s) {
    const r = 0.2126, g = 0.7152, b = 0.0722;
    final i = 1 - s;
    return [
      r * i + s, g * i, b * i, 0, 0, //
      r * i, g * i + s, b * i, 0, 0, //
      r * i, g * i, b * i + s, 0, 0, //
      0, 0, 0, 1, 0,
    ];
  }
}

/// Glass's rim (`--rim`): a 1 px light along the top inside edge that fades
/// down the corners, a faint 1 px ring inside the edge, and the accent's
/// light along the bottom inside edge.
class _RimPainter extends CustomPainter {
  _RimPainter({
    required this.radius,
    required this.light,
    required this.edge,
    required this.accent,
  });

  final BorderRadius radius;
  final Color light;
  final Color edge;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rrect = radius.toRRect(Offset.zero & size).deflate(0.5);
    if (edge.a > 0) {
      canvas.drawRRect(
        rrect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = edge,
      );
    }
    final band = math.max(radius.topLeft.y, 12.0);
    void lit(Color c, bool top) {
      if (c.a == 0) return;
      canvas
        ..save()
        ..clipRect(
          top
              ? Rect.fromLTWH(0, 0, size.width, band)
              : Rect.fromLTWH(0, size.height - band, size.width, band),
        );
      canvas
        ..drawRRect(
          rrect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..shader = ui.Gradient.linear(
              Offset(0, top ? 0 : size.height),
              Offset(0, top ? band : size.height - band),
              [c, c.withValues(alpha: 0)],
            ),
        )
        ..restore();
    }

    lit(light, true);
    lit(accent, false);
  }

  @override
  bool shouldRepaint(_RimPainter old) =>
      old.radius != radius ||
      old.light != light ||
      old.edge != edge ||
      old.accent != accent;
}

class _OuterShadowPainter extends CustomPainter {
  _OuterShadowPainter({
    required this.radius,
    required this.color,
    required this.dy,
    required this.blur,
  });

  final BorderRadius radius;
  final Color color;
  final double dy;
  final double blur;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rrect = radius.toRRect(Offset.zero & size);
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect((Offset.zero & size).inflate(blur * 2 + dy.abs()))
      ..addRRect(rrect);
    canvas
      ..save()
      ..clipPath(outside)
      ..drawRRect(
        rrect.shift(Offset(0, dy)),
        Paint()
          ..color = color
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur / 2),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_OuterShadowPainter old) =>
      old.radius != radius || old.color != color || old.dy != dy;
}
