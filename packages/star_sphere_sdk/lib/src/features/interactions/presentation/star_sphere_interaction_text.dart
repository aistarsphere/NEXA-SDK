import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// The direction of [text] from its first strong character (HTML
/// `dir="auto"`), or null when it has none (digits, punctuation only).
TextDirection? starSphereFirstStrongDirection(String text) {
  for (final r in text.runes) {
    if (_isRtl(r)) return TextDirection.rtl;
    if (_isLtrStrong(r)) return TextDirection.ltr;
  }
  return null;
}

bool _isRtl(int r) =>
    (r >= 0x0590 && r <= 0x08FF) ||
    (r >= 0xFB1D && r <= 0xFDFF) ||
    (r >= 0xFE70 && r <= 0xFEFF) ||
    (r >= 0x10800 && r <= 0x10FFF) ||
    (r >= 0x1E800 && r <= 0x1EFFF);

bool _isLtrStrong(int r) =>
    (r >= 0x41 && r <= 0x5A) ||
    (r >= 0x61 && r <= 0x7A) ||
    (r >= 0xC0 && r < 0x0590 && r != 0xD7 && r != 0xF7) ||
    (r >= 0x0900 && r < 0x2000) ||
    (r >= 0x2C00 && r < 0xFB1D && !(r >= 0x3000 && r <= 0x303F));

/// The session locale tag used to pick an LText (contract §3.1).
String starSphereInteractionLocale(BuildContext context) =>
    Localizations.maybeLocaleOf(context)?.toLanguageTag() ?? 'en';

/// One string in its own bidi isolate: a separate paragraph whose
/// direction comes from its first strong character (falls back to the
/// ambient direction). Never concatenate a label and a value into one.
class StarSphereBidiText extends StatelessWidget {
  const StarSphereBidiText(
    this.text, {
    this.style,
    this.maxLines,
    this.overflow,
    this.semanticsLabel,
    super.key,
  });

  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: style,
    maxLines: maxLines,
    overflow: overflow,
    semanticsLabel: semanticsLabel,
    textDirection:
        starSphereFirstStrongDirection(text) ?? Directionality.of(context),
  );
}

/// [money] for display: grouped digits (text manipulation only, never
/// arithmetic) followed by the ISO currency code.
String starSphereMoneyLabel(
  InteractionMoney money, {
  bool arabicIndicDigits = false,
}) {
  final amount = money.formatAmount(
    groupSeparator: arabicIndicDigits ? '٬' : ',',
    decimalSeparator: arabicIndicDigits ? '٫' : '.',
    arabicIndicDigits: arabicIndicDigits,
  );
  return '$amount ${money.currency}';
}

/// A provider Money value as an LTR isolate. The SDK never computes a
/// price or a total (handoff §5.1).
class StarSphereMoneyText extends StatelessWidget {
  const StarSphereMoneyText(this.money, {this.style, super.key});

  final InteractionMoney money;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Text(
    starSphereMoneyLabel(
      money,
      arabicIndicDigits: StarSphereInteractionTheme.of(
        context,
      ).arabicIndicDigits,
    ),
    style: style,
    textDirection: TextDirection.ltr,
  );
}

/// A number (quantity, countdown) as an LTR isolate.
class StarSphereNumberText extends StatelessWidget {
  const StarSphereNumberText(this.text, {this.style, super.key});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final indic = StarSphereInteractionTheme.of(context).arabicIndicDigits;
    return Text(
      indic ? _indic(text) : text,
      style: style,
      textDirection: TextDirection.ltr,
    );
  }
}

const _indicDigits = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];

String _indic(String s) =>
    s.replaceAllMapped(RegExp('[0-9]'), (m) => _indicDigits[int.parse(m[0]!)]);

/// An interaction image: `https` only (the parser drops anything else),
/// decoded at a capped size, a placeholder while loading or on error, the
/// `alt` text as its semantics. No cookies or tokens are sent.
class StarSphereInteractionImage extends StatelessWidget {
  const StarSphereInteractionImage(
    this.image, {
    this.width,
    this.height,
    this.borderRadius = 12,
    super.key,
  });

  final InteractionImage image;
  final double? width;
  final double? height;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final style = StarSphereInteractionTheme.of(context);
    final scheme = Theme.of(context).colorScheme;
    final alt = image.alt.pick(starSphereInteractionLocale(context));
    Widget placeholder() => Container(
      width: width,
      height: height,
      color: scheme.surfaceContainerHigh,
      alignment: Alignment.center,
      child: Icon(
        Icons.image_outlined,
        color: scheme.onSurfaceVariant,
        size: 20,
      ),
    );
    final uri = Uri.tryParse(image.url);
    final Widget img;
    if (uri == null || uri.scheme != 'https') {
      img = placeholder();
    } else if (style.imageBuilder != null) {
      img = style.imageBuilder!(context, image, width: width, height: height);
    } else {
      final cap = image.width == null
          ? style.imageCacheWidth
          : image.width!.clamp(1, style.imageCacheWidth);
      img = Image.network(
        image.url,
        width: width,
        height: height,
        fit: BoxFit.cover,
        cacheWidth: cap,
        excludeFromSemantics: true,
        loadingBuilder: (context, child, progress) =>
            progress == null ? child : placeholder(),
        errorBuilder: (_, _, _) => placeholder(),
      );
    }
    return Semantics(
      image: true,
      label: alt,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: img,
      ),
    );
  }
}

/// The user-facing text of a field issue code (contract §4.3) or of a
/// provider `field_errors` code without a message.
String starSphereIssueText(NexaLocalizations l10n, String code) =>
    switch (code) {
      'required' => l10n.ixIssueRequired,
      'too_short' => l10n.ixIssueTooShort,
      'too_long' => l10n.ixIssueTooLong,
      'out_of_range' => l10n.ixIssueOutOfRange,
      'step' => l10n.ixIssueStep,
      'not_an_option' => l10n.ixIssueNotAnOption,
      'option_disabled' => l10n.ixIssueOptionDisabled,
      'too_few' => l10n.ixIssueTooFew,
      'too_many' => l10n.ixIssueTooMany,
      _ => l10n.ixIssueInvalid,
    };
