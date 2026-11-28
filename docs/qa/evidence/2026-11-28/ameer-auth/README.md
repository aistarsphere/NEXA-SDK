# AMEER auth: real-device evidence (2026-11-28)

Branch `integration/star-sphere-ameer`. AMEER Backend `<AMEER_BASE_URL>` (https, Let's Encrypt IP certificate,
normal system trust, no pinning). Google OAuth clients: the AMEER project's Web, iOS and Android clients. Their
values are kept in git-ignored local config only.

Evidence comes from the app's token-free log: `[ameer]`/`[google]` lines with UTC times, mirrored to
`ameer_qa.log` in internal `NEXA_DEV_TOOLS` builds. It holds method, path and status only: no tokens, ID
tokens, emails or names. UTC markers were sent to the owner for cross-checking against the backend log;
no confirmation from the server side is recorded here.

## Devices and builds

| Device | Build | Use |
|---|---|---|
| iPhone 15 "LMS-QS" (iOS 27, wireless) | AMEER mode, **profile** + `NEXA_DEV_TOOLS=true`, signed (codesign verified; no ATS exception in the built Info.plist) | steps 2–5, 7; production chat/voice |
| Huawei CTR-L81 | development mode (dev SDK token), debug | dev-path regression (below) |
| Huawei CTR-L81 (microG) | AMEER mode, debug | steps 1–7 on Android, production chat/voice |
| Xiaomi 2ba15772 | — | not attached |

A wireless **debug** run on the iPhone could not attach: `flutter run` found no Xcode build settings over
wireless, then the Dart VM service was not discovered (mDNS). A debug build cannot launch on iOS without a
debugger, so the internal profile QA build was used for every iPhone step.

## Results

Android = Huawei CTR-L81, AMEER-mode **debug** build. It has microG, which provides Google sign-in through
Credential Manager, so this is not a stub. iPhone = profile QA build. Times are UTC, 2026-11-28.

| # | Check | Android (Huawei, microG) | iPhone 15 | Evidence |
|---|---|---|---|---|
| 1 | Google side: `aud` = Web client, `azp` = platform client, `iss` | **PASS** 21:04:25 (`aud` = Web ID ✓, `azp` = Android ID ✓, `iss` = `https://accounts.google.com`); again at 21:11:07 | **OPEN**: the sign-in ran on the debug build that could not attach. The backend accepts all three client IDs, so `aud` = Web ID via `GIDServerClientID` is unproven on iOS; needs one owner sign-out + sign-in on the QA build | `[google] id token aud=… azp=… iss=…`; values compared locally, not recorded here |
| 2 | Sign-in: `POST /v1/auth/google` → 200, tokens in secure storage, user shown | **PASS** 21:04:26: 200, "session stored", account card in Settings | not observed directly: the sign-in ran on the debug build without a log; a stored session existed at 20:31:34 ("stored session found") | `[ameer] POST /v1/auth/google -> 200` |
| 3 | Kill and relaunch: signed in, **no Google call** | **PASS** 21:09:29 | **PASS** 20:31:34, 20:45:54, 20:58:55 | "startup: stored session found", no "google sign-in started" |
| 4 | Refresh: 401 → refresh once → retry; rotated pair persisted; relaunch and refresh again | **PASS** 21:09:17 (DEV discard: `/v1/me` 401 → refresh 200 → 200); 21:09:43 after relaunch: refresh 200 again | **PASS** 20:45:19, natural 15-min expiry: session-token 401 → refresh 200 → session-token 200 | "refresh ok (attempt 1); rotated pair persisted" |
| 5 | `503 not_configured`: "assistant unavailable", still signed in, retry with back-off | n/a (the backend minted by then) | **PASS** 20:31:34–20:40:19: 503 retried at +10 s, +30 s, +1 min, +2 min, +5 min; account card, Try again and Sign out shown; at 20:45:19 the retry succeeded and the SDK initialised | screen plus `connect: AmeerApiException(503 not_configured)` lines |
| 6 | Logout order; relaunch stays signed out; next sign-in shows the picker | **PASS** 21:10:30: SDK `auth.signed_out` (local data cleared) → `POST /v1/auth/logout` 204 → Google sign-out → secure storage empty (`<map />`) → sign-in screen. 21:10:54 relaunch: "stored session none". 21:11:03 the microG chooser launched and completed without a tap (single account); account-picker behaviour on real Play services is unverified | **OPEN** (owner taps not done) | log order; prefs file contents |
| 7 | No crash | **PASS** (no `FATAL` in logcat) | none observed (app ran throughout; device crash logs not pulled) | logcat / app ran throughout |

### Production chat and voice (AMEER token → Go Gateway)

Grant from `POST /v1/me/star-sphere/session-token`: `application_id=<application_id>`,
`base_url=https://<host>/nexa/api`, scopes `chat:read, chat:write, sessions:create, tools:use,
voice:session`, TTL 600 s.

| Path | iPhone 20:59 | Android 21:04–21:06 |
|---|---|---|
| `GET /v1/sdk/assistant`, `GET /v1/sdk/conversations` | 200, 200 | 200, 200 |
| `POST /v1/sdk/conversations`, `POST /v1/sdk/sessions` | 201, 201 | 201, 201 |
| `GET /v1/sdk/tools`, SSE `GET /v1/sdk/sessions/<id>/events/stream` | 200, 200 (no long-poll fallback needed) | 200, 200 |
| `POST /v1/sdk/sessions/<id>/messages` | 202 → assistant completed (`stop`) | 202 → assistant completed (`stop`) |
| `POST /v1/sdk/voice/sessions` → LiveKit | 201; room connected in 1.26 s; media `<host>:7882/udp`; agent ready | 201; listening |
| Voice mute / end | mute: mic silenced in 2 ms; end `reason=user` | mute: outbound packets frozen; end: `DELETE /v1/sdk/voice/sessions/<id>` 200 |
| Tool call in the call | approval 200, result 200 | — |
| Mic after end (Android) | — | `MODE_NORMAL`, no active recorder for 2 min; no reopen |

No status ≥ 300 and no `error_code` on any SDK request.

### Server-side observation

`POST /v1/sdk/sessions` grants `textChat, toolCalling` but not `liveVoice` / `richResults`, although the app
requests them and the token carries `voice:session`. Voice works through `/v1/sdk/voice/sessions`.

Conversations do persist across logout and re-login: `conv_CzIvcmEdk5Z4ZGoJ5_R_Zw` (created 21:04:55) was
listed again after re-login and relaunch (fresh `GET /v1/sdk/conversations` 200 at 21:17:20). An earlier
"empty list" reading was a screenshot taken before the list response arrived, and is retracted.

## Development path (Huawei, AMEER_BASE_URL not set)

| Check | Result | Evidence |
|---|---|---|
| Chat turn | PASS | `POST …/sessions/<id>/messages` → 202; reply rendered (screenshot kept locally) |
| Voice start / mute / end | PASS | phase listening, mic packets flowing; muted (0/s); ended; audio mode back to `MODE_NORMAL`, empty mode owner |
| Settings diagnostics | PASS | voice effective configuration shown (fetched 20:08:09Z) |
| Crash | PASS | no `FATAL` in logcat |

The install was gated: `Actual mode = MODE_NORMAL` with an empty `Mode owner:` was checked before installing.
`com.starsphere.ameer` installed alongside `com.nexa.nexa_example`.
