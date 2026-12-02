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

Checks 2 to 12 ran on the build with SDK `a32ea39`. Two changes came after it, in `910a32b`, and have **no device proof**:
- facts of an item inside a detail section may wrap to three lines (`03` shows the defect: the delivery-time fact is cut
  mid-word at normal text size). Widget-tested only;
- ids-only diagnostics `chat.interaction_dropped` and `invoked_status` / `invoked_interaction_id`.

The build with `910a32b` (AMEER `ecfc46e`) is installed, but the platform then answered `POST /v1/sdk/sessions` with 429
`rate_limited` (retry after 30 s, repeated for more than ten minutes, after about twelve test sessions in under an hour),
so no further session could be opened: BLOCKED. The app showed its rate-limit message and a retry button.

Not tested on the device: multi-selection lists and standalone forms (the provider sends none), list expiry, a booking and its
receipt, 429 / 409 answers on `invoke`, Draft 9 during a voice call (not attempted: blocked by the rate limit; whether a call
is granted the Draft 9 tokens is therefore not confirmed on a device), TalkBack, 200 % text. These are covered
by widget and controller tests driven by the contract fixtures (not real traffic).

Observations (not SDK defects, for the platform / provider side):
- Cause not determined: in a conversation resumed from the pre-Draft 9 build, one search ran its tool and no interaction
  event reached the app (no "unsupported event" record either); the same search in a new conversation presented the list.
- Cause not determined: "Menu" on one restaurant twice ended with the provider call `succeeded`, answer 200, and no
  interaction event. Whether the answer carried `invoked.interaction_id` was not captured (the diagnostics for it were added
  afterwards and could not be exercised because of the rate limit).
- One turn showed a "did not complete" tool row with a retry chip next to a successful order; a tool call of that turn had
  ended `failed` (its name is not in the SDK's title table, so it reads "Assistant tool"). The cause was not captured.
- The backend took about three minutes to answer one search.

## Update, 19:41 UTC, clean build from SDK `a852bb9`
- Facts of an item inside a detail section wrap (`06`): PASS on the device.
- `invoke` answer: the SDK reads `invoked` (`invoked_status: succeeded`, the new interaction's id): PASS.
- A voice call is granted the Draft 9 tokens (`voice.created` `granted_capabilities` lists all five): PASS. A list shown
  during a spoken call was not exercised.
- The rate limit was the platform's five-concurrent-sessions rule; its cause and fix are in `../session-persistence/`.

## Final checks, 2026-12-01 20:45 – 21:30 UTC, clean build from SDK `56f9375` (voice checks on `a852bb9`)
Real provider traffic on the Nubia. Session ids of these runs are in the AMEER pull request (private repository).

| Check | Result |
|---|---|
| Voice call: a spoken "show me restaurants in Baghdad" (played from a Mac next to the phone) | PASS: `food.search_restaurants` ran on the voice surface; a `cards` list was presented during the call as "display only", numbered, with the "say the name or number" hint, no choose / options controls; call controls stayed visible (`07`) |
| Voice call: a spoken "show me the details of the first restaurant" | PASS: a `detail` presented in the call, display only, no action button, with a back control to the list (`08`) |
| End of the call | PASS: `voice.ended {reason: user}`, voice session `DELETE` 200, the call's two interactions closed (`session_ended`) |
| `invoke` whose result has nothing to show | PASS: answer 200 with `invoked_status: succeeded`, `invoked_interaction_id: null`; no `chat.interaction_dropped`; the list now shows "Nothing to show for this." (Arabic in `09`) and its controls stay usable. This is what the two silent "Menu" taps of the first run were: the provider's result carried no interaction for that restaurant |
| `invoke` with a result | PASS: `invoked_status: succeeded` with the new interaction's id; the list / detail presented |
| A failed `invoke` (409 `not_invokable`, 429, or `invoked.status: failed`) | NOT TESTED on the device (the provider did not produce one); covered by widget and controller tests |
| Multi-selection, standalone form, list expiry, a booking and its receipt | NOT TESTED on the device (the provider sent none; restaurants were closed at this hour) |
