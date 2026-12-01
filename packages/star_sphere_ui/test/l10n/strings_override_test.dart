// Host override of the SDK's built-in text (UI-07): the seam in
// `NexaLocale` and the scopes the SDK builds for routes, dialogs and sheets.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

class _HostAr extends NexaLocalizationsAr {
  @override
  String get cancel => 'إلغاء المضيف';
}

class _HostStrings extends LocalizationsDelegate<NexaLocalizations> {
  const _HostStrings();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'ar';

  @override
  Future<NexaLocalizations> load(Locale locale) =>
      SynchronousFuture<NexaLocalizations>(_HostAr());

  @override
  bool shouldReload(_HostStrings old) => false;
}

/// An SDK-style view: its own `Localizations` in [locale], whatever the
/// host's locale, and a dialog pushed on the host navigator.
class _SdkView extends StatelessWidget {
  const _SdkView(this.locale);

  final Locale locale;

  @override
  Widget build(BuildContext context) => Localizations(
    locale: locale,
    delegates: NexaLocale.delegatesOf(context),
    child: Builder(
      builder: (context) => TextButton(
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => nexaScoped(
            context,
            Builder(
              builder: (context) => Text(
                NexaLocalizations.of(context).cancel,
                key: const Key('in_dialog'),
              ),
            ),
          ),
        ),
        child: Text(NexaLocalizations.of(context).cancel, key: const Key('v')),
      ),
    ),
  );
}

String _text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

void main() {
  Widget app(Locale sdkLocale, {bool override = true}) => MaterialApp(
    // The host app is in English; the SDK view picks its own locale.
    supportedLocales: NexaLocale.supported,
    localizationsDelegates: override
        ? NexaLocale.delegatesWith(const _HostStrings())
        : NexaLocale.delegates,
    home: Scaffold(body: _SdkView(sdkLocale)),
  );

  testWidgets('the host text wins for the locale it covers, in the view and '
      'in a scoped dialog', (tester) async {
    await tester.pumpWidget(app(const Locale('ar')));
    expect(_text(tester, 'v'), 'إلغاء المضيف');
    await tester.tap(find.byKey(const Key('v')));
    await tester.pumpAndSettle();
    expect(_text(tester, 'in_dialog'), 'إلغاء المضيف');
  });

  testWidgets('other locales fall through to the SDK text', (tester) async {
    await tester.pumpWidget(app(const Locale('en')));
    expect(_text(tester, 'v'), 'Cancel');
    await tester.tap(find.byKey(const Key('v')));
    await tester.pumpAndSettle();
    expect(_text(tester, 'in_dialog'), 'Cancel');
  });

  testWidgets('no override: delegatesOf is the SDK default', (tester) async {
    await tester.pumpWidget(app(const Locale('ar'), override: false));
    expect(_text(tester, 'v'), 'إلغاء');
    await tester.tap(find.byKey(const Key('v')));
    await tester.pumpAndSettle();
    expect(_text(tester, 'in_dialog'), 'إلغاء');
    final context = tester.element(find.byType(_SdkView));
    expect(NexaLocale.delegatesOf(context), same(NexaLocale.delegates));
  });

  test('delegatesWith puts the host delegate before the SDK one', () {
    final list = NexaLocale.delegatesWith(const _HostStrings());
    expect(list.first, isA<_HostStrings>());
    expect(list, containsAll(NexaLocale.delegates));
    expect(
      list.indexOf(NexaLocalizations.delegate),
      greaterThan(list.indexWhere((d) => d is _HostStrings)),
    );
  });
}
