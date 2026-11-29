# AMEER cards in chat and voice — device evidence (2026-11-30)

Device: Nubia NX679J (`bf5c6761`), Android, AMEER app `com.starsphere.ameer` on application
`app_ITLwCcHMGEt1n5Q-uXnjHg`, production Star Sphere + AMEER Backend. QA build (release mode, debug-signed for local
testing only; not a release artifact), branch `feature/dynamic-interactions`.

## Chat (PASS on device)

| Step | Result | Evidence |
|---|---|---|
| "show me burger restaurants" | `food.search_restaurants` ok → `interaction_presented kind:cards` → list "المطاعم" rendered with the provider's "ما ياخذ طلبات" badge; Select was disabled — **not provider data but the pending bug below** (fixed in `1706267`: the same search as the first message of a new chat now shows Select enabled on every card) | `01-restaurant-cards-closed.jpg`, `06-restaurant-cards-AFTER-fix.jpg` |
| Next search | previous cards `superseded (new_cards)`, new meal cards with price, facts, description | `02-meal-cards.jpg` |
| Select (build `4a51ade`) | answer 200 → card "تم الاختيار", assistant follows up, **but an empty "You said:" bubble** appeared | `03-selected-empty-bubble-BEFORE.jpg` |
| A list presented while `pending` (builds up to `6e0b3df`) | **every Select disabled** unless the view was re-read later (a superseded list fetches its successor, which is why later lists in a chat were enabled) | `04-select-disabled-BEFORE.jpg` |
| After `d96f537` + `1706267` | `interaction_updated → presented` triggers one `GET …/interactions/{id}` (200, 421 ms), all Selects enabled at once; Select → `user_accepted select-itx_…`, no bubble (0 empty user rows), one "تم الاختيار", Arabic follow-up | `05-selected-AFTER-fixes.jpg` |

Diagnostics lines are ids, states and sequence numbers only (no text, no values).

## Voice (PASS on device, build with `562ec48` + fingerprint diagnostics)

Real AMEER call (user speaking, Arabic: "شنو الاكلات اللي عندك؟"):

- `voice.created granted_capabilities=toolCalling,interactions,interactions.proposal/1,interactions.form/1,interactions.cards/1`
  and `voice.interactions_session {granted: true, renderers: 3}`: the call's tool session negotiated the renderers.
- On the tool session (`ses_X57s…`, not the chat session): `food.search_restaurants` → cards presented → view
  re-read (200) → `food.menu` → previous cards `superseded (new_cards)` → menu cards presented and re-read.
- The menu cards (title, section, price, description) show in the panel above the call controls while the call
  runs; Select is disabled (cards are display-only in a call, §9.1). `07-voice-call-menu-cards.jpg`.

## The 401 "Invalid session token" of 22:17:55–22:18:10 UTC (not an AMEER app defect)

Android usage stats: the app resumed at 22:17:52 UTC was `com.nexa.nexa_example` (the SDK playground build installed
2026-11-26), not AMEER (`com.starsphere.ameer`). The playground authenticates with a fixed developer token, never
asks AMEER for one, and its "refresh" returns that same token, hence no issuance on Star Sphere and 18 rejected
requests. That run printed no `[ameer]` and no `[nexa diag]` lines, which every AMEER run does.

AMEER app token chain with fingerprints (first 8 hex of SHA-256; the token itself is never logged), cold launch
22:32:40 UTC: AMEER grant `b96acfde` (600 s) → credential to SDK `b96acfde` (`source=prefetched`) → Star Sphere
requests carry `b96acfde` → chat session started, voice session created. After a 401 the SDK also logs the sent
and refreshed fingerprints.

## Open upstream items seen in this run

- Platform: `interaction_presented` is emitted while the row is `pending` (`answerable: []`), the following
  `interaction_updated` carries no `answerable` (the SDK now re-reads; emitting after the move, or including
  `answerable` in the update, would save a request).
- Platform: chat replies arrive in one piece (`deltas: 0`).
- AMEER: `food.update_cart` failed after a selection (ordering intentionally not enabled).
- AMEER: restaurants that are not taking orders still carry a `select` action (Select is enabled on a card marked
  "ما ياخذ طلبات"); drop the action for them if a choice should not be possible. One list showed the same restaurant
  twice ("بركر B12", المثنى).
- The tool chips read the generic "أداة المساعد" (AMEER tools are not in `GET /tools`).
