// Minimal, generic Star Sphere SDK host app: configuration, a host
// credential provider, managed and headless chat, live voice, the
// conversation list, auth/error state, sign-out and user switch.
//
// Offline demo (default): mock chat and voice, a fake token provider.
//   flutter run
// Against a Star Sphere gateway, with your backend minting tokens:
//   flutter run \
//     --dart-define=STAR_SPHERE_GATEWAY=https://gateway.example.com/nexa/api \
//     --dart-define=STAR_SPHERE_APP_ID=app_... \
//     --dart-define=COMPANY_TOKEN_ENDPOINT=https://api.example.com/star-sphere/token
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:star_sphere_assistant/star_sphere_assistant.dart';
import 'package:star_sphere_example/account.dart';
import 'package:star_sphere_example/auth/company_backend_auth_provider.dart';
import 'package:star_sphere_example/auth/demo_auth_provider.dart';
import 'package:star_sphere_example/home.dart';
import 'package:star_sphere_example/permissions.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';
// Demo mocks only; a production build passes no overrides.
import 'package:star_sphere_sdk/testing.dart';

const _gateway = String.fromEnvironment('STAR_SPHERE_GATEWAY');
const _appId = String.fromEnvironment(
  'STAR_SPHERE_APP_ID',
  defaultValue: 'app_example',
);
const _tokenEndpoint = String.fromEnvironment('COMPANY_TOKEN_ENDPOINT');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final demo = _gateway.isEmpty;
  final account = HostAccount(user: 'alice');
  final StarSphereAuthProvider auth = demo
      ? DemoAuthProvider(account)
      : CompanyBackendAuthProvider(
          tokenEndpoint: Uri.parse(_tokenEndpoint),
          // Your login layer supplies this (e.g. from secure storage).
          companySession: () async => account.companySession,
        );
  final client = await StarSphere.initialize(
    config: StarSphereConfig(
      applicationId: _appId,
      // Mock transports ignore the address; it is still validated.
      gatewayBaseUri: Uri.parse(demo ? 'https://gateway.invalid' : _gateway),
      environment: demo
          ? NexaEnvironment.development
          : NexaEnvironment.production,
      requestedCapabilities: const {
        NexaCapability.textChat,
        NexaCapability.liveVoice,
      },
    ),
    auth: auth,
    // The voice session of a running call, per account (ids only): a call
    // that died with the process is ended before the next one is created.
    // Use your app-support directory; keep one store per signed-in account.
    voiceSessionStore: JsonFileVoiceSessionStore.forAccount(
      Directory.systemTemp,
      applicationId: _appId,
      accountKey: account.user ?? '',
    ),
    overrides: NexaOverrides(
      permissionHandler: const AppPermissionHandler(),
      chatTransport: demo ? MockChatTransport() : null,
      voiceTransport: demo ? MockRealtimeVoiceTransport() : null,
      voiceProvisioner: demo ? MockVoiceProvisioner() : null,
    ),
  );
  runApp(ExampleApp(client: client, account: account, demo: demo));
}

class ExampleApp extends StatefulWidget {
  const ExampleApp({
    required this.client,
    required this.account,
    required this.demo,
    super.key,
  });

  final StarSphereClient client;
  final HostAccount account;
  final bool demo;

  @override
  State<ExampleApp> createState() => _ExampleAppState();
}

class _ExampleAppState extends State<ExampleApp> {
  /// The selected tab of the home page (the call view is the Voice tab).
  final ValueNotifier<int> _tab = ValueNotifier(0);
  NexaCallServiceBinding? _callService;

  @override
  void initState() {
    super.initState();
    // Android: a foreground service holds the call in the background; the
    // notification's "End call" and swiping the app away end the call.
    final voice = widget.client.voice;
    final service = _callService = NexaCallServiceBinding(
      assistant: NexaAssistant(),
      call: voice.state,
      isCallActive: () => voice.state.value.isActive,
      endCall: (reason) async {
        await voice.end(reason: reason);
        await voice.whenIdle();
      },
      title: () => 'Call in progress',
      endLabel: () => 'End call',
    );
    voice.keepAliveInBackground = () => service.holding;
  }

  @override
  void dispose() {
    _callService?.dispose();
    _tab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Star Sphere example',
    theme: ThemeData(colorSchemeSeed: Colors.indigo),
    localizationsDelegates: NexaLocale.delegates,
    supportedLocales: const [Locale('en'), Locale('ar')],
    // Once, above the navigator: the call keeps a control (state, mute,
    // hang-up) on every screen. Leaving the call view never ends the call.
    builder: (context, child) => StarSphereCallOverlay(
      client: widget.client,
      // Open the call view (here a tab; in a routed app, push the route).
      onOpenCall: () => _tab.value = HomePage.voiceTab,
      // Clear of the home page's bottom navigation bar.
      bottomOffset: 80,
      child: child!,
    ),
    home: HomePage(
      client: widget.client,
      account: widget.account,
      demo: widget.demo,
      tab: _tab,
    ),
  );
}
