# AMEER mobile handoff: migrating the AMEER app to the Star Sphere SDK

For the agent or engineer migrating the AMEER Flutter app, which lives in a separate repository. Everything here
is what the SDK and the AMEER backend implement. Values in `<angle brackets>` are placeholders; no secret belongs
in the app or in this file.

## 1. What to depend on

| | |
|---|---|
| Repository | `https://github.com/aistarsphere/NEXA-SDK.git` |
| Branch | `feature/star-sphere-sdk` |
| Commit | `578135a` (full SHA in the YAML below; pin this exact commit). Verified there on 2026-11-28 against the Star Sphere Agent platform: `integration/flutter-sdk` 19/19 and the AMEER end-to-end acceptance (real SDK → AMEER Backend → platform, Python and Go) all steps passed; includes the security fixes (https outside loopback development; same-origin voice token-refresh path). Later commits on the branch only edit this file. |
| Packages the app depends on directly | `star_sphere_sdk` (re-exports `star_sphere_core` and the public parts of `star_sphere_ui`, `star_sphere_device` and `star_sphere_realtime`). Add `star_sphere_assistant` only if the app uses the Android in-call foreground service (the default-assistant role and wake phrase were removed on 2026-12-01). Add `star_sphere_core` only if the app imports `package:star_sphere_core/...` itself (for example `testing.dart` in tests). |
| Tested with | Flutter 3.47.7 (Dart 3.12), `tool/check.sh` green; SDK constraint `sdk: ^3.12.0`, `flutter: ">=3.44.0"` |

```yaml
dependencies:
  star_sphere_sdk:
    git:
      url: https://github.com/aistarsphere/NEXA-SDK.git
      ref: 578135a57e4e516ab6b2046e6d84850271b281d2
      path: packages/star_sphere_sdk
  star_sphere_assistant:            # only if the app uses it
    git:
      url: https://github.com/aistarsphere/NEXA-SDK.git
      ref: 578135a57e4e516ab6b2046e6d84850271b281d2
      path: packages/star_sphere_assistant
```

**No `dependency_overrides` are needed**, on macOS or anywhere else. The `star_sphere_*` packages refer to each
other by relative path, which pub resolves inside the same git repository and commit. This was verified with one
git dependency outside the workspace. Remove any old overrides for `nexa_core`, `nexa_ui`, `nexa_realtime` and
`nexa_device`. Use the same `ref` for every SDK package.

> The repository is still named `NEXA-SDK` on GitHub and the internal, unpublished workspace root is still called
> `nexa_workspace`; both are repository housekeeping, not the SDK's identity. The packages are `star_sphere_*`.

## 2. Migrating from the legacy NEXA SDK

Full guide: [MIGRATION.md](../MIGRATION.md). The old `packages/nexa_*` paths and names still compile, so do it in
one pass:

1. **pubspec.** Replace the `nexa_*` dependencies and overrides with the block above.
2. **Imports.** `package:nexa_sdk/nexa_sdk.dart` → `package:star_sphere_sdk/star_sphere_sdk.dart`. Likewise for
   `nexa_core` → `star_sphere_core` and `nexa_assistant` → `star_sphere_assistant`, and for
   `nexa_ui/l10n/generated/...` → `star_sphere_ui/l10n/generated/...`. Deep `src/` imports are not shimmed.
3. **Types.** `Nexa` → `StarSphere`, `NexaClient` → `StarSphereClient`, `NexaConfig` → `StarSphereConfig`,
   `NexaAuthProvider` → `StarSphereAuthProvider`. Every other `Nexa*` name is unchanged: `NexaCapability`,
   `NexaEnvironment`, `NexaException`, `NexaVoiceController`, `NexaHistoryOptions`, `NexaPermissionHandler`,
   `NexaBrand`, …
4. **Fonts.** Change any `package: 'nexa_ui'` in a `TextStyle` or brand constant to `'star_sphere_ui'`, or use
   `NexaTypography.package`. Otherwise the Arabic font silently falls back to the default.
5. **Android.** The plugin Gradle projects are `:star_sphere_assistant` and `:star_sphere_realtime`. Update scripts
   that name `:nexa_assistant`. Namespaces `com.nexa.*`, plugin classes and channel names did not change.
6. **iOS.** The pod is now `star_sphere_realtime`. Run `pod install` (or let SwiftPM re-resolve) once.
7. **Analyzer.** Leftover old names give `deprecated_member_use` infos, which fail `flutter analyze` by default.
   Finish steps 2 and 3, then `flutter analyze` should be clean.
8. **Auth behaviour.** A provider exception other than `StarSphereSignedOutException` is now retried (1 s, 3 s)
   before it surfaces as `AuthenticationException(retryable: true)`.

## 3. Architecture

```
AMEER app ──(Bearer AMEER access token)──► AMEER Backend: Google sign-in, device session, account,
    │                                       Star Sphere token minting, AMEER business APIs
    └──(Star Sphere SDK, Bearer nxs_ token)──► Star Sphere Agent: chat, voice, conversations, AI tools
```

- The app never holds the Star Sphere client key (`ssak_…`). Only AMEER Backend has it.
- The SDK receives short-lived, user-scoped session tokens that AMEER mints for the signed-in user. Treat them as
  opaque: no prefix or length checks, never logged.
- The user's Star Sphere **subject** is chosen by AMEER Backend and is never sent to the app. The SDK does not know
  it. The same AMEER user sees the same conversations on every device; another user sees none of them.
- Business screens read from AMEER Backend only, never from Star Sphere.

## 4. AMEER Backend API (v1) as implemented

Every error is `{"error": {"code", "message", "retryable"}}`. Base URL: `<AMEER_BASE_URL>`.

| Method and path | Auth | Request | Response |
|---|---|---|---|
| `POST /v1/auth/google` | none | `{"id_token": "<Google ID token>"}` | `200 {"access_token", "token_type": "Bearer", "expires_in", "refresh_token", "refresh_expires_in", "user": {"id", "display_name", "email", "picture"}}` |
| `POST /v1/auth/refresh` | none | `{"refresh_token"}` | `200`, same shape; the refresh token is rotated |
| `POST /v1/auth/logout` | Bearer access | `{}` | `204`. Revokes this device session and the Star Sphere tokens minted for it. Accepts an expired but genuine access token; idempotent. |
| `GET /v1/me` | Bearer access | — | `200 {"id", "display_name", "email", "picture", "locale", "tz"}` |
| `POST /v1/me/star-sphere/session-token` | Bearer access | `{"locale"?: "ar-IQ", "tz"?: "Asia/Baghdad"}` | `200 {"token", "expires_at" (RFC 3339 UTC), "scopes": [...], "application_id", "base_url"}` |

Tokens: the access token lasts 15 min. The refresh token is opaque (`amr_…`), lasts 30 days (sliding) and is
rotated on every refresh. Keep both in secure storage (Keychain or Android Keystore-backed storage).

| Where | Code | What the app does |
|---|---|---|
| any Bearer route | `401 not_authenticated` / `401 session_expired` | Call `POST /v1/auth/refresh` **once**, then retry. If refresh answers `401`/`403`, the user is **signed out**. |
| any Bearer route, refresh, sign-in | `403 account_disabled` | **Signed out / blocked.** Do not retry. |
| `/v1/me/star-sphere/session-token` | `403 subject_blocked` | **Signed out / blocked** (`StarSphereSignedOutException`). |
| `/v1/me/star-sphere/session-token` | `503 star_sphere_unavailable` (retryable) | **Transient.** Throw anything other than the signed-out exception; the SDK retries. |
| `/v1/auth/refresh` | `429 rate_limited` (retryable, `Retry-After`) | **Transient, NOT a sign-out.** Retry later with the same refresh token. |
| `/v1/auth/refresh` | `5xx` | Transient; retry later with the same refresh token. |
| `/v1/auth/google` | `401 invalid_id_token` | Sign-in failed: show the login screen again. |
| `/v1/auth/google` | `429 rate_limited`, `503 google_unavailable` (retryable) | Retry later. |
| any route | `400 invalid_request`, `404 not_found`, `503 not_configured` | App bug or deployment not configured; report it, no retry loop. |

- **Refresh grace (30 s).** If a refresh response was lost, retry with the **same** refresh token within 30 s: AMEER
  returns the same new pair. Later, or after the new token was used, it is treated as token reuse, and the whole
  device session is revoked (the next refresh gets `401 session_expired`, meaning signed out).
- **Locale/tz.** Send `locale`/`tz` if you have them. A malformed or unsupported value never fails the token
  request: AMEER falls back to the stored value, then to its defaults.
- **Logout order.** Call the SDK's `signOut()` **first**, then `POST /v1/auth/logout`. Logout revokes the minted
  tokens, and the SDK needs a live token to close its server sessions cleanly.

## 5. Implemented SDK API

### Sign-in and the host provider

The reference below has been verified end to end (SDK → AMEER → Star Sphere). It is adapted from the platform's
`integration/ameer-e2e/ameer_e2e_test.dart`. `AmeerApi` stands for the app's own HTTP client to AMEER Backend.

```dart
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// One AMEER device session (after Google sign-in: POST /v1/auth/google).
final class AmeerLogin {
  AmeerLogin(Map<String, Object?> b)
    : userId = (b['user']! as Map)['id']! as String,
      access = b['access_token']! as String,
      refresh = b['refresh_token']! as String;
  final String userId;
  String access;   // persist both in secure storage
  String refresh;
}

/// The app's StarSphereAuthProvider: AMEER mints the Star Sphere token.
final class AmeerAuthProvider implements StarSphereAuthProvider {
  AmeerAuthProvider(this.api, this.login);
  final AmeerApi api;
  final AmeerLogin login;

  SessionCredential? _first;
  late Map<String, Object?> firstBody;   // application_id, base_url

  /// Call once before StarSphere.initialize: AMEER also says which application
  /// and base URL the SDK uses. Its credential is handed to the SDK first.
  Future<void> prefetch() async {
    final (c, body) = await _mintOrThrow();
    _first = c;
    firstBody = body;
  }

  @override
  Future<SessionCredential> fetchSessionCredential() async {
    final first = _first;
    _first = null;
    if (first != null && !first.expiresWithin(const Duration(minutes: 1))) return first;
    return (await _mintOrThrow()).$1;
  }

  Future<(SessionCredential, Map<String, Object?>)> _mintOrThrow() async {
    Future<AmeerResponse> mint() => api.post('/v1/me/star-sphere/session-token',
        bearer: login.access, body: {'locale': 'ar-IQ', 'tz': 'Asia/Baghdad'});
    var r = await mint();
    if (r.status == 401) {                                   // access token expired or revoked
      final rr = await api.post('/v1/auth/refresh', body: {'refresh_token': login.refresh});
      if (rr.status == 401 || rr.status == 403) throw StarSphereSignedOutException(rr.code);
      if (rr.status != 200) throw StateError('AMEER refresh transient: ${rr.status}'); // 429, 5xx
      login
        ..access = rr.json['access_token']! as String
        ..refresh = rr.json['refresh_token']! as String;     // persist the rotated pair
      r = await mint();
      if (r.status == 401) throw StarSphereSignedOutException(r.code);
    }
    if (r.status == 403) throw StarSphereSignedOutException(r.code); // account_disabled, subject_blocked
    if (r.status != 200) throw StateError('AMEER session-token transient: ${r.status} ${r.code}');
    final b = r.json;
    return (
      SessionCredential(
        token: b['token']! as String,
        expiresAt: DateTime.parse(b['expires_at']! as String),
        scopes: Set<String>.from(b['scopes']! as List),
      ),
      b,
    );
  }
}
```

### Initialisation

`applicationId` and `gatewayBaseUri` come from AMEER's session-token response; the app has no Star Sphere
configuration of its own.

```dart
final auth = AmeerAuthProvider(api, login);
await auth.prefetch();
final client = await StarSphere.initialize(
  config: StarSphereConfig(
    applicationId: auth.firstBody['application_id']! as String,
    gatewayBaseUri: Uri.parse(auth.firstBody['base_url']! as String), // https://<host>/nexa/api
    environment: NexaEnvironment.production,  // development only for http on loopback/emulator
    languageTag: 'ar',                        // 'ar' or 'en'
    requestedCapabilities: const {
      NexaCapability.textChat,
      NexaCapability.toolCalling,
      NexaCapability.richResults,
      NexaCapability.liveVoice,               // for voice
    },
  ),
  auth: auth,
  overrides: const NexaOverrides(permissionHandler: AppPermissionHandler()), // needed for voice
  installationStore: FileInstallationIdStore(File('$support/star_sphere_installation_id')),
  history: NexaHistoryOptions(cache: JsonFileHistoryStore(File('$support/star_sphere_history.json'))),
  pendingStore: JsonFilePendingStore(File('$support/star_sphere_pending.json')),
);
```

- **One client per process.** `StarSphere.initialize` throws `ConfigurationException` if called again before
  `client.dispose()`. `StarSphere.instance` returns the live client.
- `$support` is the app's private support directory (for example `getApplicationSupportDirectory()`). Use
  device-wide file names as above: `signOut()` empties them.

### Renewal and auth state

- The SDK calls `fetchSessionCredential()` before expiry: inside the last `min(30 s, lifetime/4)`, before any
  request. After a gateway `401` it refreshes once and retries. Concurrent requests share one fetch.
- When the platform ends a session with `server_ended` (subject revoke or account disable), the SDK immediately
  asks the provider once. A signed-out answer switches the state at once.
- `StarSphereSignedOutException`: no retry, no further provider calls, chat and voice closed,
  `authState = signedOut`. Requests fail with `AuthenticationException(signedOut: true)`.
- Any other exception is transient: retried after 1 s and 3 s, then `AuthenticationException(retryable: true)`.
  An open chat keeps reconnecting with back-off.

```dart
client.authState.addListener(() {
  if (client.authState.value == StarSphereAuthState.signedOut) {
    unawaited(signOutEverywhere());          // see below, then show the login screen
  }
});
```

### Sign-out, account switch

```dart
Future<void> signOutEverywhere() async {
  await client.signOut();                    // FIRST: closes chat and voice, drops credentials, clears cached conversation data
  await api.post('/v1/auth/logout', bearer: login.access, body: const {}); // then AMEER (204, also with an expired access token)
  await secureStorage.deleteAll();           // the app's own AMEER tokens
}

// Account switch, same process:
await signOutEverywhere();
// ... user B signs in (POST /v1/auth/google) ...
// Option A (same AMEER deployment, device-wide stores as above):
client.resumeAuthentication();               // the provider must now use user B's AmeerLogin
// Option B (always safe, also for per-account stores or a new provider object):
await client.dispose();
final authB = AmeerAuthProvider(api, loginB);
await authB.prefetch();
client = await StarSphere.initialize(/* as above, auth: authB */);
```

The provider object is fixed at `initialize`. Option A only works if that object reads the current login. Option B
(dispose and re-initialise) is the simplest for an account switch.

`signOut()` clears the following on the device: the history cache, pending tool calls, captured and attached media
(`nexa_media/`), and the current conversation. The anonymous installation id is kept; it is app-scoped, not user
data. If clearing on-device data fails, `signOut()` rethrows after running every step.

### Chat

```dart
// Managed UI (unchanged look)
final assistant = client.assistantView(
  brand: const NexaBrand(name: 'AMEER', localizedNames: {'ar': 'أمير'}),
  onOpenSettings: openSettings,
);
await client.openChat(context);              // or client.chatView(...) inside your layout

// Headless
final chat = client.createChat();            // starts at once; SSE, automatic long-poll fallback, reconnect
final sub = chat.states.listen((s) => render(s.conversation.messages, s.connection, s.error));
chat.send('مرحبا');                           // ignored while !chat.state.canSend
chat.stop();                                 // cancel the reply being generated
chat.retry(failed.clientMessageId!);         // failed message, same idempotency key
chat.loadOlder();                            // older page of a resumed conversation
await sub.cancel();
await chat.close();
```

### Conversations (server-owned, the same on every device of the user)

```dart
final page = await client.listConversations(limit: 20);     // newest activity first
final next = await client.listConversations(cursor: page.nextCursor);
final c = page.items.first;                                 // c.id, c.title, c.kind, c.messageCount, c.lastMessageAt
final history = await client.conversationMessages(c.id);    // chronological; history.nextBefore for older pages
await client.resumeConversation(c.id);                      // the next session attaches (conversation_id on create)
final chat = client.createChat();                           // shows earlier messages, continues the conversation
await client.newConversation();                             // the next session starts a new conversation
```

The managed list page is `NexaConversationListPage`; with `history:` set, `client.history` drives it.

### Voice (LiveKit, contract `nexa.voice.v1`)

```dart
final voice = client.voice;                        // needs NexaCapability.liveVoice and the voice:session scope (AMEER mints it)
voice.state.addListener(() {
  final s = voice.state.value;                     // s.phase, s.muted, s.transcript, s.error, s.endReason
});
await voice.start();                               // asks the permission handler for the microphone; joins the current conversation
await voice.setMuted(muted: true);
await voice.end();
final capsule = client.voiceView();                // managed Live Voice Capsule
```

The SDK never calls OS permission APIs itself. Implement `NexaPermissionHandler` and pass it in
`NexaOverrides.permissionHandler`. The repository example is `apps/ameer-assistance-app/lib/host_permission_handler.dart`,
built on `permission_handler`.

Native configuration (from `docs/voice/flutter-voice-sdk.md`):
- **Android:** `INTERNET`, `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS`, `BLUETOOTH_CONNECT` (and `BLUETOOTH` with
  `maxSdkVersion="30"`). Add `CAMERA` and location permissions only if the device tools stay enabled.
- **iOS:** `NSMicrophoneUsageDescription`; `UIBackgroundModes` with `audio` if calls must survive backgrounding;
  deployment target ≥ 15. Add camera, photo and location usage strings if the device tools stay enabled.
- LiveKit URLs come from the platform: `wss://` in production; `ws://` only with `NexaEnvironment.development`.

## 6. Google Sign-In setup (no secret values)

Create three OAuth clients in AMEER's Google Cloud project:

| Client | Configuration |
|---|---|
| **Web (server)** | `<WEB_CLIENT_ID>`. This is the ID-token audience AMEER verifies. No secret is used by the app. |
| **Android** | Type Android, package name `<applicationId>`, SHA-1 of **each** signing key (debug, upload, Play app signing). |
| **iOS** | Type iOS, bundle id `<bundle id>` → `<IOS_CLIENT_ID>`. |

- **Android:** request the ID token with `serverClientId: '<WEB_CLIENT_ID>'` (google_sign_in). The token's `aud` is
  then the web client ID; the Android client ID appears only as `azp`.
- **iOS:** in `Info.plist` set `GIDClientID` = `<IOS_CLIENT_ID>` and `GIDServerClientID` = `<WEB_CLIENT_ID>`, so
  `aud` is the web client ID as on Android. Add a URL scheme with the **reversed** iOS client ID
  (`com.googleusercontent.apps.<…>`).
- **AMEER Backend:** `AMEER_GOOGLE_CLIENT_IDS` must list all three (web, Android, iOS) client IDs. This is set by the
  owner on the deployment.
- Send the Google **ID token** (not the access token) to `POST /v1/auth/google`.

## 7. Environments

| Setting | Development | Production |
|---|---|---|
| AMEER base URL | `http://10.0.2.2:<port>` (Android emulator to host loopback), `http://127.0.0.1:<port>` (iOS simulator) | `https://<ameer host>` |
| Star Sphere base URL | from the token response (`base_url`) | from the token response (`https://<host>/nexa/api`) |
| `StarSphereConfig.environment` | `NexaEnvironment.development` | `NexaEnvironment.production` |
| Android cleartext | `android:usesCleartextTraffic="true"` in the **debug/profile** manifests only | `false` (main manifest) |
| iOS ATS | an `NSAppTransportSecurity` exception for the development host, Debug only | no exception |

Pass the AMEER base URL per build, for example `--dart-define=AMEER_BASE_URL=...`.

**The SDK enforces https for the Star Sphere `base_url`, in every environment.** Plain `http` is accepted only for
`localhost`, `127.0.0.0/8`, `::1` and `10.0.2.2` (the Android emulator's alias of the host machine), and only with
`NexaEnvironment.development`. Anything else makes `StarSphere.initialize` throw `ConfigurationException`, including
a LAN address such as `http://192.168.x.y` or `http` with `staging`. So in development:
- AMEER's `STARSPHERE_SDK_BASE_URL` must be reachable as one of those hosts from the device. Use `10.0.2.2` for the
  Android emulator and `127.0.0.1` for the iOS simulator.
- On a physical Android phone, use `adb reverse tcp:<port> tcp:<port>` and `http://127.0.0.1:<port>`, or an https
  development host.

The SDK also refuses a server-supplied voice `token_refresh_path` that is not a relative path under the gateway (no
scheme, host or `..`). It sends no request and fails with a non-retryable `ContractViolationException`.

## 8. Limitations and requirements found in verification

- **First native build happens on macOS.** The renamed packages were verified with `flutter analyze`, every package's
  Dart/Flutter tests, the platform integration test and the AMEER end-to-end test, but NOT built natively: the
  backend host has no Android toolchain and cannot build iOS. On the first `flutter build apk` / `flutter build ios`
  check the renamed native packaging: Android Gradle project names (`:star_sphere_assistant`, `:star_sphere_realtime`;
  plugin namespaces stay `com.nexa.*`), the iOS pod / SwiftPM package `star_sphere_realtime`, and that plugin
  registration still finds the frozen channel names (`nexa_assistant/methods`, `nexa_realtime/call_audio`).
  Report any native build error against this commit.
- Verified against BOTH the migrated Star Sphere Agent and the current production platform code (`31b2c06`):
  `integration/flutter-sdk` 19/19 on each, so the app works against the production gateway the live AMEER backend
  uses today.
- One SDK client per process: `StarSphere.initialize` throws on a second call until `dispose()`.
- https is required for every non-loopback Star Sphere host, whatever the environment flag (section 7).
- The AMEER Backend repository is local to the backend host (no remote). The app integrates against its deployed
  URL (see the AMEER backend's own `docs/mobile-google-sign-in-handoff.md` for the live base URL and Google client
  IDs; that document still names SDK commit `d86db4d` — use the commit pinned HERE).
- AMEER's password login `POST /auth/login` is **development only**: not routed with `AMEER_ENV=production`. Do not
  ship UI for it.
- AMEER rate limits on `/v1/auth/google` and `/v1/auth/refresh`: 60/min per client IP, 10/min per account (defaults).
  Users behind carrier NAT share an IP. `429` is never a sign-out.
- Organisation active-token cap on the platform (default 200): each signed-in device holds about one live token.
  The owner sizes it for expected concurrent devices.
- Not supported yet: the `hostActions` capability (`host_action` event) and BCP-47 `locale` in the SDK (it sends
  `language_tag` `ar`/`en`; AMEER passes `locale`/`tz` in the token).
- Voice needs a deployed LiveKit; it was not exercised end to end in this verification.
