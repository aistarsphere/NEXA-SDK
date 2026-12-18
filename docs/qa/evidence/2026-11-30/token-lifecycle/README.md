# Star Sphere token lifecycle — incident 2026-11-30 13:46 UTC (16:46 device time)

## Root cause
The failing requests (13:46:13 and 13:46:26 UTC, `invalid_token`) came from the OLD playground app
`com.nexa.nexa_example`, not AMEER: at 16:46 the device log showed the failing requests from pid 5271, `ps` mapped
5271 to `com.nexa.nexa_example`, it was the resumed activity, and `pidof com.starsphere.ameer` was empty. The
playground app authenticates with a fixed developer token, not one minted by AMEER Backend. Its 401 handler
"renewed" to the same token, and every chat-session, conversation and voice-session request re-sent that refused
token (`401 → refreshing credential once → 401` per request; `voice failed: AuthenticationException … Invalid session
token`). AMEER itself never substituted another credential: its provider mints every Star Sphere token through
AMEER Backend (`POST /v1/me/star-sphere/session-token`) and refreshes the AMEER login once on 401.

## SDK fix (`0b0409a`)
- A token refused with 401 is remembered (fingerprint only). A renewal that hands it back fails at once
  (non-retryable `AuthenticationException`), is never cached, and later chat/voice requests fail locally instead of
  re-sending it — the app shows its authentication error instead of looping.
- A 401 for a token another request already replaced reuses the current credential; a renewal in flight is joined:
  concurrent chat + voice 401s cost one renewal.
- Unchanged: proactive refresh before expiry (30 s, or a quarter of the lifetime), single-flight refresh, one retry
  per request, signed-out latch, AMEER provider.

Tests: `star_sphere_core/test/auth/credential_manager_test.dart` (concurrent 401s, stale 401 after renewal, rejected
token handed back, expired token), `star_sphere_sdk/test/security/token_lifecycle_test.dart` (invalid token renewed
once + retried once, concurrent chat+voice 401s, no repeated sends of a refused token — fails without the fix,
expired token renewed before sending). Existing AMEER tests cover login refresh (401 → refresh → retry, refresh 401 /
403 → signed out, concurrent callers, retry limits). All suites pass (core 276, ui 122, realtime 60, sdk 852, app 241).

## Device (Nubia, AMEER, build `0b0409a`), 17:49–17:50 device time
| Check | Result |
|---|---|
| AMEER login had expired: `session-token -> 401`, AMEER session refreshed, fresh Star Sphere grant minted | PASS |
| Same token end to end: grant fp `9882324c` → "credential to SDK fp=9882324c" → "requests use credential fp=9882324c" | PASS |
| Chat session started, assistant replied | PASS |
| Voice session created with AMEER's token: `POST /v1/sdk/voice/sessions` 201, no 401 | PASS (`01-…`) |
| Call media | FAIL, not auth: first call `room_connect_failed MediaConnectException`; second call connected the downlink (sub ICE connected) but the uplink (pub) stayed ICE "checking" with 0 packets → "Microphone audio is not reaching the voice server" on Wi-Fi "CTW" (`02-…`). Separate network/media issue. |
| Also seen | `Unsupported event "session_ended": voice_ended is not one of the supported values` — the platform sends a reason the SDK parser does not know; the event is dropped (separate compatibility defect). |

## Follow-ups (same day)
- Playground app `com.nexa.nexa_example` uninstalled from the Nubia (user approved); only AMEER remains.
- `session_ended {reason: voice_ended}` is now parsed (unknown reasons → `serverEnded`), commit `909d6fd`.
- Call media on Wi-Fi "CTW", investigated:
  - Failed call (17:50): the publisher (uplink) connection only formed host-candidate pairs to LiveKit UDP 7882;
    217 STUN checks, 0 responses (`diagnosis: no_stun_responses`); the ICE-TCP pair (7881) stayed `waiting` and was
    never tried. The subscriber (downlink) on the same server port connected via its srflx candidate.
  - Retest at 18:34 on the same Wi-Fi: the publisher connected at once via `local=srflx → host/udp 7882`, the call
    reached `listening` with audio flowing, and the user hang-up ended cleanly (`voice.ended {reason: user}`, no
    error, no unsupported event).
  - Conclusion: intermittent uplink ICE failure (NAT mapping / UDP path or server not answering the publisher's
    checks), not authentication and not deterministic. Candidate client mitigation (not implemented, needs approval):
    when the publisher stays `checking` with `no_stun_responses` while the subscriber is connected, trigger one ICE
    restart / LiveKit reconnect before ending the call with "Microphone audio is not reaching the voice server".
    Server-side check for the Star Sphere/LiveKit owner: publisher STUN handling on UDP 7882 and ICE-TCP 7881 availability.

## Authentication lifecycle and automatic logout (build `f89bbab`, Nubia, ~18:40–18:55 device time)
Root cause of the remaining gap: an AMEER refresh already in flight when sign-out started could finish afterwards
and write the rotated tokens back, quietly restoring the session after the wipe. Fix `f89bbab`: `AmeerAuthSession.close()`
runs first in sign-out; a refresh that lands after it is discarded and ends as `signed_out`. Also a dev-only Settings
action, "DEV: invalidate refresh session", to make AMEER refuse the refresh on purpose.

| Check | Result |
|---|---|
| Expired AMEER access token (DEV discard access): `/v1/me 401 → refresh 200 → rotated pair stored → /v1/me 200`; chat then started and the assistant replied | PASS |
| Revoked AMEER refresh (DEV invalidate refresh session): `/v1/me 401 → refresh 401 → SDK chat session DELETE 204 → session.ended signed_out → auth.signed_out {local_data_cleared: true} → logout (401 ignored) → "signed out everywhere (sdk, logout, google, storage)"` → sign-in screen | PASS (`03-…`) |
| Cold restart after the logout: `startup: stored session none`, sign-in screen, nothing restored | PASS (`04-…`) |
| Sign in again: `auth/google 200 → session stored → new grant fp=bce804ab` (before the logout `75c1febe`) → SDK and requests use `bce804ab`; no earlier credential reused | PASS |
| Voice call after sign-in: publisher ICE `srflx/udp`, uplink packets flowing, `listening`; hang-up → `voice.ended {reason: user, rejected_events: 0}`, `DELETE /v1/sdk/voice/sessions/… 200`, no "Unsupported event", audio mode back to NORMAL | PASS |
| Invalid Star Sphere token renewed once / replacement refused → terminal, no repeat sends / concurrent chat + voice 401s share one renewal | Unit/integration tests only (`token_lifecycle_test.dart`, `credential_manager_test.dart`); NOT TESTED on device (the platform can't be made to refuse a token on demand) |
| Signing in as a *different* Google account | NOT TESTED (only one account on the Nubia); the same wipe path is covered by `ameer_session_controller_test.dart` |

Tests at `f89bbab`: core 278, sdk 852, app 244; `flutter analyze` 0 issues.
