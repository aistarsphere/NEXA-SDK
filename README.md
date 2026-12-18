# Star Sphere SDK (Flutter)

Embeddable chat and live-voice SDK for independent Flutter client apps of **Star Sphere Agent**. Any company can
integrate it with its own backend, auth method and branding. It was formerly the "NEXA Flutter SDK". Contracts:
`labeeb.sdk/1` (REST/SSE), `nexa.ui/1` (dynamic UI) and `nexa.voice.v1` (LiveKit voice). Those wire ids keep their
names (ADR 0009).

> **New integration?** Start with the generic example [apps/star_sphere_example](apps/star_sphere_example) (no
> client-specific code) and the sections below.
>
> **Third-party developers:** the step-by-step integration guide (Star Sphere setup, server-side token issuance,
> auth provider, chat, voice, errors, security) is [docs/sdk/FLUTTER_SDK_INTEGRATION_GUIDE.md](docs/sdk/FLUTTER_SDK_INTEGRATION_GUIDE.md).
>
> **AMEER** is the first reference client (its own backend and Google sign-in). It moved out of this repository on
> 2026-12-01 and is now `app/` in the AMEER monorepo (`aistarsphere/ameer`), using these packages as a pinned git dependency. Migrating it:
> [docs/AMEER_MOBILE_HANDOFF.md](docs/AMEER_MOBILE_HANDOFF.md).
>
> **Backend team:** what the SDK expects from the new Client API:
> [docs/STAR_SPHERE_AGENT_BACKEND_HANDOFF.md](docs/STAR_SPHERE_AGENT_BACKEND_HANDOFF.md).

> **Legacy names.** Until 0.2.0 the packages were `nexa_core`, `nexa_ui`, `nexa_realtime`, `nexa_device`,
> `nexa_assistant` and `nexa_sdk`, and the entry types were `Nexa`, `NexaClient`, `NexaConfig` and `NexaAuthProvider`.
> All of them still work as deprecated compatibility shims and aliases. See [MIGRATION.md](MIGRATION.md) and
> [CHANGELOG.md](CHANGELOG.md).

Monorepo (pub workspace):

| Package | Purpose |
|---|---|
| `packages/star_sphere_core` | Pure-Dart contracts: config, auth seam, events, sequencer and reducer, tools, errors, transports, voice state machine, labelled mocks |
| `packages/star_sphere_ui` | Material 3 Expressive theme, Noto Sans / Tajawal, en+ar localisation, chat components |
| `packages/star_sphere_realtime` | LiveKit (WebRTC) voice transport and call-audio plugin; the only package with native media dependencies |
| `packages/star_sphere_device` | Client device tools (location, camera, photo library, files) and their capture UI |
| `packages/star_sphere_assistant` | Android in-call foreground service (keeps a voice call alive in the background) |
| `packages/star_sphere_sdk` | Public API (`StarSphere`, `StarSphereClient`), session, chat engine (SSE and long-poll), headless chat, voice controller, conversations, chat and voice views |
| `packages/nexa_*` | **Deprecated** re-export shims of the packages above (old import paths keep working) |
| `apps/star_sphere_example` | **Generic example**: minimal host for any company (config, credential provider, managed and headless chat, voice, conversations, sign-out, user switch); offline demo mode |
| `tools/nexa_reference_gateway` | **Development infrastructure, not a backend.** Local gateway with scripted replies |
| `tools/legacy_consumer` | Test tooling: a host written against the pre-rename names, kept compiling by the shims |

```bash
./tool/bootstrap.sh   # flutter pub get (workspace)
./tool/gen.sh         # freezed / json / retrofit / injectable / gen-l10n
./tool/check.sh       # format + analyze + all tests (incl. SDK ↔ reference-gateway contract tests)
make gateway          # run the reference gateway on 127.0.0.1:8080
cd apps/star_sphere_example && flutter run         # the generic example
make e2e              # on-device journey of an app: NEXA_E2E_APP=<app folder> tool/e2e.sh [device-id] [test-file]
```

Example app switches: `--dart-define=NEXA_GATEWAY_URL=http://127.0.0.1:port` (plain http only to `localhost`,
`127.0.0.0/8`, `::1` or `10.0.2.2` in development; https everywhere else),
`--dart-define=NEXA_USE_MOCK=true` (in-memory mock, no server).

## Depending on the SDK

The packages are not published. Depend on one package from git, pinned to a commit. Its sibling packages come
with it, because the SDK packages refer to each other by relative path:

```yaml
dependencies:
  star_sphere_sdk:
    git:
      url: <this repository>
      ref: <commit>
      path: packages/star_sphere_sdk
```

A path dependency on a checkout works the same way (`path: ../star-sphere-sdk/packages/star_sphere_sdk`).
Existing pubspecs that point at `packages/nexa_sdk` (and `dependency_overrides` for the other `nexa_*` paths) keep
resolving through the shims.

## Platforms and native setup

| | Supported | Notes |
|---|---|---|
| Android | minSdk 24, compileSdk per Flutter | `INTERNET`, `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS`, `BLUETOOTH_CONNECT` (+ `BLUETOOTH` maxSdk 30) for voice. Device tools: `CAMERA`, `ACCESS_FINE_LOCATION`/`ACCESS_COARSE_LOCATION`, and a `<queries>` entry for `https` VIEW intents (maps/browser). |
| iOS | 13.0 minimum for the SDK plugins (both example apps target 15.0) | `NSMicrophoneUsageDescription`; for device tools `NSCameraUsageDescription`, `NSLocationWhenInUseUsageDescription`, `NSPhotoLibraryUsageDescription`; `UIBackgroundModes: audio` to keep a call alive in the background. |
| Web, desktop | Not supported | The SDK is not offered for web or desktop. The AMEER app keeps a macOS runner as a development / QA target only (not distributed, not built in CI): see the AMEER app's README (`app/README.md` in `aistarsphere/ameer`), "macOS". |

- Flutter >= 3.44, Dart >= 3.12. CI uses Flutter 3.47.7.
- The SDK never asks for OS permissions itself: pass a `NexaPermissionHandler` in `NexaOverrides` (the default denies
  everything, so voice needs one). Device tools are on by default; turn off what you do not ship with
  `NexaClientToolOptions` and leave out its permissions.
- `star_sphere_assistant` (optional, Android only) merges `RECORD_AUDIO`, `FOREGROUND_SERVICE`,
  `FOREGROUND_SERVICE_MICROPHONE` and `POST_NOTIFICATIONS` and one non-exported service: the in-call foreground
  service. The default-assistant role and the wake phrase were removed on 2026-12-01 (MIGRATION.md §8).
- Plain http is accepted only to `localhost`, `127.0.0.0/8`, `::1` and `10.0.2.2` with
  `NexaEnvironment.development`. The bearer token is sent only to the configured gateway (same scheme, host, port,
  under its base path; ids are encoded path segments), and LiveKit URLs must be `wss://`.

## Host integration

The host app owns sign-in. Its **own backend** holds the Star Sphere client key and mints short-lived, user-scoped
session tokens. The SDK never holds a secret and never knows the user's subject.

### Initialise

```dart
// After the user signed in to the host, fetch the first token once: its
// response carries application_id and base_url.
final first = await hostApi.starSphereSessionToken(locale: 'ar');
final client = await StarSphere.initialize(
  config: StarSphereConfig(
    applicationId: first.applicationId,
    gatewayBaseUri: Uri.parse(first.baseUrl),       // https://<host>/nexa/api
    languageTag: 'ar',
    requestedCapabilities: {NexaCapability.textChat, NexaCapability.toolCalling, NexaCapability.liveVoice},
  ),
  auth: HostAuthProvider(hostApi, primed: first),
  history: NexaHistoryOptions(cache: JsonFileHistoryStore(File('$appSupport/star_sphere_history.json'))),
  pendingStore: JsonFilePendingStore(File('$appSupport/star_sphere_pending.json')),
);
```

### Auth provider, renewal, signed-out vs transient

```dart
final class HostAuthProvider implements StarSphereAuthProvider {
  HostAuthProvider(this.api, {SessionTokenResponse? primed}) : _primed = primed;
  final HostApi api;
  SessionTokenResponse? _primed;

  @override
  Future<SessionCredential> fetchSessionCredential() async {
    final r = _primed ?? await api.starSphereSessionToken();  // POST /v1/me/star-sphere/session-token
    _primed = null;
    return SessionCredential(token: r.token, expiresAt: r.expiresAt, scopes: r.scopes.toSet());
  }
}
// Inside api.starSphereSessionToken():
//   401 not_authenticated / session_expired -> refresh the host session once, retry;
//     still 401                         -> throw const StarSphereSignedOutException('session_expired');
//   403 account_disabled / subject_blocked -> throw StarSphereSignedOutException(code);
//   anything else (503, timeout, offline)  -> throw it as is: the SDK treats it as transient.
```

- **Renewal.** The SDK asks for a new credential before expiry: inside the last `min(30 s, lifetime/4)`, before any
  request. After a gateway `401` it refreshes once and retries. Concurrent requests share one fetch. Tokens are
  opaque: no prefix or length checks, and they are never logged.
- **Transient failure** (any exception except the one below). The SDK retries after 1 s and 3 s
  (`NexaOverrides.authRetryDelays`). If that fails it surfaces
  `AuthenticationException(retryable: true)`, and an open chat keeps reconnecting with back-off.
- **Server-ended session.** When the platform ends a session with `server_ended` (subject revoke, account
  disable), the SDK asks the provider once right away, so a signed-out user is noticed at once.
- **Signed out** (`StarSphereSignedOutException`). No retry. The SDK stops renewing: no provider call until
  `resumeAuthentication()`. It closes the chat session and voice call and sets
  `client.authState.value == StarSphereAuthState.signedOut`. Requests fail with
  `AuthenticationException(signedOut: true)`.

```dart
client.authState.addListener(() {
  if (client.authState.value == StarSphereAuthState.signedOut) router.go('/login');
});
```

### Sign-out and account switch (shared devices)

```dart
await client.signOut();          // FIRST: closes chat and voice, drops credentials, clears cached conversation data
await hostApi.logout();          // then the host's own logout (revokes the minted tokens)
// account switch: after the next user signed in
client.resumeAuthentication();   // or: await client.dispose(); then StarSphere.initialize(...) again
```

`signOut()` ends the voice call and chat session (best effort, bounded). It drops every credential and forgets the
current conversation. It clears media, tool calls and surfaces in memory, and on the device the history cache store,
the pending tool-call store and captured or attached media files. It rethrows the first error if clearing on-device
data failed. The anonymous installation id is app-scoped, not user data, and is kept.

The stores passed to `initialize` are fixed for the client's lifetime. Use device-wide stores (as above), which
`signOut()` empties. If you use per-account stores (`JsonFileHistoryStore.forAccount`), switch accounts with
`dispose()` and a new `initialize` instead of `resumeAuthentication()`.

### Chat: managed or headless

```dart
// Managed UI
await client.openChat(context);                        // full screen
final view = client.chatView(onVoice: openCall);       // embed in your layout
final assistant = client.assistantView(brand: brand);  // header + chat + live voice

// Headless (same engine: SSE with automatic long-poll fallback, reconnect, idempotent retry)
final chat = client.createChat();
chat.states.listen((s) => render(s.conversation.messages, s.connection, s.error));
chat.send('Hello');
chat.stop();                     // cancel the reply being generated
chat.retry(failedClientMessageId);
await chat.close();
```

### Conversations (server-owned, per user, across devices)

```dart
final page = await client.listConversations(limit: 20);              // newest activity first
final older = await client.listConversations(cursor: page.nextCursor);
final msgs = await client.conversationMessages(page.items.first.id); // chronological; msgs.nextBefore pages back
await client.resumeConversation(page.items.first.id); // next session attaches (conversation_id on create)
final chat = client.createChat();                      // shows earlier messages, continues the conversation
await client.newConversation();                        // next session starts a new one
```

### Dynamic interactions (reviews, forms, cards; opt-in)

```dart
StarSphereConfig(..., interactions: StarSphereInteractionsConfig.all); // default: off
// client.chatView() renders them at their tool call's place. Own layout:
StarSphereInteractionList(controller: client.interactions, onOpenUrl: open);
```

Widgets, theming, voice behaviour and security rules: [docs/sdk/DYNAMIC_INTERACTIONS.md](docs/sdk/DYNAMIC_INTERACTIONS.md).

### Voice (LiveKit, `nexa.voice.v1`)

```dart
final voice = client.voice;                 // needs NexaCapability.liveVoice, scope voice:session, mic permission handler
voice.state.addListener(() => render(voice.state.value.phase, voice.state.value.transcript));
await voice.start();                        // joins the current conversation
await voice.setMuted(muted: true);
await voice.end();
final capsule = client.voiceView();         // managed Live Voice Capsule
```

## Testing your integration

`package:star_sphere_sdk/testing.dart` exports in-memory mocks (`MockChatTransport`, `MockRealtimeVoiceTransport`,
`MockVoiceProvisioner`, `MockAuthProvider`). Pass them through `NexaOverrides` in tests and demos only; the SDK logs
a warning when an override is active outside `NexaEnvironment.development`. The generic example's offline mode uses
them.

## Limitations

- The packages are not on pub.dev; depend on the repository by git commit (above).
- `star_sphere_sdk` depends on `star_sphere_device` (camera, location, file picker, share, url_launcher, record)
  and `star_sphere_realtime` (LiveKit/WebRTC) and `audioplayers`. Every host links those native plugins even when it
  turns the features off.
- UI languages: `en` and `ar`.
- The SDK's own types still use the `Nexa*` prefix for most classes (`NexaVoiceController`, `NexaException`);
  `Labeeb*` names are deprecated aliases (see [MIGRATION.md](MIGRATION.md)).
- Features that the deployed (older) production gateway lacks are not SDK defects; see the backend handoff.

## Status

- Implemented: session lifecycle, streaming replies (SSE, long-poll, automatic fallback), stop, retry with
  idempotency, reconnect with back-off, auth renewal, signed-out and transient auth failures, `signOut()`,
  conversations (list, history, resume), headless chat, tool calls, dynamic UI, en/ar and RTL, live voice over
  LiveKit.
- Validated against: the local reference gateway (`packages/star_sphere_sdk/test/integration`). The Star Sphere
  Agent integration harness (platform repository `integration/flutter-sdk`) is run by the platform team.
- Readiness audit: [docs/star-sphere-sdk-readiness.md](docs/star-sphere-sdk-readiness.md).
- Built here (2026-11-28, Flutter 3.47.7): Android debug APK and iOS `--no-codesign --debug` for both example apps.
  Not verified here: release signing, real-device acceptance.

Read `.ai/flutter-architecture.md` and `.ai/assumptions-and-blockers.md` before contributing; decisions are in
`docs/adr/`.
