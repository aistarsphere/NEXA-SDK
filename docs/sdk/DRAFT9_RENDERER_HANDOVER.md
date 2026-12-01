# Draft 9 renderers: hand-over from phase 1 (models, routes, controller)

Temporary note for the agent that builds the Draft 9 widgets; the coordinator may delete it afterwards.
Reference: `docs/sdk/DYNAMIC_INTERACTIONS.md` "Draft 9", the dartdoc of the classes named here, and
`packages/star_sphere_sdk/test/features/interaction_draft9_test.dart` (every behaviour below is pinned there).

## What exists

`c` = `StarSphereInteractionController` (chat: `StarSphereClient.interactions`; call:
`StarSphereCallInteractions.controller`), `e` = `StarSphereInteraction` (`c.interaction(id)`), `v` = `e.view`,
`active` = `StarSphereActiveInteractionController`.

| Component (handoff table) | Read | Act |
|---|---|---|
| Title / subtitle / body | `LText` members of each document, `.pick(locale)` | |
| Image / gallery | `InteractionImage`; `DetailDocument.images` (≤ 8), `ReceiptDocument.images` (≤ 4), `item.image` | existing `StarSphereInteractionImage` |
| Price | `item.price`, `item.originalPrice` (already same-currency or null); `DetailDocument.price` / `.originalPrice`; typed `InteractionTypedPrice {amount, original, discountPercent, unit}` | `InteractionMoney.formatAmount`; never compute |
| Badge | `item.badges`, `DetailDocument.badges` | |
| Status chip | `InteractionStatus {code, label, tone}` on `item.status`, `DetailDocument.status`, `ReceiptDocument.status` (nullable), `InteractionTypedStatus.status` | colour by `InteractionTone` only |
| Fact row | `InteractionFact {label, value, typed}` | `switch (fact.typed)` over the sealed `InteractionTypedValue`; `null` → show `fact.value` |
| Item card | `InteractionCardItem` (cards items; `InteractionDetailSection.items` have no actions) | |
| Selection | `v.cards.selection` (`isMultiSelect`, `minSelected`, `maxSelected`, `submitLabel`, `allows(n)`) | single: `c.select(id, itemId:, actionId:)`; multiple: keep the picked ids in widget state, then ONE `c.selectMany(id, itemIds:, actionId:)` |
| Pager | `v.cards.page` (`hasNext`, `total`, `label`) | `c.more(id)` |
| Action button | `InteractionCardAction.kind` (`select`, `openUrl`, `invoke`) | `select`: as above / detail `c.selectAction(id, actionId:)`; `openUrl`: the existing url opener; `invoke`: `c.invoke(id, actionId:, itemId:)` (no `itemId` on a detail) |
| Form fields | `v.form` (`FormDocument`, standalone) | reuse `StarSphereInteractionForm`; `c.submitForm(id, values)`, `c.cancel(id)`; issues in `e.issues`, the user's values in `e.lastValues` |
| Review | unchanged | unchanged |
| Receipt | `v.receipt` (`ReceiptDocument`) | `open_url` actions only |

Rules the widgets must follow, and the state that carries them:

- **Show a control only if its action is in `v.answerable`; enable it with `e.canAnswer(action)`.** On a voice
  call lists, details and forms have `answerable: []` (display only). `canAnswer` already covers: answer in
  flight, expired on the device clock, session ended, the Confirm hold, the 429 hold.
- **Spinner:** `e.isBusy(InteractionAction.invoke, itemId: …, actionId: …)` / `e.busy`. While `e.answering != null`
  every control of that interaction is disabled.
- **429:** result status `rateLimited` with `retryAfter`; `e.isRateLimited()` / `e.retryIn()` / `e.retryAt`. The
  controller notifies once when the hold ends. Do not resend; do not add a timer that taps.
- **Other results:** `notInvokable`, `voiceSession`, `invalidValues`, `notAllowed` with `code`
  (`not_answerable`, `unknown_item`, `selection_bounds`, `expired`, `offline`, …), `pending` (timed out: wait for
  events). `e.lastError` keeps the last code.
- **After `invoke` / `more`:** `result.invoked?.interactionId` may name the new interaction; it arrives as its own
  entry through events (do not fetch it yourself).
- **Detail over list:** `active.active` is the detail, `active.beneath` the live list (may be null).
  Back / ✕ on a detail → `active.closeDetail()`. Never call `c.cancel` for that.
- **Expired / superseded:** `v.state` `expired` / `superseded` with `v.reason` (open set; constants in
  `InteractionReason`). The entry stays in `c.interactions`: grey it, no controls. `e.localExpiresAt` /
  `e.remaining()` for a countdown.
- **Receipts** are in `c.interactions` / `c.forToolCall(toolCallId)`, never `active`. `e.closedLocally` is never
  true for a receipt, also after the session ended and for a stored one (`e.stored`): draw it normally.
- **Granted tokens:** `c.grants(InteractionCapabilities.values)` etc. for that session. Members that were not
  negotiated do not arrive; use this only to be defensive (e.g. ignore `fact.typed` without `values/1`), and
  **only for live entries of that controller**. For a stored entry (`e.stored`: an earlier session, or a call) draw
  what the document contains: the platform already filtered it for the session that showed it, and the current
  session's grant may differ. Gating a stored receipt on `c.grants` would strip its typed facts and status.
- **Recorded answers:** `v.outcome?.selected` (`itemIds`, `actionId`), `v.outcome?.submitted` (`values`, `at`),
  `v.outcome?.isRecorded` → reference mode (no controls; the platform also sends `answerable: []`).

## What phase 1 did NOT do

- No Draft 9 widget. `StarSphereInteractionCard` draws `SizedBox.shrink()` for detail / form / receipt documents;
  the cards view draws nothing for an `invoke` action and knows nothing of `selection`, `page`, `status`,
  `originalPrice`, typed facts or list expiry.
- `starSphereDetentFor` is unchanged: every non-review opens in Peek. Choose detents for detail and form.
- The surface, host, chat view and motion code still special-case `InteractionKind.cards` in places
  (`yieldToPrompt`, `noteUserMessage`, `noteUserTyping`, `open` expanding only lists, the chat view's
  `kind == cards` checks, chip labels and pills). Review each for detail and form. A smoke test proves the
  current widgets do not throw with these kinds present.
- No l10n strings were added (no user-facing text below the widgets).
- The selection turn: a `select` / `submit` becomes the user's next message. `InteractionSelectionTurn` hides the
  Draft 8 selection bubble by `client_message_id` prefix `select-itx_`; the contract does not say what prefix a
  `submit` turn or a multi-selection carries. Check on a live session before hiding anything.
- Nothing was verified against a live platform or on a device.

## Contract-silent points and what was chosen (verify against the platform)

- `outcome.selected` of a multi-selection: read as `{item_ids: [...], action_id, at}` (mirroring the answer),
  falling back to `item_id`. A detail's: `{action_id, at}`.
- A receipt's `state`: not stated. Receipts are recognised by `kind`, never by state.
- `invoked.status` values: not listed; kept as a string.
- 429 without `retry_after_seconds` (body, else `Retry-After` header): no hold.
- The view's `expires_at` for lists / details: assumed to mirror the document's; the document's is the fallback.
- `selection.mode` unknown → treated as no `selection` (single choice). `min_selected` absent → at least one item.
