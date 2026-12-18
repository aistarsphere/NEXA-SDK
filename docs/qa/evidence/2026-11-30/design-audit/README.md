# Design audit and corrections: device evidence (2026-11-30)

Device: Nubia NX679J (`bf5c6761`), AMEER (`com.starsphere.ameer`). QA build: release mode, debug-signed for local
testing only, of `feature/dynamic-interactions`: rows 1–5 and 7–11 at `d7bc838` (rows 10–11 still show the review title twice, fixed in `60623c3`); rows 6, 12, 13 at `60623c3`; rows 14–15 at `b86f025`.
Production Star Sphere + AMEER Backend for the live chat rows. "dev preview" = the developer-only Interactions preview
→ "Chat layout": SAMPLE documents and a local fake platform (nothing is sent anywhere), rendered by the same
`StarSphereInteractionHost` / surface that `NexaChatView` uses. AMEER sends no reviews today, so reviews are shown
only that way.
Gap assessment: `docs/sdk/DYNAMIC_INTERACTIONS_DESIGN_GAP.md`. Voice: `VOICE_INTERRUPTIONS.md` here.

| # | Check | Design board | Result | Evidence |
|---|---|---|---|---|
| 1 | "عرض الكل" opens the Sheet over the chat and the composer, history dimmed by a scrim | Chat · results expanded | PASS (live) | `after-01-sheet-overlay-scrim.jpg` (before: `before-01-sheet-docked-no-scrim.jpg`) |
| 2 | Android back collapses the Sheet to Peek (stays in the chat) | State model | PASS (live) | `after-02-back-collapses-to-peek.jpg` |
| 3 | Keyboard up: Peek shrinks to one row, the composer stays visible | Overview 5 | PASS (live) | `after-03-keyboard-peek-one-row.jpg` |
| 4 | "restaurants near me" while the menu is open: the location prompt appears, the menu steps aside to its pill, chip still "مفتوحة" (nothing sent) | State model (one active) | PASS (live) | `after-04-location-prompt-list-steps-aside.jpg` |
| 5 | Allow → nearby list replaces the menu (`superseded/new_cards`), shown in Peek | Result states · replaced | PASS (live) | `after-05-new-list-replaces-menu.jpg` |
| 6 | Order review opens in Focus: full height, ⌄ header, summary first, pinned footer (voice hint, expiry, "ليس الآن", wide "تأكيد الطلب") | Checkout · focused review | PASS (dev preview) | `after-06-focus-review-sticky-footer-devpreview.jpg` |
| 7 | A quantity edit not yet sent: Confirm unavailable + "أرسل تعديلاتك أولاً، بعدين أكّد." | Cart review & edit | PASS (dev preview) | `after-07-unsent-edit-confirm-off-devpreview.jpg` |
| 8 | ⌄ minimises the review to the pill; history chips reachable | Result states · minimised | PASS (dev preview) | `after-08-minimised-pill-chips-devpreview.jpg` |
| 9 | Pill → back in Focus with the unsent edit kept | — (state safety) | PASS (dev preview) | `after-09-restored-draft-kept-devpreview.jpg` |
| 10 | "تحديث المراجعة" → re-priced revision; Confirm held for the arming delay. No "تم تحديث المراجعة" notice: the SDK shows it only when the user had *answered* the old revision, not after their own edit (a design conflict, see the gap doc §2) | Review states · updated | PASS for the hold; notice NOT shown by design choice (dev preview). Note 2026-12-01: true for this build (`d7bc838`) only. Later builds show the notice after the user's own edit too: `../interactions-final/README.md` row 7 | `after-10-new-revision-confirm-held-devpreview.jpg` |
| 11 | …then Confirm ready | Confirm button | PASS (dev preview) | `after-11-confirm-ready-devpreview.jpg` |
| 12 | English LTR: chip, header actions and tiles mirror | Chat · English LTR | PASS (dev preview) | `after-12-english-ltr-devpreview.jpg` |
| 13 | Light theme, live chat Peek | Chat · results in peek | PASS (live; appearance restored to "النظام" afterwards) | `after-13-light-theme-peek.jpg` |
| 14 | Edit refused by the platform (`invalid_values`): the values were not applied, Confirm stays unavailable with the notice | Cart review & edit (safety) | PASS (dev preview) | `after-14-refused-edit-confirm-stays-off-devpreview.jpg` |
| 15 | Keyboard in a Focus form: the pinned footer stays above the keyboard, the field stays visible | Checkout / Cart | PASS (dev preview) | `after-15-focus-form-keyboard-footer-visible-devpreview.jpg` |
| — | Voice panel on the current build | Voice · read-only results | NOT TESTED on device since `a6b731f` (surface code changed since; widget tests pass) | — |

Tests at `b86f025`: SDK 666 passed (13 skipped), ui 86, app 238; analyze 0 issues.
