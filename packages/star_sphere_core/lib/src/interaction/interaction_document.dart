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

  /// `proposal`, `form`, `cards`, or whatever an unknown document said.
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

/// A `{label, value}` fact row.
@immutable
final class InteractionFact {
  const InteractionFact({required this.label, required this.value});

  final LText label;
  final LText value;

  static InteractionFact? tryParse(Map<String, Object?> j) {
    final label = _ltOpt(j['label'], LTextLimit.short);
    final value = _ltOpt(j['value']);
    if (label == null || value == null) return null;
    return InteractionFact(label: label, value: value);
  }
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
    final lines = <InteractionLine>[];
    for (final l in _maps(j['lines'], InteractionCaps.lines)) {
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
      facts: [
        for (final f in _maps(j['facts'], InteractionCaps.facts))
          ?InteractionFact.tryParse(f),
      ],
      lines: lines,
      totals: [
        for (final t in _maps(j['totals'], InteractionCaps.totals))
          if (InteractionMoney.tryParse(t['amount']) case final amount?)
            InteractionTotal(
              label: _lt(t['label'], LTextLimit.short),
              amount: amount,
              emphasis: t['emphasis'] == true,
            ),
      ],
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

/// `kind: form`: typed editable fields (contract §2.2). In v1 it appears
/// only inside a proposal; its values travel in an `edit` answer.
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

  /// Local check of an `edit` answer with the platform's rules (contract
  /// §4.3). The platform and the provider validate again.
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

/// `kind` of a card action.
enum InteractionCardActionKind { select, openUrl }

/// A card action: `select` answers the interaction; `open_url` opens
/// [url] in the in-app browser (host already restricted by the platform).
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

/// One card of a cards document.
@immutable
final class InteractionCardItem {
  const InteractionCardItem({
    required this.id,
    required this.title,
    this.subtitle,
    this.body,
    this.image,
    this.price,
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
  final List<LText> badges;
  final List<InteractionFact> facts;
  final List<InteractionCardAction> actions;
}

/// `kind: cards`: a media-rich result list (contract §2.3). Information
/// and choice only: it never approves anything.
final class CardsDocument extends InteractionDocument {
  const CardsDocument._(
    super.raw, {
    required this.layout,
    required this.items,
    this.title,
  });

  @override
  String get kind => 'cards';

  final LText? title;
  final InteractionCardsLayout layout;
  final List<InteractionCardItem> items;

  /// The item [itemId], or null.
  InteractionCardItem? item(String itemId) {
    for (final i in items) {
      if (i.id == itemId) return i;
    }
    return null;
  }

  static CardsDocument _parse(Map<String, Object?> j) {
    final items = <InteractionCardItem>[];
    final seen = <String>{};
    for (final i in _maps(j['items'], InteractionCaps.cardItems)) {
      final id = _str(i['id']);
      final title = _ltOpt(i['title'], LTextLimit.short);
      if (id == null || !_itemId.hasMatch(id) || title == null) continue;
      if (!seen.add(id)) continue;
      final actions = <InteractionCardAction>[];
      final actionIds = <String>{};
      for (final a in _maps(i['actions'], InteractionCaps.cardActions)) {
        final aid = _str(a['id']);
        final label = _ltOpt(a['label'], LTextLimit.short);
        if (aid == null || !_itemId.hasMatch(aid) || label == null) continue;
        if (!actionIds.add(aid)) continue;
        switch (a['kind']) {
          case 'select':
            actions.add(
              InteractionCardAction(
                id: aid,
                label: label,
                kind: InteractionCardActionKind.select,
              ),
            );
          case 'open_url':
            final url = _httpsUrl(a['url']);
            if (url != null) {
              actions.add(
                InteractionCardAction(
                  id: aid,
                  label: label,
                  kind: InteractionCardActionKind.openUrl,
                  url: url,
                ),
              );
            }
        }
      }
      items.add(
        InteractionCardItem(
          id: id,
          title: title,
          subtitle: _ltOpt(i['subtitle'], LTextLimit.short),
          body: _ltOpt(i['body']),
          image: InteractionImage.tryParse(i['image']),
          price: InteractionMoney.tryParse(i['price']),
          badges: _capped(
            i['badges'],
            (b) => _ltOpt(b, LTextLimit.short),
            InteractionCaps.cardBadges,
          ),
          facts: [
            for (final f in _maps(i['facts'], InteractionCaps.cardFacts))
              ?InteractionFact.tryParse(f),
          ],
          actions: actions,
        ),
      );
    }
    return CardsDocument._(
      j,
      title: _ltOpt(j['title'], LTextLimit.short),
      layout: switch (j['layout']) {
        'grid' => InteractionCardsLayout.grid,
        'carousel' => InteractionCardsLayout.carousel,
        _ => InteractionCardsLayout.list,
      },
      items: items,
    );
  }
}
