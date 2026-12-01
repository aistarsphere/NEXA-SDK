# Dynamic interactions (interaction/v1) in the Star Sphere SDK

The platform can ask the user to review an operation (a **proposal**, optionally with an editable **form**) or to
pick from a media-rich list (**cards**). The SDK renders them, answers them through the platform, and keeps the
older confirmation card (`ui_presented`, `nexa.ui/1`) working for sessions without the capability.

Contract: `contracts/interaction/v1/README.md` and `docs/handoff/sdk-dynamic-interactions.md` in the platform
repository. This document describes the SDK side only.

Setting up the SDK itself (install, tokens, auth provider, chat, voice): [FLUTTER_SDK_INTEGRATION_GUIDE.md](FLUTTER_SDK_INTEGRATION_GUIDE.md).

## Opt in

Interactions are **off by default**. A host turns the renderers on in its configuration:

```dart
final config = StarSphereConfig(
  // ...
  interactions: StarSphereInteractionsConfig.all, // or (proposal: true, form: true) / (cards: true)
);
```

The session then requests `interactions` plus one token per renderer. The gateway grants them only for an enabled
tenant with `toolCalling`. `StarSphereClient.interactions` (a `StarSphereInteractionController`) is active only
when the session was granted `interactions` (`enabled`); otherwise, or after a `403 capability_not_granted`
(`capabilityFallback`), the platform sends the confirmation card and the SDK shows it as before.

Without `interactions.form/1` the platform leaves the form out: the review is approve/reject only.

## Where they appear

- **Managed chat** (`client.chatView()`, `openChat`, `assistantView`): each interaction is shown under the card of
  the tool call that produced it; one without a tool card is appended at the end, in presentation order. A newer
  revision (after an edit, or a re-priced proposal) replaces the older one **in place**, so the user keeps their
  scroll position. A progress line ("Preparing your order…", from `tool_call_progress`) shows while a slow tool runs;
  it is a status, never a success.
- **Own layout**: place the widgets yourself over `client.interactions`.

```dart
// Everything, oldest first, with the progress lines:
StarSphereInteractionList(controller: client.interactions, onOpenUrl: openInAppBrowser);

// One tool call's interactions next to your own tool UI:
StarSphereInteractionList(controller: client.interactions, toolCallId: callId);

// One interaction:
StarSphereInteractionCard(controller: client.interactions, interactionId: id);
```

Lower-level, controller-free pieces are exported too: `StarSphereProposalBody` (images, title, summary, facts, lines,
totals, warnings), `StarSphereInteractionForm` (the 11 field types; `onSubmit` gets the contract values),
`StarSphereCardsView` (list / grid / carousel), `StarSphereInteractionProgress`, `StarSphereInteractionStateChip`,
`StarSphereConfirmHint`, `StarSphereBidiText`, `StarSphereMoneyText` and `StarSphereInteractionImage`.

The widgets lay out in the ambient `Directionality` (the chat view sets it from the session language) and need
`NexaLocalizations` (`NexaLocale.delegates`); strings exist in English and Arabic.

## Theming

Colours come from the active `ThemeData` and `NexaColors` (success, warning, info); nothing is brand specific.
Override per subtree with `StarSphereInteractionTheme`:

```dart
StarSphereInteractionTheme(
  style: const StarSphereInteractionStyle(
    cardColor: ..., borderColor: ..., highRiskColor: ...,
    borderRadius: 16, headerImageHeight: 160, thumbnailSize: 48,
    imageCacheWidth: 1024,      // decode cap (memory)
    arabicIndicDigits: false,   // only if the app's locale settings use them
    imageBuilder: null,         // your own loader; must not send credentials
  ),
  child: client.chatView(),
)
```

## What the renderers do

- **Proposal**: images (≤ 4), title, summary, facts, lines (label, detail, quantity × unit price, amount,
  thumbnail), totals (the emphasised one larger), warnings (prominent), the form when present, field issues next to
  their fields, then Reject / Confirm (`reject_label` / `confirm_label` or the defaults). `risk: high` gets a red
  border, a banner and a red Confirm button.
- **Hints**: "You can also say yes" only when `confirmation.voice` is true and the review does not require a tap;
  otherwise "Tap Confirm to continue" (always for `requires_tap`).
- **Buttons** are disabled while an answer is in flight (a second tap sends nothing), after the decision, at expiry
  (countdown from `expires_at`, corrected by the server clock skew) and whenever the platform does not accept the
  action. A `409 stale_revision` refreshes the view: the newer revision renders and the user decides again; nothing
  is resubmitted automatically.
- **States**: Confirmed (also "Confirmed by voice" for `approved_via: voice`), In progress (executing / outcome
  pending), Done, Didn't go through, Couldn't confirm (outcome unknown), Declined, Expired, Cancelled, Replaced; with
  the provider's `outcome.message`.
- **Form**: text (multiline, email / phone / numeric keyboards), number and money as Decimal **strings** (`scale`
  fraction digits; Arabic-Indic digits typed are normalised), quantity stepper (min / max / step), choice (list,
  chips, dropdown, cards with image, description and price delta), multi-choice (min / max selected), date / time /
  date-time pickers bounded by min / max (time snapped to `step_minutes`; date-time sent in UTC `…Z`), toggle,
  composite (grouped, `preset: address`). Defaults pre-fill, read-only fields are shown and never sent, disabled
  options are greyed. Values are checked locally with the platform's rules for instant feedback; the platform and
  the provider re-validate. After `422 invalid_values` the user's values stay and the issues show under their fields;
  the provider's `field_errors` show their own message.
- **Cards**: `select` answers once per cards interaction (the chosen item is marked, the other select buttons are
  disabled); `409 assistant_busy` shows "Try again when the reply finishes" with a retry button. `open_url` goes to
  the host's `onOpenUrl` (https only). A superseded cards interaction is greyed out. Cards never approve anything.
- **Money and text**: the SDK never computes a price, total or conversion; amounts are shown as sent, grouped, with
  the ISO currency code, in an LTR isolate. Every string is its own bidi isolate (direction from its first strong
  character); a label and a value are never concatenated in one text.
- **Images**: `https` only, decoded at a capped width, placeholder while loading or on error, `alt` as semantics, a
  plain network request with no cookies, session token or authorization header.

## Voice (concurrent voice and UI)

### Negotiated renderers (contract §9.1, platform Draft 6)

When the host opted in (`StarSphereConfig.interactions`), the SDK sends the same renderer tokens on voice create
as on a chat session, only together with `tools: true`:

```
POST /v1/sdk/voice/sessions
{"language_tag": "ar", "conversation_id": "conv_…", "tools": true,
 "requested_capabilities": ["interactions", "interactions.proposal/1", "interactions.form/1", "interactions.cards/1"]}
```

The answer reports `tools.granted_capabilities`. With `interactions` granted:

- The call's reviews, forms and cards arrive on the **tool session's** event stream
  (`GET /v1/sdk/sessions/{tools.session_id}/events/stream`), not on the voice channel. The SDK follows that stream
  for the length of the call (`StarSphereClient.callInteractions`, a controller of its own, so the chat's
  interactions stay bound to the chat session) and stops when the call ends.
- They are drawn in the call UI (`StarSphereVoiceCompanion`, a height-bounded, scrollable panel above the call
  controls) while the assistant speaks. The spoken reply summarizes; the panel shows the full list.
- **Cards are display-only in a call** (`answerable: []`): no Select button is enabled. The user says the choice.
- Reviews follow the chat rules and are answered on the tool session
  (`POST /v1/sdk/sessions/{tools.session_id}/interactions/{id}/answer`); a tap is final. Revisions after the first
  are approved in the app only (the platform refuses a spoken approval for them).
- Hosts that switch on `NexaVoiceEvent` are unaffected: the grant is announced on the separate
  `NexaVoiceController.toolSessions` stream.
- A tool call whose review or cards came as an interaction is answered on the interaction card only (the call
  card's own approval buttons are not shown, so there is one Confirm, on the answer route).
- The follower reconnects after every interrupted stream (idle close, network) while the call lasts; only repeated
  non-retryable failures stop it; a `session_ended` on the tool session stops it.
- **Known gap:** `assistantView()`'s call page draws the call's interactions. The compact panel
  (`NexaCompactVoicePanel`) and a bare `voiceView()` do not yet: a host that uses them gets the cards and reviews
  only through `client.callInteractions.controller` (e.g. `StarSphereInteractionList(controller: …)`).

### Fallback (no renderers requested or granted)

Without a grant the call's tool session has only `toolCalling`, so it receives the **confirmation card**
(`ui_presented`, relayed) and the tool call, whose `result.interaction` is
`{id, revision, payload_version, confirmation: {ui, voice}}`.

- The review is shown at once in the call UI (`StarSphereVoiceCompanion`, compact panel), while the assistant is
  still speaking. Its Confirm / Reject (and the compact panel's buttons) are a **tap, and a tap is final**: no extra
  spoken confirmation.
- The tap goes to the tool-call approval route on the call's tool session and echoes the revision the user saw:

  ```
  POST /v1/sdk/sessions/{tools.session_id}/tool-calls/{tool_call_id}/approval
  {"granted": true, "interaction_id": "itx_…", "revision": 1, "payload_version": "pv_…"}
  ```

  (`granted: false` for Reject.) The button stays disabled once tapped; a repeated tap is answered 200 with the
  decided state by the platform. A card that showed an older revision than the call's latest sends nothing.
- `409 stale_revision`: the SDK reads the call again (`GET …/tool-calls/{id}`), shows the newer revision and lets
  the user decide again; it never resubmits.
- A result too large for one voice packet (`{"truncated": true}`) is read over HTTPS for its `result.interaction`.
- The hint follows `confirmation.voice` as above. If the call is approved by voice, the call card shows the
  confirmed state ("Confirmed by voice" when the event says `approved_via: voice`).
- Standard voice is the target; Realtime (GPU) voice gating is unchanged.

**Limitation (fallback only):** editing is not available on this path. The confirmation card is approve / reject
only; the user says what to change and the assistant makes a new proposal.

### Replacement replies (`response_id`, handoff D232)

Normative source: `docs/handoff/flutter-response-ids.md` (copy of the backend handoff). The agent can cancel a reply
it started and publish a **replacement reply for the same user turn**. Each reply then has its own `response_id`.

- **Gate:** the SDK reads `agent_ready.capabilities.response_ids` once per call (or the first `session_state` /
  `resume` answer with `capabilities` when `agent_ready` was missed). Absent or `false`: exact v1 behaviour, no
  sets, no `response_id` on `playback`. Today's servers do not advertise it.
- **Where:** `VoiceEventPipeline` (`star_sphere_core`), after the `seq` dedupe and before events are mapped. It keeps
  `cancelled` and `finished` reply ids (last 200 each) and drops any event of those replies (the closing
  `assistant_turn_ended(interrupted)` of `interrupted(R)` is recorded, not shown). A reply-side event of an
  interrupted turn is applied when it carries a new `response_id`. Without one, the v1 rule still ignores it.
  Audio start, turn end and caption assembly are counted per reply, so `thinking(R2)` → `ai_speaking` →
  `listening` works after `interrupted(R1)`. If R1 was cut while speaking and the user is not speaking, the stale
  `user_speaking` is closed first. The `resume` answer can only turn the capability on.
- **Cards:** open tool calls are tracked per (`turn_id`, `response_id`, `tool_call_id`). On `interrupted(R)` only
  R's open calls are re-read once over HTTPS (`GET …/tool-calls/{id}`; `NexaVoiceController.cancelledReplies` →
  `StarSphereToolCallController.recheckCancelledVoiceCalls`). Only a terminal answer is applied. Otherwise the card
  stays exactly as it was: it is not re-run, re-prompted or re-armed. Nothing is closed, answered or sent locally.
  Cards of the replacement reply stay open and complete normally. **Open gap:** a re-read that is not terminal is
  not followed further, and R's later events are dropped, so such a card keeps its last state until the
  conversation is re-read.
- **Audio:** the SDK holds no agent audio of its own: WebRTC plays the agent's track as it arrives. So "flush R's
  audio" means `playback stopped` is reported for R at once. The replacement reply's `assistant_thinking` changes
  nothing.
- **Playback signal** (only when `client_signals.client_event` is advertised): `playback` carries
  `response_id` = the latest `assistant_audio_started.response_id`. The dedupe key includes it, so a new reply sends
  a new `started`. On `interrupted(R)`, `stopped` with `response_id: R` is sent at once, and R's leftover energy
  does not announce R again.
- **Rollout:** the platform's `NEXA_VOICE_WIRE_RESPONSE_ID=1` must only be set **after this SDK version is in the
  apps that call the platform**. An older SDK receives the replacement reply's tool and UI events (the v1 per-turn
  rule only ignores thinking, audio start and captions of an interrupted turn) and its turn end. That behaviour is
  pinned in `voice_event_pipeline_test.dart`.

## Chat: a selection is not a chat bubble

A card `select` becomes the user's next turn on the platform (`client_message_id` `select-itx_…`; stored text
`[interaction] …` with internal ids). The card already shows the choice ("Selected"), so the SDK draws neither the
live turn nor the stored one (`InteractionSelectionTurn`). The raw `conversationMessages()` API is unfiltered.

## Draft 9 (contract §15): models, controller and lifecycle

Draft 9 is additive and **off by default**. This section covers everything below the widgets; the Draft 9
renderers are a separate step (until they land, a Draft 9 document that is granted and arrives is kept by the
controller and drawn as nothing by the Draft 8 widgets). Contract fixtures: Engine commit `e33936f`
(`packages/star_sphere_core/test/fixtures/interaction_v1`).

### Tokens

| `StarSphereInteractionsConfig` | Token (`InteractionCapabilities`) | Enables |
|---|---|---|
| `values` | `interactions.values/1` (`values`) | `fact.typed`, `status`, `original_price` on any document |
| `cardsV2` | `interactions.cards/2` (`cards2`) | `selection`, `page`, list `expires_at`, `invoke` actions in cards and details |
| `standaloneForm` | `interactions.form/2` (`form2`) | a standalone form (`submit` / `cancel`) |
| `detail` | `interactions.detail/1` (`detail`) | `detail` documents |
| `receipt` | `interactions.receipt/1` (`receipt`) | `receipt` documents |

- `StarSphereInteractionsConfig.all` is **unchanged**: the three Draft 8 tokens. A host that used `all` requests
  exactly what it did before. `StarSphereInteractionsConfig.draft9` is `all` plus the five tokens above.
- `cardsV2: true` also requests `interactions.cards/1` (the platform expects them together).
- Chat and voice negotiate separately with the same list (`requestedTokens`; voice:
  `requested_capabilities` on the voice session). The full list is 9 strings, inside the 16-string limit.
- What was GRANTED to a session: `StarSphereInteractionController.grantedTokens` / `grants(token)` (the chat's
  controller for the chat session, `StarSphereCallInteractions.controller` for a call's tool session). The platform
  never sends a member that was not negotiated; a renderer that wants to be defensive draws a member only when its
  token is granted. That check is for live entries only: a stored snapshot (`StarSphereInteraction.stored`) was
  filtered by the platform for the session that showed it, which may have negotiated other tokens than the current
  one, so it is drawn as its document is.
- A `form`, `detail` or `receipt` interaction is kept only when its token was granted to that session; otherwise it
  is dropped, as every unknown kind was before Draft 9.

### Models (`star_sphere_core`)

- **Typed facts.** `InteractionFact.typed` is an `InteractionTypedValue?`: a sealed class with one subtype per
  contract type (`InteractionTypedMoney`, `…Price`, `…Date`, `…Time`, `…DateTime`, `…Duration`, `…Quantity`,
  `…Number`, `…Percent`, `…Rating`, `…Status`, `…Boolean`), so a renderer switches exhaustively. `fact.value` is
  always kept: show it when `typed` is null (not negotiated, malformed, or a type this SDK does not know).
  Decimals are strings; `InteractionTypedDateTime.at` is UTC (show `at.toLocal()`).
- **Status.** `InteractionStatus {code, label, tone}`; `InteractionTone` (`neutral`, `positive`, `warning`,
  `negative`, `info`; unknown → `neutral`). Colour by tone only.
- **Items.** `InteractionCardItem.originalPrice` (only with a `price` in the same currency) and `.status`.
- **Actions.** `InteractionCardActionKind.invoke`. An `invoke` action has an id and a label only: what it runs
  (`tool`, `arguments`) is not part of the model, is absent from the client view, and is never sent.
- **Cards.** `CardsDocument.selection` (`InteractionCardsSelection {mode, minSelected, maxSelected, submitLabel}`,
  `isMultiSelect`, `selection.allows(count)`), `.page` (`InteractionCardsPage {hasNext, total, label}`; `hasNext`
  is the presence of `next`, which is `{}` in a view), `.expiresAt`.
- **Detail.** `DetailDocument` (title, subtitle, body, images ≤ 8, badges, status, price, originalPrice, facts ≤ 20,
  sections ≤ 10 with facts ≤ 20 and action-less items ≤ 20, actions ≤ 4, expiresAt).
- **Receipt.** `ReceiptDocument` (title, status, summary, `InteractionReference` reference, issuedAt, facts, lines,
  totals, images ≤ 4, `open_url` actions ≤ 3; any other action kind is dropped).
- **Standalone form.** The existing `FormDocument`, as an interaction of kind `InteractionKind.form`
  (`InteractionView.form`). A proposal's form is still `view.proposal?.form`.
- **View.** `InteractionKind.form / detail / receipt`; `InteractionAction.submit / invoke / more`;
  `InteractionView.detail / receipt / form`; `InteractionOutcome.submitted` (`{values, at}`), `.selected.itemIds`
  (several for a multi-selection, none for a detail's choice), `.isRecorded`; `InteractionView.invoked`
  (`InteractionInvoked {toolCallId, status, interactionId}`, only on the answer response of `invoke` / `more`).
  `reason` stays an open string; the names the contract uses are constants in `InteractionReason`.

The parser stays a tolerant reader: unknown members, action kinds, tones and typed types never drop a document.

### Controller API (`StarSphereInteractionController`)

| Method | Body sent | For |
|---|---|---|
| `select(id, itemId:, actionId:)` | `select {revision, item_id, action_id}` (on a multi list: `item_ids: [itemId]`) | cards |
| `selectMany(id, itemIds:, actionId:)` | `select {revision, item_ids, action_id}` | cards with `selection.mode: multiple` |
| `selectAction(id, actionId:)` | `select {revision, action_id}` | detail |
| `invoke(id, actionId:, itemId:)` | `invoke {revision, item_id?, action_id}` | cards (with `itemId`), detail (without) |
| `more(id)` | `more {revision}` | cards |
| `submitForm(id, values)` | `submit {revision, values}` | standalone form |
| `cancel(id)` | `cancel {revision}` (+ `payload_version` for a review) | standalone form, review |

- **Refused locally, nothing sent**, when the action is not in the view's `answerable`, does not belong to the
  interaction's kind, names an item / action that was not shown (`unknown_item`), is a selection outside
  `min_selected..max_selected` (`selection_bounds`), has invalid form values (`invalidValues` with issues, the
  user's values kept in `lastValues`), or is an `invoke` / `more` during a 429 hold.
- **Busy.** While an answer is on its way `StarSphereInteraction.busy` is the tapped control
  (`StarSphereInteractionControl {action, itemId, actionId, itemIds}`; `isBusy(action, itemId:, actionId:)`): show
  the spinner there. It clears with the response, or earlier when the interaction ends (a list replaced by its
  next page). At most one answer per interaction is in flight.
- **`invoke` / `more` result.** `StarSphereAnswerResult.invoked` names the new tool call; the new document arrives
  as `interaction_presented`.
- **Errors.** `StarSphereAnswerStatus.notInvokable` (409 `not_invokable`), `.voiceSession` (409 `voice_session`),
  `.rateLimited` (429 `rate_limited`), `.invalidValues` (422, `submit` as `edit`).
- **429.** `StarSphereAnswerResult.retryAfter` is `retry_after_seconds`. `invoke` and `more` of the whole session
  are held until `StarSphereInteraction.retryAt` (`isRateLimited()`, `retryIn()`;
  `controller.rateLimitedUntil`): `canAnswer` is false for them, every other action is unaffected. Listeners are
  notified once when the hold ends. The SDK never resends. Without `retry_after_seconds` there is no hold.
- **Approval safety is unchanged.** `submit`, `select`, `invoke` and `more` are never sent to a review and do not
  touch a review's revision, `payload_version` or Confirm hold.

### Lifecycle

- **Who closes whom is the platform's decision** (contract §15.3). It sends `interaction_updated superseded` with
  `reason` (`new_proposal`, `new_cards`, `next_page`, `new_detail`, `new_form`, …) and the controller applies it.
  The SDK closes nothing locally because something arrived; the one local replacement is a newer revision of a
  review taking the older review's place, as before.
- **Detail over list.** A detail does not close the list it was opened from.
  `StarSphereActiveInteractionController.active` is the newest open form / detail / list (after a review);
  while it is a detail, `beneath` is the live list under it. `closeDetail()` is client-only: the list is active
  again if it is still live. A detail the platform closes gives way by itself. `open(id)` shows a closed-by-user
  detail again.
- **Receipts are history.** Never answerable (`canAnswer` is always false); an update that would end one is
  ignored; `session_ended`, `sessionEnded()` and a new session leave it as it is; it is not expected in
  `?open=true` and is never re-read on reconnect; it never takes the active surface (it stays in
  `controller.interactions` / `forToolCall`).
- **Expiry.** `interaction_updated expired` on a list, detail or form: state `expired`, no controls, the document
  stays for a greyed card. `StarSphereInteraction.localExpiresAt` / `remaining()` come from the view's
  `expires_at`, else the document's (`CardsDocument.expiresAt`, `DetailDocument.expiresAt`); once it passes on the
  device clock `canAnswer` is false.
- **Voice.** On a call's tool session lists, details and forms arrive with `answerable: []`: they are exposed for
  display and every answer is refused locally.
- A redundant `interaction_updated presented` changes nothing.

### What survives a reconnect and a restart

| | Reconnect (same process) | App restart, session resumed | App restart, new session |
|---|---|---|---|
| Open list / detail / form | kept; re-read with `?open=true` | restored from `?open=true` ("restored" notice) | stored snapshot, shown `cancelled` / `session_ended` |
| Receipt | kept as it is; not re-read | **only from the snapshot store** (it is not in `?open=true`) | stored snapshot, shown as it was (state and document unchanged) |

A snapshot keeps ids, kind, state, reason, revision, chain links, the document and the outcome; never
`answerable`, `payload_version`, the expiry or `invoked`. Without an `InteractionSnapshotStore` a receipt does not
survive a restart, exactly like any other finished interaction. The limits of the store
(`InteractionSnapshotLimits`) apply to receipts too.

## Security rules

- Every answer names the exact `revision` and `payload_version` the user saw (answer route and voice approval
  route). The platform refuses a mismatch; the SDK never retries an answer on its own.
- Execution is authorised by the platform only (`presented → approved` once, one execution); the SDK never treats a
  local state as approval and never computes amounts.
- Nothing is logged but ids, states, codes and counts: never documents, values, addresses, notes, message text or
  tokens.
