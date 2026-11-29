import 'package:meta/meta.dart';

/// Length classes of interaction/v1 localized text (contract §3.1), in
/// Unicode code points. Renderers cap what they show at these limits.
abstract final class LTextLimit {
  /// Titles, labels, button labels, badges.
  static const int short = 120;

  /// A proposal's `summary`.
  static const int summary = 240;

  /// Descriptions, details, help, warnings, values, bodies.
  static const int text = 1000;
}

/// interaction/v1 localized text: `{<BCP 47 tag>: string}` (contract §3.1).
///
/// Parsed defensively ([tryParse]): non-string entries are dropped and each
/// string is capped at the class limit, so a renderer never has to.
@immutable
final class LText {
  const LText(this.entries);

  /// Locale tag → text, as sent (tags keep their original case).
  final Map<String, String> entries;

  /// An LText from [json] (a JSON object of strings), or null when [json]
  /// holds no usable entry. Strings longer than [maxLength] code points are
  /// cut (display cap; the platform already refuses longer ones).
  static LText? tryParse(Object? json, {int maxLength = LTextLimit.text}) {
    if (json is! Map) return null;
    final out = <String, String>{};
    for (final MapEntry(:key, :value) in json.entries) {
      if (key is! String || value is! String) continue;
      out[key] = _cap(value, maxLength);
      if (out.length == 8) break;
    }
    return out.isEmpty ? null : LText(Map.unmodifiable(out));
  }

  static String _cap(String s, int max) {
    final runes = s.runes;
    if (runes.length <= max) return s;
    return String.fromCharCodes(runes.take(max));
  }

  bool get isEmpty => entries.isEmpty;

  /// The text for [locale] (contract §3.1, `vectors/locale.json`): (1) the
  /// exact tag, case-insensitive; (2) the first key in sorted order with
  /// the same primary subtag; (3) `en`; (4) `ar`; (5) the first key in
  /// sorted order. Empty string when there are no entries.
  String pick(String? locale) => pickLText(entries, locale);

  @override
  bool operator ==(Object other) {
    if (other is! LText || other.entries.length != entries.length) {
      return false;
    }
    for (final MapEntry(:key, :value) in entries.entries) {
      if (other.entries[key] != value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAllUnordered(
    entries.entries.map((e) => Object.hash(e.key, e.value)),
  );

  @override
  String toString() => 'LText(${entries.keys.join(',')})';
}

/// [LText.pick] on a plain map (contract §3.1). Sorting is by code unit,
/// which equals code point order for the ASCII tags the contract allows.
String pickLText(Map<String, String> ltext, String? locale) {
  if (ltext.isEmpty) return '';
  final keys = ltext.keys.toList()..sort();
  final loc = (locale ?? '').toLowerCase();
  for (final k in keys) {
    if (k.toLowerCase() == loc) return ltext[k]!;
  }
  final prim = loc.split('-').first;
  if (prim.isNotEmpty) {
    for (final k in keys) {
      if (k.toLowerCase().split('-').first == prim) return ltext[k]!;
    }
  }
  for (final k in const ['en', 'ar']) {
    final v = ltext[k];
    if (v != null) return v;
  }
  return ltext[keys.first]!;
}
