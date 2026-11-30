import 'package:flutter/material.dart';
import 'package:nexa_example/ameer/ameer_auth_provider.dart';
import 'package:nexa_example/ameer/ameer_session_controller.dart';
import 'package:nexa_example/ameer/ameer_sign_in_page.dart';
import 'package:nexa_example/brand/labeeb_brand.dart';
import 'package:nexa_example/brand/labeeb_theme_controller.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// AMEER mode root: the app's routes exist only behind a session.
///
/// Until the session is ready it shows [AmeerSignInPage] (sign-in, startup,
/// retry). When ready it builds [signedIn] for that client; a new client
/// (account switch) builds a fresh tree, and sign-out removes it before the
/// client is disposed.
class AmeerGate extends StatelessWidget {
  const AmeerGate({
    required this.controller,
    required this.signedIn,
    required this.languageTag,
    this.theme,
    super.key,
  });

  final AmeerSessionController controller;
  final Widget Function(StarSphereClient client, AmeerAuthProvider auth)
  signedIn;

  /// The sign-in screen's language (the SDK's language once signed in).
  final String languageTag;
  final LabeebThemeController? theme;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final client = controller.client;
      final auth = controller.auth;
      if (controller.phase == AmeerPhase.ready &&
          client != null &&
          auth != null) {
        return KeyedSubtree(
          key: ObjectKey(client),
          child: signedIn(client, auth),
        );
      }
      return _SignedOutApp(
        controller: controller,
        languageTag: languageTag,
        theme: theme,
      );
    },
  );
}

class _SignedOutApp extends StatelessWidget {
  const _SignedOutApp({
    required this.controller,
    required this.languageTag,
    this.theme,
  });

  final AmeerSessionController controller;
  final String languageTag;
  final LabeebThemeController? theme;

  @override
  Widget build(BuildContext context) {
    final locale = NexaLocale.fromTag(languageTag);
    final t = theme;
    ThemeData themed(Brightness b) {
      if (t == null) {
        return b == Brightness.light
            ? LabeebTheme.light(locale)
            : LabeebTheme.dark(locale);
      }
      final (scheme, roles) = t.colors(b);
      return LabeebTheme.fromColors(scheme, roles, locale);
    }

    return MaterialApp(
      key: const Key('ameer_signed_out_app'),
      title: Labeeb.nameEn,
      debugShowCheckedModeBanner: false,
      locale: locale,
      supportedLocales: NexaLocale.supported,
      localizationsDelegates: NexaLocale.delegates,
      theme: themed(Brightness.light),
      darkTheme: themed(Brightness.dark),
      themeMode: switch (t?.appliedAppearance) {
        NexaAppearance.light => ThemeMode.light,
        NexaAppearance.dark => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      home: AmeerSignInPage(controller: controller),
    );
  }
}
