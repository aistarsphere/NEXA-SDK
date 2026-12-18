import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

/// interaction/v1 Decimal string (contract §3.3): at most 15 integer and 4
/// fraction digits. **Never** a JSON number and never parsed to `double`.
final RegExp interactionDecimalPattern = RegExp(
  r'^-?(0|[1-9][0-9]{0,14})(\.[0-9]{1,4})?$',
);

/// Decimal of a `number` field: up to 6 fraction digits.
final RegExp interactionNumberPattern = RegExp(
  r'^-?(0|[1-9][0-9]{0,14})(\.[0-9]{1,6})?$',
);

final RegExp _currencyPattern = RegExp(r'^[A-Z]{3}$');

/// Compares two Decimal strings exactly (scaled big integers, no floating
/// point). Both must match [interactionNumberPattern].
int compareInteractionDecimals(String a, String b) =>
    _scaled(a).compareTo(_scaled(b)).sign;

BigInt _scaled(String s) {
  final neg = s.startsWith('-');
  final body = neg ? s.substring(1) : s;
  final dot = body.indexOf('.');
  final whole = dot < 0 ? body : body.substring(0, dot);
  final frac = dot < 0 ? '' : body.substring(dot + 1);
  final n =
      BigInt.parse(whole) * BigInt.from(1000000) +
      BigInt.parse('${frac}000000'.substring(0, 6));
  return neg ? -n : n;
}

/// A provider's money value `{amount: Decimal, currency: ISO 4217}`.
///
/// The SDK only displays it: no arithmetic, no conversion, no totals
/// (contract §3.3, handoff §5.1).
@immutable
final class InteractionMoney {
  const InteractionMoney({required this.amount, required this.currency});

  /// Decimal string, exactly as the provider sent it.
  final String amount;

  /// ISO 4217 code (`IQD`, `USD`).
  final String currency;

  /// Null unless [json] is a well-formed Money (a JSON number amount is
  /// refused: it may already have lost precision).
  static InteractionMoney? tryParse(Object? json) {
    if (json is! Map) return null;
    final amount = json['amount'];
    final currency = json['currency'];
    if (amount is! String || !interactionDecimalPattern.hasMatch(amount)) {
      return null;
    }
    if (currency is! String || !_currencyPattern.hasMatch(currency)) {
      return null;
    }
    return InteractionMoney(amount: amount, currency: currency);
  }

  Map<String, Object?> toJson() => {'amount': amount, 'currency': currency};

  /// [amount] with digit grouping (see [formatInteractionDecimal]).
  String formatAmount({
    String groupSeparator = ',',
    String decimalSeparator = '.',
    bool arabicIndicDigits = false,
  }) => formatInteractionDecimal(
    amount,
    groupSeparator: groupSeparator,
    decimalSeparator: decimalSeparator,
    arabicIndicDigits: arabicIndicDigits,
  );

  @override
  bool operator ==(Object other) =>
      other is InteractionMoney &&
      other.amount == amount &&
      other.currency == currency;

  @override
  int get hashCode => Object.hash(amount, currency);

  @override
  String toString() => 'InteractionMoney($amount $currency)';
}

const _arabicIndic = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];

/// Formats a Decimal string for display by text manipulation only: groups
/// the integer digits by three, swaps the separators and optionally the
/// digits. It never rounds, pads or computes; a string that is not a
/// Decimal is returned unchanged.
String formatInteractionDecimal(
  String decimal, {
  String groupSeparator = ',',
  String decimalSeparator = '.',
  bool arabicIndicDigits = false,
}) {
  if (!interactionNumberPattern.hasMatch(decimal)) return decimal;
  final neg = decimal.startsWith('-');
  final body = neg ? decimal.substring(1) : decimal;
  final dot = body.indexOf('.');
  final whole = dot < 0 ? body : body.substring(0, dot);
  final frac = dot < 0 ? null : body.substring(dot + 1);
  final grouped = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) grouped.write(groupSeparator);
    grouped.write(whole[i]);
  }
  var out =
      '${neg ? '-' : ''}$grouped${frac == null ? '' : '$decimalSeparator$frac'}';
  if (arabicIndicDigits) {
    out = out.replaceAllMapped(
      RegExp('[0-9]'),
      (m) => _arabicIndic[int.parse(m[0]!)],
    );
  }
  return out;
}

/// One field-level issue of an `edit` answer (contract §4.3), as the
/// platform returns it in 422 `invalid_values`. [field] is a form field id,
/// `fieldId.subId` inside a composite, or `''` for the whole answer.
@immutable
final class InteractionIssue {
  const InteractionIssue({required this.field, required this.code});

  final String field;

  /// `required`, `invalid_type`, `too_short`, `too_long`, `out_of_range`,
  /// `step`, `not_an_option`, `option_disabled`, `too_few`, `too_many`,
  /// `duplicate`, `invalid_format`, `read_only`, `unknown_field`,
  /// `currency_mismatch` (open set: a newer platform may add codes).
  final String code;

  /// Parses `[{field, code}]`, dropping malformed entries.
  static List<InteractionIssue> listFrom(Object? json) => [
    if (json is List)
      for (final i in json.take(100))
        if (i is Map && i['field'] is String && i['code'] is String)
          InteractionIssue(
            field: i['field'] as String,
            code: i['code'] as String,
          ),
  ];

  Map<String, Object?> toJson() => {'field': field, 'code': code};

  @override
  bool operator ==(Object other) =>
      other is InteractionIssue && other.field == field && other.code == code;

  @override
  int get hashCode => Object.hash(field, code);

  @override
  String toString() => '$field:$code';
}

// --------------------------------------------------------------- §4.3 rules

final RegExp _ctrlLine = RegExp('[\u0000-\u001f\u007f-\u009f\u2028\u2029]');
final RegExp _ctrlText = RegExp(
  '[\u0000-\u0009\u000b-\u001f\u007f-\u009f\u2028\u2029]',
);
final RegExp _bidi = RegExp('[\u202a-\u202e\u2066-\u2069]');
final RegExp _datePattern = RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$');
final RegExp _timePattern = RegExp(r'^([01][0-9]|2[0-3]):[0-5][0-9]$');
final RegExp _instantPattern = RegExp(
  r'^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$',
);

const _deep = DeepCollectionEquality();

/// Validates the values of an `edit` answer against a (valid) form
/// document, exactly as the platform does before every `revise` (contract
/// §4.3, `vectors/values.json`). [form] is the raw form JSON (a `form`
/// document, or any map with `fields`). Returns issues in the platform's
/// order: unknown keys first (in [values] order), then the form's fields
/// in order. Empty when the answer is acceptable.
List<InteractionIssue> validateInteractionValues(
  Map<String, Object?> form,
  Object? values,
) {
  if (values is! Map) {
    return const [InteractionIssue(field: '', code: 'invalid_type')];
  }
  final fields = <String, Map<Object?, Object?>>{};
  final rawFields = form['fields'];
  if (rawFields is List) {
    for (final f in rawFields) {
      if (f is Map && f['id'] is String) fields[f['id'] as String] = f;
    }
  }
  final out = <InteractionIssue>[];
  for (final k in values.keys) {
    if (!fields.containsKey(k)) {
      out.add(InteractionIssue(field: '$k', code: 'unknown_field'));
    }
  }
  for (final MapEntry(key: fid, value: f) in fields.entries) {
    if (!values.containsKey(fid)) {
      if (f['required'] == true && !f.containsKey('default')) {
        out.add(InteractionIssue(field: fid, code: 'required'));
      }
      continue;
    }
    if (f['read_only'] == true) {
      if (!_deep.equals(values[fid], f['default'])) {
        out.add(InteractionIssue(field: fid, code: 'read_only'));
      }
      continue;
    }
    out.addAll(_valueIssues(f, values[fid], fid));
  }
  return out;
}

int _int(Object? v, int fallback) => v is num ? v.toInt() : fallback;

bool _isDate(String s) {
  if (!_datePattern.hasMatch(s)) return false;
  final y = int.parse(s.substring(0, 4));
  final m = int.parse(s.substring(5, 7));
  final d = int.parse(s.substring(8, 10));
  if (y < 1 || m < 1 || m > 12 || d < 1) return false;
  final dt = DateTime.utc(y, m, d);
  return dt.year == y && dt.month == m && dt.day == d;
}

bool _isInstant(String s) {
  if (!_instantPattern.hasMatch(s)) return false;
  if (!_isDate(s.substring(0, 10))) return false;
  final h = int.parse(s.substring(11, 13));
  final mi = int.parse(s.substring(14, 16));
  final se = int.parse(s.substring(17, 19));
  // Python's strptime %S accepts 0..61.
  return h <= 23 && mi <= 59 && se <= 61;
}

List<InteractionIssue> _valueIssues(
  Map<Object?, Object?> f,
  Object? val,
  String fid,
) {
  final t = f['type'];
  List<InteractionIssue> bad(String code) => [
    InteractionIssue(field: fid, code: code),
  ];

  switch (t) {
    case 'text':
      if (val is! String) return bad('invalid_type');
      final len = val.runes.length;
      if (len < _int(f['min_length'], 0) ||
          (f['required'] == true && val.trim().isEmpty)) {
        return bad(val.isNotEmpty ? 'too_short' : 'required');
      }
      if (len > _int(f['max_length'], 200)) return bad('too_long');
      final ctrl = f['multiline'] == true ? _ctrlText : _ctrlLine;
      if (ctrl.hasMatch(val) || _bidi.hasMatch(val)) {
        return bad('invalid_format');
      }
      return const [];
    case 'number' || 'money':
      var v = val;
      if (t == 'money') {
        if (v is! Map ||
            v.length != 2 ||
            !v.containsKey('amount') ||
            !v.containsKey('currency')) {
          return bad('invalid_type');
        }
        if (v['currency'] != f['currency']) return bad('currency_mismatch');
        v = v['amount'];
      }
      final pattern = t == 'number'
          ? interactionNumberPattern
          : interactionDecimalPattern;
      if (v is! String || !pattern.hasMatch(v)) return bad('invalid_format');
      final scale = _int(f['scale'], t == 'number' ? 0 : 2);
      final dot = v.indexOf('.');
      final fracLen = dot < 0 ? 0 : v.length - dot - 1;
      if (fracLen > scale) return bad('invalid_format');
      final min = f['min'];
      final max = f['max'];
      if ((min is String && compareInteractionDecimals(v, min) < 0) ||
          (max is String && compareInteractionDecimals(v, max) > 0)) {
        return bad('out_of_range');
      }
      return const [];
    case 'quantity':
      if (val is! int) return bad('invalid_type');
      final lo = _int(f['min'], 0);
      final hi = _int(f['max'], 100);
      final step = _int(f['step'], 1);
      if (val < lo || val > hi) return bad('out_of_range');
      if (step > 0 && (val - lo) % step != 0) return bad('step');
      return const [];
    case 'choice' || 'multi_choice':
      final opts = <Object?, Map<Object?, Object?>>{};
      final rawOpts = f['options'];
      if (rawOpts is List) {
        for (final o in rawOpts) {
          if (o is Map) opts[o['id']] = o;
        }
      }
      final List<Object?> picked;
      if (t == 'choice') {
        if (val is! String) return bad('invalid_type');
        picked = [val];
      } else {
        if (val is! List || !val.every((x) => x is String)) {
          return bad('invalid_type');
        }
        picked = val;
      }
      for (final x in picked) {
        final o = opts[x];
        if (o == null) return bad('not_an_option');
        if (o['disabled'] == true) return bad('option_disabled');
      }
      if (t == 'multi_choice') {
        if (picked.toSet().length != picked.length) return bad('duplicate');
        if (picked.length < _int(f['min_selected'], 0)) return bad('too_few');
        if (picked.length > _int(f['max_selected'], opts.length)) {
          return bad('too_many');
        }
      }
      return const [];
    case 'date' || 'time' || 'datetime':
      final ok = switch (t) {
        'date' => val is String && _isDate(val),
        'time' => val is String && _timePattern.hasMatch(val),
        _ => val is String && _isInstant(val),
      };
      if (!ok) return bad('invalid_format');
      final s = val! as String;
      final min = f['min'];
      final max = f['max'];
      if ((min is String && s.compareTo(min) < 0) ||
          (max is String && s.compareTo(max) > 0)) {
        return bad('out_of_range');
      }
      final stepMinutes = f['step_minutes'];
      if (t == 'time' && stepMinutes is num && stepMinutes.toInt() > 0) {
        final minutes =
            int.parse(s.substring(0, 2)) * 60 + int.parse(s.substring(3, 5));
        if (minutes % stepMinutes.toInt() != 0) return bad('step');
      }
      return const [];
    case 'toggle':
      return val is bool ? const [] : bad('invalid_type');
    case 'composite':
      if (val is! Map) return bad('invalid_type');
      final sub = validateInteractionValues({'fields': f['fields']}, val);
      return [
        for (final i in sub)
          InteractionIssue(
            field: i.field.isEmpty ? fid : '$fid.${i.field}',
            code: i.code,
          ),
      ];
    default:
      // A field type this SDK does not know: the platform validates it.
      return const [];
  }
}
