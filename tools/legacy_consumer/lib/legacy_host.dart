// A host app module written before the Star Sphere rename. It must keep
// compiling unchanged; only deprecation hints are expected (silenced here).
// ignore_for_file: deprecated_member_use, unnecessary_import

import 'package:flutter/widgets.dart';
import 'package:nexa_assistant/nexa_assistant.dart';
import 'package:nexa_core/nexa_core.dart';
import 'package:nexa_core/testing.dart';
import 'package:nexa_device/nexa_device.dart';
import 'package:nexa_realtime/nexa_realtime.dart';
import 'package:nexa_sdk/nexa_sdk.dart';
import 'package:nexa_ui/l10n/generated/nexa_localizations.dart';
import 'package:nexa_ui/nexa_ui.dart';

/// The host's auth provider, declared against the old interface name.
final class LegacyAuthProvider implements NexaAuthProvider {
  int issued = 0;

  @override
  Future<SessionCredential> fetchSessionCredential() async {
    issued++;
    return SessionCredential(
      token: 'legacy-$issued',
      expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 15)),
    );
  }
}

/// Old configuration and entry-point names.
NexaConfig legacyConfig() => NexaConfig(
  applicationId: 'app_legacy',
  gatewayBaseUri: Uri.parse('https://gw.example/nexa/api'),
  languageTag: NexaConfig.supportedLanguageTags.first,
);

Future<NexaClient> startLegacy(NexaAuthProvider auth) => Nexa.initialize(
  config: legacyConfig(),
  auth: auth,
  overrides: NexaOverrides(chatTransport: MockChatTransport()),
  // A text-only host: no device tools (and no media store to clear).
  clientTools: const NexaClientToolOptions(
    location: false,
    camera: false,
    photoLibrary: false,
    files: false,
  ),
);

bool get legacyInitialized => Nexa.isInitialized;

NexaClient get legacyInstance => Nexa.instance;

/// Types from every other old package resolve too.
List<Object> legacySymbols() => [
  NexaAssistant,
  NexaCallAudio,
  NexaMediaStore,
  NexaTheme,
  NexaLocalizations.supportedLocales,
  const NexaThemeOverrides(),
  NexaTypography.package,
];

Widget legacyChat(NexaClient client) => client.chatView();
