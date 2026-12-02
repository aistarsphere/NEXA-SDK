# AMEER authentication: setup and run modes

> **Moved 2026-12-01.** The AMEER app is no longer in this repository; it is `app/` in `aistarsphere/ameer`. Paths written here as `apps/ameer-assistance-app/…`, and the scripts `tool/build_qa_apk.sh`, `tool/check_android_build_rules.sh` and `tool/branding/`, now live there. This file is kept as a record and is maintained in the AMEER repository from now on.

The AMEER app (`apps/ameer-assistance-app`, package/bundle `com.starsphere.ameer`) has two build-time modes.
Reference for the API and SDK side: [AMEER_MOBILE_HANDOFF.md](../AMEER_MOBILE_HANDOFF.md).

| | Development mode | AMEER mode |
|---|---|---|
| Switch | `AMEER_BASE_URL` not set | `--dart-define=AMEER_BASE_URL=...` |
| Sign-in | none | Google, then AMEER Backend session |
| SDK token | `DevTokenAuthProvider` (secrets file) or the local reference gateway | `AmeerAuthProvider` (AMEER mints it) |
| Star Sphere app id / gateway | `NEXA_APP_ID` / `NEXA_GATEWAY_URL` | from `POST /v1/me/star-sphere/session-token` |
| Release builds | internal test builds only (`NEXA_DEV_TOOLS=true`) | required for production |

Startup refuses these configurations (`AmeerConfig.problem`, tested in `test/ameer/ameer_config_test.dart`):
a release build without `AMEER_BASE_URL` (unless `NEXA_DEV_TOOLS=true`); a release AMEER build that contains
`NEXA_DEV_SDK_TOKEN` or uses `http`; AMEER mode without `GOOGLE_WEB_CLIENT_ID`; or AMEER mode combined with
`NEXA_USE_MOCK` or `NEXA_REAL_BACKEND`. In AMEER mode the development token is never compiled in.

## Dart defines

| Define | Value |
|---|---|
| `AMEER_BASE_URL` | AMEER Backend base URL, routes appended (`<base>/v1/auth/google`). `https` gives `NexaEnvironment.production`. `http` is allowed only in debug/profile builds and gives `development`. |
| `GOOGLE_WEB_CLIENT_ID` | The **Web** OAuth client ID: the ID-token audience (Android `serverClientId`). |

Keep them in a local file outside the repository, for example `~/.nexa/ameer.json`:

```json
{ "AMEER_BASE_URL": "https://<ameer host>/<prefix>", "GOOGLE_WEB_CLIENT_ID": "<WEB_CLIENT_ID>.apps.googleusercontent.com" }
```

## iOS: `ios/Flutter/Google.xcconfig`

`Info.plist` reads `GIDClientID`, `GIDServerClientID` and the `CFBundleURLTypes` scheme from build settings.
`Debug.xcconfig` and `Release.xcconfig` (Profile uses Release) include the git-ignored `Google.xcconfig` with
`#include?`:

```sh
cp apps/ameer-assistance-app/ios/Flutter/Google.xcconfig.example apps/ameer-assistance-app/ios/Flutter/Google.xcconfig
# fill GOOGLE_IOS_CLIENT_ID, GOOGLE_WEB_CLIENT_ID, GOOGLE_REVERSED_CLIENT_ID
```

Without it the values are empty. Development mode still works, but AMEER sign-in on iOS does not.

ATS: the `NSAllowsLocalNetworking` exception (http on a local address) is removed from Release and Profile builds
by the "Thin Binary" build phase. Only Debug builds keep it.

## Google Cloud console (AMEER project)

| Client | Configuration |
|---|---|
| Web | The ID-token audience: the `GOOGLE_WEB_CLIENT_ID` dart-define and the same key in `Google.xcconfig` (iOS `GIDServerClientID`). |
| Android | Package `com.starsphere.ameer`, SHA-1 of **each** signing key (debug, upload, Play app signing). Not referenced by the app. |
| iOS | Bundle id `com.starsphere.ameer`. Goes into `GOOGLE_IOS_CLIENT_ID`; reversed into `GOOGLE_REVERSED_CLIENT_ID`. |

- AMEER Backend's `AMEER_GOOGLE_CLIENT_IDS` lists all three.
- While the consent screen is in testing, every tester must be a listed test user.
- No Firebase, no client secret, no JSON key files.
- Google sign-in needs Google Play services or microG (Credential Manager). The test Huawei (microG) signed
  in successfully on 2026-11-28; Huawei phones with neither cannot.

## Running

```sh
F=~/development/flutter-3.47.7/bin/flutter
cd apps/ameer-assistance-app
# Development mode (dev SDK token, unchanged):
$F run --dart-define-from-file=$HOME/.nexa/nexa_dev.json
# AMEER mode:
$F run --dart-define-from-file=$HOME/.nexa/ameer.json
# AMEER mode, internal QA build (profile + developer tools: AMEER call status
# log lines, "discard access token" action):
$F build ios --profile --dart-define-from-file=$HOME/.nexa/ameer.json --dart-define=NEXA_DEV_TOOLS=true
```

The three build kinds (store release, internal QA with developer tools, debug), their exact commands and what
the Android and iOS builds refuse are in [RELEASE.md](RELEASE.md). In short: the Android QA build is
`tool/build_qa_apk.sh <defines.json>` (release APK, debug-signed, version `-qa`); on iOS a QA build is a
profile or release build onto a tethered iPhone, and a Release archive (`flutter build ipa`) with
`NEXA_DEV_TOOLS=true` is refused. The Profile configuration is not checked by that guard.

Do not pass both files to one build. In AMEER mode the dev token is ignored, and a release build refuses it.

Internal QA builds (`NEXA_DEV_TOOLS=true`, AMEER mode) write evidence to `ameer_qa.log` in the app support
directory: the `[ameer]`/`[google]` lines and the SDK diagnostics (method, path, status, error code), with UTC
times. Token-shaped strings are masked. Read it with
`xcrun devicectl device copy from --domain-type appDataContainer --domain-identifier com.starsphere.ameer
--source "Library/Application Support/ameer_qa.log" ...` or `adb shell run-as com.starsphere.ameer cat
files/ameer_qa.log`. Debug and QA builds also log the ID token's `aud`/`azp`/`iss`, never the token.
Device results for 2026-11-28: `docs/qa/evidence/2026-11-28/ameer-auth/README.md`.

Debug builds with `GOOGLE_WEB_CLIENT_ID` set also show **Settings → Developer → Google sign-in check**. It runs
Google `authenticate()` only and shows the ID token's `aud`, `azp` and `iss`. The token itself is discarded:
it is not sent anywhere and not logged.

## How it works (code: `apps/ameer-assistance-app/lib/ameer/`)

- `AmeerApi`: HTTP client for API v1. It decodes `{"error":{code,message,retryable}}`, reads `Retry-After`,
  and applies a 15 s timeout. Debug and dev-tools builds log only `method path -> status`.
- `SecureAmeerSessionStore`: `flutter_secure_storage`. On iOS this is the Keychain (this device only, after
  first unlock). On Android it is Keystore-backed and excluded from cloud backup and device transfer
  (`res/xml/backup_rules.xml`, `data_extraction_rules.xml`).
- `AmeerAuthSession`: holds the token pair.
  - A Bearer `401` refreshes once and retries. A second `401`, or a refresh answering `401`/`403`, means
    signed out. `403 account_disabled` means signed out.
  - Only one refresh runs at a time; concurrent callers share it. A late `401` for an already-replaced access
    token retries without refreshing again.
  - The rotated pair replaces the old one in memory and storage before any retry. If storage can't be
    written, the spent pair is deleted so it is never replayed.
  - A refresh that got no response is re-sent with the same token only inside 25 s (AMEER's replay grace is
    30 s).
  - `429` and `5xx` are transient. After a `429`, refresh fails fast until `Retry-After` has passed.
- `AmeerAuthProvider`: the SDK's `StarSphereAuthProvider`. `prefetch()` returns the application id and
  gateway. A `403` (`account_disabled`, `subject_blocked`) throws `StarSphereSignedOutException`; everything
  else is transient.
- `AmeerSessionController`: handles bootstrap, sign-in, sign-out and account switch.
  - Bootstrap:
    - A stored session connects without Google.
    - With no session, the app shows the sign-in screen.
    - A network failure or `503 star_sphere_unavailable`/`not_configured` keeps the user signed in. The app
      shows "can't connect" or "assistant unavailable", with the account, Try again and Sign out, and retries
      automatically with back-off (10 s, 30 s, 1 min, 2 min, 5 min, then every 5 min). The SDK is
      initialised only once AMEER returns a token; there is no dev-token fallback.
  - Sign-out runs SDK `signOut()`, then `POST /v1/auth/logout`, then Google `signOut()`, then the secure
    storage is cleared, then the client is disposed. It runs the same way when the SDK's `authState`
    becomes `signedOut`.
  - Account switch: sign out, then sign in. A new provider and a new client are created (handoff Option B).
- `AmeerGate`: the app's routes exist only while the session is ready. The signed-in tree is rebuilt for each
  client. Conversations are the SDK's server-owned ones (`client.history` uses `LabeebConversationsApi` with
  a real gateway); `signOut()` empties the local cache (`star_sphere_history.json`, `star_sphere_pending.json`,
  `nexa_media/`).

Tests: `apps/ameer-assistance-app/test/ameer/`.
