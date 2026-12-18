import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:star_sphere_ui/l10n/generated/nexa_localizations.dart';

/// Locale helpers for the SDK UI.
abstract final class NexaLocale {
  /// Locales the SDK ships strings for.
  static const supported = [Locale('en'), Locale('ar')];

  /// Delegates a host `MaterialApp` or the SDK's own `Localizations` wrapper
  /// must install.
  static const delegates = <LocalizationsDelegate<Object>>[
    NexaLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ];

  /// [delegates] with a host's own built-in text placed first.
  ///
  /// [strings] loads a [NexaLocalizations] (usually a subclass of
  /// `NexaLocalizationsAr` / `NexaLocalizationsEn` with a few getters
  /// overridden). It wins for every locale its `isSupported` accepts; other
  /// locales fall through to the SDK's text. Install the result on the
  /// host `MaterialApp`: the SDK views, which build their own
  /// `Localizations`, pick the override up from there ([delegatesOf]).
  static List<LocalizationsDelegate<Object>> delegatesWith(
    LocalizationsDelegate<NexaLocalizations> strings,
  ) => [strings, _NexaStringsCarrier(strings), ...delegates];

  /// The delegates an SDK `Localizations` wrapper installs at [context]:
  /// [delegates], preceded by the host's override when one was installed
  /// above with [delegatesWith].
  static List<LocalizationsDelegate<Object>> delegatesOf(BuildContext context) {
    final host = Localizations.of<NexaStringsOverride>(
      context,
      NexaStringsOverride,
    );
    return host == null ? delegates : delegatesWith(host.delegate);
  }

  /// Parses a BCP-47 tag into a supported [Locale], defaulting to English.
  static Locale fromTag(String tag) {
    final code = tag.split(RegExp('[-_]')).first.toLowerCase();
    return supported.firstWhere(
      (l) => l.languageCode == code,
      orElse: () => const Locale('en'),
    );
  }

  /// Whether [locale] is written right-to-left.
  static bool isRtl(Locale locale) => locale.languageCode == 'ar';

  /// Text direction for [locale].
  static TextDirection directionOf(Locale locale) =>
      isRtl(locale) ? TextDirection.rtl : TextDirection.ltr;
}

/// The host's override of the SDK's built-in text, as installed with
/// [NexaLocale.delegatesWith]. Carried through `Localizations` so every
/// SDK view below finds it, whatever its own locale.
@immutable
final class NexaStringsOverride {
  const NexaStringsOverride(this.delegate);

  /// Loads the host's [NexaLocalizations] for a locale.
  final LocalizationsDelegate<NexaLocalizations> delegate;
}

class _NexaStringsCarrier extends LocalizationsDelegate<NexaStringsOverride> {
  const _NexaStringsCarrier(this.delegate);

  final LocalizationsDelegate<NexaLocalizations> delegate;

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<NexaStringsOverride> load(Locale locale) =>
      SynchronousFuture(NexaStringsOverride(delegate));

  @override
  bool shouldReload(_NexaStringsCarrier old) => old.delegate != delegate;
}
