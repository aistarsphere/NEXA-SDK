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

## Voice (code complete; NOT TESTED on device)

Commit `6e0b3df`: the voice create sends `requested_capabilities` (interaction/v1 §9.1), the call's tool-session
event stream is followed into `StarSphereClient.callInteractions`, and the call screen shows reviews and
display-only cards. Covered by unit and widget tests (20-card list bounded above the call controls, Select disabled).
A real call is needed to confirm `voice.created granted_capabilities=…` and cards on screen during speech.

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
