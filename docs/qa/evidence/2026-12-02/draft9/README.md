# Dynamic Interactions Draft 9 on a device (2026-12-02)

Device: Nubia NX679J (Android 13). App: AMEER QA build (debug-signed) from `aistarsphere/ameer` branch `app/draft9-sdk`,
SDK pinned at `a32ea39`. Backends: production Star Sphere (Draft 9, `e33936f`) and AMEER Backend (`387615d`), restaurant
provider in its **test environment** (reviews and receipts say so). Everything below is **real provider traffic**, not fixtures.

| # | Check | Result |
|---|---|---|
| 1 | Pre-Draft 9 build (SDK `e40dc4e`): a restaurant search still returns the plain list with "choose" only (`01`) | PASS |
| 2 | Draft 9 build: the session is granted `values/1`, `cards/2`, `form/2`, `detail/1`, `receipt/1` besides the Draft 8 tokens | PASS |
| 3 | Search: list of 8 with "8 of 137", per-item choose and a menu with the two `invoke` actions (`02`) | PASS |
| 4 | `invoke` "Details": answer 200, `food.restaurant` call on the stream, a `detail` presented over the list: status chip, body, section with a branch item, typed money and duration, an `invoke` button (`03`) | PASS |
| 5 | Back from the detail: the list underneath is still live | PASS |
| 6 | `more`: old list and detail `superseded` (`next_page`), next page presented | PASS |
| 7 | `invoke` "Menu": search list `superseded` (`new_cards`), a list of 50 dishes with prices | PASS (for one restaurant the provider's call succeeded and no list was presented: nothing to show, no error) |
| 8 | `select` a dish: recorded once, the list stays as a reference ("chosen") | PASS |
| 9 | Review after a choice: lists `superseded` (`new_proposal`); the review shows the test-environment fact and warning | PASS after the fix in `a32ea39` (before it the review wrongly showed "this review was updated"; `05` is after) |
| 10 | Approve the test order (tap): `approved` → `executing` → `succeeded`; a `receipt` presented and kept in the conversation: status chip, reference with copy, local issue time, facts, lines, totals (`04`) | PASS |
| 11 | Restart the app and reopen the conversation: the receipt is still shown (from the snapshot store) | PASS |
| 12 | Reject a review: `rejected` (`user_rejected`), the tool call `denied`, no order | PASS |

Not tested on the device: multi-selection lists and standalone forms (the provider sends none), list expiry, a booking and its
receipt, 429 / 409 answers, Draft 9 during a voice call (needs a spoken conversation), TalkBack, 200 % text. These are covered
by widget and controller tests driven by the contract fixtures (not real traffic).

Observations (not SDK defects, for the platform / provider side):
- In a conversation resumed from the pre-Draft 9 build, one search ran its tool and no interaction was presented; the same
  search in a new conversation presented the list.
- One turn showed a "did not complete" tool row with a retry chip next to a successful order; a tool call of that turn had
  ended `failed` (its name is not in the SDK's title table, so it reads "Assistant tool"). The cause was not captured.
- The backend took about three minutes to answer one search.
