# Dynamic Interactions Phase 1 — device evidence (2026-11-30)

Nubia NX679J (`bf5c6761`), AMEER app on `app_ITLwCcHMGEt1n5Q-uXnjHg`, production Star Sphere + AMEER Backend,
QA build (release mode, debug-signed for local testing only) of `feature/dynamic-interactions` at `3a1e2cb` (rows 1–5) and `143e667` (rows 8–9).
Design: canvas "Star Sphere SDK — Chat & Dynamic Interactions" (Phase 1 = SDK change, no contract change).

| # | Check | Result | Evidence |
|---|---|---|---|
| 1 | Restaurant / meal search: the tool call is one activity line ("✓ … · 13 نتيجة"), the interaction one ringed chip ("مفتوحة بالأسفل"), the list in Peek above the composer; no tool-call card, no nested borders | PASS | `01-activity-line-live-chip-peek.jpg` |
| 2 | "عرض الكل (n)" → Sheet with all items; composer and the top of the history stay on screen | PASS (after `3a1e2cb`; `1893e83` pushed the composer off) | `02-sheet-expanded.jpg` |
| 3 | Select in the Sheet: answer 200, `select-itx_…` turn not drawn, the surface closes after the hold, chip "اخترت جيز بركر · تم الاختيار", Arabic follow-up | PASS | `03-selected-folds-into-chip.jpg` |
| 4 | ✕ minimises to the 44 px pill; chip "مفتوحة"; the cards stay `presented` (nothing sent) | PASS | `04-minimised-pill.jpg` |
| 5 | A new search: `superseded / new_cards`, the surface shows the new list, the old chip reads "استُبدلت" | PASS | `05-replaced-chip-and-new-list.jpg` |
| 6 | Reviews (proposal) in Sheet / Focus with the arming hold | NOT TESTED on device (AMEER sends no proposals; ordering is off). Covered by widget/unit tests and the dev preview tests | — |
| 7 | Voice: the same surface above the call controls, numbered read-only rows | NOT TESTED on device in this build (needs a spoken call); widget test at 390×844: starts at 42 %, 70 % on tap, controls stay | — |
| 8 | Regression: "restaurants near me" → the location Allow card stays a card with سماح / ليس الآن; Allow → approval 200 → result 200 → nearby list (distances) in the surface; the finished call then reads as a line "✓ استخدام موقعك الحالي" | PASS | `06-location-allow-card.jpg`, `07-nearby-after-allow.jpg`, `08-after-relaunch-no-chip.jpg` |
| 9 | Force-stop with a list open, relaunch, open the conversation: a NEW session starts (`interactions_restored {count: 0}`); per the contract interactions end with their session, so the list's chip and the surface do not come back (text and activity lines do) | AS DESIGNED BY THE CONTRACT; chips across restarts need the local snapshot store (NOT IMPLEMENTED) | `08-after-relaunch-no-chip.jpg` |

Tests (at `143e667`): SDK 661 passed (13 skipped), app 238, core 238, ui 86; analyze 0 issues.
