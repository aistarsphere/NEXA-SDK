# Star Sphere Agent: new-backend deployment handoff (Flutter SDK)

Written 2026-11-28 on branch `integration/sdk-hardening`. For the platform team deploying the **new** Star Sphere
Agent Client API. Production currently runs an older gateway; features it lacks are not SDK defects, and the SDK
does not relax security or re-add legacy behaviour for it.

## 1. What the SDK expects

Base: `gatewayBaseUri` from the host config, e.g. `https://<host>/nexa/api`. All routes below are relative to it.
Contract snapshot: `docs/contracts/labeeb-sdk-1/contract-1.0.0.json`.

**Transport rules the SDK enforces (do not rely on anything else):**

- https for every non-loopback host; LiveKit URLs `wss://`.
- The bearer token goes only to the gateway's scheme, host, port and base path. Server-supplied paths (for example
  `reconnect.token_refresh_path`) must be **relative** to the base; an absolute URL is refused. Do not redirect
  authenticated requests to another host: dart:io drops `Authorization` on a cross-host redirect, so they arrive
  unauthenticated.
- Ids (conversation, session, tool call, asset, voice session) are sent as one percent-encoded path segment. Ids must
  not contain `/`, and `.` / `..` are refused.

**Headers sent on every request:** `Authorization: Bearer <session token>` (opaque to the SDK), `X-Nexa-App-Id`,
`X-Nexa-Sdk-Version` (`0.2.0`), `X-Nexa-Installation-Id` (anonymous, app-scoped), `X-Request-Id`. Uploads add
`X-Nexa-Filename`. The SDK reads `x-request-id` / `x-nexa-request-id` and `retry-after` from responses and the
error body `{"error": {"code", "message"}}`.

**Routes used** (contract `labeeb.sdk/1`, voice `nexa.voice.v1`):

| Area | Routes |
|---|---|
| Contract, tools | `GET /v1/sdk/contract`, `GET /v1/sdk/tools` (scope `tools:use`) |
| Chat sessions | `POST /v1/sdk/sessions` (with `conversation_id`, `client_tools`), `GET .../sessions/{id}/events/stream?after=` (SSE), `GET .../sessions/{id}/events?after&wait_ms` (long-poll), `POST .../messages`, `POST .../messages/{id}/cancel`, `POST .../tool-actions`, `POST .../permissions/{id}`, `DELETE /v1/sdk/sessions/{id}` |
| Tool calls | `GET/POST .../sessions/{sid}/tool-calls/{id}` (`/approval`, `/result`, `/cancel`) |
| Conversations | `POST/GET /v1/sdk/conversations` (`client_ref` idempotent per subject; `cursor`, `limit`, `kind`), `GET/PATCH/DELETE .../conversations/{id}`, `GET .../{id}/messages?before_seq`, `POST .../{id}/voice-turns`, `POST .../{id}/assets` |
| Assets | `GET /v1/sdk/assets/{id}`, `GET .../{id}/content`, `DELETE .../{id}` |
| User data | `GET/PUT/DELETE /v1/sdk/me/preferences`, `DELETE /v1/sdk/me/assistant-data`, `GET /v1/sdk/assistant` |
| Voice | `POST /v1/sdk/voice/sessions`, `GET/DELETE .../{id}`, `GET .../{id}/config` (effective configuration), `POST .../{id}/token` or the relative `token_refresh_path` |

**Token scopes** the host backend should mint: chat (`chat:*`), `voice:session` for live voice, `tools:use` for the
tool catalogue and tool calls, `assets:write` for uploads. The SDK sends what it gets; missing scopes surface as the
gateway's own `403` codes.

**Auth seam (host side, not the gateway):** the host's backend mints tokens. On `401` after its own refresh or a
`403 account_disabled / subject_blocked`, the host throws `StarSphereSignedOutException`; the SDK then stops
renewing and closes chat and voice. A session ended with `server_ended` triggers one credential re-check.

## 2. Tests that need the new backend

Everything else runs offline (`tool/check.sh`: unit, widget, contract and the local reference gateway).

| Test | Needs | How to run |
|---|---|---|
| `packages/star_sphere_sdk/test/live/labeeb_live_test.dart` | A deployed gateway, an application id and a developer session token with the scopes above | `flutter test test/live/labeeb_live_test.dart --dart-define-from-file=$HOME/.nexa/nexa_dev.json` (keys `NEXA_REAL_BACKEND=true`, `NEXA_GATEWAY_URL`, `NEXA_APP_ID`, `NEXA_DEV_SDK_TOKEN`; the file never enters the repo) |
| `apps/ameer-assistance-app/integration_test/real_backend_voice_test.dart` | The above plus a LiveKit agent; a phone or simulator with a microphone | `flutter test integration_test/real_backend_voice_test.dart -d <device> --dart-define-from-file=...` |
| Generic example against a gateway | A company token endpoint that mints session tokens | `apps/star_sphere_example/README.md` |
| Device acceptance (voice): Huawei mic released after end, iPhone voice | Real phones and the new backend | `docs/qa/` sheets; not run on this branch |

## 3. Verifying a deployment

1. `GET /v1/sdk/contract` returns `labeeb.sdk/1` and the tool and error sets the snapshot lists. Diff it against
   `docs/contracts/labeeb-sdk-1/contract-1.0.0.json`; update the snapshot and `labeeb_sdk_1_test.dart` if it moved.
2. Run the live test file above with a fresh token: conversation create, send, streamed reply (SSE; long-poll
   fallback if a proxy breaks streaming), history list/open/rename/delete, preferences, assistant profile.
3. `GET /v1/sdk/tools` returns 200 with the token's `tools:use` scope (it returned 403 on the old gateway).
4. Voice: create a session; `token_refresh_path`, if present, is relative; `GET .../config` returns the effective
   configuration; `DELETE` ends it; spoken turns appear in `GET .../messages` after the call.
5. Run the generic example against the deployment with a minted token: chat, headless chat, voice, list and resume,
   sign-out and switch user (the second user must not see the first user's conversations).
6. Check the gateway's logs: no request arrives with an absolute or `..` path, and the request ids (`X-Request-Id`)
   match the SDK's diagnostics.
