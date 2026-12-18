# Runtime integration audit — Dynamic Interactions + restaurant tools (2026-11-29, ~17:10–17:25 local)

Device: Huawei CTR-L81 (Android 12, microG). Package `com.starsphere.ameer` 0.1.0 (1), SDK `0.2.0`.
Builds: food tests 1–2 on `ef768d9` (installed 17:01:54); tests 3–4 on `54e0172`/`ae50a42` (diagnostics only, see
below). All release APKs debug-signed for testing, `NEXA_DEV_TOOLS=true`. Production: AMEER Backend
`https://52.58.22.19/ameer`, Star Sphere `https://52.58.22.19/nexa/api`, application `app_1Atzjgrw-kFLRCyF-OojKQ`.

## Evidence (SDK diagnostics from logcat; no tokens, no message text)

Capability negotiation (`POST /v1/sdk/sessions` 201):
```
session.started {"granted":"textChat,toolCalling","not_granted":"richResults,liveVoice","interactions":false,
 "requested_tokens":"interactions,interactions.proposal/1,interactions.form/1,interactions.cards/1",
 "granted_tokens":"textChat,toolCalling"}
chat.interactions_session {"granted":false,"renderers":0}
```
→ the app requests all four interaction tokens; the platform grants none of them to AMEER's application.

Tool catalogue offered to AMEER (`GET /v1/sdk/tools` 200): 60 tools, 55 available, 5 unavailable. Available:
device.*, maps.open_directions, places.search_nearby, places.search_text, file.*, web.*, news.*, sports.*,
browser.open_url, app.theme.*, jobs.*, jira.* (26), action.confirm, weather.forecast, voice.profile.*.
Unavailable: vision.analyze, image.generate, image.edit (no_model_selected), ocr.extract (not_enabled_for_application),
video.search (requires_configuration). **No `food.*` / restaurant tool is offered.**

Food request in chat ("find me a burger restaurant to order from", and "I want to order food for dinner…"):
```
tool.call {"tool":"device.location.get_current","side":"client","status":"awaiting_approval"}
```
→ the agent starts the location → places flow. No `interaction_presented` / `interaction_updated`, no unsupported
event logged.

## Results
| # | Check | Result |
|---|---|---|
| 1 | Installed build = `ef768d9` (later `ae50a42`), SDK 0.2.0 | PASS |
| 2 | `StarSphereConfig.interactions` = all for AMEER | PASS (`requested_tokens` above) |
| 3 | Capability request and response captured | PASS |
| 4 | Platform grants interactions to AMEER | NO — not granted (`interactions:false`) |
| 5 | Real interaction events reach the SDK / render in chat | BLOCKED — none sent (not granted, no provider tools) |
| 6 | Forms during Standard Voice playback | BLOCKED — no proposals exist for AMEER |
| 7 | Real approval with revision + payload_version | BLOCKED (unit tests + preview only) |
| 8 | Developer preview separate from real interactions | PASS (code: `const InteractionsPreviewPage()` has no client; own controller over a local fake API; reachable only from the dev Settings tile) |
| 9 | Food request → restaurant tools | NO — not offered; agent uses device.location + places |

Note: `liveVoice` is also not granted on the chat session, yet voice sessions are created (201) — unchanged
from earlier tests (voice uses its own route).
