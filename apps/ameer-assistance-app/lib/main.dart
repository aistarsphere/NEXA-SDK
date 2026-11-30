import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:nexa_example/ameer/ameer_api.dart';
import 'package:nexa_example/ameer/ameer_config.dart';
import 'package:nexa_example/ameer/ameer_gate.dart';
import 'package:nexa_example/ameer/ameer_local_files.dart';
import 'package:nexa_example/ameer/ameer_session_controller.dart';
import 'package:nexa_example/ameer/ameer_session_store.dart';
import 'package:nexa_example/ameer/google_id_tokens.dart';
import 'package:nexa_example/assistant/assistant_page.dart';
import 'package:nexa_example/assistant/assistant_settings_page.dart';
import 'package:nexa_example/assistant/device_assistant.dart';
import 'package:nexa_example/assistant/device_assistant_page.dart';
import 'package:nexa_example/assistant/labeeb_router.dart';
import 'package:nexa_example/brand/labeeb_brand.dart';
import 'package:nexa_example/brand/labeeb_theme_controller.dart';
import 'package:nexa_example/crash/crash_sink.dart';
import 'package:nexa_example/desktop/desktop_assistant.dart';
import 'package:nexa_example/dev/aec_lab.dart';
import 'package:nexa_example/dev/call_audio_debug.dart';
import 'package:nexa_example/dev/dynamic_ui_gallery_page.dart';
import 'package:nexa_example/dev/qa/qa_recorder.dart';
import 'package:nexa_example/dev_token_auth_provider.dart';
import 'package:nexa_example/example_config.dart';
import 'package:nexa_example/host_auth_provider.dart';
import 'package:nexa_example/host_permission_handler.dart';
import 'package:nexa_example/notifications/dev_sample_notifications.dart';
import 'package:nexa_example/notifications/firebase_push_messaging.dart';
import 'package:nexa_example/notifications/notification_backend.dart';
import 'package:nexa_example/notifications/notification_destinations.dart';
import 'package:nexa_example/notifications/notification_service.dart';
import 'package:nexa_example/notifications/notification_store.dart';
import 'package:nexa_example/notifications/push_messaging.dart';
import 'package:nexa_example/notifications/ui/notification_center_page.dart';
import 'package:nexa_example/notifications/ui/notification_preferences_page.dart';
import 'package:nexa_example/notifications/ui/notification_widgets.dart';
import 'package:nexa_example/playground/embedded_chat_page.dart';
import 'package:nexa_example/playground/home_page.dart';
import 'package:nexa_example/playground/settings_page.dart';
import 'package:nexa_example/playground/voice_page.dart';
import 'package:path_provider/path_provider.dart';
// MOCK ONLY: used when the app is built with --dart-define=NEXA_USE_MOCK=true.
import 'package:star_sphere_core/testing.dart'
    show
        MockAuthProvider,
        MockChatTransport,
        MockRealtimeVoiceTransport,
        MockVoiceProvisioner;
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// The account whose local cache is used in the development path (no
/// sign-in there). AMEER mode uses device-wide files that signOut() empties.
const _accountKey = 'default';

/// LABEEB | لبيب: the assistant app, built on the NEXA SDK (its example host).
///
/// The user-facing app is the assistant (`lib/assistant/`): chat through
/// `client.chatView()`, live voice through `client.voiceView()`, settings.
/// Development builds add the SDK playground (`lib/playground/`), which
/// demonstrates the three integration styles:
/// 1. `StarSphere.openChat(context)` - full-screen modal chat.
/// 2. `client.chatView()` - chat embedded in a host page.
/// 3. Runtime language / theme switching through the client.
///
/// By default the SDK talks over real HTTP (SSE) to the **local reference
/// gateway** (`make gateway`). With `NEXA_REAL_BACKEND=true` it talks to the
/// real NEXA backend; the token then comes from the development-only
/// [DevTokenAuthProvider] until the customer's host backend exists. The
/// host-side pieces (`HostAuthProvider`, `HostPermissionHandler`) are exactly
/// what a real host would write.
///
/// With `AMEER_BASE_URL` set (AMEER mode, `lib/ameer/`) the app requires
/// Google sign-in: AMEER Backend holds the session and mints the Star Sphere
/// token, and the development token path is not compiled in.
Future<void> main() async {
  // Uncaught errors go to a CrashSink (type and stack, never message text).
  // No vendor yet: debug builds print the type, release builds report nothing.
  installCrashHandlers(
    kDebugMode ? const DebugPrintCrashSink() : const NoopCrashSink(),
  );
  WidgetsFlutterBinding.ensureInitialized();
  // DEVELOPMENT ONLY: the echo-cancellation lab (tools/aec_lab) replaces
  // the app when its local-server URL and token are compiled in. Never in
  // production builds (devTools is a compile-time constant).
  if (ExampleConfig.devTools && AecLabConfig.configured) {
    runApp(const AecLabApp());
    return;
  }
  ExampleConfig.validate();
  await Labeeb.loadAssets();

  // DEVELOPMENT ONLY: per-session QA diagnostics on the device. Compiled
  // out of production builds (devTools is a compile-time constant).
  final qa = ExampleConfig.devTools ? await _openQaRecorder() : null;
  final support = await getApplicationSupportDirectory();
  final legacyHistory = File('${support.path}/history.json');
  if (legacyHistory.existsSync()) await legacyHistory.delete();
  // LABEEB's palette + light/dark/system; the assistant may preview and
  // (with the user's approval) apply it through the SDK host capability.
  final theme = await LabeebThemeController.load(
    File('${support.path}/labeeb_theme.json'),
  );

  if (AmeerConfig.enabled) {
    if (ExampleConfig.devTools) _mirrorAmeerLog(support);
    await _runAmeer(support: support, qa: qa, theme: theme);
    return;
  }

  final StarSphereAuthProvider auth = ExampleConfig.useMock
      // MOCK ONLY: no server, so no token issuer either.
      ? MockAuthProvider()
      : ExampleConfig.realBackend
      ? DevTokenAuthProvider(
          token: ExampleConfig.devSdkToken,
          expiresAt: ExampleConfig.devSdkTokenExpiresAt,
        )
      : HostAuthProvider(
          hostBackendUri: ExampleConfig.gatewayUri,
          applicationId: ExampleConfig.applicationId,
        );
  final client = await _initialize(
    applicationId: ExampleConfig.applicationId,
    gatewayBaseUri: ExampleConfig.gatewayUri,
    // Real backend: production-like policies (wss only, no ws:// LiveKit).
    environment: ExampleConfig.realBackend
        ? NexaEnvironment.staging
        : NexaEnvironment.development,
    auth: auth,
    qa: qa,
    theme: theme,
    // Unfinished tool calls survive a restart (per account).
    pendingStore: JsonFilePendingStore.forAccount(support, _accountKey),
    // Anonymous app-scoped installation id (correlation only, not auth).
    installationStore: FileInstallationIdStore(
      File('${support.path}/installation_id'),
    ),
    // One file per account (`history_<hash>.json`). Without AMEER sign-in
    // the single account key is `default`.
    historyCache: JsonFileHistoryStore.forAccount(support, _accountKey),
    // History chips of ended sessions (per application and account).
    interactionSnapshots: JsonFileInteractionSnapshotStore.forAccount(
      support,
      applicationId: ExampleConfig.applicationId,
      accountKey: _accountKey,
    ),
  );

  // Android: default assistant + «أمير» (on-device). No-op elsewhere.
  final device = DeviceAssistant(client: client);
  await device.start();
  // macOS: the wake helper's «أمير» opens the island at the notch.
  final desktop = DesktopAssistant(client: client);

  runApp(
    ExampleApp(
      client: client,
      auth: auth,
      qa: qa,
      theme: theme,
      device: device,
      desktop: desktop.supported ? desktop : null,
    ),
  );
  // After runApp: a launch by the wake opens the island in the first frames.
  await desktop.start();
}

/// DEVELOPMENT/QA BUILDS ONLY: also appends the `[ameer]` / `[google]` log
/// lines (status codes and steps; never tokens, ids or user data) with a UTC
/// time to `ameer_qa.log` in the app support directory, so a profile build
/// on a phone without an attached debugger leaves evidence.
void _mirrorAmeerLog(Directory support) {
  final file = File('${support.path}/ameer_qa.log');
  final original = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {
    original(message, wrapWidth: wrapWidth);
    if (message == null) return;
    if (!message.startsWith('[ameer]') &&
        !message.startsWith('[google]') &&
        !message.startsWith('[nexa')) {
      return;
    }
    // Defence in depth: SDK lines carry paths and statuses, never tokens;
    // anything token-shaped is masked anyway.
    final safe = message.replaceAll(
      RegExp(r'(nxs_|amr_|eyJ)[A-Za-z0-9._\-]+|Bearer\s+\S+|token=[^&\s]+'),
      '<redacted>',
    );
    try {
      // Bounded: past 1 MB the log rotates to ameer_qa.log.1 (one
      // generation kept), so a long QA session cannot fill the device.
      if (file.existsSync() && file.lengthSync() > 1024 * 1024) {
        file.renameSync('${file.path}.1');
      }
      file.writeAsStringSync(
        '${DateTime.now().toUtc().toIso8601String()} $safe\n',
        mode: FileMode.append,
        flush: true,
      );
    } on Object {
      // Evidence only.
    }
  };
}

/// AMEER mode: Google sign-in, AMEER Backend session, the SDK client per
/// signed-in user (docs/AMEER_MOBILE_HANDOFF.md).
Future<void> _runAmeer({
  required Directory support,
  required QaRecorder? qa,
  required LabeebThemeController theme,
}) async {
  // Notifications live above the sign-in gate: a tap that launched the app
  // waits for the session, and sign-out cleans up before AMEER logout.
  final api = AmeerApi(baseUri: AmeerConfig.baseUri);
  final notifications = AmeerConfig.notifications
      ? await _startNotifications(support, AmeerNotificationsApi(api))
      : null;
  // Per application (AMEER can move a user to another Star Sphere
  // application): conversations cached for one application are never shown
  // or resumed under another. signOut() empties the current ones;
  // wipeLocalData removes every application's (and the pre-0.2 device-wide
  // files).
  String safe(String id) => id.replaceAll(RegExp('[^A-Za-z0-9_-]'), '_');
  File historyFile(String app) =>
      File('${support.path}/star_sphere_history_${safe(app)}.json');
  File pendingFile(String app) =>
      File('${support.path}/star_sphere_pending_${safe(app)}.json');
  final controller = AmeerSessionController(
    api: api,
    store: SecureAmeerSessionStore(),
    google: GoogleSignInIdTokens(serverClientId: AmeerConfig.googleWebClientId),
    locale: () => StarSphere.isInitialized
        ? StarSphere.instance.uiSettings.value.languageTag
        : ExampleConfig.initialLanguage,
    createClient: (auth, grant) => _initialize(
      // AMEER says which application and gateway this user's SDK uses.
      applicationId: grant.applicationId,
      gatewayBaseUri: grant.baseUrl,
      environment: AmeerConfig.environmentFor(AmeerConfig.baseUri),
      auth: auth,
      qa: qa,
      theme: theme,
      pendingStore: JsonFilePendingStore(pendingFile(grant.applicationId)),
      installationStore: FileInstallationIdStore(
        File('${support.path}/star_sphere_installation_id'),
      ),
      historyCache: JsonFileHistoryStore(historyFile(grant.applicationId)),
      // History chips of ended sessions, per application and per AMEER
      // account (the store hashes the stable user id; the e-mail is never
      // used). Without a known user id nothing is kept rather than shared.
      interactionSnapshots: switch (auth.session.tokens.user?.id) {
        final String id when id.isNotEmpty =>
          JsonFileInteractionSnapshotStore.forAccount(
            support,
            applicationId: grant.applicationId,
            accountKey: 'ameer:$id',
          ),
        _ => null,
      },
    ),
    // Push token, tray and notification history (before AMEER logout).
    onSigningOut: notifications == null
        ? null
        : (accessToken) => notifications.detach(accessToken: accessToken),
    // On every sign-out: the SDK's
    // cached conversation data is removed directly.
    wipeLocalData: () async {
      // First (it never throws): temp files and the image cache.
      await wipeAmeerAppFiles();
      // The SDK's own temp files (voice drafts, recordings, played audio):
      // a sign-out without a client would otherwise leave them (AUTH-06).
      await StarSphere.deleteTemporaryFiles();
      // Dev-tools builds: the QA evidence is per account too.
      if (ExampleConfig.devTools) {
        await wipeAmeerQaFiles(support: support, qa: qa);
      }
      for (final f in support.listSync().whereType<File>()) {
        final name = f.uri.pathSegments.last;
        if (RegExp(
          r'^star_sphere_(history|pending)(_[A-Za-z0-9_-]+)?\.json$',
        ).hasMatch(name)) {
          await f.delete();
        }
      }
      // Interaction snapshots of every account and application (sign-out
      // and account switch both pass here).
      await JsonFileInteractionSnapshotStore.deleteAll(support);
      final media = Directory('${support.path}/nexa_media');
      if (media.existsSync()) await media.delete(recursive: true);
    },
  );
  if (notifications != null) {
    // Bind the notifications to the account once the session is ready.
    controller.addListener(() {
      final user = controller.user;
      if (controller.phase != AmeerPhase.ready ||
          controller.signingOut ||
          user == null) {
        return;
      }
      unawaited(
        notifications.attach(
          accountId: user.id,
          authorized: controller.authorized,
        ),
      );
    });
  }
  runApp(
    AmeerGate(
      controller: controller,
      theme: theme,
      languageTag: ExampleConfig.initialLanguage,
      signedIn: (client, auth) => AmeerSignedInApp(
        client: client,
        auth: auth,
        account: controller,
        qa: qa,
        theme: theme,
        notifications: notifications,
      ),
    ),
  );
  unawaited(controller.start());
}

/// Firebase (when this build has a project), the notification service and
/// the Android notification channels.
Future<AmeerNotificationService> _startNotifications(
  Directory support,
  AmeerNotificationsApi backend,
) async {
  final service = AmeerNotificationService(
    push: await AmeerFirebase.start(),
    files: NotificationFiles(support),
    remote: backend,
    registrar: backend,
    appId: AmeerConfig.appId,
    // Until the signed-in app reports the SDK's language.
    language: ExampleConfig.initialLanguage,
  );
  await const PushTray().ensureChannels(
    arabic: ExampleConfig.initialLanguage.startsWith('ar'),
  );
  await service.start();
  return service;
}

/// The signed-in app for one SDK client (AMEER mode): the existing routes,
/// plus the per-client Android assistant and macOS island.
class AmeerSignedInApp extends StatefulWidget {
  const AmeerSignedInApp({
    required this.client,
    required this.auth,
    required this.account,
    this.qa,
    this.theme,
    this.notifications,
    super.key,
  });

  final StarSphereClient client;
  final StarSphereAuthProvider auth;
  final AmeerSessionController account;
  final AmeerNotificationService? notifications;
  final QaRecorder? qa;
  final LabeebThemeController? theme;

  @override
  State<AmeerSignedInApp> createState() => _AmeerSignedInAppState();
}

class _AmeerSignedInAppState extends State<AmeerSignedInApp> {
  late final DeviceAssistant _device = DeviceAssistant(client: widget.client);
  late final DesktopAssistant _desktop = DesktopAssistant(
    client: widget.client,
  );

  @override
  void initState() {
    super.initState();
    unawaited(Labeeb.loadProfile(widget.client));
    unawaited(_device.start());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _desktop.supported) unawaited(_desktop.start());
    });
  }

  @override
  void dispose() {
    _device.dispose();
    if (_desktop.supported) _desktop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExampleApp(
    client: widget.client,
    auth: widget.auth,
    account: widget.account,
    notifications: widget.notifications,
    qa: widget.qa,
    theme: widget.theme,
    device: _device,
    desktop: _desktop.supported ? _desktop : null,
  );
}

/// `StarSphere.initialize` with this app's host pieces (both modes).
Future<StarSphereClient> _initialize({
  required String applicationId,
  required Uri gatewayBaseUri,
  required NexaEnvironment environment,
  required StarSphereAuthProvider auth,
  required QaRecorder? qa,
  required LabeebThemeController theme,
  required StarSpherePendingStore pendingStore,
  required NexaInstallationIdStore installationStore,
  required NexaHistoryStore historyCache,
  InteractionSnapshotStore? interactionSnapshots,
}) async {
  final client = await StarSphere.initialize(
    config: StarSphereConfig(
      applicationId: applicationId,
      gatewayBaseUri: gatewayBaseUri,
      environment: environment,
      languageTag: ExampleConfig.initialLanguage,
      requestedCapabilities: const {
        NexaCapability.textChat,
        NexaCapability.toolCalling,
        NexaCapability.richResults,
        NexaCapability.liveVoice,
        // Voice messages in the chat: granted only while the platform's
        // switch (NEXA_CHAT_VOICE_MESSAGES) is on; until then the composer
        // stays the text composer.
        NexaCapability.voiceMessages,
      },
      clientMetadata: const {'host_app_version': '1.1.0'},
      // Generic SDK renderers for the reviews AMEER Backend authors
      // (order/cancellation proposals, edits, cards). Approval always goes
      // through the platform with the shown revision; nothing executes here.
      interactions: AmeerConfig.interactions
          ? StarSphereInteractionsConfig.all
          : StarSphereInteractionsConfig.off,
    ),
    auth: auth,
    host: NexaHostCapabilities(theme: theme),
    overrides: NexaOverrides(
      // MOCK ONLY when NEXA_USE_MOCK=true; otherwise the real HTTP transport
      // and the real LiveKit voice transport.
      chatTransport: ExampleConfig.useMock ? MockChatTransport() : null,
      voiceTransport: ExampleConfig.useMock
          ? MockRealtimeVoiceTransport()
          : null,
      voiceProvisioner: ExampleConfig.useMock ? MockVoiceProvisioner() : null,
      permissionHandler: const HostPermissionHandler(),
      logger: const _PrintLogger(),
      // AMEER QA builds: SDK diagnostics are mirrored to ameer_qa.log too.
      diagnostics: AmeerConfig.enabled && qa != null
          ? _MirroredDiagnostics(qa)
          : qa,
    ),
    // Device tools: each run asks the user; nothing is uploaded while the
    // backend has no client-tool / attachment API.
    clientTools: NexaClientToolOptions(
      onOpenSettings: HostPermissionHandler.openSettings,
      // Apps the assistant may open (LABEEB's allowlist).
      apps: LabeebApps.allowlist,
    ),
    pendingStore: pendingStore,
    installationStore: installationStore,
    interactionSnapshots: interactionSnapshots,
    // Server-owned conversations (labeeb.sdk/1, wired by the SDK for a real
    // gateway); the file is a bounded UI cache only, emptied by signOut().
    // The unscoped `history.json` of older builds held ses_/vs_ rows that
    // can never match the server and is removed at startup.
    history: NexaHistoryOptions(
      cache: historyCache,
      onClearHostData: qa == null
          ? null
          : () async {
              final n = qa.index.value.length;
              await qa.delete();
              return n;
            },
    ),
  );

  // The SDK's voice-message composer and bubbles (shown only when the
  // session is granted voiceMessages); a denied microphone opens Settings.
  client.voiceMessages = const StarSphereVoiceMessageOptions(
    onOpenSettings: _openMicrophoneSettings,
  );

  client.lifecycle.listen((event) {
    // Hosts typically forward these to analytics / crash reporting.
    debugPrint('[nexa lifecycle] $event');
  });

  if (!ExampleConfig.useMock && !AmeerConfig.enabled) {
    unawaited(Labeeb.loadProfile(client));
  }
  return client;
}

Future<QaRecorder> _openQaRecorder() async {
  // macOS (not sandboxed): ~/Documents would trigger a privacy prompt and
  // block a background (wake) launch; keep QA records in Application Support.
  final docs = Platform.isMacOS
      ? await getApplicationSupportDirectory()
      : await getApplicationDocumentsDirectory();
  final qa = await QaRecorder.open(
    root: Directory('${docs.path}/nexa_qa'),
    appMeta: {
      'app_id': ExampleConfig.applicationId,
      'app_version': ExampleConfig.appVersion,
      'sdk_version': nexaSdkVersion,
      'platform': Platform.operatingSystem,
      'os_version': Platform.operatingSystemVersion,
      'build_mode': kReleaseMode
          ? 'release'
          : kProfileMode
          ? 'profile'
          : 'debug',
      'backend': AmeerConfig.enabled
          ? 'ameer'
          : ExampleConfig.useMock
          ? 'mock'
          : ExampleConfig.realBackend
          ? 'real'
          : 'reference',
      'gateway_host': ExampleConfig.gatewayUri.host,
      'language': ExampleConfig.initialLanguage,
    },
  );
  WidgetsBinding.instance.addObserver(qa);
  return qa;
}

/// The NEXA assistant app.
///
/// * `/` the assistant (chat, with live voice on top), `/settings`.
/// * `/dev/…` the SDK playground (modal + embedded chat, voice event log,
///   theme overrides): registered only when [ExampleConfig.devTools] is on,
///   so production builds cannot reach it.
class ExampleApp extends StatelessWidget {
  ExampleApp({
    required this.client,
    required this.auth,
    this.initialLocation = '/',
    this.qa,
    this.theme,
    this.device,
    this.desktop,
    this.account,
    this.notifications,
    super.key,
  });

  final StarSphereClient client;

  /// AMEER notifications (Notification Center, push taps, in-app banner);
  /// null without AMEER sign-in or with AMEER_NOTIFICATIONS=false.
  final AmeerNotificationService? notifications;

  /// Where a notification leads, with this app's router. Services register
  /// handlers here as the app gains pages for their resources.
  late final NotificationDestinations notificationDestinations =
      NotificationDestinations.standard();

  /// AMEER mode: the signed-in account (Settings shows it and Sign out).
  final AmeerSessionController? account;

  /// Android assistant integration; null in tests and on other platforms.
  final DeviceAssistant? device;

  /// macOS island (wake helper); null in tests and on other platforms.
  final DesktopAssistant? desktop;

  /// LABEEB's theme controller; null keeps the fixed Mocha palette and the
  /// SDK's light/dark/system setting (tests).
  final LabeebThemeController? theme;
  final StarSphereAuthProvider auth;

  /// Development builds only (see [QaRecorder]).
  final QaRecorder? qa;

  /// Integration tests start in the playground (`/dev`).
  final String initialLocation;

  /// The app router (exposed for navigation tests).
  @visibleForTesting
  GoRouter get router => _router;

  late final GoRouter _router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/c/:id',
        builder: (context, state) => RouteConversation(
          key: ValueKey('chat_${state.pathParameters['id']}'),
          client: client,
          alwaysResume: true,
          conversationId: state.pathParameters['id']!,
          builder: (context) => AssistantPage(
            client: client,
            auth: auth,
            voiceRequests: device?.voiceRequests,
            chatOnly: true,
          ),
        ),
        routes: [
          GoRoute(
            path: 'call',
            pageBuilder: (context, state) {
              final id = state.pathParameters['id']!;
              return MaterialPage<void>(
                key: state.pageKey,
                fullscreenDialog: true,
                child: RouteConversation(
                  client: client,
                  conversationId: id,
                  builder: (context) =>
                      labeebAssistantView(context, client).callPage(
                        onClose: () => context.canPop()
                            ? context.pop()
                            : context.go('/c/$id'),
                      ),
                ),
              );
            },
          ),
        ],
      ),
      GoRoute(
        path: '/',
        builder: (context, state) => AssistantPage(
          client: client,
          auth: auth,
          voiceRequests: device?.voiceRequests,
          list: ExampleConfig.launchMode == NexaLaunchMode.list,
        ),
        routes: [
          GoRoute(
            path: 'settings',
            builder: (context, state) => AssistantSettingsPage(
              client: client,
              auth: auth,
              qa: qa,
              device: device,
              account: account,
            ),
            routes: [
              if (device case final DeviceAssistant d when d.supported)
                GoRoute(
                  path: 'assistant',
                  builder: (context, state) =>
                      DeviceAssistantPage(assistant: d),
                ),
            ],
          ),
          if (notifications != null)
            GoRoute(
              path: 'notifications',
              builder: (context, state) => NotificationCenterPage(
                openId: state.uri.queryParameters['open'],
                gone: state.uri.queryParameters['gone'] == '1',
                // DEVELOPMENT ONLY: sample data in the Center's menu.
                debugActions: ExampleConfig.devTools
                    ? (service) => devNotificationActions(
                        service,
                        arabic: client.uiSettings.value.languageTag.startsWith(
                          'ar',
                        ),
                        conversationId: client.conversationId,
                      )
                    : null,
              ),
              routes: [
                GoRoute(
                  path: 'settings',
                  builder: (context, state) =>
                      const NotificationPreferencesPage(),
                ),
              ],
            ),
          if (ExampleConfig.devTools)
            GoRoute(
              path: 'dev',
              builder: (context, state) => HomePage(client: client, auth: auth),
              routes: [
                GoRoute(
                  path: 'embedded',
                  builder: (context, state) => EmbeddedChatPage(client: client),
                ),
                GoRoute(
                  path: 'voice',
                  builder: (context, state) => VoicePage(client: client),
                ),
                GoRoute(
                  path: 'settings',
                  builder: (context, state) =>
                      SettingsPage(client: client, auth: auth),
                ),
                GoRoute(
                  path: 'dynamic-ui',
                  builder: (context, state) =>
                      DynamicUiGalleryPage(client: client),
                ),
              ],
            ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    // App chrome uses the LABEEB theme and follows the SDK's language and
    // the host theme controller, so the whole app switches together (incl.
    // RTL and an assistant theme preview).
    return ListenableBuilder(
      listenable: Listenable.merge([client.uiSettings, ?theme]),
      builder: (context, _) {
        final settings = client.uiSettings.value;
        final locale = NexaLocale.fromTag(settings.languageTag);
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

        return MaterialApp.router(
          title: Labeeb.nameEn,
          onGenerateTitle: (context) =>
              Labeeb.name(Localizations.localeOf(context).languageCode),
          debugShowCheckedModeBanner: false,
          locale: locale,
          supportedLocales: NexaLocale.supported,
          localizationsDelegates: NexaLocale.delegates,
          // LABEEB supplies its own theme; the SDK views inherit it.
          theme: themed(Brightness.light),
          darkTheme: themed(Brightness.dark),
          themeMode:
              t?.themeMode ??
              switch (settings.themeMode) {
                NexaThemeMode.light => ThemeMode.light,
                NexaThemeMode.dark => ThemeMode.dark,
                NexaThemeMode.system => ThemeMode.system,
              },
          routerConfig: _router,
          builder: (context, child) {
            final d = device;
            var app = child ?? const SizedBox.shrink();
            if (CallAudioDebugOverlay.enabled) {
              app = CallAudioDebugOverlay(voice: client.voice, child: app);
            }
            if (desktop case final DesktopAssistant desk) {
              desk.openConversation ??= (id) =>
                  _router.go(id == null ? '/' : '/c/$id');
              app = DesktopIslandHost(
                desktop: desk,
                islandTheme: themed(Brightness.dark),
                child: app,
              );
            }
            if (notifications case final n?) {
              app = NotificationsScope(
                service: n,
                destinations: notificationDestinations,
                child: NotificationOpenerHost(
                  service: n,
                  destinations: notificationDestinations,
                  router: _router,
                  languageTag: settings.languageTag,
                  child: NotificationBannerHost(service: n, child: app),
                ),
              );
            }
            return d == null
                ? app
                : DeviceAssistantLockGate(
                    assistant: d,
                    child: DeviceAssistantPanelHost(assistant: d, child: app),
                  );
          },
        );
      },
    );
  }
}

/// DEVELOPMENT/QA BUILDS ONLY (AMEER mode): forwards SDK diagnostics to the
/// QA recorder and prints them as `[nexa diag]` lines, which
/// `_mirrorAmeerLog` appends to `ameer_qa.log`. SDK diagnostics carry
/// method, path, status, request ids and error codes, never headers, bodies
/// or tokens; network addresses are not requested.
final class _MirroredDiagnostics implements NexaDiagnostics {
  const _MirroredDiagnostics(this.inner);
  final NexaDiagnostics inner;

  @override
  bool get enabled => true;

  @override
  bool get captureContent => false;

  @override
  void record(String event, [Map<String, Object?> data = const {}]) {
    inner.record(event, data);
    String? encoded;
    try {
      encoded = jsonEncode(data, toEncodable: (o) => o.toString());
    } on Object {
      encoded = data.keys.join(',');
    }
    debugPrint('[nexa diag] $event $encoded');
  }
}

final class _PrintLogger implements NexaLogger {
  const _PrintLogger();
  @override
  void log(
    NexaLogLevel level,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) {
    debugPrint(
      '[nexa ${level.name}] $message${error == null ? '' : ' $error'}',
    );
  }
}

void _openMicrophoneSettings() =>
    unawaited(HostPermissionHandler.openSettings());
