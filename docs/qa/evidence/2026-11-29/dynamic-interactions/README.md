# Dynamic Interactions — device evidence (2026-11-29)

Build: `feature/dynamic-interactions` @ `85a0e3d`, release APK (arm64, debug-signed, `NEXA_DEV_TOOLS=true`,
defines from the local git-ignored `ameer.json`). Device: Huawei CTR-L81 (Android 12, microG), serial 2GRYD24313001706.
Install gated on `MODE_NORMAL` + empty mode owner.

## Production regression (AMEER Backend + Star Sphere, interactions requested)
| Check | Result |
|---|---|
| Stored session restore → `/v1/auth/refresh` 200, session-token grant, SDK init, `/v1/me` 200 | PASS |
| `POST /v1/sdk/sessions` with `interactions`, `interactions.proposal/1`, `interactions.form/1`, `interactions.cards/1` requested | PASS (201; `interactions` not granted — tenant not enabled, expected) |
| Chat: message 202, Arabic reply streamed | PASS |
| Voice (Standard): connect, ICE/DTLS, STT transcripts, assistant thinking, end (DELETE 200), audio mode back to NORMAL | PASS |
| Voice: spoken assistant reply | NOT VERIFIED (nearby people talking barged in every reply; no errors) |
| Any HTTP status ≥ 400 | none |

## Rendering (developer preview, local fake platform, SAMPLE data, no network)
| Check | Result | Screenshot |
|---|---|---|
| Arabic RTL order review: facts, lines, qty × unit, totals (emphasis), sandbox warning, LTR money isolates | PASS | 1, 2 |
| Form: quantity steppers (min disables −), saved addresses as cards, notes, "optional" | PASS | 2, 3 |
| Voice hint (`confirmation.voice` true) and expiry countdown | PASS | 3 |
| Edit → new revision, re-priced totals from the platform (28,000 → 34,000 IQD), old one superseded | PASS | 4 |
| Double tap Confirm → one `approve` (r2) → approved → executing → succeeded | PASS | 4 |
| High-risk cancellation: red treatment, risk banner, tap-only hint (no voice hint) | PASS | 5 |
| 409 `stale_revision` → GET, newer revision rendered, no resubmit | PASS | 6 |

Cosmetic note: a fact value that starts with a Latin character (e.g. `S-1042 (عينة)`) is laid out LTR at the start
edge, per the bidi rule (direction from the first strong character).

No tokens, documents, form values or transcripts are recorded here; screenshots contain SAMPLE data only.
