# AMEER on the new Star Sphere application — device E2E (2026-11-29, ~22:00–22:30 local)

Platform release `e470b75`; AMEER Backend `e4171cd` (as reported). Application `app_ITLwCcHMGEt1n5Q-uXnjHg`.
Builds (debug-signed test APKs, `NEXA_DEV_TOOLS=true`): `f68ae24` (Xiaomi), `9dc0fa9` (Nubia NX679J, Android 13,
Google Play services). Evidence: SDK diagnostics in logcat (no tokens, no message text).

## Identity and token flow
| Step | Result |
|---|---|
| Xiaomi (stored session): session-token 401 → `/v1/auth/refresh` 200 → session-token 200 | PASS |
| Nubia (fresh install): Google consent → `POST /v1/auth/google` 200 → session-token 200 | PASS |
| Grant `application_id=app_ITLwCcHMGEt1n5Q-uXnjHg`, `base_url=https://52.58.22.19/nexa/api`, scopes chat:read,chat:write,sessions:create,tools:use,voice:session, TTL 600 s | PASS |
| SDK initialised with the returned application id; `/v1/sdk/*` calls 2xx (no `application_mismatch`) | PASS |

## Capability negotiation (`POST /v1/sdk/sessions` 201)
```
requested_tokens: interactions,interactions.proposal/1,interactions.form/1,interactions.cards/1
granted_tokens:   interactions,interactions.cards/1,interactions.form/1,interactions.proposal/1,textChat,toolCalling
chat.interactions_session {"granted":true,"renderers":3}   GET …/interactions?open=true 200 (0 open)
```
(Earlier the same day on the old S1 application: none granted.)

## Tools in real chat sessions (server-executed)
| Request | Tool calls | Reply |
|---|---|---|
| burger restaurant in Baghdad + menu (1st) | `food.search_restaurants` ✓, `food.menu` ✓ | FAILED `inference_unavailable` (retryable) |
| same (2nd) | `food.search_restaurants` ✓ | PASS — real data: no burger restaurant open now |
| any open restaurant + menu | `food.search_restaurants` ✓, `food.menu` ✓ ×2 | PASS (menu listed) |
| add two of the first meal to the cart, do not place | `food.account` ✗ failed | PASS text: ordering system not available |
| latest news in Iraq | `news.iraq` ✓ (news cards rendered) | FAILED `tool_decision_invalid` (retryable) |
| last Real Madrid score | `sports.matches` ✓ | FAILED `tool_decision_invalid` (retryable) |

No `interaction_presented` / `interaction_updated` event was received: the restaurant results carry no cards
document and no order proposal was created (cart/ordering unavailable, real ordering disabled).

`GET /v1/sdk/tools` still lists 60 platform tools and no `food.*` (the catalogue does not include the application's
provider tools); the SDK does not depend on it for server tools.

## Mobile bug found and fixed
A reply that failed before any text (after its tools ran) was hidden entirely — the failure was silent. Fixed in
`9dc0fa9` (failed status always shows its error row); verified on the Nubia (screenshot 12).

## Standard Voice (Nubia, `vs_7EEaspz0mHli1ULoAqJkaQ`, ~22:31–22:36 local, user speaking Arabic)
| Check | Result |
|---|---|
| Voice session 201, `voice_path: standard`, `tools_enabled: true`, agent ready | PASS |
| Arabic transcripts → thinking → speaking → listening; 4 spoken replies | PASS |
| Tools during voice: `food.search_restaurants` ✓, `food.search_meals` ✓ ×2 / ✗ ×1, `food.menu` ✗ ×1, `food.account` ✗ ×1 | PARTIAL (failures on AMEER Backend) |
| Assistant spoke real menu items and prices from AMEER data | PASS |
| `llm_error` turns (recoverable, back to listening) | 2 — platform |
| Interaction events during voice | none sent (no cards/proposal produced) |
| End: `voice.ended reason=user`, DELETE 200, teardown 550 ms, audio mode back to NORMAL | PASS |

## Not tested
Dynamic Interactions with a real proposal or cards (none produced by the platform), on-screen approval during voice.
