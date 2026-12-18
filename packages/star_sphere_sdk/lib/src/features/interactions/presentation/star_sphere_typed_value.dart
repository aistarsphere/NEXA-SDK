import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_ix_kit.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

// interaction/v1 Draft 9, `interactions.values/1` (contract §15.1): typed
// facts, status chips and struck-through original prices. One formatter
// and one widget per component, shared by reviews, lists, details and
// receipts. Nothing here computes: Decimal strings stay strings.

/// Whether the `interactions.values/1` members (typed facts, `status`,
/// `original_price`) are drawn below it. [StarSphereInteractionCard] sets
/// it from the session's granted tokens (a stored entry draws what its
/// document holds); without it nothing typed is drawn, so a host that
/// builds the widgets itself opts in by wrapping them.
class StarSphereTypedValuesScope extends InheritedWidget {
  const StarSphereTypedValuesScope({
    required this.enabled,
    required super.child,
    super.key,
  });

  final bool enabled;

  /// Whether typed values are drawn here (false without a scope).
  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<StarSphereTypedValuesScope>()
          ?.enabled ??
      false;

  @override
  bool updateShouldNotify(StarSphereTypedValuesScope oldWidget) =>
      enabled != oldWidget.enabled;
}

/// Converts a typed `datetime` (a UTC instant) to the time shown. Tests
/// pin a zone here; null uses the device's.
@visibleForTesting
DateTime Function(DateTime utc)? starSphereDebugLocalTime;

const _indicZero = 0x0660;
const _persianZero = 0x06F0;

/// A date or time of the framework's localizations with the host's digits
/// (`StarSphereInteractionStyle.arabicIndicDigits`), like every other
/// number of an interaction: some locales format dates with their own
/// digits whatever the host chose.
String _hostDigits(BuildContext context, String text) => starSphereDigits(
  context,
  String.fromCharCodes([
    for (final r in text.runes)
      if (r >= _indicZero && r <= _indicZero + 9)
        0x30 + r - _indicZero
      else if (r >= _persianZero && r <= _persianZero + 9)
        0x30 + r - _persianZero
      else
        r,
  ]),
);

DateTime _local(DateTime utc) =>
    (starSphereDebugLocalTime ?? (DateTime d) => d.toLocal())(utc);

/// A Decimal string for display: the host's digits and decimal mark. Text
/// only, never parsed to a double.
String starSphereDecimalLabel(BuildContext context, String value) {
  final indic = StarSphereInteractionTheme.of(context).arabicIndicDigits;
  return starSphereDigits(context, indic ? value.replaceAll('.', '٫') : value);
}

/// Minutes as a compact duration: "45 min", "2 h 30 min", and days once
/// it is a day or more ("2 days", "1 day 3 h").
String starSphereDurationLabel(BuildContext context, int minutes) {
  final l10n = NexaLocalizations.of(context);
  final m = minutes < 0 ? 0 : minutes;
  final days = m ~/ 1440;
  final hours = (m % 1440) ~/ 60;
  final mins = m % 60;
  final parts = <String>[
    if (days > 0) l10n.ixDurationDays(days),
    if (hours > 0) l10n.ixDurationHours(hours),
    // A day or more: minutes are noise.
    if (mins > 0 && days == 0) l10n.ixDurationMinutes(mins),
  ];
  if (parts.isEmpty) {
    return starSphereDigits(context, l10n.ixDurationMinutes(0));
  }
  final text = parts.length == 1
      ? parts.first
      : l10n.ixDurationJoin(parts[0], parts[1]);
  return starSphereDigits(context, text);
}

String _money(BuildContext context, InteractionMoney m) => starSphereMoneyLabel(
  m,
  arabicIndicDigits: StarSphereInteractionTheme.of(context).arabicIndicDigits,
);

String _withUnit(BuildContext context, String value, LText? unit) {
  final u = unit?.pick(starSphereInteractionLocale(context)).trim() ?? '';
  return u.isEmpty ? value : '$value $u';
}

/// A price for a screen reader: the price, the original one it replaces,
/// the discount and the unit, in words (never only a visual strike).
String starSpherePriceSemantics(
  BuildContext context,
  InteractionMoney price, {
  InteractionMoney? original,
  String? discountPercent,
  LText? unit,
}) {
  final l10n = NexaLocalizations.of(context);
  final now = _withUnit(context, _money(context, price), unit);
  final parts = <String>[
    if (original == null)
      now
    else
      l10n.ixPriceWas(now, _money(context, original)),
    if (discountPercent != null)
      l10n.ixDiscountOff(starSphereDecimalLabel(context, discountPercent)),
  ];
  return parts.join(' · ');
}

/// [typed] as one line of text in the user's locale: what a meta line
/// shows and what a screen reader says.
String starSphereTypedValueLabel(
  BuildContext context,
  InteractionTypedValue typed,
) {
  final l10n = NexaLocalizations.of(context);
  final ml = MaterialLocalizations.of(context);
  final loc = starSphereInteractionLocale(context);
  String time(TimeOfDay t) => ml.formatTimeOfDay(
    t,
    alwaysUse24HourFormat:
        MediaQuery.maybeAlwaysUse24HourFormatOf(context) ?? false,
  );
  switch (typed) {
    case InteractionTypedMoney(:final amount):
      return _money(context, amount);
    case InteractionTypedPrice(
      :final amount,
      :final original,
      :final discountPercent,
      :final unit,
    ):
      return starSpherePriceSemantics(
        context,
        amount,
        original: original,
        discountPercent: discountPercent,
        unit: unit,
      );
    case InteractionTypedDate(:final date):
      final y = int.tryParse(date.substring(0, 4));
      final m = int.tryParse(date.substring(5, 7));
      final d = int.tryParse(date.substring(8, 10));
      if (y == null || m == null || d == null) return date;
      return _hostDigits(context, ml.formatShortDate(DateTime(y, m, d)));
    case InteractionTypedTime(:final hour, :final minute):
      return _hostDigits(context, time(TimeOfDay(hour: hour, minute: minute)));
    case InteractionTypedDateTime(:final at):
      return starSphereDateTimeLabel(context, at);
    case InteractionTypedDuration(:final minutes):
      return starSphereDurationLabel(context, minutes);
    case InteractionTypedQuantity(:final value, :final unit):
      return _withUnit(context, starSphereDigits(context, '$value'), unit);
    case InteractionTypedNumber(:final value, :final unit):
      return _withUnit(context, starSphereDecimalLabel(context, value), unit);
    case InteractionTypedPercent(:final value):
      return '${starSphereDecimalLabel(context, value)}%';
    case InteractionTypedRating(:final value, :final max):
      return l10n.ixRatingOf(
        starSphereDecimalLabel(context, value),
        starSphereDigits(context, '$max'),
      );
    case InteractionTypedStatus(:final status):
      return status.label.pick(loc);
    case InteractionTypedBoolean(:final value):
      return value ? l10n.ixYes : l10n.ixNo;
  }
}

/// A UTC instant as the local date and time of the user's locale.
String starSphereDateTimeLabel(BuildContext context, DateTime instant) {
  final ml = MaterialLocalizations.of(context);
  final at = _local(instant.toUtc());
  final time = ml.formatTimeOfDay(
    TimeOfDay(hour: at.hour, minute: at.minute),
    alwaysUse24HourFormat:
        MediaQuery.maybeAlwaysUse24HourFormatOf(context) ?? false,
  );
  return _hostDigits(
    context,
    '${ml.formatShortDate(DateTime(at.year, at.month, at.day))} $time',
  );
}

/// The colour of [tone] from the host's theme (never from a status code).
Color starSphereToneColor(BuildContext context, InteractionTone tone) {
  final skin = StarSphereSkin.of(context);
  return switch (tone) {
    InteractionTone.neutral => skin.muted,
    InteractionTone.positive => skin.ok,
    InteractionTone.warning => skin.warn,
    InteractionTone.negative => skin.error,
    InteractionTone.info => skin.info,
  };
}

/// The fill of a status chip of [tone]: a tint of its colour on the
/// surface. The label on it is `onSurface`, so it stays readable in light
/// and dark whatever the host's tone colours are.
Color starSphereToneFill(BuildContext context, InteractionTone tone) {
  final skin = StarSphereSkin.of(context);
  final soft = switch (tone) {
    InteractionTone.neutral => skin.surface2,
    InteractionTone.positive => skin.okSoft,
    InteractionTone.warning => skin.warnSoft,
    InteractionTone.negative => skin.errorSoft,
    InteractionTone.info => skin.infoSoft,
  };
  // Solid, as it shows over the card (the skin's soft tones are tints).
  return Color.alphaBlend(soft, Color.alphaBlend(skin.surface, skin.bg));
}

/// A status chip (`{code, label, tone}`): the provider's label, coloured
/// by `tone` only (design "Status pill": a dot and the label in the tone's
/// colour on its soft fill).
class StarSphereStatusChip extends StatelessWidget {
  const StarSphereStatusChip(this.status, {super.key});

  final InteractionStatus status;

  @override
  Widget build(BuildContext context) {
    final label = status.label.pick(starSphereInteractionLocale(context));
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: StarSphereIxStatusPill(
        key: Key('ix_status_${status.code}'),
        label: label,
        tone: status.tone,
        labelKey: Key('ix_status_tone_${status.tone.name}'),
      ),
    );
  }
}

/// A price with its offer: the amount, the original amount struck through
/// next to it, the discount and the unit. One semantics label says all of
/// it in words. The SDK never computes any of them.
class StarSpherePriceText extends StatelessWidget {
  const StarSpherePriceText(
    this.price, {
    this.original,
    this.discountPercent,
    this.unit,
    this.style,
    this.inline = false,
    super.key,
  });

  final InteractionMoney price;

  /// The price before the offer (same currency), shown struck through.
  final InteractionMoney? original;

  /// A Decimal string ("10" → "10% off").
  final String? discountPercent;

  /// E.g. "per night".
  final LText? unit;

  /// The amount's style (default: `titleSmall`, bold).
  final TextStyle? style;

  /// One unwrapped line (a row's meta line) instead of a wrapping one.
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final loc = starSphereInteractionLocale(context);
    // Design "Money": the price 15 / 700 ink, the old one 12.5 --mut.
    final base =
        style ?? starSphereIxText(context, 15, FontWeight.w700, skin.ink);
    final muted = starSphereIxText(context, 12.5, FontWeight.w400, skin.muted);
    final was = original;
    final off = discountPercent;
    final per = unit?.pick(loc).trim() ?? '';
    final parts = <Widget>[
      StarSphereMoneyText(price, style: base),
      if (was != null)
        StarSphereMoneyText(
          was,
          key: const Key('ix_price_original'),
          style: muted.copyWith(decoration: TextDecoration.lineThrough),
        ),
      if (off != null)
        Text(
          l10n.ixDiscountOff(starSphereDecimalLabel(context, off)),
          key: const Key('ix_price_discount'),
          style: muted.copyWith(color: skin.ok, fontWeight: FontWeight.w600),
        ),
      if (per.isNotEmpty) StarSphereBidiText(per, style: muted),
    ];
    return Semantics(
      label: starSpherePriceSemantics(
        context,
        price,
        original: was,
        discountPercent: off,
        unit: unit,
      ),
      excludeSemantics: true,
      child: inline
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (n, p) in parts.indexed) ...[
                  if (n > 0) const SizedBox(width: 6),
                  p,
                ],
              ],
            )
          : Wrap(
              spacing: 6,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: parts,
            ),
    );
  }
}

/// A typed display value (`fact.typed`), drawn by its type in the user's
/// locale: money and prices, dates and times (a `datetime` in local time),
/// durations, quantities and numbers with their unit, percentages, ratings
/// out of their maximum, a status chip, a check or a cross.
class StarSphereTypedValue extends StatelessWidget {
  const StarSphereTypedValue(this.value, {this.style, super.key});

  final InteractionTypedValue value;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final skin = StarSphereSkin.of(context);
    final style = this.style ?? theme.textTheme.bodyMedium;
    final label = starSphereTypedValueLabel(context, value);
    // A chip or an icon sits where the text would: at the end of an
    // end-aligned fact row's value, else at the start.
    final align = DefaultTextStyle.of(context).textAlign == TextAlign.end
        ? AlignmentDirectional.centerEnd
        : AlignmentDirectional.centerStart;
    final Widget child;
    switch (value) {
      case InteractionTypedMoney(:final amount):
        child = StarSphereMoneyText(amount, style: style);
      case InteractionTypedPrice(
        :final amount,
        :final original,
        :final discountPercent,
        :final unit,
      ):
        child = StarSpherePriceText(
          amount,
          original: original,
          discountPercent: discountPercent,
          unit: unit,
          style: style?.copyWith(fontWeight: FontWeight.w700),
        );
      case InteractionTypedStatus(:final status):
        child = Align(alignment: align, child: StarSphereStatusChip(status));
      case InteractionTypedBoolean(value: final yes):
        child = Semantics(
          label: label,
          child: Align(
            alignment: align,
            child: Icon(
              yes ? Icons.check_rounded : Icons.close_rounded,
              size: 18,
              color: yes ? skin.ok : skin.muted,
            ),
          ),
        );
      case InteractionTypedRating(value: final v, :final max):
        child = Semantics(
          label: label,
          excludeSemantics: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.star_rounded, size: 16, color: skin.accentLine),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  '${starSphereDecimalLabel(context, v)} / '
                  '${starSphereDigits(context, '$max')}',
                  textDirection: TextDirection.ltr,
                  style: style,
                ),
              ),
            ],
          ),
        );
      case InteractionTypedPercent():
        child = Text(
          label,
          textDirection: TextDirection.ltr,
          textAlign: starSphereLayoutAlign(context),
          style: style,
        );
      case InteractionTypedDate() ||
          InteractionTypedTime() ||
          InteractionTypedDateTime() ||
          InteractionTypedDuration() ||
          InteractionTypedQuantity() ||
          InteractionTypedNumber():
        child = StarSphereBidiText(label, style: style);
    }
    return KeyedSubtree(key: Key('ix_typed_${value.type}'), child: child);
  }
}

/// A fact's value: its typed form when `interactions.values/1` is drawn
/// here ([StarSphereTypedValuesScope]), else the provider's own text.
class StarSphereFactValue extends StatelessWidget {
  const StarSphereFactValue(this.fact, {this.style, super.key});

  final InteractionFact fact;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final typed = fact.typed;
    if (typed != null && StarSphereTypedValuesScope.of(context)) {
      return StarSphereTypedValue(typed, style: style);
    }
    return StarSphereBidiText(
      fact.value.pick(starSphereInteractionLocale(context)),
      style: style ?? Theme.of(context).textTheme.bodyMedium,
    );
  }
}

/// [fact]'s value as text (a row's one-line meta): typed when drawn here,
/// else the provider's own text.
String starSphereFactValueLabel(BuildContext context, InteractionFact fact) {
  final typed = fact.typed;
  return typed != null && StarSphereTypedValuesScope.of(context)
      ? starSphereTypedValueLabel(context, typed)
      : fact.value.pick(starSphereInteractionLocale(context));
}

/// A label / value row of facts (reviews, details, receipts), drawn as the
/// kit's [StarSphereIxFactRow]: label 14 `--mut` at the start, value
/// 14 / 500 ink at the end, wrapping; [divider] draws `--ln` under it.
class StarSphereFactRow extends StatelessWidget {
  const StarSphereFactRow(this.fact, {this.divider = false, super.key});

  final InteractionFact fact;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    return StarSphereIxFactRow(
      label: fact.label.pick(starSphereInteractionLocale(context)),
      divider: divider,
      value: StarSphereFactValue(
        fact,
        style: starSphereIxText(context, 14, FontWeight.w500, skin.ink),
      ),
    );
  }
}

/// [fact] as a chip of a row's fact line (design "Fact chip"). Where
/// `interactions.values/1` is drawn, a rating shows its star (`--acL`) and
/// its value (13 / 700), and a duration, time or date its clock or
/// calendar with the value only; every other fact reads "label value".
/// Icons come from the value's type only, never from its words. The
/// screen reader always hears "label: value".
Widget starSphereIxFactChip(BuildContext context, InteractionFact fact) {
  final loc = starSphereInteractionLocale(context);
  final label = fact.label.pick(loc).trim();
  final value = starSphereFactValueLabel(context, fact).trim();
  final spoken = label.isEmpty ? value : '$label: $value';
  final typed = StarSphereTypedValuesScope.of(context) ? fact.typed : null;
  switch (typed) {
    case InteractionTypedRating(value: final v):
      return StarSphereIxFactChip(
        icon: Icons.star_rounded,
        text: starSphereDecimalLabel(context, v),
        strong: true,
        semanticsLabel: spoken,
      );
    case InteractionTypedDuration() ||
        InteractionTypedTime() ||
        InteractionTypedDateTime():
      return StarSphereIxFactChip(
        icon: Icons.schedule_rounded,
        text: value,
        semanticsLabel: spoken,
      );
    case InteractionTypedDate():
      return StarSphereIxFactChip(
        icon: Icons.calendar_today_outlined,
        text: value,
        semanticsLabel: spoken,
      );
    default:
      return StarSphereIxFactChip(
        text: [label, value].where((t) => t.isNotEmpty).join(' '),
        semanticsLabel: spoken,
      );
  }
}
