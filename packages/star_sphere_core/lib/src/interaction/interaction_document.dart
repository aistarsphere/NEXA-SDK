import 'dart:convert';

import 'package:meta/meta.dart';
import 'package:star_sphere_core/src/interaction/interaction_values.dart';
import 'package:star_sphere_core/src/interaction/ltext.dart';

/// Display caps of interaction/v1 documents (contract §2). The platform
/// validates documents before they reach the SDK; the parser still caps
/// every list so a renderer never shows more than the contract allows.
abstract final class InteractionCaps {
  static const int images = 4;
  static const int facts = 20;
  static const int lines = 50;
  static const int totals = 8;
  static const int warnings = 5;
  static const int fieldErrors = 40;
  static const int formFields = 40;
  static const int compositeFields = 12;
  static const int options = 100;
  static const int cardItems = 50;
  static const int cardBadges = 4;
  static const int cardFacts = 6;
  static const int cardActions = 3;

  /// Draft 9 (contract §15.2, schema `detail` / `receipt`).
  static const int detailImages = 8;
  static const int detailSections = 10;
  static const int detailSectionFacts = 20;
  static const int detailSectionItems = 20;
  static const int detailActions = 4;
  static const int receiptActions = 3;

  /// PROPOSED (`interactions.question/1`, not published by the Engine):
  /// questions of one question document, options of one question.
  static const int questions = 8;
  static const int questionOptions = 12;

  /// Largest document (UTF-8 bytes of its JSON) the SDK parses and keeps.
  /// A larger one is an [UnknownInteractionDocument] without its content.
  /// A device-side bound, not a contract value: several times the
  /// largest document the caps above make plausible.
  static const int maxBytes = 256000;
}

/// The schema id every interaction/v1 document carries.
const String interactionSchemaId = 'interaction/v1';

final RegExp _itemId = RegExp(r'^[A-Za-z0-9._:-]{1,64}$');
final RegExp _fieldId = RegExp(r'^[a-z][a-z0-9_]{0,63}$');

Map<String, Object?> _map(Object? v) =>
    v is Map ? v.cast<String, Object?>() : const {};

Iterable<Map<String, Object?>> _maps(Object? v, int cap) sync* {
  if (v is! List) return;
  var n = 0;
  for (final e in v) {
    if (n >= cap) return;
    if (e is Map) {
      n++;
      yield e.cast<String, Object?>();
    }
  }
}

LText _lt(Object? v, [int max = LTextLimit.text]) =>
    LText.tryParse(v, maxLength: max) ?? const LText({});

LText? _ltOpt(Object? v, [int max = LTextLimit.text]) =>
    LText.tryParse(v, maxLength: max);

/// The first [cap] usable entries of list [v] (invalid ones do not count).
List<T> _capped<T>(Object? v, T? Function(Object?) parse, int cap) => [
  if (v is List) ...v.map(parse).whereType<T>().take(cap),
];

int? _intOpt(Object? v) => v is int ? v : null;

String? _str(Object? v) => v is String ? v : null;

String? _httpsUrl(Object? v) {
  if (v is! String || v.length > 2048) return null;
  final uri = Uri.tryParse(v);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
  if (uri.userInfo.isNotEmpty) return null;
  return v;
}

/// An interaction/v1 document (contract §2). Parsing never throws: an
/// unusable document is [UnknownInteractionDocument].
@immutable
sealed class InteractionDocument {
  const InteractionDocument(this.raw);

  /// The document as received (for validation of answers and debugging;
  /// never log it: it holds user data).
  final Map<String, Object?> raw;

  /// `proposal`, `form`, `cards`, `detail`, `receipt`, `question`
  /// (PROPOSED), or whatever an
  /// unknown document said.
  String get kind;

  /// Parses [json] tolerantly: unknown members are ignored, malformed list
  /// entries dropped, lists capped ([InteractionCaps]).
  static InteractionDocument parse(Object? json) {
    final raw = _map(json);
    try {
      if (utf8.encode(jsonEncode(raw)).length > InteractionCaps.maxBytes) {
        // Too large: nothing of it is held in memory or reaches the
        // snapshot file. Only a short `kind` is kept (for diagnostics).
        final kind = raw['kind'];
        return UnknownInteractionDocument({
          if (kind is String && kind.length <= 64) 'kind': kind,
        });
      }
      if (raw['schema'] != interactionSchemaId) {
        return UnknownInteractionDocument(raw);
      }
      return switch (raw['kind']) {
        'proposal' => ProposalDocument._parse(raw),
        'form' => FormDocument._parse(raw),
        'cards' => CardsDocument._parse(raw),
        'detail' => DetailDocument._parse(raw),
        'receipt' => ReceiptDocument._parse(raw),
        'question' => QuestionDocument._parse(raw),
        _ => UnknownInteractionDocument(raw),
      };
    } on Object {
      return UnknownInteractionDocument(raw);
    }
  }
}

/// A document this SDK cannot render (unknown kind or schema).
final class UnknownInteractionDocument extends InteractionDocument {
  const UnknownInteractionDocument(super.raw);

  @override
  String get kind => _str(raw['kind']) ?? '';
}

/// `risk` of a proposal (closed set; an unknown value reads as `normal`).
enum InteractionRisk { low, normal, high }

/// `{url, alt, width?, height?}` (contract §3.4). Only `https` URLs survive
/// parsing; the platform already restricted the host.
@immutable
final class InteractionImage {
  const InteractionImage({
    required this.url,
    required this.alt,
    this.width,
    this.height,
  });

  final String url;
  final LText alt;
  final int? width;
  final int? height;

  static InteractionImage? tryParse(Object? json) {
    final j = _map(json);
    final url = _httpsUrl(j['url']);
    if (url == null) return null;
    return InteractionImage(
      url: url,
      alt: _lt(j['alt'], LTextLimit.short),
      width: _intOpt(j['width']),
      height: _intOpt(j['height']),
    );
  }
}

/// A `{label, value, typed?}` fact row (contract §15.1).
///
/// [value] is the provider's own text and is always present: it is what a
/// renderer shows when [typed] is null (the session did not negotiate
/// `interactions.values/1`, or the type is one this SDK does not know).
@immutable
final class InteractionFact {
  const InteractionFact({required this.label, required this.value, this.typed});

  final LText label;
  final LText value;

  /// Draft 9 (`interactions.values/1`): the same fact as a typed display
  /// value, to be formatted for the user's locale. Null when absent,
  /// malformed or of an unknown type: show [value].
  final InteractionTypedValue? typed;

  static InteractionFact? tryParse(Map<String, Object?> j) {
    final label = _ltOpt(j['label'], LTextLimit.short);
    final value = _ltOpt(j['value']);
    if (label == null || value == null) return null;
    return InteractionFact(
      label: label,
      value: value,
      typed: InteractionTypedValue.tryParse(j['typed']),
    );
  }
}

List<InteractionFact> _facts(Object? json, int cap) => [
  for (final f in _maps(json, cap)) ?InteractionFact.tryParse(f),
];

/// `tone` of a status chip (contract §15.1). The renderer chooses colours
/// from the tone only; an unknown value reads as [neutral].
enum InteractionTone {
  neutral,
  positive,
  warning,
  negative,
  info;

  static InteractionTone fromWire(Object? v) {
    for (final t in values) {
      if (t.name == v) return t;
    }
    return neutral;
  }
}

/// A status chip `{code, label, tone}` (contract §15.1), used for an
/// item's, a detail's or a receipt's state and as a typed fact.
@immutable
final class InteractionStatus {
  const InteractionStatus({
    required this.code,
    required this.label,
    this.tone = InteractionTone.neutral,
  });

  /// The provider's own machine value (never shown; never drives colour).
  final String code;
  final LText label;
  final InteractionTone tone;

  /// Null without a `code` string or a usable `label`.
  static InteractionStatus? tryParse(Object? json) {
    if (json is! Map) return null;
    final code = _str(json['code']);
    final label = _ltOpt(json['label'], LTextLimit.short);
    if (code == null || code.isEmpty || code.length > 32 || label == null) {
      return null;
    }
    return InteractionStatus(
      code: code,
      label: label,
      tone: InteractionTone.fromWire(json['tone']),
    );
  }
}

final RegExp _decimal6 = RegExp(r'^-?(0|[1-9][0-9]{0,14})(\.[0-9]{1,6})?$');
final RegExp _ymd = RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$');
final RegExp _hm = RegExp(r'^([01][0-9]|2[0-3]):[0-5][0-9]$');

String? _decimalStr(Object? v) =>
    v is String && _decimal6.hasMatch(v) ? v : null;

/// A UTC instant; null when [v] is not a parseable timestamp.
DateTime? _utcInstant(Object? v) =>
    v is String ? DateTime.tryParse(v)?.toUtc() : null;

/// A typed display value of a fact (contract §15.1, `fact.typed`, token
/// `interactions.values/1`): a sealed class with one subtype per contract
/// type, so a renderer can `switch` exhaustively. The renderer formats it
/// for the user's locale; the SDK never computes with it.
///
/// Decimals stay **strings** (no floating point). [tryParse] returns null
/// for an unknown `type` or a value whose required members are missing or
/// malformed: the fact is kept and its text `value` is shown instead.
@immutable
sealed class InteractionTypedValue {
  const InteractionTypedValue();

  /// The wire `type` (`money`, `price`, `date`, …).
  String get type;

  static InteractionTypedValue? tryParse(Object? json) {
    if (json is! Map) return null;
    final j = json.cast<String, Object?>();
    switch (j['type']) {
      case 'money':
        final amount = InteractionMoney.tryParse(j['amount']);
        return amount == null ? null : InteractionTypedMoney(amount);
      case 'price':
        final amount = InteractionMoney.tryParse(j['amount']);
        if (amount == null) return null;
        final original = InteractionMoney.tryParse(j['original']);
        return InteractionTypedPrice(
          amount,
          // Shown struck through: only in the same currency.
          original: original != null && original.currency == amount.currency
              ? original
              : null,
          discountPercent: _decimalStr(j['discount_percent']),
          unit: _ltOpt(j['unit'], LTextLimit.short),
        );
      case 'date':
        final d = _str(j['date']);
        return d != null && _ymd.hasMatch(d) ? InteractionTypedDate(d) : null;
      case 'time':
        final t = _str(j['time']);
        return t != null && _hm.hasMatch(t) ? InteractionTypedTime(t) : null;
      case 'datetime':
        final at = _utcInstant(j['at']);
        return at == null ? null : InteractionTypedDateTime(at);
      case 'duration':
        final m = _intOpt(j['minutes']);
        return m == null || m < 0 ? null : InteractionTypedDuration(m);
      case 'quantity':
        final v = _intOpt(j['value']);
        return v == null
            ? null
            : InteractionTypedQuantity(
                v,
                unit: _ltOpt(j['unit'], LTextLimit.short),
              );
      case 'number':
        final v = _decimalStr(j['value']);
        return v == null
            ? null
            : InteractionTypedNumber(
                v,
                unit: _ltOpt(j['unit'], LTextLimit.short),
              );
      case 'percent':
        final v = _decimalStr(j['value']);
        return v == null ? null : InteractionTypedPercent(v);
      case 'rating':
        final v = _decimalStr(j['value']);
        final max = _intOpt(j['max']);
        return v == null || max == null || max < 1
            ? null
            : InteractionTypedRating(v, max: max);
      case 'status':
        final s = InteractionStatus.tryParse(j);
        return s == null ? null : InteractionTypedStatus(s);
      case 'boolean':
        final v = j['value'];
        return v is bool ? InteractionTypedBoolean(v) : null;
      default:
        return null;
    }
  }
}

/// `money`: an amount in its currency.
final class InteractionTypedMoney extends InteractionTypedValue {
  const InteractionTypedMoney(this.amount);
  final InteractionMoney amount;
  @override
  String get type => 'money';
}

/// `price`: an amount, optionally as an offer ([original] struck through,
/// [discountPercent]) and per [unit] (e.g. "per night").
final class InteractionTypedPrice extends InteractionTypedValue {
  const InteractionTypedPrice(
    this.amount, {
    this.original,
    this.discountPercent,
    this.unit,
  });
  final InteractionMoney amount;

  /// Same currency as [amount] (dropped by the parser otherwise).
  final InteractionMoney? original;

  /// A Decimal string, shown as given.
  final String? discountPercent;
  final LText? unit;
  @override
  String get type => 'price';
}

/// `date`: a calendar date `YYYY-MM-DD` (no time zone).
final class InteractionTypedDate extends InteractionTypedValue {
  const InteractionTypedDate(this.date);
  final String date;

  /// [date] as a local-midnight [DateTime] for formatting; null if the
  /// string is not a real date.
  DateTime? get asDateTime => DateTime.tryParse(date);
  @override
  String get type => 'date';
}

/// `time`: a wall-clock time `HH:MM` (24 h, no time zone).
final class InteractionTypedTime extends InteractionTypedValue {
  const InteractionTypedTime(this.time);
  final String time;
  int get hour => int.parse(time.substring(0, 2));
  int get minute => int.parse(time.substring(3, 5));
  @override
  String get type => 'time';
}

/// `datetime`: a UTC instant. Show it in the user's local time
/// (`at.toLocal()`).
final class InteractionTypedDateTime extends InteractionTypedValue {
  const InteractionTypedDateTime(this.at);

  /// Always UTC.
  final DateTime at;
  @override
  String get type => 'datetime';
}

/// `duration`: whole minutes (0..1000000).
final class InteractionTypedDuration extends InteractionTypedValue {
  const InteractionTypedDuration(this.minutes);
  final int minutes;
  Duration get duration => Duration(minutes: minutes);
  @override
  String get type => 'duration';
}

/// `quantity`: an integer with an optional [unit].
final class InteractionTypedQuantity extends InteractionTypedValue {
  const InteractionTypedQuantity(this.value, {this.unit});
  final int value;
  final LText? unit;
  @override
  String get type => 'quantity';
}

/// `number`: a Decimal **string** (scale ≤ 6) with an optional [unit].
final class InteractionTypedNumber extends InteractionTypedValue {
  const InteractionTypedNumber(this.value, {this.unit});
  final String value;
  final LText? unit;
  @override
  String get type => 'number';
}

/// `percent`: a Decimal **string** (`"10"` = 10 %).
final class InteractionTypedPercent extends InteractionTypedValue {
  const InteractionTypedPercent(this.value);
  final String value;
  @override
  String get type => 'percent';
}

/// `rating`: a Decimal **string** out of [max] (1..10), e.g. stars.
final class InteractionTypedRating extends InteractionTypedValue {
  const InteractionTypedRating(this.value, {required this.max});
  final String value;
  final int max;
  @override
  String get type => 'rating';
}

/// `status`: a status chip.
final class InteractionTypedStatus extends InteractionTypedValue {
  const InteractionTypedStatus(this.status);
  final InteractionStatus status;
  @override
  String get type => 'status';
}

/// `boolean`: a check or a cross.
final class InteractionTypedBoolean extends InteractionTypedValue {
  const InteractionTypedBoolean(this.value);
  // A positional bool is the whole value here.
  // ignore: avoid_positional_boolean_parameters
  final bool value;
  @override
  String get type => 'boolean';
}

/// One item of a proposal: `{id, label, detail?, quantity?, unit_price?,
/// amount?, image?}`. Amounts are shown as sent, never computed.
@immutable
final class InteractionLine {
  const InteractionLine({
    required this.id,
    required this.label,
    this.detail,
    this.quantity,
    this.unitPrice,
    this.amount,
    this.image,
  });

  final String id;
  final LText label;
  final LText? detail;
  final int? quantity;
  final InteractionMoney? unitPrice;
  final InteractionMoney? amount;
  final InteractionImage? image;
}

/// One provider total `{label, amount, emphasis?}`.
@immutable
final class InteractionTotal {
  const InteractionTotal({
    required this.label,
    required this.amount,
    this.emphasis = false,
  });

  final LText label;
  final InteractionMoney amount;
  final bool emphasis;
}

List<InteractionLine> _lines(Object? json) {
  final lines = <InteractionLine>[];
  for (final l in _maps(json, InteractionCaps.lines)) {
    final id = _str(l['id']);
    final label = _ltOpt(l['label'], LTextLimit.short);
    if (id == null || !_itemId.hasMatch(id) || label == null) continue;
    lines.add(
      InteractionLine(
        id: id,
        label: label,
        detail: _ltOpt(l['detail']),
        quantity: _intOpt(l['quantity']),
        unitPrice: InteractionMoney.tryParse(l['unit_price']),
        amount: InteractionMoney.tryParse(l['amount']),
        image: InteractionImage.tryParse(l['image']),
      ),
    );
  }
  return lines;
}

List<InteractionTotal> _totals(Object? json) => [
  for (final t in _maps(json, InteractionCaps.totals))
    if (InteractionMoney.tryParse(t['amount']) case final amount?)
      InteractionTotal(
        label: _lt(t['label'], LTextLimit.short),
        amount: amount,
        emphasis: t['emphasis'] == true,
      ),
];

/// The provider's verdict on a field after the last edit.
@immutable
final class InteractionFieldError {
  const InteractionFieldError({
    required this.field,
    required this.code,
    required this.message,
  });

  /// A form field id, or `fieldId.subId` inside a composite.
  final String field;
  final String code;
  final LText message;
}

/// `kind: proposal`: a provider-authored review of one operation
/// (contract §2.1).
final class ProposalDocument extends InteractionDocument {
  const ProposalDocument._(
    super.raw, {
    required this.title,
    required this.summary,
    required this.risk,
    required this.requiresTap,
    required this.facts,
    required this.lines,
    required this.totals,
    required this.warnings,
    required this.images,
    required this.fieldErrors,
    this.confirmLabel,
    this.rejectLabel,
    this.form,
  });

  @override
  String get kind => 'proposal';

  final LText title;

  /// One speakable sentence; text-only clients show it as the question.
  final LText summary;
  final InteractionRisk risk;

  /// The document's own `requires_tap` (the view's flag is authoritative).
  final bool requiresTap;
  final List<InteractionFact> facts;
  final List<InteractionLine> lines;
  final List<InteractionTotal> totals;
  final List<LText> warnings;
  final List<InteractionImage> images;
  final LText? confirmLabel;
  final LText? rejectLabel;

  /// Present only when the proposal is editable (and the session was
  /// granted `interactions.form/1`).
  final FormDocument? form;
  final List<InteractionFieldError> fieldErrors;

  static ProposalDocument _parse(Map<String, Object?> j) {
    final lines = _lines(j['lines']);
    final rawForm = j['form'];
    return ProposalDocument._(
      j,
      title: _lt(j['title'], LTextLimit.short),
      summary: _lt(j['summary'], LTextLimit.summary),
      risk: switch (j['risk']) {
        'low' => InteractionRisk.low,
        'high' => InteractionRisk.high,
        _ => InteractionRisk.normal,
      },
      requiresTap: j['requires_tap'] == true,
      facts: _facts(j['facts'], InteractionCaps.facts),
      lines: lines,
      totals: _totals(j['totals']),
      warnings: _capped(j['warnings'], _ltOpt, InteractionCaps.warnings),
      images: _capped(
        j['images'],
        InteractionImage.tryParse,
        InteractionCaps.images,
      ),
      confirmLabel: _ltOpt(j['confirm_label'], LTextLimit.short),
      rejectLabel: _ltOpt(j['reject_label'], LTextLimit.short),
      form: rawForm is Map
          ? FormDocument._parse(rawForm.cast<String, Object?>())
          : null,
      fieldErrors: [
        for (final e in _maps(j['field_errors'], InteractionCaps.fieldErrors))
          if (_str(e['field']) case final field?)
            InteractionFieldError(
              field: field,
              code: _str(e['code']) ?? '',
              message: _lt(e['message']),
            ),
      ],
    );
  }
}

/// `kind: form`: typed editable fields (contract §2.2). Inside a proposal
/// (`interactions.form/1`) its values travel in an `edit` answer. Draft 9
/// (`interactions.form/2`, contract §15.2): it may also be an interaction
/// of its own (`InteractionKind.form`), answered with `submit` or `cancel`;
/// a submission is the user's next turn and never an approval.
final class FormDocument extends InteractionDocument {
  const FormDocument._(
    super.raw, {
    required this.fields,
    this.title,
    this.description,
    this.submitLabel,
  });

  @override
  String get kind => 'form';

  final LText? title;
  final LText? description;
  final List<InteractionField> fields;
  final LText? submitLabel;

  /// Local check of an `edit` / `submit` answer with the platform's rules
  /// (contract §4.3). The platform and the provider validate again.
  List<InteractionIssue> validate(Object? values) =>
      validateInteractionValues(raw, values);

  /// The values the form starts with: each field's `default` (composites:
  /// an object of their sub-fields' defaults, when any).
  Map<String, Object?> get initialValues => {
    for (final f in fields)
      if (f.defaultValue != null)
        f.id: f.defaultValue
      else if (f case InteractionCompositeField(
        :final fields,
      ) when fields.any((s) => s.defaultValue != null))
        f.id: {
          for (final s in fields)
            if (s.defaultValue != null) s.id: s.defaultValue,
        },
  };

  static FormDocument _parse(Map<String, Object?> j) => FormDocument._(
    j,
    title: _ltOpt(j['title'], LTextLimit.short),
    description: _ltOpt(j['description']),
    submitLabel: _ltOpt(j['submit_label'], LTextLimit.short),
    fields: InteractionField._list(
      j['fields'],
      InteractionCaps.formFields,
      nested: false,
    ),
  );
}

/// The 11 field types of interaction/v1 (closed set).
enum InteractionFieldType {
  text,
  number,
  money,
  quantity,
  choice,
  multiChoice,
  date,
  time,
  datetime,
  toggle,
  composite,
}

/// A form field (contract §2.2). Each [type] has its own subclass with
/// the members that type allows. A field whose type is unknown, or whose
/// id or label is missing, is left out by the parser.
@immutable
sealed class InteractionField {
  const InteractionField(
    this.raw, {
    required this.id,
    required this.label,
    this.help,
    this.required = false,
    this.readOnly = false,
    this.defaultValue,
  });

  final Map<String, Object?> raw;

  /// `^[a-z][a-z0-9_]{0,63}$`; the key of its value in an `edit` answer.
  final String id;
  final LText label;
  final LText? help;
  final bool required;

  /// Shown, but its value is never changed.
  final bool readOnly;

  /// The pre-filled value (already of the field's value type).
  final Object? defaultValue;

  InteractionFieldType get type;

  static List<InteractionField> _list(
    Object? json,
    int cap, {
    required bool nested,
  }) {
    final out = <InteractionField>[];
    final seen = <String>{};
    for (final f in _maps(json, cap)) {
      final parsed = _parse(f, nested: nested);
      if (parsed != null && seen.add(parsed.id)) out.add(parsed);
    }
    return out;
  }

  static InteractionField? _parse(
    Map<String, Object?> j, {
    required bool nested,
  }) {
    final id = _str(j['id']);
    final label = _ltOpt(j['label'], LTextLimit.short);
    if (id == null || !_fieldId.hasMatch(id) || label == null) return null;
    final help = _ltOpt(j['help']);
    final required = j['required'] == true;
    final readOnly = j['read_only'] == true;
    final def = j['default'];
    switch (j['type']) {
      case 'text':
        return InteractionTextField._(
          j,
          id: id,
          label: label,
          help: help,
          required: required,
          readOnly: readOnly,
          defaultValue: def is String ? def : null,
          minLength: _intOpt(j['min_length']) ?? 0,
          maxLength: _intOpt(j['max_length']) ?? 200,
          multiline: j['multiline'] == true,
          input: _str(j['input']) ?? 'plain',
        );
      case 'number':
        return InteractionNumberField._(
          j,
          id: id,
          label: label,
          help: help,
          required: required,
          readOnly: readOnly,
          defaultValue: def is String ? def : null,
          min: _str(j['min']),
          max: _str(j['max']),
          scale: _intOpt(j['scale']) ?? 0,
        );
      case 'money':
        final currency = _str(j['currency']);
        if (currency == null) return null;
        return InteractionMoneyField._(
          j,
          id: id,
          label: label,
          help: help,
          required: required,
          readOnly: readOnly,
          defaultValue: InteractionMoney.tryParse(def)?.toJson(),
          currency: currency,
          min: _str(j['min']),
          max: _str(j['max']),
          scale: _intOpt(j['scale']) ?? 2,
        );
      case 'quantity':
        return InteractionQuantityField._(
          j,
          id: id,
          label: label,
          help: help,
          required: required,
          readOnly: readOnly,
          defaultValue: def is int ? def : null,
          min: _intOpt(j['min']) ?? 0,
          max: _intOpt(j['max']) ?? 100,
          step: _intOpt(j['step']) ?? 1,
          unit: _ltOpt(j['unit'], LTextLimit.short),
        );
      case 'choice':
        return InteractionChoiceField._(
          j,
          id: id,
          label: label,
          help: help,
          required: required,
          readOnly: readOnly,
          defaultValue: def is String ? def : null,
          options: InteractionOption._list(j['options']),
          presentation: _str(j['presentation']) ?? 'list',
        );
      case 'multi_choice':
        final options = InteractionOption._list(j['options']);
        return InteractionMultiChoiceField._(
          j,
          id: id,
          label: label,
          help: help,
          required: required,
          readOnly: readOnly,
          defaultValue: def is List && def.every((e) => e is String)
              ? List<String>.unmodifiable(def)
              : null,
          options: options,
          presentation: _str(j['presentation']) ?? 'list',
          minSelected: _intOpt(j['min_selected']) ?? 0,
          maxSelected: _intOpt(j['max_selected']) ?? options.length,
        );
      case 'date':
        return InteractionDateField._(
          j,
          id: id,
          label: label,
          help: help,
          required: required,
          readOnly: readOnly,
          defaultValue: def is String ? def : null,
          min: _str(j['min']),
          max: _str(j['max']),
        );
      case 'time':
        return InteractionTimeField._(
          j,
          id: id,
          label: label,
          help: help,
          required: required,
          readOnly: readOnly,
          defaultValue: def is String ? def : null,
          min: _str(j['min']),
          max: _str(j['max']),
          stepMinutes: _intOpt(j['step_minutes']),
        );
      case 'datetime':
        return InteractionDateTimeField._(
          j,
          id: id,
          label: label,
          help: help,
          required: required,
          readOnly: readOnly,
          defaultValue: def is String ? def : null,
          min: _str(j['min']),
          max: _str(j['max']),
        );
      case 'toggle':
        return InteractionToggleField._(
          j,
          id: id,
          label: label,
          help: help,
          required: required,
          readOnly: readOnly,
          defaultValue: def is bool ? def : null,
        );
      case 'composite':
        if (nested) return null; // no composite inside a composite
        return InteractionCompositeField._(
          j,
          id: id,
          label: label,
          help: help,
          required: required,
          readOnly: readOnly,
          defaultValue: def is Map ? def.cast<String, Object?>() : null,
          preset: _str(j['preset']) ?? 'none',
          fields: _list(
            j['fields'],
            InteractionCaps.compositeFields,
            nested: true,
          ),
        );
      default:
        return null;
    }
  }
}

/// `text`: string; single line unless [multiline].
final class InteractionTextField extends InteractionField {
  const InteractionTextField._(
    super.raw, {
    required super.id,
    required super.label,
    super.help,
    super.required,
    super.readOnly,
    super.defaultValue,
    required this.minLength,
    required this.maxLength,
    required this.multiline,
    required this.input,
  });

  @override
  InteractionFieldType get type => InteractionFieldType.text;

  final int minLength;
  final int maxLength;
  final bool multiline;

  /// Keyboard hint: `plain`, `email`, `phone`, `numeric_code` (open set:
  /// treat an unknown value as `plain`).
  final String input;
}

/// `number`: a Decimal **string** with at most [scale] fraction digits.
final class InteractionNumberField extends InteractionField {
  const InteractionNumberField._(
    super.raw, {
    required super.id,
    required super.label,
    super.help,
    super.required,
    super.readOnly,
    super.defaultValue,
    this.min,
    this.max,
    required this.scale,
  });

  @override
  InteractionFieldType get type => InteractionFieldType.number;

  final String? min;
  final String? max;
  final int scale;
}

/// `money`: `{amount: Decimal string, currency}` with [currency] fixed.
final class InteractionMoneyField extends InteractionField {
  const InteractionMoneyField._(
    super.raw, {
    required super.id,
    required super.label,
    super.help,
    super.required,
    super.readOnly,
    super.defaultValue,
    required this.currency,
    this.min,
    this.max,
    required this.scale,
  });

  @override
  InteractionFieldType get type => InteractionFieldType.money;

  final String currency;
  final String? min;
  final String? max;
  final int scale;
}

/// `quantity`: an integer, `(value - min) % step == 0`.
final class InteractionQuantityField extends InteractionField {
  const InteractionQuantityField._(
    super.raw, {
    required super.id,
    required super.label,
    super.help,
    super.required,
    super.readOnly,
    super.defaultValue,
    required this.min,
    required this.max,
    required this.step,
    this.unit,
  });

  @override
  InteractionFieldType get type => InteractionFieldType.quantity;

  final int min;
  final int max;
  final int step;
  final LText? unit;
}

/// An option of a `choice` / `multi_choice` field.
@immutable
final class InteractionOption {
  const InteractionOption({
    required this.id,
    required this.label,
    this.description,
    this.image,
    this.priceDelta,
    this.disabled = false,
  });

  final String id;
  final LText label;
  final LText? description;
  final InteractionImage? image;

  /// Shown as given (e.g. "+1,500 IQD"); never added to a total.
  final InteractionMoney? priceDelta;

  /// Shown greyed; cannot be chosen.
  final bool disabled;

  static List<InteractionOption> _list(Object? json) {
    final out = <InteractionOption>[];
    final seen = <String>{};
    for (final o in _maps(json, InteractionCaps.options)) {
      final id = _str(o['id']);
      final label = _ltOpt(o['label'], LTextLimit.short);
      if (id == null || !_itemId.hasMatch(id) || label == null) continue;
      if (!seen.add(id)) continue;
      out.add(
        InteractionOption(
          id: id,
          label: label,
          description: _ltOpt(o['description']),
          image: InteractionImage.tryParse(o['image']),
          priceDelta: InteractionMoney.tryParse(o['price_delta']),
          disabled: o['disabled'] == true,
        ),
      );
    }
    return out;
  }
}

/// `choice`: one option id.
final class InteractionChoiceField extends InteractionField {
  const InteractionChoiceField._(
    super.raw, {
    required super.id,
    required super.label,
    super.help,
    super.required,
    super.readOnly,
    super.defaultValue,
    required this.options,
    required this.presentation,
  });

  @override
  InteractionFieldType get type => InteractionFieldType.choice;

  final List<InteractionOption> options;

  /// `list`, `chips`, `dropdown`, `cards` (open set: unknown → `list`).
  final String presentation;
}

/// `multi_choice`: an array of unique option ids.
final class InteractionMultiChoiceField extends InteractionField {
  const InteractionMultiChoiceField._(
    super.raw, {
    required super.id,
    required super.label,
    super.help,
    super.required,
    super.readOnly,
    super.defaultValue,
    required this.options,
    required this.presentation,
    required this.minSelected,
    required this.maxSelected,
  });

  @override
  InteractionFieldType get type => InteractionFieldType.multiChoice;

  final List<InteractionOption> options;
  final String presentation;
  final int minSelected;
  final int maxSelected;
}

/// `date`: `YYYY-MM-DD`.
final class InteractionDateField extends InteractionField {
  const InteractionDateField._(
    super.raw, {
    required super.id,
    required super.label,
    super.help,
    super.required,
    super.readOnly,
    super.defaultValue,
    this.min,
    this.max,
  });

  @override
  InteractionFieldType get type => InteractionFieldType.date;

  final String? min;
  final String? max;
}

/// `time`: `HH:MM` (24 h).
final class InteractionTimeField extends InteractionField {
  const InteractionTimeField._(
    super.raw, {
    required super.id,
    required super.label,
    super.help,
    super.required,
    super.readOnly,
    super.defaultValue,
    this.min,
    this.max,
    this.stepMinutes,
  });

  @override
  InteractionFieldType get type => InteractionFieldType.time;

  final String? min;
  final String? max;
  final int? stepMinutes;
}

/// `datetime`: a UTC instant `YYYY-MM-DDTHH:MM:SSZ`.
final class InteractionDateTimeField extends InteractionField {
  const InteractionDateTimeField._(
    super.raw, {
    required super.id,
    required super.label,
    super.help,
    super.required,
    super.readOnly,
    super.defaultValue,
    this.min,
    this.max,
  });

  @override
  InteractionFieldType get type => InteractionFieldType.datetime;

  final String? min;
  final String? max;
}

/// `toggle`: a boolean.
final class InteractionToggleField extends InteractionField {
  const InteractionToggleField._(
    super.raw, {
    required super.id,
    required super.label,
    super.help,
    super.required,
    super.readOnly,
    super.defaultValue,
  });

  @override
  InteractionFieldType get type => InteractionFieldType.toggle;
}

/// `composite`: a group of sub-fields; its value is `{subId: value}`.
final class InteractionCompositeField extends InteractionField {
  const InteractionCompositeField._(
    super.raw, {
    required super.id,
    required super.label,
    super.help,
    super.required,
    super.readOnly,
    super.defaultValue,
    required this.preset,
    required this.fields,
  });

  @override
  InteractionFieldType get type => InteractionFieldType.composite;

  /// Layout hint: `address`, `contact`, `none` (open set).
  final String preset;

  /// Sub-fields (any type except `composite`).
  final List<InteractionField> fields;
}

/// `layout` of a cards document (unknown → [list]).
enum InteractionCardsLayout { list, grid, carousel }

/// `kind` of an action on a card, a detail or a receipt.
enum InteractionCardActionKind {
  /// Answers the interaction with `select`.
  select,

  /// Opens the action's `url` in the in-app browser.
  openUrl,

  /// Draft 9 (`interactions.cards/2`, contract §15.1 / §15.4): the platform
  /// runs the provider's own read; the client answers `invoke` naming only
  /// this action (and its item).
  invoke,
}

/// An action: `select` answers the interaction; `open_url` opens [url] in
/// the in-app browser (host already restricted by the platform); `invoke`
/// (Draft 9) asks the platform to run the provider's read behind it.
///
/// What an `invoke` runs (the provider's `tool` and `arguments`) is not
/// part of this model on purpose: a client view does not carry them, and a
/// client never sends them.
@immutable
final class InteractionCardAction {
  const InteractionCardAction({
    required this.id,
    required this.label,
    required this.kind,
    this.url,
  });

  final String id;
  final LText label;
  final InteractionCardActionKind kind;

  /// Only for [InteractionCardActionKind.openUrl] (`https`).
  final String? url;
}

/// The first [cap] usable actions of [json] whose kind is in [kinds]
/// (unknown kinds, kinds not allowed here and duplicate ids are dropped).
List<InteractionCardAction> _actions(
  Object? json,
  int cap, {
  Set<InteractionCardActionKind> kinds = const {
    InteractionCardActionKind.select,
    InteractionCardActionKind.openUrl,
    InteractionCardActionKind.invoke,
  },
}) {
  final actions = <InteractionCardAction>[];
  final ids = <String>{};
  for (final a in _maps(json, cap)) {
    final id = _str(a['id']);
    final label = _ltOpt(a['label'], LTextLimit.short);
    if (id == null || !_itemId.hasMatch(id) || label == null) continue;
    final kind = switch (a['kind']) {
      'select' => InteractionCardActionKind.select,
      'open_url' => InteractionCardActionKind.openUrl,
      'invoke' => InteractionCardActionKind.invoke,
      _ => null,
    };
    if (kind == null || !kinds.contains(kind)) continue;
    final url = kind == InteractionCardActionKind.openUrl
        ? _httpsUrl(a['url'])
        : null;
    if (kind == InteractionCardActionKind.openUrl && url == null) continue;
    if (!ids.add(id)) continue;
    actions.add(
      InteractionCardAction(id: id, label: label, kind: kind, url: url),
    );
  }
  return actions;
}

/// The shared item block (contract §15.1): a card of a cards document, or
/// an action-less sub-item of a detail's section.
@immutable
final class InteractionCardItem {
  const InteractionCardItem({
    required this.id,
    required this.title,
    this.subtitle,
    this.body,
    this.image,
    this.price,
    this.originalPrice,
    this.status,
    this.badges = const [],
    this.facts = const [],
    this.actions = const [],
  });

  final String id;
  final LText title;
  final LText? subtitle;
  final LText? body;
  final InteractionImage? image;
  final InteractionMoney? price;

  /// Draft 9 (`interactions.values/1`): shown struck through beside
  /// [price]. Only present with a [price] in the same currency.
  final InteractionMoney? originalPrice;

  /// Draft 9 (`interactions.values/1`): the item's status chip.
  final InteractionStatus? status;
  final List<LText> badges;
  final List<InteractionFact> facts;
  final List<InteractionCardAction> actions;

  /// The action [actionId], or null.
  InteractionCardAction? action(String actionId) {
    for (final a in actions) {
      if (a.id == actionId) return a;
    }
    return null;
  }

  static List<InteractionCardItem> _list(
    Object? json,
    int cap, {
    required bool actions,
  }) {
    final items = <InteractionCardItem>[];
    final seen = <String>{};
    for (final i in _maps(json, cap)) {
      final id = _str(i['id']);
      final title = _ltOpt(i['title'], LTextLimit.short);
      if (id == null || !_itemId.hasMatch(id) || title == null) continue;
      if (!seen.add(id)) continue;
      final price = InteractionMoney.tryParse(i['price']);
      items.add(
        InteractionCardItem(
          id: id,
          title: title,
          subtitle: _ltOpt(i['subtitle'], LTextLimit.short),
          body: _ltOpt(i['body']),
          image: InteractionImage.tryParse(i['image']),
          price: price,
          originalPrice: _original(price, i['original_price']),
          status: InteractionStatus.tryParse(i['status']),
          badges: _capped(
            i['badges'],
            (b) => _ltOpt(b, LTextLimit.short),
            InteractionCaps.cardBadges,
          ),
          facts: _facts(i['facts'], InteractionCaps.cardFacts),
          actions: actions
              ? _actions(i['actions'], InteractionCaps.cardActions)
              : const [],
        ),
      );
    }
    return items;
  }
}

/// `original_price` needs a `price` in the same currency (contract §15.1).
InteractionMoney? _original(InteractionMoney? price, Object? json) {
  final o = InteractionMoney.tryParse(json);
  return price != null && o != null && o.currency == price.currency ? o : null;
}

/// `selection.mode` of a cards document.
enum InteractionSelectionMode { single, multiple }

/// Draft 9 (`interactions.cards/2`, contract §15.2): how a list is chosen
/// from. [InteractionSelectionMode.multiple]: the user picks
/// [minSelected]..[maxSelected] items and answers **once** with
/// `select {item_ids, action_id}`.
@immutable
final class InteractionCardsSelection {
  const InteractionCardsSelection({
    required this.mode,
    this.minSelected,
    this.maxSelected,
    this.submitLabel,
  });

  final InteractionSelectionMode mode;

  /// As sent (0..50); null when the provider gave none.
  final int? minSelected;

  /// As sent (1..50); null when the provider gave none.
  final int? maxSelected;

  /// The label of the one "submit the selection" control.
  final LText? submitLabel;

  bool get isMultiple => mode == InteractionSelectionMode.multiple;

  /// Whether choosing [count] items is within the bounds. An answer always
  /// names at least one item (schema `answer.item_ids`).
  bool allows(int count) =>
      count >= 1 &&
      count >= (minSelected ?? 0) &&
      count <= (maxSelected ?? InteractionCaps.cardItems);

  /// Null without a known `mode` (the list then behaves as a single
  /// choice, as a Draft 8 list).
  static InteractionCardsSelection? tryParse(Object? json) {
    if (json is! Map) return null;
    final mode = switch (json['mode']) {
      'single' => InteractionSelectionMode.single,
      'multiple' => InteractionSelectionMode.multiple,
      _ => null,
    };
    if (mode == null) return null;
    return InteractionCardsSelection(
      mode: mode,
      minSelected: _intOpt(json['min_selected']),
      maxSelected: _intOpt(json['max_selected']),
      submitLabel: _ltOpt(json['submit_label'], LTextLimit.short),
    );
  }
}

/// Draft 9 (`interactions.cards/2`, contract §15.2): the list's pager.
/// What the next page runs stays on the platform: the client answers
/// `more` and never sends arguments.
@immutable
final class InteractionCardsPage {
  const InteractionCardsPage({required this.hasNext, this.total, this.label});

  /// A next page exists (`next` is present; `{}` in a client view).
  final bool hasNext;

  /// The total number of results, when the provider knows it.
  final int? total;

  /// The label of the "more" control.
  final LText? label;

  static InteractionCardsPage? tryParse(Object? json) {
    if (json is! Map) return null;
    return InteractionCardsPage(
      hasNext: json['next'] is Map,
      total: _intOpt(json['total']),
      label: _ltOpt(json['label'], LTextLimit.short),
    );
  }
}

/// `kind: cards`: a media-rich result list (contract §2.3). Information
/// and choice only: it never approves anything.
final class CardsDocument extends InteractionDocument {
  const CardsDocument._(
    super.raw, {
    required this.layout,
    required this.items,
    this.title,
    this.selection,
    this.page,
    this.expiresAt,
  });

  @override
  String get kind => 'cards';

  final LText? title;
  final InteractionCardsLayout layout;
  final List<InteractionCardItem> items;

  /// Draft 9 (`interactions.cards/2`); null for a Draft 8 list (one
  /// choice).
  final InteractionCardsSelection? selection;

  /// Draft 9 (`interactions.cards/2`); null without a pager.
  final InteractionCardsPage? page;

  /// Draft 9 (`interactions.cards/2`): the list's data stops being current
  /// then (UTC); the platform expires it with an event.
  final DateTime? expiresAt;

  /// The user picks several items and answers once.
  bool get isMultiSelect => selection?.isMultiple ?? false;

  /// The item [itemId], or null.
  InteractionCardItem? item(String itemId) {
    for (final i in items) {
      if (i.id == itemId) return i;
    }
    return null;
  }

  static CardsDocument _parse(Map<String, Object?> j) => CardsDocument._(
    j,
    title: _ltOpt(j['title'], LTextLimit.short),
    layout: switch (j['layout']) {
      'grid' => InteractionCardsLayout.grid,
      'carousel' => InteractionCardsLayout.carousel,
      _ => InteractionCardsLayout.list,
    },
    items: InteractionCardItem._list(
      j['items'],
      InteractionCaps.cardItems,
      actions: true,
    ),
    selection: InteractionCardsSelection.tryParse(j['selection']),
    page: InteractionCardsPage.tryParse(j['page']),
    expiresAt: _utcInstant(j['expires_at']),
  );
}

/// One section of a detail: `{title?, body?, facts?, items?}`. Its
/// [items] are the shared item block **without actions**.
@immutable
final class InteractionDetailSection {
  const InteractionDetailSection({
    this.title,
    this.body,
    this.facts = const [],
    this.items = const [],
  });

  final LText? title;
  final LText? body;
  final List<InteractionFact> facts;
  final List<InteractionCardItem> items;
}

/// `kind: detail` (Draft 9, `interactions.detail/1`, contract §15.2): one
/// entity in full, shown above the list it was opened from. Its `select`
/// names only an action (no item).
final class DetailDocument extends InteractionDocument {
  const DetailDocument._(
    super.raw, {
    required this.title,
    required this.images,
    required this.badges,
    required this.facts,
    required this.sections,
    required this.actions,
    this.subtitle,
    this.body,
    this.status,
    this.price,
    this.originalPrice,
    this.expiresAt,
  });

  @override
  String get kind => 'detail';

  final LText title;
  final LText? subtitle;
  final LText? body;

  /// The gallery (at most [InteractionCaps.detailImages]).
  final List<InteractionImage> images;
  final List<LText> badges;

  /// `interactions.values/1`.
  final InteractionStatus? status;
  final InteractionMoney? price;

  /// `interactions.values/1`; only with a [price] in the same currency.
  final InteractionMoney? originalPrice;
  final List<InteractionFact> facts;
  final List<InteractionDetailSection> sections;

  /// `select`, `open_url` and `invoke` (`interactions.cards/2`) actions.
  final List<InteractionCardAction> actions;

  /// The detail's data stops being current then (UTC).
  final DateTime? expiresAt;

  /// The action [actionId], or null.
  InteractionCardAction? action(String actionId) {
    for (final a in actions) {
      if (a.id == actionId) return a;
    }
    return null;
  }

  static DetailDocument _parse(Map<String, Object?> j) {
    final price = InteractionMoney.tryParse(j['price']);
    return DetailDocument._(
      j,
      title: _lt(j['title'], LTextLimit.short),
      subtitle: _ltOpt(j['subtitle'], LTextLimit.short),
      body: _ltOpt(j['body']),
      images: _capped(
        j['images'],
        InteractionImage.tryParse,
        InteractionCaps.detailImages,
      ),
      badges: _capped(
        j['badges'],
        (b) => _ltOpt(b, LTextLimit.short),
        InteractionCaps.cardBadges,
      ),
      status: InteractionStatus.tryParse(j['status']),
      price: price,
      originalPrice: _original(price, j['original_price']),
      facts: _facts(j['facts'], InteractionCaps.facts),
      sections: [
        for (final s in _maps(j['sections'], InteractionCaps.detailSections))
          InteractionDetailSection(
            title: _ltOpt(s['title'], LTextLimit.short),
            body: _ltOpt(s['body']),
            facts: _facts(s['facts'], InteractionCaps.detailSectionFacts),
            items: InteractionCardItem._list(
              s['items'],
              InteractionCaps.detailSectionItems,
              actions: false,
            ),
          ),
      ],
      actions: _actions(j['actions'], InteractionCaps.detailActions),
      expiresAt: _utcInstant(j['expires_at']),
    );
  }
}

/// `reference` of a receipt: `{label, value}` (e.g. "Order" / "ORD-42").
@immutable
final class InteractionReference {
  const InteractionReference({required this.label, required this.value});

  final LText label;
  final LText value;
}

/// `kind: receipt` (Draft 9, `interactions.receipt/1`, contract §15.2): a
/// structured outcome. It is **history**: never answerable, never
/// superseded, never ended by the session end, and not listed as open.
final class ReceiptDocument extends InteractionDocument {
  const ReceiptDocument._(
    super.raw, {
    required this.title,
    required this.facts,
    required this.lines,
    required this.totals,
    required this.images,
    required this.actions,
    this.status,
    this.summary,
    this.reference,
    this.issuedAt,
  });

  @override
  String get kind => 'receipt';

  final LText title;

  /// Required by the contract; null only when the received one was
  /// unusable (the receipt is still shown).
  final InteractionStatus? status;
  final LText? summary;
  final InteractionReference? reference;

  /// When the outcome was issued (UTC); show it in local time.
  final DateTime? issuedAt;
  final List<InteractionFact> facts;
  final List<InteractionLine> lines;
  final List<InteractionTotal> totals;
  final List<InteractionImage> images;

  /// `open_url` actions only (any other kind is dropped).
  final List<InteractionCardAction> actions;

  static ReceiptDocument _parse(Map<String, Object?> j) {
    final ref = _map(j['reference']);
    final refLabel = _ltOpt(ref['label'], LTextLimit.short);
    final refValue = _ltOpt(ref['value'], LTextLimit.short);
    return ReceiptDocument._(
      j,
      title: _lt(j['title'], LTextLimit.short),
      status: InteractionStatus.tryParse(j['status']),
      summary: _ltOpt(j['summary'], LTextLimit.summary),
      reference: refLabel != null && refValue != null
          ? InteractionReference(label: refLabel, value: refValue)
          : null,
      issuedAt: _utcInstant(j['issued_at']),
      facts: _facts(j['facts'], InteractionCaps.facts),
      lines: _lines(j['lines']),
      totals: _totals(j['totals']),
      images: _capped(
        j['images'],
        InteractionImage.tryParse,
        InteractionCaps.images,
      ),
      actions: _actions(
        j['actions'],
        InteractionCaps.receiptActions,
        kinds: const {InteractionCardActionKind.openUrl},
      ),
    );
  }
}

// ------------------------------------------------------------ question
//
// PROPOSED: `kind: question` (`interactions.question/1`). The Engine has
// not published this kind; the shape below is the SDK's proposal
// (docs/contracts/interaction-question.proposed.md) and may change.

/// Who asks (PROPOSED): the assistant itself, or a tool / service.
enum InteractionQuestionAsker { assistant, tool }

/// How a question is answered (PROPOSED).
enum InteractionQuestionType { text, single, multiple }

/// One choice of a `single` / `multiple` question (PROPOSED). The id is
/// opaque and never shown.
@immutable
final class InteractionQuestionOption {
  const InteractionQuestionOption({
    required this.id,
    required this.label,
    this.hint,
  });

  final String id;
  final LText label;
  final LText? hint;
}

/// The one answer a question takes besides its own input ("not printed on
/// the sheet"), sent as `{"escape": id}` (PROPOSED). Shown only when the
/// document offers it.
@immutable
final class InteractionQuestionEscape {
  const InteractionQuestionEscape({required this.id, required this.label});

  final String id;
  final LText label;
}

/// One question of a [QuestionDocument] (PROPOSED).
@immutable
final class InteractionQuestion {
  const InteractionQuestion({
    required this.id,
    required this.prompt,
    required this.type,
    this.label,
    this.context,
    this.required = true,
    this.placeholder,
    this.maxLength,
    this.options = const [],
    this.min,
    this.max,
    this.escape,
  });

  /// Opaque; the key of its value in `submit.values`. Never shown.
  final String id;

  /// A short name ("Ferritin · normal range"): the chip of the answer and
  /// the waiting strip use it.
  final LText? label;
  final LText prompt;

  /// Why it is asked.
  final LText? context;
  final bool required;
  final InteractionQuestionType type;

  /// `text`: the field's hint and longest answer (code points).
  final LText? placeholder;
  final int? maxLength;

  /// `single` / `multiple`: the choices (at most
  /// [InteractionCaps.questionOptions]).
  final List<InteractionQuestionOption> options;

  /// `multiple`: how many may be chosen (null: no bound).
  final int? min;
  final int? max;
  final InteractionQuestionEscape? escape;

  /// The option [id], or null.
  InteractionQuestionOption? option(String id) {
    for (final o in options) {
      if (o.id == id) return o;
    }
    return null;
  }

  /// The longest text answer the SDK accepts (the document's, else the
  /// text class limit).
  int get textLimit => maxLength ?? LTextLimit.text;

  /// Whether [value] answers this question (a non-blank text, a known
  /// option, a non-empty list of options, or this question's escape).
  bool isAnswered(Object? value) {
    if (value == null) return false;
    if (value is Map) {
      final e = escape;
      return e != null && value['escape'] == e.id;
    }
    return switch (type) {
      InteractionQuestionType.text => value is String && value.trim() != '',
      InteractionQuestionType.single => value is String && value != '',
      InteractionQuestionType.multiple => value is List && value.isNotEmpty,
    };
  }

  static InteractionQuestion? _parse(Map<String, Object?> j) {
    final id = _str(j['id']);
    final prompt = _ltOpt(j['prompt']);
    if (id == null || !_itemId.hasMatch(id) || prompt == null) return null;
    final a = _map(j['answer']);
    final type = switch (a['type']) {
      'text' => InteractionQuestionType.text,
      'single' => InteractionQuestionType.single,
      'multiple' => InteractionQuestionType.multiple,
      _ => null,
    };
    if (type == null) return null;
    final options = <InteractionQuestionOption>[];
    if (type != InteractionQuestionType.text) {
      final seen = <String>{};
      for (final o in _maps(a['options'], InteractionCaps.questionOptions)) {
        final oid = _str(o['id']);
        final label = _ltOpt(o['label'], LTextLimit.short);
        if (oid == null || !_itemId.hasMatch(oid) || label == null) continue;
        if (!seen.add(oid)) continue;
        options.add(
          InteractionQuestionOption(
            id: oid,
            label: label,
            hint: _ltOpt(o['hint'], LTextLimit.short),
          ),
        );
      }
      // A choice without choices cannot be answered: not shown.
      if (options.isEmpty) return null;
    }
    final maxLength = _intOpt(a['max_length']);
    final e = _map(j['escape']);
    final escapeId = _str(e['id']);
    final escapeLabel = _ltOpt(e['label'], LTextLimit.short);
    int? bound(Object? v) {
      final n = _intOpt(v);
      return n == null || n < 0 ? null : n;
    }

    return InteractionQuestion(
      id: id,
      prompt: prompt,
      type: type,
      label: _ltOpt(j['label'], LTextLimit.short),
      context: _ltOpt(j['context']),
      required: j['required'] != false,
      placeholder: type == InteractionQuestionType.text
          ? _ltOpt(a['placeholder'], LTextLimit.short)
          : null,
      maxLength:
          type == InteractionQuestionType.text &&
              maxLength != null &&
              maxLength > 0
          ? (maxLength > LTextLimit.text ? LTextLimit.text : maxLength)
          : null,
      options: List.unmodifiable(options),
      min: type == InteractionQuestionType.multiple ? bound(a['min']) : null,
      max: type == InteractionQuestionType.multiple ? bound(a['max']) : null,
      escape:
          escapeId != null && _itemId.hasMatch(escapeId) && escapeLabel != null
          ? InteractionQuestionEscape(id: escapeId, label: escapeLabel)
          : null,
    );
  }
}

/// PROPOSED `kind: question` (`interactions.question/1`): one question, or
/// a group answered with one `submit {revision, values}`; skipped with
/// `cancel` when [skippable]. Never an approval: a question never confirms
/// anything (an order's review still comes with its own Confirm).
///
/// `values[questionId]` is a string (text), an option id (single), a list
/// of option ids (multiple) or `{"escape": <escape id>}`.
final class QuestionDocument extends InteractionDocument {
  const QuestionDocument._(
    super.raw, {
    required this.asker,
    required this.questions,
    required this.skippable,
    this.askerName,
    this.title,
  });

  @override
  String get kind => 'question';

  final InteractionQuestionAsker asker;

  /// The service that asks (asker `tool`); the assistant's own name comes
  /// from the host.
  final LText? askerName;
  final LText? title;

  /// At most [InteractionCaps.questions]; unusable ones are dropped.
  final List<InteractionQuestion> questions;

  /// `cancel` ("Skip") is offered.
  final bool skippable;

  /// More than one question: one card, one progress line, one submit.
  bool get isGroup => questions.length > 1;

  /// The question [id], or null.
  InteractionQuestion? question(String id) {
    for (final q in questions) {
      if (q.id == id) return q;
    }
    return null;
  }

  /// How many questions [values] answer.
  int answeredCount(Map<String, Object?> values) =>
      questions.where((q) => q.isAnswered(values[q.id])).length;

  /// Every required question has an answer in [values].
  bool isComplete(Map<String, Object?> values) =>
      questions.every((q) => !q.required || q.isAnswered(values[q.id]));

  /// [values] as sent: text trimmed, unanswered optional questions left
  /// out.
  Map<String, Object?> normalize(Map<String, Object?> values) => {
    for (final q in questions)
      if (q.isAnswered(values[q.id]))
        q.id: switch (values[q.id]) {
          final String s when q.type == InteractionQuestionType.text =>
            s.trim(),
          final List<Object?> l => List<Object?>.unmodifiable(l),
          final v => v,
        },
  };

  /// Local check of [values] before they are sent (the platform checks
  /// again). Issue codes as forms: `required`, `invalid_type`, `too_long`,
  /// `not_an_option`, `duplicate`, `too_few`, `too_many`, `unknown_field`.
  List<InteractionIssue> validate(Map<String, Object?> values) {
    final issues = <InteractionIssue>[];
    void add(String field, String code) =>
        issues.add(InteractionIssue(field: field, code: code));
    for (final k in values.keys) {
      if (question(k) == null) add(k, 'unknown_field');
    }
    for (final q in questions) {
      final v = values[q.id];
      if (!q.isAnswered(v)) {
        if (v is Map) {
          add(q.id, 'not_an_option');
        } else if (q.required) {
          add(q.id, 'required');
        } else if (v != null && v is! String && v is! List) {
          add(q.id, 'invalid_type');
        }
        continue;
      }
      if (v is Map) continue; // the escape (checked by isAnswered)
      switch (q.type) {
        case InteractionQuestionType.text:
          if (v is! String) {
            add(q.id, 'invalid_type');
          } else if (v.trim().runes.length > q.textLimit) {
            add(q.id, 'too_long');
          }
        case InteractionQuestionType.single:
          if (v is! String) {
            add(q.id, 'invalid_type');
          } else if (q.option(v) == null) {
            add(q.id, 'not_an_option');
          }
        case InteractionQuestionType.multiple:
          if (v is! List || v.any((e) => e is! String)) {
            add(q.id, 'invalid_type');
            continue;
          }
          final ids = v.cast<String>();
          if (ids.toSet().length != ids.length) {
            add(q.id, 'duplicate');
          } else if (ids.any((id) => q.option(id) == null)) {
            add(q.id, 'not_an_option');
          } else if (q.min != null && ids.length < q.min!) {
            add(q.id, 'too_few');
          } else if (q.max != null && ids.length > q.max!) {
            add(q.id, 'too_many');
          }
      }
    }
    return issues;
  }

  static InteractionDocument _parse(Map<String, Object?> j) {
    final asker = _map(j['asker']);
    final questions = [
      for (final q in _maps(j['questions'], InteractionCaps.questions))
        ?InteractionQuestion._parse(q),
    ];
    final ids = <String>{};
    // Ids are the keys of the answer: a document that repeats one cannot
    // be answered unambiguously.
    if (questions.isEmpty || !questions.every((q) => ids.add(q.id))) {
      return UnknownInteractionDocument(j);
    }
    return QuestionDocument._(
      j,
      asker: asker['kind'] == 'tool'
          ? InteractionQuestionAsker.tool
          : InteractionQuestionAsker.assistant,
      askerName: _ltOpt(asker['name'], LTextLimit.short),
      title: _ltOpt(j['title'], LTextLimit.short),
      questions: List.unmodifiable(questions),
      skippable: j['skippable'] == true,
    );
  }
}
