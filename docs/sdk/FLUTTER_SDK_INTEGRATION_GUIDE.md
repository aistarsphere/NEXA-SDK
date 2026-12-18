# Star Sphere Flutter SDK: integration guide

For developers adding the Star Sphere assistant (chat, live voice, tools and reviews) to their own Flutter app.
It covers the app and the small piece of backend you need. SDK version **0.2.0**.

You will need:

- an organization and an application in Star Sphere (section 2),
- a backend you control. It signs your users in and issues Star Sphere tokens for them (section 4),
- a Flutter app on Android or iOS.

The SDK never holds a secret. Your backend keeps the Star Sphere client key. The app only gets short-lived,
per-user tokens from your backend.

Contents:

1. [Install and initialize](#1-install-and-initialize)
2. [Organization and application setup in Star Sphere](#2-organization-and-application-setup-in-star-sphere)
3. [Application ID vs client key vs SDK access token](#3-application-id-vs-client-key-vs-sdk-access-token)
4. [Secure server-side token issuance](#4-secure-server-side-token-issuance)
5. [Passing identity and tokens to the SDK](#5-passing-identity-and-tokens-to-the-sdk)
6. [Chat and voice setup](#6-chat-and-voice-setup)
7. [Dynamic Interactions and capability negotiation](#7-dynamic-interactions-and-capability-negotiation)
8. [Token refresh, expiry, restoration and error handling](#8-token-refresh-expiry-restoration-and-error-handling)
9. [Security requirements](#9-security-requirements)
10. [Minimal working example](#10-minimal-working-example)
11. [Troubleshooting](#11-troubleshooting)
12. [Supported versions and compatibility](#12-supported-versions-and-compatibility)
- [Appendix: where each fact comes from](#appendix-where-each-fact-comes-from)

---

## 1. Install and initialize

### 1.1 Add the dependency

The packages are **not on pub.dev**. Depend on the SDK from git. Pin `ref` to a release tag or a commit; the tag is
chosen at release time. Do not track a branch.

```yaml
# pubspec.yaml of your app
environment:
  sdk: ^3.12.0
  flutter: ">=3.44.0"

dependencies:
  flutter:
    sdk: flutter
  star_sphere_sdk:
    git:
      url: https://github.com/aistarsphere/NEXA-SDK
      ref: <release tag or commit>   # chosen at release time; never a branch
      path: packages/star_sphere_sdk
```

You only list `star_sphere_sdk`. Its sibling packages (`star_sphere_core`, `star_sphere_ui`, `star_sphere_realtime`,
`star_sphere_device`) come from the same checkout, because they refer to each other by relative path. Import one
library:

```dart
import 'package:star_sphere_sdk/star_sphere_sdk.dart';
```

The `nexa_*` packages and the `Nexa`/`NexaClient`/`NexaConfig`/`NexaAuthProvider` names are deprecated
compatibility shims. Don't use them in new code. Many current types still carry the `Nexa` prefix
(`NexaCapability`, `NexaEnvironment`, `NexaVoiceController`, `NexaException`, ...). Those are current names, not
deprecated ones.

### 1.2 Native setup

| | What to add |
|---|---|
| Android | `minSdk` 24 or higher (Flutter's default is 24). Permissions: `INTERNET`, and for voice `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS`, `BLUETOOTH_CONNECT` (+ `BLUETOOTH` with `android:maxSdkVersion="30"`). For the device tools you keep: `CAMERA`, `ACCESS_FINE_LOCATION` / `ACCESS_COARSE_LOCATION`, and a `<queries>` entry for `https` `VIEW` intents (maps, browser). |
| iOS | Deployment target 13.0 or higher; the example apps use 15.0. `NSMicrophoneUsageDescription` for voice. `NSCameraUsageDescription`, `NSLocationWhenInUseUsageDescription` and `NSPhotoLibraryUsageDescription` for the device tools you keep. `UIBackgroundModes` = `audio` to keep a call alive in the background. |

`apps/star_sphere_example/android/app/src/main/AndroidManifest.xml` and `apps/star_sphere_example/ios/Runner/Info.plist`
are working references.

The SDK never asks for OS permissions itself. Give it a `NexaPermissionHandler`. The default handler denies
everything, so voice will not start without one. Example with the `permission_handler` package:

```dart
import 'package:permission_handler/permission_handler.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// The SDK never asks for OS permissions itself; your app decides how.
final class AppPermissionHandler implements NexaPermissionHandler {
  const AppPermissionHandler();

  @override
  Future<bool> request(NexaPermission permission) async {
    final p = switch (permission) {
      NexaPermission.microphone => Permission.microphone,
      NexaPermission.camera => Permission.camera,
      NexaPermission.location => Permission.locationWhenInUse,
      NexaPermission.notifications => Permission.notification,
      NexaPermission.bluetooth => Permission.bluetoothConnect,
    };
    return (await p.request()).isGranted;
  }
}
```

### 1.3 Initialize

Call `StarSphere.initialize` once, after **your** user has signed in. It returns a `StarSphereClient`.

```dart
final client = await StarSphere.initialize(
  config: StarSphereConfig(
    applicationId: first.applicationId,        // from your backend (section 5)
    gatewayBaseUri: first.baseUrl,             // from your backend (section 5)
    languageTag: 'en',                         // 'en' or 'ar'
    requestedCapabilities: const {
      NexaCapability.textChat,
      NexaCapability.toolCalling,
      NexaCapability.liveVoice,
    },
  ),
  auth: myAuthProvider,                        // your StarSphereAuthProvider (section 5)
  overrides: const NexaOverrides(permissionHandler: AppPermissionHandler()),
);
```

`StarSphere.initialize` parameters:

| Parameter | Required | Purpose |
|---|---|---|
| `config` | yes | `StarSphereConfig` (below) |
| `auth` | yes | Your `StarSphereAuthProvider` |
| `overrides` | no | `NexaOverrides`: `permissionHandler`, `logger`, `diagnostics`, `authRetryDelays`, and test transports |
| `voiceOptions` | no | `NexaVoiceOptions`: live-voice tuning |
| `clientTools` | no | `NexaClientToolOptions`: turn device tools off, add your own |
| `history` | no | `NexaHistoryOptions`: local conversation cache |
| `installationStore` | no | `NexaInstallationIdStore`; the default is in memory (a new id each launch) |
| `host` | no | `NexaHostCapabilities`: what the assistant may control in your app (for example its theme) |
| `pendingStore` | no | `StarSpherePendingStore`: unfinished tool calls survive a restart |
| `sessionStore` | no | `StarSphereSessionStore`: the open chat session survives a restart (section 1.4). Recommended. |

`StarSphereConfig` fields:

| Field | Default | Notes |
|---|---|---|
| `applicationId` | required | Public `app_…` id. Sent as `X-Nexa-App-Id`. |
| `gatewayBaseUri` | required | `https://<platform host>/star-sphere/api` (the older `/nexa/api` prefix also works). The SDK adds `/v1/sdk/...`. Must be `https`. Plain `http` is allowed only to `localhost`, `127.0.0.0/8`, `::1` or `10.0.2.2` with `NexaEnvironment.development`. |
| `environment` | `NexaEnvironment.production` | `development`, `staging` or `production`. Tunes logging. |
| `languageTag` | `'en'` | `en` or `ar`. Change at runtime with `client.setLanguage`. |
| `requestedCapabilities` | `{NexaCapability.textChat}` | What you ask for. The gateway decides what is granted (section 7). |
| `interactions` | `StarSphereInteractionsConfig.off` | Dynamic Interactions opt-in (section 7). |
| `connectTimeout` / `receiveTimeout` | 10 s / 30 s | HTTP timeouts. |
| `eventDelivery` | `NexaEventDelivery.serverSentEvents` | Long-polling for networks that cannot keep a stream open. |
| `eventPollInterval`, `maxReconnectAttempts` | 750 ms, 5 | Reconnect back-off. |
| `clientMetadata` | `{}` | Diagnostics only. A key containing `secret`, `token` or `key` is refused. |

`initialize` validates the config and throws `ConfigurationException` when something is wrong. A second
`initialize` without `dispose()` also throws. Optional on-device persistence:

```dart
import 'dart:io';

import 'package:star_sphere_sdk/star_sphere_sdk.dart';

// `appSupport` is your app's private directory (for example from
// path_provider's getApplicationSupportDirectory()).
Future<StarSphereClient> initWithPersistence(
  StarSphereConfig config,
  StarSphereAuthProvider auth,
  Directory appSupport,
) => StarSphere.initialize(
  config: config,
  auth: auth,
  installationStore: FileInstallationIdStore(
    File('${appSupport.path}/star_sphere_installation_id'),
  ),
  history: NexaHistoryOptions(
    cache: JsonFileHistoryStore(
      File('${appSupport.path}/star_sphere_history.json'),
    ),
  ),
  pendingStore: JsonFilePendingStore(
    File('${appSupport.path}/star_sphere_pending.json'),
  ),
);
```

### 1.4 Session store: the chat session across restarts

The platform allows a user only a few open chat sessions at a time (5 today), and a session nobody ends stays open
until it expires (one hour). Without a session store the SDK keeps the open session in memory only: after a kill, a
crash, a reinstall or a hot restart the next launch opens another one, and a few restarts within the hour end in
`429 rate_limited` on session create. Pass a store and the next launch continues the session it already has.

```dart
final client = await StarSphere.initialize(
  config: config,
  auth: auth,
  // One store per application AND signed-in account.
  sessionStore: JsonFileSessionStore.forAccount(
    appSupport,
    applicationId: config.applicationId,
    accountKey: signedInUserId, // a stable id from your own sign-in
  ),
);
```

- **Keying.** `forAccount` writes `session_<12 hex>_<12 hex>.json` in the directory you give it (hashes of the
  application id and of the account key; neither is readable from the name). The file also names both inside, and a
  file that names another application or account is not read. With an empty account key the store keeps nothing
  and writes no file: a session is never stored where two accounts could share it. Create the client (and its
  stores) per signed-in account, and `signOut()` or `dispose()` the previous client before the next one is made.
- **What is stored.** The session id, its conversation id, its expiry, the last event sequence the chat applied,
  the granted capabilities, and a hash of what the session was created with (language, requested capabilities and
  interaction tokens, declared device tools). No token, no message, nothing the user typed.
- **On the next launch.** The first `startSession()` (or chat or voice start) continues the stored session when it
  is not about to expire (60 s margin), was created with the same inputs, and belongs to the conversation the app
  is about to use. With no conversation chosen, the app continues the stored session's conversation, and the chat
  shows its earlier messages as after `resumeConversation`. `resumeConversation(sameId)` keeps it (before the
  first start, and for the live session of this run: section 6.3);
  `resumeConversation(otherId)`, `newConversation()` and `endSession()` end it on the platform first. If the
  platform no longer has the session, the SDK opens one new session in the same conversation.
- **Cleared by** `endSession()`, the chat's End button, an end reported by the platform, `dispose()` (which ends
  the session, as before) and `signOut()`. After `signOut()` this client object no longer writes to the store (it
  belongs to the account that left); create a new client for the next account. For a sign-out without a client,
  `JsonFileSessionStore.deleteAll(appSupport)` removes the files of every account (the sessions then expire on the
  platform).
- **429 on session create.** The SDK never opens more than one session per process, ends a stored session it does
  not continue, and after a `RateLimitedException` sends no further create until its `retryAfter` is over: until
  then `startSession()`, the chat and voice get the same typed error with the time left.
- **One known window.** If the process dies after the platform created a session and before the SDK stored its
  record, that one session is not remembered. It expires on the platform within the hour.

Your own store: implement `StarSphereSessionStore` (`read`, `write`, `clear`; at most one record) with the same
per-application, per-account keying.

---

## 2. Organization and application setup in Star Sphere

This follows the platform's customer onboarding. The Star Sphere team does 2.1 once per company. You do 2.2 in the
Client Admin Dashboard or through the Client API.

### 2.1 Star Sphere team (once per company)

1. Approve your access request. Your organization is created and its owner invited.
2. Assign a plan. Plans carry the `agent_definitions` and `dynamic_interactions` entitlements. Tool groups (managed
   tools) are granted per organization.
3. Only when your tool backend has no public domain or public IP: create a private or same-host provider connection
   for you.

### 2.2 Your owner or admin

1. **Sign in** (MFA recommended; required for key and secret actions). **Create an application** (Applications →
   New). Note its **Application ID** (`app_…`).
2. **Create a client key** for your backend (Keys & tokens) with the scopes you need:
   - `tokens:mint` (and `tokens:revoke`) to issue and revoke end-user tokens. This is all the SDK needs.
   - `tools:read` / `tools:write` to manage tool providers, `agents:read` / `agents:write` / `agents:publish` for
     agent definitions. `tools:write` and `agents:publish` need owner/admin.

   Store the key **server-side only**. Its format is `ssak_{live|test}_{keyid}_{secret}`.
3. **Optional, your own tools.** Register a tool provider (Tools & Integrations → Custom tool providers, or
   `PUT /v1/client/applications/{app}/tool-providers/{provider_id}`). Rotate its signing secret, install the secret
   in your backend, and test the connection. Then implement the provider per `tool-provider/v1`.
4. **Define the agent** (Applications → Agent editor, or the `agent-definitions` routes): identity, instructions,
   languages, voice, `managed_packs` and your own `tools[]`. Publishing needs `agents:publish`.
5. **Dynamic Interactions** (optional): turn on the per-application switch (Tools & Integrations → Confirmations) and
   set the voice/typed confirmation policy. Off by default.

### 2.3 What the app needs from this

Only two values, and your backend hands both to the app (section 5): the **Application ID** and the **gateway base
URL**. The client key never leaves your backend.

The SDK does not need to know your tool names. Tools defined in your agent definition, including tools on your own
provider, run on the platform. The chat shows their progress and results with no app code (section 6.4).

---

## 3. Application ID vs client key vs SDK access token

| | Application ID | Client key | SDK access token |
|---|---|---|---|
| Looks like | `app_…` | `ssak_live_…` / `ssak_test_…` (legacy: `nxk_…`) | opaque string (today `nxs_…`; do not parse it) |
| Secret? | **No**, public | **Yes**, high value | Yes, but short-lived and limited to one user |
| Lives in | Your backend config; the app gets it from your backend | **Your backend only** | Issued by your backend; held in memory by the SDK |
| Used for | `StarSphereConfig.applicationId` → `X-Nexa-App-Id` header | Calling the Client API (`/v1/client/...`): minting and revoking tokens, managing tools and agents | `Authorization: Bearer` on every SDK request |
| Proves | Nothing. The gateway checks it matches the token's application | Your organization's backend | That one user (`subject`) may use one application |
| Lifetime | Permanent | Until rotated/revoked | 60–900 s on `/v1/client/session-tokens` (you choose; plan caps apply) |

Rules:

- The gateway takes the application and the user from the **token**. `applicationId` in the app is only a
  cross-check. If it differs from the token's application, every request fails with `403 application_mismatch`.
- Your backend should return `application_id` and the gateway `base_url` together with each token. The app
  initializes the SDK with those values. If they ever change (new application, new environment, new host),
  `dispose()` the client and `initialize` it again with the new values.

---

## 4. Secure server-side token issuance

### 4.1 Mint route

```
POST https://<platform host>/star-sphere/api/v1/client/session-tokens
Authorization: Bearer ssak_live_…              (your client key; scope tokens:mint)
Content-Type: application/json
Idempotency-Key: <fresh UUID per mint>          (required; 400 invalid_request without it)
```

The older `/nexa/api/...` prefix serves the same routes.

Request body:

| Field | Required | Notes |
|---|---|---|
| `application_id` | yes | Your `app_…`. Must be one your key is bound to (otherwise `404 not_found`). |
| `subject` | yes | Your **opaque, pseudonymous** user id, ≤ 128 chars, no PII and no secrets. Conversations belong to `(application, subject)`, so keep it stable per user. |
| `ttl_seconds` | no | 60–900. Omitted: the platform default, capped by your plan's maximum token lifetime. Always read `expires_at`. |
| `scopes` | no | Up to 8 of `sessions:create`, `chat:read`, `chat:write`, `voice:session`, `assets:write`, `tools:use`. Default when omitted: `sessions:create chat:read chat:write`, plus your application's own default scopes. |
| `context` | no | `{"v":1, "locale", "tz", "roles", "attrs"}`, ≤ 1024 bytes. Readable on the device and forwarded to your tool provider as end-user claims. Never put secrets in it. |

Scopes you will want:

- `sessions:create`, `chat:read`, `chat:write`: text chat.
- `tools:use`: **any** tool call, including your own. Without it, sessions get text chat only. Minting with
  `tools:use` for an application that has no tools enabled fails with `422 scope_not_authorized`.
- `voice:session`: live voice.
- `assets:write`: uploads (photos, files).

Response `201`:

```json
{"token_id": "tok_…", "token": "nxs_…", "token_type": "Bearer", "expires_at": "2026-12-01T10:10:00Z"}
```

`token_id`, `token`, `token_type` and `expires_at` are the contract. The platform currently also returns
`application_id`, `scopes` and, when something about the grant needs attention, `notes`. One such note is
`tools_enabled_but_not_in_token`. Ignore fields you don't know.

The same `Idempotency-Key` with the same body returns the **stored first response** for 24 h, and with a different
body returns `409 idempotency_conflict`. Use a fresh key for every new token. A fixed key per user would hand back an
old, possibly expired token.

### 4.2 Revoke routes (scope `tokens:revoke`)

| Route | Effect |
|---|---|
| `POST /v1/client/session-tokens/{token_id}/revoke` | Revokes one token. `204`, idempotent. |
| `POST /v1/client/subjects/revoke` with `{"application_id", "subject"}` | Revokes every token of that user and ends their live chat streams and voice calls. Returns `{"tokens_revoked", "voice_calls_ended"}`. |

The open SDK session notices a server-side end (`server_ended`). The SDK then asks your provider for a token once,
right away. If your backend now says the user is signed out, the SDK moves to the signed-out state (section 8).

### 4.3 Active-token limit (`409 token_limit_reached`)

Each organization has a cap, `max_active_tokens`. What it counts:

- **What counts:** every SDK token of the **organization** with `revoked_at is null and expires_at > now()`, across
  all applications and all users. It is checked when a token is minted, under a lock on the organization.
- **What doesn't:** sessions, and requests per minute. It is not a rate over time. Expired and revoked tokens stop
  counting at once.
- **Above the cap:** minting fails with `409 token_limit_reached`. Existing tokens keep working.
- **Defaults:** platform default 200 (`portal_max_active_tokens_per_org`). Demo organizations get 20. The Star Sphere
  team can set a different value for your organization, lower or higher. Beta Testing Mode raises the cap to at least
  100 for the covered application.
- **Related limits:** `max_sdk_token_ttl_s` caps the token lifetime. `max_active_keys` is a different limit: it counts
  server-side keys of the legacy `nxk_` format, not SDK tokens.

How many tokens your app holds. The SDK caches one credential per client and refreshes it shortly before expiry
(section 8). So one active device holds about **one** token, briefly two at renewal. But every new app launch (or
new `StarSphereClient`) asks for a new token. The previous launch's token stays active until it expires, unless
you revoke it.

Recommendations:

- Size the cap at about **concurrent devices × 2**.
- **Reuse** an unexpired token per user and installation when the app asks again (for example a cache keyed by
  `subject` + device id that returns the cached token while more than half its lifetime remains).
- **Revoke on logout**: the device's token ids, or `subjects/revoke` for "sign out everywhere" and account deletion.
  Don't revoke the previous token at every renewal. Revoking a token ends the chat stream and voice call that are
  using it. (A token that was replaced at renewal stays valid until it expires, at most about half the TTL with the
  reuse rule above; a per-device logout that revokes only the latest token leaves it to expire.)
- Keep the TTL **short** (for example 600 s), so abandoned tokens stop counting quickly.

### 4.4 Your backend endpoint

Your app talks to your own endpoint, for example `POST https://api.example.com/me/star-sphere/session-token`. It:

1. authenticates **your** user with your own session (any method: password, OAuth, SSO …),
2. derives the pseudonymous `subject`,
3. reuses a cached unexpired token for this device, or mints a new one with the client key,
4. returns `token`, `expires_at`, `scopes`, `application_id` and `base_url` to the app.

Map statuses carefully, because the app reads them (section 5):

| Situation | Answer your app with |
|---|---|
| Your user is not signed in, or your session expired | `401` |
| Your user is disabled or blocked | `403` |
| Star Sphere answered `409 token_limit_reached`, `429`, `5xx`, or was unreachable | `503` (+ `Retry-After`) |
| Star Sphere answered `400`/`401`/`403`/`404`/`422` (a configuration problem on your side) | `500` |

Never forward a Star Sphere `401`/`403` to the app as `401`/`403`. The app treats those as "the user is signed out".

> **Illustrative only.** The sketch below (Node 18+, Express 4) shows the flow. `yourAuth` stands in for your own
> auth code. Use any language. Keep the client key in a secret store.

```js
// ILLUSTRATIVE host backend (Node 18+, Express 4). Not production code:
// add your own logging, persistence and error handling.
import crypto from "node:crypto";
import express from "express";

const STAR_SPHERE_API = process.env.STAR_SPHERE_API_BASE;         // https://<platform host>/star-sphere/api
const CLIENT_KEY = process.env.STAR_SPHERE_CLIENT_KEY;            // ssak_live_… (secret, server only)
const APPLICATION_ID = process.env.STAR_SPHERE_APPLICATION_ID;    // app_… (public)
const GATEWAY_BASE_URL = process.env.STAR_SPHERE_GATEWAY_BASE_URL; // what the SDK calls, usually = STAR_SPHERE_API
const SUBJECT_PEPPER = process.env.SUBJECT_PEPPER;                // secret used to pseudonymise user ids
const TTL_SECONDS = 600;

const app = express();
app.use(express.json());

// Your own authentication. Replace with your session / JWT check.
async function requireUser(req, res, next) {
  const user = await yourAuth.userFromRequest(req); // hypothetical helper
  if (!user) return res.status(401).json({ error: "not_authenticated" });
  if (user.disabled) return res.status(403).json({ error: "account_disabled" });
  req.user = user;
  next();
}

// Opaque, stable, pseudonymous: never an e-mail or phone number.
function subjectFor(user) {
  return "u_" + crypto.createHmac("sha256", SUBJECT_PEPPER).update(String(user.id)).digest("base64url").slice(0, 32);
}

// Reuse an unexpired token per (subject, device) so app restarts do not
// pile up active tokens. In production use a shared store (e.g. Redis)
// and treat its contents as secrets.
const tokenCache = new Map();

async function starSphere(path, body) {
  return fetch(`${STAR_SPHERE_API}${path}`, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${CLIENT_KEY}`,
      "Content-Type": "application/json",
      "Idempotency-Key": crypto.randomUUID(), // fresh per logical request
    },
    body: JSON.stringify(body ?? {}),
  });
}

app.post("/me/star-sphere/session-token", requireUser, async (req, res) => {
  const subject = subjectFor(req.user);
  const device = String(req.get("X-Device-Id") ?? "default").slice(0, 64);
  const cacheKey = `${subject}:${device}`;

  const cached = tokenCache.get(cacheKey);
  if (cached && Date.parse(cached.expires_at) - Date.now() > (TTL_SECONDS * 1000) / 2) {
    return res.json(toApp(cached));
  }

  let r;
  try {
    r = await starSphere("/v1/client/session-tokens", {
      application_id: APPLICATION_ID,
      subject,
      ttl_seconds: TTL_SECONDS,
      scopes: ["sessions:create", "chat:read", "chat:write", "voice:session", "tools:use"],
      context: { v: 1, locale: req.user.locale ?? "en" },
    });
  } catch {
    return res.status(503).set("Retry-After", "5").json({ error: "star_sphere_unreachable" });
  }
  if (r.status !== 201) {
    const err = (await r.json().catch(() => ({}))).error ?? {};
    // Never answer 401/403 here: the app would treat it as "user signed out".
    const retryable = r.status === 409 || r.status === 429 || r.status >= 500;
    console.error("star sphere mint failed", r.status, err.code); // codes only, never tokens
    return res
      .status(retryable ? 503 : 500)
      .set("Retry-After", String(err.retry_after_seconds ?? 5))
      .json({ error: err.code ?? "mint_failed" });
  }
  const minted = await r.json(); // {token_id, token, token_type, expires_at, ...}
  tokenCache.set(cacheKey, minted);
  res.json(toApp(minted));
});

function toApp(t) {
  return {
    token: t.token,
    expires_at: t.expires_at,
    scopes: t.scopes ?? [],
    application_id: APPLICATION_ID,
    base_url: GATEWAY_BASE_URL,
  };
}

// Logout on this device: revoke what this device was given.
app.post("/me/logout", requireUser, async (req, res) => {
  const subject = subjectFor(req.user);
  const device = String(req.get("X-Device-Id") ?? "default").slice(0, 64);
  const cached = tokenCache.get(`${subject}:${device}`);
  tokenCache.delete(`${subject}:${device}`);
  if (cached) await starSphere(`/v1/client/session-tokens/${encodeURIComponent(cached.token_id)}/revoke`);
  // "Sign out everywhere" or account deletion: revoke the whole subject instead.
  // await starSphere("/v1/client/subjects/revoke", { application_id: APPLICATION_ID, subject });
  await yourAuth.endSession(req); // hypothetical helper
  res.status(204).end();
});

app.listen(8080);
```

---

## 5. Passing identity and tokens to the SDK

The SDK gets credentials only through your `StarSphereAuthProvider`:

```dart
abstract interface class StarSphereAuthProvider {
  Future<SessionCredential> fetchSessionCredential();
}
```

Return a `SessionCredential(token:, expiresAt:, scopes:)`. Signal the outcome like this:

- **Signed out:** throw `StarSphereSignedOutException(reason)` when your backend says the user is signed out (401 after
  renewing your own session once, or 403 for a disabled account). The SDK stops renewing, closes chat and voice, and
  reports `StarSphereAuthState.signedOut`.
- **Transient:** throw **anything else** (offline, timeout, 5xx, 503). The SDK retries after 1 s and 3 s, then reports
  a retryable `AuthenticationException`.
- **Never** return an already-expired credential. The SDK rejects it.

A complete provider for `https://api.example.com/me/star-sphere/session-token`, using only `dart:io`:

```dart
import 'dart:convert';
import 'dart:io';

import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// What your backend returns from `POST /me/star-sphere/session-token`.
final class StarSphereSessionToken {
  StarSphereSessionToken({
    required this.token,
    required this.expiresAt,
    required this.scopes,
    required this.applicationId,
    required this.baseUrl,
  });

  factory StarSphereSessionToken.fromJson(Map<String, Object?> json) =>
      StarSphereSessionToken(
        token: json['token']! as String,
        expiresAt: DateTime.parse(json['expires_at']! as String),
        scopes: {
          for (final s in (json['scopes'] as List<Object?>?) ?? const [])
            if (s is String) s,
        },
        applicationId: json['application_id']! as String,
        baseUrl: Uri.parse(json['base_url']! as String),
      );

  final String token;
  final DateTime expiresAt;
  final Set<String> scopes;
  final String applicationId;
  final Uri baseUrl;
}

/// Your app's own sign-in session. [refresh] asks your auth layer to renew
/// it first. Returns null when nobody is signed in.
typedef HostAccessToken = Future<String?> Function({bool refresh});

/// Calls your backend. Never talks to Star Sphere directly and never holds
/// a Star Sphere secret.
final class StarSphereTokenApi {
  StarSphereTokenApi({
    required this.hostAccessToken,
    this.deviceId,
    Uri? endpoint,
  }) : endpoint =
           endpoint ??
           Uri.parse('https://api.example.com/me/star-sphere/session-token');

  final Uri endpoint;
  final HostAccessToken hostAccessToken;

  /// Your app's own per-install id (optional). Lets your backend reuse an
  /// unexpired token for this device instead of minting a new one.
  final String? deviceId;

  /// Throws [StarSphereSignedOutException] when your backend says the user
  /// is signed out; any other exception means "try again later".
  Future<StarSphereSessionToken> fetch() async {
    var session = await hostAccessToken();
    if (session == null) {
      throw const StarSphereSignedOutException('no_host_session');
    }
    var response = await _post(session);
    if (response.status == HttpStatus.unauthorized) {
      // Your own session may just be stale: renew it once.
      session = await hostAccessToken(refresh: true);
      if (session == null) {
        throw const StarSphereSignedOutException('session_expired');
      }
      response = await _post(session);
    }
    switch (response.status) {
      case HttpStatus.ok:
        return StarSphereSessionToken.fromJson(
          jsonDecode(response.body) as Map<String, Object?>,
        );
      case HttpStatus.unauthorized:
        throw const StarSphereSignedOutException('session_expired');
      case HttpStatus.forbidden:
        // e.g. account_disabled: your backend decided the user may not use
        // the assistant any more.
        throw const StarSphereSignedOutException('forbidden');
      default:
        // 429, 5xx, a 503 your backend returns for token_limit_reached ...
        throw HttpException('token endpoint answered ${response.status}');
    }
  }

  Future<({int status, String body})> _post(String session) async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await http.postUrl(endpoint);
      request.headers
        ..set(HttpHeaders.authorizationHeader, 'Bearer $session')
        ..contentType = ContentType.json;
      if (deviceId case final id?) request.headers.set('X-Device-Id', id);
      request.write('{}');
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      final body = await response.transform(utf8.decoder).join();
      return (status: response.statusCode, body: body);
    } finally {
      http.close();
    }
  }
}

/// The SDK's credential source. The SDK calls [fetchSessionCredential] on
/// first use, shortly before expiry and once after a gateway 401.
final class HostAuthProvider implements StarSphereAuthProvider {
  HostAuthProvider(
    this.api, {
    required this.applicationId,
    required this.baseUrl,
    required this.onBindingChanged,
    StarSphereSessionToken? primed,
  }) : _primed = primed;

  final StarSphereTokenApi api;

  /// The application id and gateway the SDK was initialised with.
  final String applicationId;
  final Uri baseUrl;

  /// Called when your backend starts returning a different application id
  /// or gateway: dispose the client and initialise it again.
  final void Function(StarSphereSessionToken next) onBindingChanged;

  StarSphereSessionToken? _primed;
  bool _bindingReported = false;

  @override
  Future<SessionCredential> fetchSessionCredential() async {
    final t = _primed ?? await api.fetch();
    _primed = null; // use the bootstrap token once
    if (t.applicationId != applicationId || t.baseUrl != baseUrl) {
      // The SDK retries a failing provider: report the change only once.
      if (!_bindingReported) {
        _bindingReported = true;
        onBindingChanged(t);
      }
      // Transient for the SDK: it retries; the host re-initialises meanwhile.
      throw StateError('Star Sphere application or gateway changed');
    }
    return SessionCredential(
      token: t.token,
      expiresAt: t.expiresAt,
      scopes: t.scopes,
    );
  }
}
```

Notes:

- `fetch()` runs once **before** `initialize`, because its answer gives the `applicationId` and `gatewayBaseUri`.
  That token is passed as `primed`, so the SDK does not mint a second one immediately.
- `onBindingChanged` covers the case in section 3: your backend now names a different application or gateway.
  It fires once per provider (the SDK retries a failing provider, so the provider latches). Dispose and
  re-initialize (see `AssistantHost.restart` in section 10, which shares one restart between concurrent calls).
- The SDK never sees your user's identity. It doesn't store the subject, and it never logs tokens.

---

## 6. Chat and voice setup

### 6.1 Managed chat UI

```dart
client.chatView();                       // embed in your own layout
await client.openChat(context);          // full-screen route, returns when closed
client.assistantView(brand: const NexaBrand(name: 'Example Assistant')); // header + chat + live voice
```

`chatView` takes `suggestions` (first messages per language), `onVoice` (adds a voice button; you decide how to show
`voiceView`), `showEndAction` and `onEnded`. Include `NexaLocale.delegates` in your `MaterialApp`. The SDK views follow
your `ThemeData`. Adjust them with `client.setThemeOverrides(...)`, `setThemeMode(...)` and `setThemeSource(...)`.

The built-in text is English and neutral Modern Standard Arabic. To replace some of it (a dialect, your own wording),
install `NexaLocale.delegatesWith(yourDelegate)` instead of `NexaLocale.delegates`: see
[Customising built-in text](BUILT_IN_TEXT.md#customising-built-in-text).

### 6.2 Headless chat

The same engine without widgets: SSE with automatic long-poll fallback, reconnect, and idempotent retry.

```dart
final chat = client.createChat();
final sub = chat.states.listen((s) {
  debugPrint('${s.conversation.messages.length} messages, ${s.connection}');
});
chat.send('Hello');
chat.stop();                 // cancel the reply being generated
await sub.cancel();
await chat.close();
```

### 6.3 Conversations

Conversations are stored on the server per `(application, subject)`, so they follow the user across devices.

```dart
final page = await client.listConversations(limit: 20);
final msgs = await client.conversationMessages(page.items.first.id);
await client.resumeConversation(page.items.first.id);   // the next session continues it
await client.newConversation();                         // the next session starts a new one
```

`resumeConversation(id)` is safe to call every time the user opens a conversation from your list:

- **The conversation of the live chat session** (the user left the chat page and opened the same conversation
  again): the session is **kept**. Nothing is ended or created on the platform, and a review, list, form or device
  tool that is waiting in it stays as it is and can still be answered (a review keeps its revision and its Confirm
  hold; nothing is sent again). The chat you open next shows the conversation's earlier messages and the session's
  events, each once, including a reply that is still streaming. Diagnostics record `session.kept`
  `{session_id, reason: same_conversation}`. With or without a session store.
- **Any other case** (another conversation, no session yet, a session that expired or was ended, a client that is
  signed out or signing out): the current session is ended on the platform, media, tool calls and interactions in
  memory are cleared, and the next chat or `startSession()` opens one session in that conversation.
  `newConversation()` and `endSession()` always end the current session.

If the platform ended a kept session while no chat was following it, the chat that opens next carries on in one new
session of the same conversation (as it does for a session continued after a restart); a session the platform ended
for the account or its quota stays ended.

### 6.4 Tools

- **Server tools** (managed tools and the tools in your agent definition, including your own provider's) need no app
  code. The chat shows each tool call's progress, approvals and results. You need: `NexaCapability.toolCalling` in
  `requestedCapabilities`, and `tools:use` in the token.
- **Device tools** (location, camera, photo library, files, directions, open URL, share, settings, network, theme,
  microphone sample) run on the phone. Each run asks the user first. The SDK declares them to the platform as
  `client_tools` when a session or call starts. At most **8** are declared
  (`StarSphereToolCallController.maxDeclaredTools`), in priority order, and only tools the platform lists as
  available for your application. Turn off what you don't ship, and leave out its OS permissions:

```dart
const toolOptions = NexaClientToolOptions(
  camera: false,
  photoLibrary: false,
  files: false,
);
// StarSphere.initialize(config: ..., auth: ..., clientTools: toolOptions);
```

`NexaClientToolOptions.declarationPriority` changes which tools win the 8 slots. `extraTools` and `toolOverrides`
add or replace device tools with your own `ClientToolExecutor`s.

### 6.5 Live voice

Voice is a LiveKit (WebRTC) call on contract `nexa.voice.v1`. It needs all of these:

1. `NexaCapability.liveVoice` in `requestedCapabilities`. `assistantView` hides voice without it.
2. A token with the `voice:session` scope. The voice endpoint checks it on every call.
3. A `NexaPermissionHandler` that grants the microphone. Otherwise the call fails with
   `PermissionDeniedException('microphone')`.
4. Native setup from section 1.2.

```dart
final voice = client.voice;              // NexaVoiceController
voice.state.addListener(() {
  final s = voice.state.value;           // NexaVoiceState: phase, muted, transcript, error …
  debugPrint('voice ${s.phase.name} ${s.error?.code.name ?? ''}');
});
await voice.start();                     // joins the current conversation
await voice.setMuted(muted: true);
await voice.end();

client.voiceView();                      // managed Live Voice Capsule; you own navigation
```

**A call belongs to the client, not to a screen.** Closing or popping a call view never ends the call; opening one
again attaches to the running call. Mount `StarSphereCallOverlay` once above your navigator so the call keeps a
control (state, mute, hang-up, back to the call) on every screen, and pass a `voiceSessionStore` so a call that died
with the process does not block the next one:

```dart
MaterialApp.router(
  routerConfig: router,
  builder: (context, child) => StarSphereCallOverlay(
    client: client,
    onOpenCall: () => router.push('/call'),
    child: child!,
  ),
);
```

What ends a call, the Android call service, process death and requests that arrive while the call view is closed:
[VOICE_LIFECYCLE.md](VOICE_LIFECYCLE.md).

**Standard and Realtime voice.** The platform has two voice paths: `standard`, and `realtime` (GPU). The **platform**
chooses one for each call from your application's voice configuration. The SDK has no switch for it and uses the same
API and UI for both. It records the path it got (`voice_path`) in its diagnostics only. Realtime depends on the
platform's GPU capacity and your plan, and the call-create request can refuse it:

- `503 voice_unavailable`: the SDK waits out `Retry-After` before it creates again.
- `503 voice_busy`, `voice_plan_unavailable` or `voice_gpu_unavailable`: these come back as a `ServerException`
  whose `serverCode` is one of those codes, and are retryable. Show "try again shortly", not a failure screen.

Plan for both paths. Treat Realtime as available only when your application has it enabled and it works in your
tests.

---

## 7. Dynamic Interactions and capability negotiation

### 7.1 Requested vs granted

The gateway grants the **intersection** of what you request, what your plan and application allow, and what the
platform supports. Never assume that a capability you requested was granted:

```dart
final session = await client.startSession();       // or client.currentSession
final tools = session.has(NexaCapability.toolCalling);
final reviews = session.grants('interactions');     // raw capability strings
```

### 7.2 Opt in to Dynamic Interactions

Dynamic Interactions are reviews with approve/reject (**proposal**), editable **forms** inside a review, and
media-rich **cards** with `select`. They are **off by default**.

```dart
StarSphereConfig(
  applicationId: appId,
  gatewayBaseUri: gateway,
  requestedCapabilities: const {
    NexaCapability.textChat,
    NexaCapability.toolCalling,          // required: interactions are granted only with toolCalling
  },
  interactions: StarSphereInteractionsConfig.all,
  // or: const StarSphereInteractionsConfig(proposal: true, form: true)
);
```

When any renderer is on, the session also requests `interactions` plus one token per renderer
(`interactions.proposal/1`, `interactions.form/1`, `interactions.cards/1`). The platform grants them only when your
organization is enabled for Dynamic Interactions (the platform turns this on for your organization; plan entitlement
`dynamic_interactions`), the application's switch is on, `toolCalling` is granted, the token has `tools:use`, and the
application's agent definition actually uses provider confirmations or media hosts. If all of that holds and
`interactions` is still not granted, ask the Star Sphere team to check that it is enabled for your organization.

### 7.3 Fallback

- `client.interactions` (`StarSphereInteractionController`) is active only when the session was granted
  `interactions` (`client.interactions.enabled`).
- If it was not granted, or a route later answers `403 capability_not_granted` (`capabilityFallback`), the platform
  sends the **legacy confirmation card** (`ui_presented`, `nexa.ui/1`). The SDK shows that card as before. Nothing
  breaks for the user.
- Without `interactions.form/1`, reviews arrive without their form (approve/reject only). Without `interactions.cards/1`,
  cards are not sent.

### 7.4 Rendering

The managed chat (`chatView`, `openChat`, `assistantView`) shows each interaction under the tool call that produced
it. If you build your own layout, place the widgets yourself:

```dart
ListenableBuilder(
  listenable: client.interactions,
  builder: (context, _) => client.interactions.enabled
      ? StarSphereInteractionList(controller: client.interactions)
      : const SizedBox.shrink(),
);
```

`StarSphereInteractionCard`, `StarSphereProposalBody`, `StarSphereInteractionForm`, `StarSphereCardsView` and
`StarSphereInteractionTheme` are also exported. See [DYNAMIC_INTERACTIONS.md](DYNAMIC_INTERACTIONS.md) for widgets,
theming and every state.

**Draft 9** (typed values, multi-selection, pages, `invoke`, details, standalone forms, receipts) is off by default.
Opt in with `interactions: StarSphereInteractionsConfig.draft9` (or token by token); the chat and call views then
render it without further code. See [DYNAMIC_INTERACTIONS.md](DYNAMIC_INTERACTIONS.md), "Draft 9".

### 7.5 Rules the SDK enforces (and you must keep if you answer yourself)

- **Exact version.** Every answer (`approve`, `reject`, `edit`, `select`, `cancel` on `client.interactions`) carries
  the `revision` and `payload_version` the user saw. On `409 stale_revision` the SDK shows the newer revision and the
  user decides again. It never resubmits on its own.
- **A tap is final.** Confirm approves at once. There is no extra spoken confirmation, and the button stays disabled
  once tapped.
- **The platform authorizes execution.** A local state is never treated as approval, and the SDK never computes
  prices or totals.

### 7.6 Voice limitations

During a call, the phone's tool session has `toolCalling` only. It receives the **confirmation card** (relayed), not
interaction events:

- The review appears at once in the call UI. Its Confirm / Reject is a tap, and the tap is final. It goes to the
  tool-call approval route with the revision the user saw.
- **No editing on the voice path.** The card is approve/reject only. The user says what to change, and the assistant
  makes a new proposal.
- During a GPU Realtime call, the voice agent learns of a tap only at the user's next utterance. The decision itself is
  already final, and the app shows it immediately.

---

## 8. Token refresh, expiry, restoration and error handling

### 8.1 What the SDK does with credentials

`CredentialManager` (internal to the client) handles credentials as follows:

- **Caching:** it caches **one** credential per client.
- **Renewal:** it renews before any request when the credential expires within `min(30 s, lifetime / 4)`. A 60 s
  token is not refreshed on every call.
- **Concurrent renewal:** concurrent requests share one in-flight renewal.
- **After a 401:** on a gateway `401` (for example `token_expired`), it renews once and retries the request once.
- **Transient provider failure:** it retries after 1 s and 3 s (`NexaOverrides.authRetryDelays`), then surfaces
  `AuthenticationException(retryable: true)`. An open chat keeps reconnecting with back-off.
- **Server-ended session:** when a session ends with `server_ended` (subject revoke, account disable), it asks your
  provider once, right away.
- **Signed out:** after `StarSphereSignedOutException` it **latches**. It makes no provider calls until
  `resumeAuthentication()`, closes chat and voice, and every request fails with
  `AuthenticationException(signedOut: true)`.

A token expiring mid-session does not end the session. The next request carries a fresh token.

### 8.2 Auth state, sign-out, restore

```dart
client.authState.addListener(() {
  if (client.authState.value == StarSphereAuthState.signedOut) goToLogin();
});

// Logout: the SDK first, then your backend (which revokes the tokens).
await client.signOut();
await yourBackendLogout();

// The same or another user signed in again:
client.resumeAuthentication();
```

- `signOut()` ends voice and chat (best effort, bounded). It drops every credential and forgets the current
  conversation. It also clears in-memory media, tool calls and surfaces, and on-device history cache, pending
  tool-call store, the stored session record (section 1.4), captured media and temp files. The anonymous
  installation id is kept.
- For a **different account**, call `signOut()` before `resumeAuthentication()`. If you use per-account stores
  (`JsonFileHistoryStore.forAccount`), switch accounts with `dispose()` + `initialize` instead.
- **App restart:** call `initialize` again after your sign-in is restored. Server conversations come back through
  `listConversations` / `resumeConversation`. With a backend token cache (section 4.4), a restart reuses the unexpired
  token instead of minting.

### 8.3 Errors the app sees

Every SDK error is a `NexaException` (sealed). Listen on `client.lifecycle` for `NexaErrorOccurred`, or catch the
exception from calls such as `startSession()` and `voice.start()`. `gatewayErrorCode(e)` returns the platform's
`error.code`, and `gatewayStatus(e)` returns the HTTP status. Switch on the code, never on the message.

```dart
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

void watchErrors(StarSphereClient client, void Function(String) showBanner) {
  client.lifecycle.listen((event) {
    if (event is! NexaErrorOccurred) return;
    final e = event.error;
    final code = gatewayErrorCode(e); // the platform's error.code, if any
    switch (e) {
      case AuthenticationException(signedOut: true):
        showBanner('Please sign in again.');
      case AuthenticationException() when code == 'application_mismatch':
        showBanner('App configuration changed. Restarting the assistant.');
      case AuthenticationException(retryable: true):
        showBanner('Could not reach the sign-in service. Retrying.');
      case RateLimitedException(:final retryAfter):
        showBanner('Busy. Try again in ${retryAfter?.inSeconds ?? 5} s.');
      case CapabilityNotGrantedException(:final capability):
        showBanner('Not enabled for this app: $capability');
      default:
        showBanner('Assistant error: ${e.code.name}');
    }
  });
}
```

### 8.4 Code table

| Where | HTTP / signal | Code | Meaning | What to do |
|---|---|---|---|---|
| SDK → gateway | 401 | `missing_token`, `invalid_token` | No or unknown/revoked token | Automatic: renew once and retry. If it persists, check your backend returns the platform's token unchanged. |
| SDK → gateway | 401 | `token_expired` | Token expired | Automatic renewal; nothing to do. |
| SDK → gateway | 403 | `application_mismatch` | `applicationId` ≠ the token's application (audited as `auth.application_mismatch`) | Return `application_id` with the token and initialize with it. On change: `dispose()` + `initialize`. Surfaces as `AuthenticationException`. |
| SDK → gateway | 403 | `forbidden` | Token lacks the scope for this route (audited `auth.scope_denied`), or the tenant/application is not active | Add the scope at mint (`voice:session`, `tools:use`, `assets:write`), or check the application status. |
| SDK → gateway | 403 | `capability_not_granted` | A route needs a capability the session doesn't have | `CapabilityNotGrantedException`. Interactions fall back to the confirmation card. |
| SDK → gateway | 400 | `missing_sdk_version` | `X-Nexa-Sdk-Version` header missing | The SDK always sends it (`0.2.0`). Only a proxy that strips headers causes this. |
| SDK → gateway | 400 | `bad_request` | `X-Nexa-App-Id` header missing | Same as above. |
| SDK → gateway | 429 | `rate_limited` | Too many requests (also failed-auth throttle per IP) | `RateLimitedException.retryAfter`. On session create it means too many open chat sessions for the user: pass a `sessionStore` (section 1.4). |
| SDK → gateway | 402 | `quota_exceeded` | Monthly allowance used up | `QuotaExceededException.quotaKind`. |
| SDK → gateway | 503 | `voice_unavailable`, `voice_busy`, `voice_plan_unavailable`, `voice_gpu_unavailable` | Voice cannot start now | Retry after `Retry-After` (section 6.5). |
| Backend → Client API | 409 | `token_limit_reached` | Organization at `max_active_tokens` | Return 503 to the app. Reuse/revoke tokens and shorten TTL (section 4.3), or ask for a higher cap. |
| Backend → Client API | 422 | `scope_not_authorized` | `tools:use` requested but the application has no tools enabled | Enable tools for the application, or mint without `tools:use`. |
| Backend → Client API | 422 | `validation_failed` | `ttl_seconds` out of range, or unknown/empty scopes | Fix the request. |
| Backend → Client API | 400 | `invalid_request`, `invalid_context` | Missing `Idempotency-Key`, bad `context` | Fix the request. |
| Backend → Client API | 401 / 403 / 404 | `invalid_credential`, `credential_expired` / `insufficient_scope` / `not_found` | Bad or revoked client key / key lacks `tokens:mint` / application not bound to the key | Fix the key. Answer the app with 500, **not** 401/403. |
| Backend → Client API | 409 | `idempotency_conflict` | `Idempotency-Key` reused with a different body | Use a fresh key per mint. |
| Backend → Client API | 429 | `rate_limited` | Mint rate per organization | Back off `retry_after_seconds`; answer the app with 503. |
| Your provider | `StarSphereSignedOutException` | — | Your user is signed out | SDK latches signed-out; `authState` becomes `signedOut`. |
| Your provider | any other exception | — | Transient | SDK retries, then `AuthenticationException(retryable: true)`. |

---

## 9. Security requirements

Required:

- The **client key** (`ssak_…`, legacy `nxk_…`) lives only on your backend, in a secret store. It is never in the
  app, never in `--dart-define`, never in source control, and never in logs.
- The app gets only short-lived, per-user tokens from **your** authenticated endpoint. Your endpoint must
  authenticate your user before minting.
- `subject` is opaque and pseudonymous. Never use an e-mail address, phone number or name. Keep it stable per user.
- Keep the token TTL short (60–900 s; for example 600 s). Revoke on logout and on account deletion
  (`subjects/revoke`).
- Use a fresh `Idempotency-Key` per mint.
- Use `https` for `gatewayBaseUri` (the SDK refuses anything else outside local development).
- Never log tokens, the client key, or user content.

Prohibited client-side (in the app binary, its config or its storage):

| Never in the app | Why |
|---|---|
| Client key / API key / provider signing secret | Lets anyone mint tokens for any user of your organization, or impersonate your tool backend |
| Provider credentials (LLM, TTS, maps keys) | `StarSphereConfig` deliberately has no field for them; they stay on the platform or your backend |
| Secrets in `clientMetadata` or token `context` | Both are readable; the SDK refuses metadata keys containing `secret`, `token` or `key` |
| A hard-coded SDK token | It expires within minutes and is tied to one user |

What the SDK does for you:

- It sends the bearer token only to the configured gateway (same scheme, host, port and base path) and refuses other
  targets.
- It requires `wss://` for LiveKit.
- It never logs tokens.
- It renders interaction images with no cookies or authorization header.
- It wipes on-device conversation data on `signOut()`.
- It deletes only files it owns: its own directories (`nexa_tmp/` under the system temp directory, `nexa_media/`
  under application support) and the temporary copies its own picker or camera made. A file of yours is never
  deleted, also when it lies in the app's cache or temporary directory: a path you pass to
  `NexaMediaStore.importImage` / `importFile`, or one your own `imagePicker`, `filePicker` or
  `cameraSessionFactory` returns. `StarSphere.deleteTemporaryFiles()` removes the `nexa_tmp/` directory only.

`NexaOverrides` test transports (`MockChatTransport` etc. from `package:star_sphere_sdk/testing.dart`) are for tests
and demos only. The SDK logs a warning when one is active outside `NexaEnvironment.development`.

---

## 10. Minimal working example

Generic: a backend at `api.example.com` and a Flutter app. The full generic example app in this repository is
`apps/star_sphere_example`: managed and headless chat, voice, conversations, sign-out, user switch, and an offline
demo mode. A client-specific reference integration also exists in `apps/ameer-assistance-app`.

**Backend:** the Express sketch in section 4.4, with these environment variables:

```sh
STAR_SPHERE_API_BASE=https://<platform host>/star-sphere/api
STAR_SPHERE_GATEWAY_BASE_URL=https://<platform host>/star-sphere/api
STAR_SPHERE_APPLICATION_ID=app_…
STAR_SPHERE_CLIENT_KEY=ssak_live_…      # secret store, never committed
SUBJECT_PEPPER=<random 32+ bytes>       # secret store
```

**App:** `pubspec.yaml` from section 1.1 plus `permission_handler`. Then three files: `lib/permissions.dart`
(section 1.2), `lib/star_sphere_token_provider.dart` (section 5), and this `lib/main.dart`. Replace `my_app` in the imports
with your package name.

```dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:my_app/permissions.dart';
import 'package:my_app/star_sphere_token_provider.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// Owns the SDK client for the signed-in user and re-creates it when your
/// backend reports a different application id or gateway.
final class AssistantHost extends ChangeNotifier {
  AssistantHost(this.api);

  final StarSphereTokenApi api;
  StarSphereClient? client;

  Future<void> start() async {
    // The first token also says which application and gateway to use.
    final first = await api.fetch();
    client = await StarSphere.initialize(
      config: StarSphereConfig(
        applicationId: first.applicationId,
        gatewayBaseUri: first.baseUrl,
        languageTag: 'en',
        requestedCapabilities: const {
          NexaCapability.textChat,
          NexaCapability.toolCalling,
          NexaCapability.liveVoice,
        },
      ),
      auth: HostAuthProvider(
        api,
        applicationId: first.applicationId,
        baseUrl: first.baseUrl,
        primed: first,
        onBindingChanged: (_) => unawaited(restart()),
      ),
      overrides: const NexaOverrides(
        permissionHandler: AppPermissionHandler(),
      ),
    );
    notifyListeners();
  }

  Future<void>? _restarting;

  /// Concurrent calls share one restart.
  Future<void> restart() =>
      _restarting ??= _restart().whenComplete(() => _restarting = null);

  Future<void> _restart() async {
    final old = client;
    client = null;
    notifyListeners();
    await old?.dispose();
    await start();
  }
}

/// Stand-in for your app's own auth layer (any sign-in method).
Future<String?> myAppAccessToken({bool refresh = false}) async =>
    'host-session-token-from-your-login-flow';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final host = AssistantHost(
    StarSphereTokenApi(hostAccessToken: myAppAccessToken),
  );
  await host.start(); // after your own sign-in
  runApp(ExampleApp(host: host));
}

class ExampleApp extends StatelessWidget {
  const ExampleApp({required this.host, super.key});

  final AssistantHost host;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Example',
    localizationsDelegates: NexaLocale.delegates,
    supportedLocales: const [Locale('en'), Locale('ar')],
    home: Scaffold(
      appBar: AppBar(title: const Text('Assistant')),
      body: ListenableBuilder(
        listenable: host,
        builder: (context, _) {
          final client = host.client;
          return client == null
              ? const Center(child: CircularProgressIndicator())
              : client.chatView();
        },
      ),
    ),
  );
}
```

What happens when it runs:

1. Your sign-in completes. `AssistantHost.start()` calls your backend once and gets the token, application id and
   gateway.
2. `StarSphere.initialize` uses them. `chatView()` opens a session with the primed token. The SDK renews it through
   your provider.
3. On logout: `await host.client?.signOut()`, then your backend logout.

All Dart code in this guide (complete files and fragments) was checked with `flutter analyze` against SDK 0.2.0
resolved as a git dependency.

---

## 11. Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| Every request fails with `403`, `gatewayErrorCode(e) == 'application_mismatch'`; the platform audit log shows `auth.application_mismatch` | `StarSphereConfig.applicationId` is not the application the token was minted for (wrong environment, copied id, backend switched applications) | Initialize with the `application_id` your backend returns with the token. On change: `dispose()` + `initialize`. |
| Your backend gets `409 token_limit_reached` | The organization is at `max_active_tokens` (all apps, all users, unexpired and unrevoked) | Reuse unexpired tokens per user+device, revoke on logout, shorten TTL, size the cap at about devices × 2 (section 4.3). |
| Users get logged out when Star Sphere has a problem | Your endpoint forwards platform 401/403/409/5xx as 401/403 | Map them as in section 4.4: 503 or 500, never 401/403. |
| Mint fails `422 scope_not_authorized` | `tools:use` requested but the application has no tools enabled | Enable tools (managed tool groups or a published definition with tools), or mint without `tools:use`. |
| The assistant never calls tools | Token lacks `tools:use` (mint response `notes`: `tools_enabled_but_not_in_token`), or `NexaCapability.toolCalling` not requested | Add both. Check `session.has(NexaCapability.toolCalling)`. |
| Voice does not start: `PermissionDeniedException` | No `NexaPermissionHandler` (default denies all) or the user refused | Pass `NexaOverrides(permissionHandler: ...)`, add the native usage strings. |
| Voice fails `403 forbidden` | Token lacks `voice:session` | Mint with `voice:session`. |
| Voice fails `503 voice_busy` / `voice_plan_unavailable` / `voice_unavailable` | Voice capacity is busy or loading (Realtime/GPU), or the previous call is still closing | Retry after `Retry-After`; show "try again shortly". |
| No voice button in `assistantView` | `NexaCapability.liveVoice` not requested | Add it to `requestedCapabilities`. |
| Reviews show as the old confirmation card | Interactions not requested; not granted (organization not enabled by the platform, plan, application switch, `toolCalling`, `tools:use`, or the agent definition uses no provider confirmations or media hosts); or `capabilityFallback` | Set `interactions:`, check `session.grants('interactions')`, enable Dynamic Interactions for the application, and ask the Star Sphere team to confirm your organization is enabled. |
| `ConfigurationException` at `initialize` | `http://` gateway outside local development, unsupported `languageTag`, `clientMetadata` key with `secret`/`token`/`key`, or `initialize` called twice | Fix the config; `dispose()` before re-initializing. |
| `AuthenticationException(retryable: true)` | Your provider threw a non-signed-out exception three times | Check your token endpoint's availability. The SDK keeps retrying on the next request. |
| Signed-out state never clears | `StarSphereSignedOutException` latches the client | Call `client.resumeAuthentication()` after the user signs in again. |
| `422 validation_failed` when a session starts with many device tools | More than 8 `client_tools` | The SDK already caps at `StarSphereToolCallController.maxDeclaredTools` (8). Check custom transports or older builds. |
| `400 missing_sdk_version` / `400 bad_request` (`X-Nexa-App-Id is required`) | A proxy or custom HTTP layer removed SDK headers | Send SDK traffic to the gateway unchanged. |

---

## 12. Supported versions and compatibility

| Item | Value |
|---|---|
| SDK version | **0.2.0** (`nexaSdkVersion`, sent as `X-Nexa-Sdk-Version`) |
| Dart | `^3.12.0` |
| Flutter | `>=3.44.0` (repository CI uses 3.47.7) |
| Android | `minSdk` 24 (SDK plugins; Flutter's default) |
| iOS | 13.0 minimum for the SDK plugins; example apps target 15.0 |
| Web, desktop | Not supported |
| UI languages | `en`, `ar` (RTL supported) |
| SDK REST/SSE contract | `labeeb.sdk/1` (`labeebSdkContractV1`; served at `GET /v1/sdk/contract`) |
| Voice contract | `nexa.voice.v1` (LiveKit) |
| Dynamic UI documents | `nexa.ui/1` (legacy confirmation card) |
| Dynamic Interactions | `interaction/v1` (`interactions`, `interactions.proposal/1`, `interactions.form/1`, `interactions.cards/1`) |
| Client API | `client-api/v1` (`/v1/client/...`, `ssak_` keys); legacy `/v1/server/...` routes remain for `nxk_` keys |
| Device tools declared | at most 8 per session/call |

The wire ids (`labeeb.sdk/1`, `nexa.voice.v1`, `nexa.ui/1`, header names `X-Nexa-*`) are frozen and keep their names.
Changes inside them are additive, and the SDK ignores unknown events and fields. Deprecated `nexa_*` packages and
`Nexa`/`Labeeb*` aliases remain until at least 1.0 (see `MIGRATION.md`).

---

## Appendix: where each fact comes from

SDK repository (this repo):

| Fact | Source |
|---|---|
| Public exports | `packages/star_sphere_sdk/lib/star_sphere_sdk.dart`, `packages/star_sphere_core/lib/star_sphere_core.dart` |
| `StarSphere.initialize`, `StarSphereClient` (chatView, voiceView, assistantView, voice, interactions, createChat, signOut, resumeAuthentication, authState, dispose …) | `packages/star_sphere_sdk/lib/src/nexa.dart` |
| `StarSphereConfig` fields and validation | `packages/star_sphere_core/lib/src/config/nexa_config.dart` |
| `StarSphereInteractionsConfig` | `packages/star_sphere_core/lib/src/config/interactions_config.dart` |
| `StarSphereAuthProvider`, `SessionCredential` | `packages/star_sphere_core/lib/src/auth/session_credential.dart` |
| Refresh skew 30 s / quarter lifetime, collapsed refresh, retry 1 s + 3 s, signed-out latch | `packages/star_sphere_core/lib/src/auth/credential_manager.dart` |
| `StarSphereSignedOutException`, `StarSphereAuthState` | `packages/star_sphere_core/lib/src/auth/auth_state.dart` |
| One refresh-and-retry after 401; `X-Nexa-App-Id`, `X-Nexa-Sdk-Version` headers | `packages/star_sphere_sdk/lib/src/data/network/dio_factory.dart` |
| HTTP status → exception mapping; `gatewayErrorCode`, `gatewayStatus` | `packages/star_sphere_sdk/lib/src/data/network/error_mapper.dart` |
| `server_ended` → one provider re-check | `packages/star_sphere_sdk/lib/src/session/session_manager.dart` |
| `maxDeclaredTools = 8`, declaration priority | `packages/star_sphere_sdk/lib/src/features/tools/labeeb_tool_calls.dart` |
| `NexaClientToolOptions` | `packages/star_sphere_sdk/lib/src/features/media/nexa_conversation_media.dart` |
| Interaction controller (`enabled`, `capabilityFallback`, answers) | `packages/star_sphere_sdk/lib/src/features/interactions/star_sphere_interaction_controller.dart` |
| Voice create, `voice_unavailable` wait, `voice_path` diagnostics | `packages/star_sphere_sdk/lib/src/features/voice/nexa_voice_controller.dart`, `packages/star_sphere_core/lib/src/voice/voice_grant.dart` |
| SDK version 0.2.0 | `packages/star_sphere_sdk/lib/src/version.dart`, `packages/star_sphere_sdk/pubspec.yaml` |
| Dart/Flutter constraints | `packages/star_sphere_*/pubspec.yaml` |
| Android minSdk 24, iOS 13.0 | `packages/star_sphere_realtime/android/build.gradle.kts`, `packages/star_sphere_realtime/ios/star_sphere_realtime.podspec`; example apps: `apps/star_sphere_example/android/app/build.gradle.kts`, `apps/star_sphere_example/ios/Runner.xcodeproj/project.pbxproj` |
| `labeeb.sdk/1` constant | `packages/star_sphere_core/lib/src/config/contract_ids.dart` |
| Generic example | `apps/star_sphere_example/` |
| Interaction rendering and voice rules | `docs/sdk/DYNAMIC_INTERACTIONS.md` |

Star Sphere platform repository (production docs level; branch `migration/star-sphere-agent`, `beb3df6`):

| Fact | Source |
|---|---|
| Onboarding steps, API base `/star-sphere/api/v1` | `docs/CUSTOMER-ONBOARDING.md`; `deploy/aws-shared/starsphere-agent/nginx-star-sphere-api.conf` |
| Mint/revoke routes, body, response, scopes, idempotency, error codes | `contracts/client-api/v1/README.md`, `contracts/client-api/v1/openapi.yaml`, `python/gateway/src/nexa_gateway/api/client_routes.py` |
| Mint logic: TTL bounds, default scopes, `scope_not_authorized`, `token_limit_reached` under tenant lock, Beta cap ≥ 100, extra response fields | `python/gateway/src/nexa_gateway/tenants.py` (`mint_sdk_token`) |
| Active-token count, `max_active_keys` counts `nxk` keys, limit sources | `python/gateway/src/nexa_gateway/policy_limits.py` |
| Platform default 200, token TTL defaults | `python/gateway/src/nexa_gateway/config.py` |
| Demo organization default 20 | `python/gateway/src/nexa_gateway/portal/onboarding.py` |
| SDK request auth (`application_mismatch`, `missing_sdk_version`, `token_expired`, `auth.scope_denied`) | `python/gateway/src/nexa_gateway/auth.py`; `docs/auth-and-sessions.md` |
| Token scopes and prefix | `python/gateway/src/nexa_gateway/security/credentials.py` |
| `422 validation_failed` envelope | `python/gateway/src/nexa_gateway/api/app.py` |
| Contract ids | `contracts/sdk/README.md` |
| Dynamic Interactions capability negotiation and voice limitation | `contracts/interaction/v1/README.md`, `docs/handoff/sdk-dynamic-interactions.md` |
