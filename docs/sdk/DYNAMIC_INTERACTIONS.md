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

## The surface: size, transitions, the call control, dismissal

### Since 2026-12-03: one full-viewport layer (the default)

`StarSphereActiveInteractionController.defaultLayout` is `StarSphereSurfaceLayout.fullViewport`. Every interaction
that is not a status strip takes **the whole conversation viewport**, whatever its length:

| | Chat | Call screen |
|---|---|---|
| List, detail, light review | a layer from under the header to the keyboard or the lower edge | all the space above the call controls |
| Heavy review, standalone form | Focus (the whole screen below the status bar) | all the space above the call controls |
| Running review / restored review | the compact strip above the composer (unchanged) | unchanged |

- **Motion:** the layer fades in place (280 ms, no rise) and fades out (240 ms) when it is completed, dismissed or
  replaced; one interaction replacing another cross-fades inside the one layer (no second overlay, no stale scrim).
  Reduced motion: 120 ms fades.
- **Content:** it scrolls inside the layer; a review's or form's buttons sit at the layer's lower edge (sticky
  footer), with the keyboard too. Long list titles wrap with large system text (full rows; up to 3 lines).
- **No half-height state:** no Peek, no drag-to-resize, no ⤢ / ⤡. ✕, a swipe down on the header, system back and
  a tap outside dismiss it to its pill; **dismissing never answers** (a pending review or form stays answerable and
  survives navigation; a read-only list is not cancelled).
- **A closed interaction's chip** opens its read-only snapshot as a page over the whole screen (fading in, ✕ or
  back closes it), not a bottom sheet. The legacy `nexa.ui/1` document surface (used only when interaction/v1 is not
  granted) keeps its earlier Peek and motion.
- **The call control stays above the layer:** the chat moves its call pill (or the host's `StarSphereCallOverlay`)
  above it; mute, hang-up and the timer stay visible, and the layer's last row and buttons end above the control.

`StarSphereSurfaceLayout.adaptive` keeps the detents described below (Peek above the composer, Sheet sized by its
content, the call panel's 42 % list share). Set `StarSphereActiveInteractionController.defaultLayout` once at
startup, or pass `layout:` to a controller you create.

### The adaptive layout (opt-in)

The managed chat and the call screen show the one active interaction in the **Active Interaction Surface**
(`StarSphereInteractionHost` / `StarSphereInteractionSurface`). It keeps its detents (Peek, Sheet, Focus); since
2026-12-02 the largest one may use the **whole conversation viewport**. The earlier rule "voice panel 42 % by
default, 70 % on demand" and the 85 % Sheet cap are superseded.

**Size. Content decides; the surface scrolls inside beyond its bound.**

| Interaction | Chat: opens as | Chat: largest | Call screen: opens as | Call screen: largest |
|---|---|---|---|---|
| List (`cards`) | Peek: two rows (or the tiles), about 40 % | Sheet: its content, up to the viewport (drag the header, ⤢, "Show all") | 42 % of the screen | ⤢: all the space above the call controls |
| Light review (≤ 4 lines, not high risk, no form, voice allowed) | Sheet: its content (totals and both buttons without scrolling when they fit) | the viewport | its content | all the space above the call controls |
| Heavy review (high risk, tap only, a form, > 4 lines) | Focus: the whole screen below the status bar, lines scroll above the sticky buttons | the same | its content | all the space above the call controls |
| Detail | Sheet: its content | the viewport | its content | all the space above the call controls |
| Standalone form | Focus | the same | its content (display only) | all the space above the call controls |

- *The viewport* is the host's own area: from under its header (a Sheet over a page that reaches under the status
  bar stays below the status bar) down to the keyboard, or to the lower edge. A Sheet is drawn over the composer.
- A short document is never stretched (Focus is the exception: it is a page of its own, as before).
- `StarSphereInteractionStyle.sheetMaxHeight` is now `1.0` (it was `0.85`); `0.85` restores the strip of
  conversation above every Sheet. `peekMaxHeight` (0.4) is unchanged. The read-only snapshot sheet of a closed chip
  keeps its 85 %.
- On the call screen `NexaVoiceCapsule` gives the panel all the space left above its control row (banners and the
  progress phrase keep theirs; the captions get what the panel leaves, down to nothing under a full-height panel;
  ⌄ brings them back). A review footer that is taller than that space (very large text) scrolls too.

**Transitions** (`StarSphereMotion`, no new tokens). A surface fades in while it rises (docked: 280 ms; Sheet /
Focus: 280 ms) and fades out while it leaves (minimise 240 ms, close 220 ms, a choice or a success folds into its
chip). One interaction replaced by another cross-fades (200 ms, 8 px toward the reading direction); the leaving one
takes no taps and is not announced, so one surface is live at every frame. The new one is a new element: no scroll
position, picks or form draft of the previous one. A newer revision under the **same** id updates the same surface
in place (changed values flash once; the scroll position and the form draft stay; the Confirm hold rules of the
controller apply). When a Sheet / Focus is replaced by a docked Peek the old content is removed at once, the scrim
fades out (200 ms) and the new one fades in at the dock. With
`MediaQuery.disableAnimations` everything is a 120 ms fade, nothing slides; the Confirm arming hold stays.

**The call control is never covered and never covers.**

- *Chat with its own call pill* (`chatView()` while voice is on): the pill sits above the docked surface; over a
  Sheet / Focus it floats at the top of the chat and the overlay leaves its row free (Focus stays inside the chat).
- *The host's floating control* (`StarSphereCallOverlay`, shown when no call view or chat pill is on screen): the
  host and the chat read `StarSphereCallControlInsets`. Focus (root overlay), a Sheet, the docked surface and the
  composer all end above the control; the control stands on the keyboard, so a focused form field and Submit are
  between the header and the control. A custom layout around `StarSphereInteractionHost` gets this for Sheet and
  Focus; it pads its own composer with `StarSphereCallControlInsets.of(context).bottom`.
- *Call screen*: the panel is laid out above the control row.

Tests assert, at 320 and 412 dp, text 1.0 and 2.0, LTR and RTL, that Confirm, Reject, Submit, the selection
submit, "More", the totals row and the last list row take a tap at their centre and that their rects do not meet
the control's, and the same for mute and hang-up (`interaction_call_control_test.dart`).

**Dismissal never answers.** ✕, ⌄, a swipe down on the header, a scrim tap, system back, "Back to the list",
dragging a list down to its pill, sending a message, and leaving the chat or the call screen are client-only:
nothing is sent, a pending review stays pending with the same revision and is answered once when it is opened and
tapped. Only the explicit buttons answer: Confirm, Reject, a form's Submit and Cancel, a list's choice, and
"Cancel" on a restored review. A review that is approved / executing cannot be hidden; it keeps running when the
screen is left and shows its outcome when it arrives (as a chip state when no view is mounted).

**State belongs to the conversation.** The interactions live in `client.interactions` (chat) and
`client.callInteractions` (call). The chat's view state — what is minimised to its pill, the expanded list, the
chip the user opened, details they closed, acknowledged unknown outcomes — is kept with `client.interactions`
(`StarSphereActiveInteractionController(keepViewState: true)`), so leaving the chat and coming back to the same
session shows the same surface once, with the multi-selection picks; the scroll position starts at the top.
Another session starts empty. Not kept: a failed review that was on screen (it is a chip with its state after the
return). After a reconnect the open interactions are re-read (`GET …/interactions?open=true`) and shown once.

**Diagnostics** (ids, kinds and names only):

| Event | Fields |
|---|---|
| `interaction.surface_shown` | `interaction_id`, `kind`, `detent` (`peek` / `sheet` / `focus`), `surface` (`chat` / `call`). Recorded after the frame that shows it, and again when its detent changes. "Shown" means visible: a surface mounted under another route (the chat under the call page) or in a hidden tab is not shown; it is `surface_hidden {reason: navigation}` when it gets covered and shown again when it is uncovered |
| `interaction.surface_hidden` | `interaction_id`, `reason`: `minimised` (put away, still open), `replaced` (another one took the surface), `ended` (no longer open), `navigation` (the view went away) |

`chat.interaction_presented` without a following `interaction.surface_shown` means "received, not on screen". On
the call screen `detent` is the controller's (a list: `peek`, expanded `sheet`); the panel has no Focus there.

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

## Draft 9 (contract §15): tokens, models, controller, lifecycle, renderers

Draft 9 is additive and **off by default**. A host opts in per token; the SDK's own views (chat, call) then draw
every Draft 9 document with the existing surface, cards and form widgets. Contract fixtures: Engine commit `e33936f`
(`packages/star_sphere_core/test/fixtures/interaction_v1`).

```dart
final config = StarSphereConfig(
  // ...
  // Draft 8 (`all`) plus values/1, cards/2, form/2, detail/1, receipt/1; chat and voice sessions alike.
  interactions: StarSphereInteractionsConfig.draft9,
);
```

Request only what you render: a host with its own layout switches the tokens on one by one (below).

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

### Conversation-bound entity cards (an order and its statuses)

A receipt documents a real operation (an order placed, a booking, a cancellation). When the user asks about it
again, the platform sends a **new** receipt (a new interaction id) with the latest status. The managed chat shows the
receipts of one entity as **one card**:

- The host says which entity a receipt documents, from the receipt's **authoritative tool result** only:
  `client.receiptEntities.resolver = (tool, result) => StarSphereEntityRef(key: 'order:<id>', terminal: …)`.
  Never from a model's words, never from the receipt's display fields (`reference.value` is a localized label).
  Without a resolver (or for a result it does not know) receipts are shown one by one, as before.
- The **latest** receipt of an entity is its card: "Active · Last update 7:32 PM · Status as of the last check, not
  live", then the receipt. A terminal entity is "Final": read-only history, a compact summary with "Show details".
  It is never shown as active again, and a receipt has no answer to arm.
- **Earlier** receipts of the entity become one status-history line each ("R-000288 · Earlier status: … · 7:32 PM"),
  which opens the receipt as it was. Two entities stay two cards; another conversation's receipts are never
  grouped with this one's.
- A voice result too large for one packet (`{truncated: true}` from the worker) is read over HTTPS for its entity,
  so an order placed during a call is grouped the same way. Snapshot stores evict receipts last.
- The entity is stored with the receipt's local snapshot (`InteractionSnapshot.entity`, `entity` in the device
  file), because the history of an **approved write** does not keep its result (see the Engine handoff
  `docs/handoff/engine-order-card-contract-gaps.md`). A status read's history part keeps it, so it is grouped after
  a restart on any device. `client.receiptEntities` is cleared on sign-out.
- The status is what the platform returned when it was read; the SDK never invents or advances it. A live status
  push (e.g. the host's own notifications) is not wired in.

### What survives a reconnect and a restart

| | Reconnect (same process) | App restart, session resumed | App restart, new session |
|---|---|---|---|
| Open list / detail / form | kept; re-read with `?open=true` | restored from `?open=true` ("restored" notice) | stored snapshot, shown `cancelled` / `session_ended` |
| Receipt | kept as it is; not re-read | **only from the snapshot store** (it is not in `?open=true`) | stored snapshot, shown as it was (state and document unchanged) |

A snapshot keeps ids, kind, state, reason, revision, chain links, the document and the outcome; never
`answerable`, `payload_version`, the expiry or `invoked`. Without an `InteractionSnapshotStore` a receipt does not
survive a restart, exactly like any other finished interaction. The limits of the store
(`InteractionSnapshotLimits`) apply to receipts too.

### What each token renders

Every component is built once and used by every document. Nothing below reads a tool name, a status code or an
industry: colours come from `tone`, labels from the provider, formats from the user's locale.

| Token | Drawn by the SDK | Widget |
|---|---|---|
| `values/1` | Typed facts in reviews, list rows, details and receipts; status chips on items and details; a struck-through `original_price` next to `price` | `StarSphereTypedValue`, `StarSphereFactValue` / `StarSphereFactRow`, `StarSphereStatusChip`, `StarSpherePriceText` |
| `cards/2` | `invoke` buttons on items and details; multi-selection (a checkbox per item, a count, one submit); the pager (total and a "more" control); list expiry | `StarSphereCardsView` (new members, off by default), `StarSphereInteractionCard` |
| `detail/1` | A detail in the surface over the list it came from; a chip in the history | `StarSphereDetailBody` |
| `form/2` | A standalone form with Send and Cancel; recorded once submitted | `StarSphereInteractionForm` |
| `receipt/1` | A receipt card at its place in the conversation | `StarSphereReceiptBody` |

**Typed values.** One formatter (`starSphereTypedValueLabel`, also what a screen reader hears) and one widget
(`StarSphereTypedValue`):

| Type | Shown as |
|---|---|
| `money` | the grouped Decimal string and the ISO code ("1,234.50 USD"); never parsed to a double |
| `price` | the amount; `original` struck through beside it; `discount_percent` ("25% off"); `unit` ("per night"). Read aloud as "90.00 USD per night, was 120.00 USD · 25% off" |
| `date`, `time` | the locale's short date / time of day (`MaterialLocalizations`) |
| `datetime` | the UTC instant converted to the device's local date and time |
| `duration` | "45 min", "2 h 30 min"; from one day on "2 days", "1 day 3 h" |
| `quantity`, `number` | the value and its unit |
| `percent` | "10%" |
| `rating` | a star and "4.7 / 5" (read as "4.7 of 5") |
| `status` | the status chip |
| `boolean` | a check or a cross, with "Yes" / "No" as its text alternative |

- Digits follow `StarSphereInteractionStyle.arabicIndicDigits` everywhere, dates included.
- `fact.value` is shown instead when `typed` is null or `values/1` was not granted for the session.
- **Status chip**: the provider's label on a tint of the tone colour with a dot of that colour. `neutral` →
  `colorScheme.outline`, `positive` → `NexaColors.success`, `warning` → `NexaColors.warning`, `negative` →
  `colorScheme.error`, `info` → `NexaColors.info`. The label is `onSurface`, so it stays readable in light and dark.

**Lists (`cards/2`).**

- `invoke`: the first action of an item is a pill, the others are in the ⋯ menu. The tapped control shows a spinner
  while `busy` (the menu button when the action is inside it). After a 429 the `invoke` and "more" controls are
  disabled with "Too many requests. Try again shortly." until `retryAt`; nothing is resent. `not_invokable`,
  `voice_session` and other refusals are a line under the row; the list stays usable.
- Multi-selection (`selection.mode: multiple`): a checkbox per item with a `select` action, the picked rows tinted,
  "2 of 3 selected", "Choose at least 1" below `min_selected`, no further pick at `max_selected`, and one button
  labelled `submit_label` (else "Send selection") that calls `selectMany` once. Picking sends nothing.
- Pager: "2 of 24" when `page.total` is given, and a button labelled `page.label` (else "Show more") that calls
  `more`, with a spinner while busy. It is the list's last entry (a long list scrolls to it); the selection's count
  and submit stay under the list.
- A row with a checkbox, or with an `invoke` and a second action at a large text size, puts its actions under its
  text so it fits a narrow surface. Rows without Draft 9 controls are laid out as before.
- The picked items survive the surface moving between Peek and Sheet.
- Expiry: a list whose state is `expired`, or whose `expires_at` passed on the device clock, is greyed with
  "Expired" and has no controls. The same holds for a detail and a standalone form.
- A multi-selection is never drawn as a single choice: without `cards/2` it has no selection control at all.

**Controls follow `answerable`.** A control is drawn only when its action is in the view's `answerable`, and enabled
only while `canAnswer(action)` is true. On a voice call lists, details and forms arrive with `answerable: []`: they
are shown in the in-call panel without any control ("View only"), and the user says what they want. In a session
with `cards/2` this also applies to a list's `select` buttons (a list that cannot be answered has none); a session
without `cards/2` keeps the Draft 8 buttons unchanged.

**Detail.** Gallery (one image full width, several in a horizontal strip, alt text as semantics), title, subtitle,
status and badges, price, body, facts, sections (title, body, facts, action-less items), then the actions: `select`
(sends only `action_id`), `invoke`, `open_url`. In the chat it opens as a Sheet; in a call in the panel (as tall as its
content, up to the space above the call controls, which stay visible). While a live list is under it the header shows "Back to the list"
(`StarSphereActiveInteractionController.dismiss` → `closeDetail`); the swipe down and the scrim do the same. Without
a list under it, ✕ shrinks it to its pill as for any interaction.

**Standalone form.** The fields, validation and issue texts of a review's form. "Send" (or the form's
`submit_label`) calls `submitForm`; "Cancel" calls `cancel`. A 422 `invalid_values` shows each issue on its field
and keeps what the user typed. After the submission is recorded the form shows what was sent with "Sent" and no
control. It is not a review: there is no Confirm, no hold and no approve wording. In the chat it opens in Focus
(like a review with a form).

**Receipt.** Title and status chip, summary, reference (selectable, with a copy button), "Issued …" in local time,
facts, lines, totals, images and `open_url` links. It has no answer control, is never greyed and is never the
active surface. In the chat view it is a card in the conversation where its tool call is (the other kinds leave a
reference chip there); it stays after newer interactions and after the session ended, and is drawn again from the
snapshot store after a restart. The call screen has no conversation history, so a receipt that arrives during a
call is shown in the chat's history ("from the call" entries), not in the in-call panel.

**History.** An answered list, a chosen detail, a submitted form, and superseded or expired ones stay as reference
chips ("Chosen", "Sent", "Replaced", "Expired"); a chip opens a read-only snapshot without controls. A recorded
choice or submission is kept when a later update (e.g. `superseded`) carries no outcome.

**The active surface with the new kinds.** A detail or a standalone form that arrives takes the surface from a
list the user had opened from its chip. Like a list, both step aside to their pill when another tool call asks the
user something (`yieldToPrompt`, `activeYields`); a review never does. When the user sends a message, an open
detail shrinks to its pill so the reply is visible; a form keeps its place. Typing alone hides neither.

### Custom-layout hosts

A host that draws interactions itself uses the same pieces:

```dart
// One interaction, drawn by kind, with its answers wired to the controller.
StarSphereInteractionCard(controller: client.interactions, interactionId: id, onOpenUrl: open);

// Or the bodies alone, with your own callbacks.
StarSphereTypedValuesScope(
  // Typed facts, status chips and original prices are drawn only below an enabled scope.
  enabled: client.interactions.grants(InteractionCapabilities.values),
  child: StarSphereDetailBody(
    document: view.detail!,
    onSelect: view.answerable.contains(InteractionAction.select)
        ? (a) => client.interactions.selectAction(id, actionId: a.id)
        : null,
    onInvoke: view.answerable.contains(InteractionAction.invoke)
        ? (a) => client.interactions.invoke(id, actionId: a.id)
        : null,
    onOpenUrl: open,
  ),
);
```

- `StarSphereCardsView` draws the Draft 9 item controls only when asked: `onInvoke`, `invokeEnabled`, `invokeBusy`,
  `invokeDisabledReason`, `picked` / `onTogglePick` / `pickEnabled` / `canPickMore`, `showSelect`, `trailing` (your
  pager, after the last item). With the
  defaults it draws exactly the Draft 8 item. Keep the picked ids in your state and send one `selectMany`.
- Pass a callback only when its action is in `answerable`; a null callback draws no button.
- `StarSphereReceiptBody(document:, onOpenUrl:)`, `StarSphereInteractionLines(lines:, totals:)`,
  `StarSphereItemBadges`, `StarSphereCardItemRow` and `starSphereDateTimeLabel` are exported for the same purpose.
- Built-in text of the Draft 9 widgets (override as in [BUILT_IN_TEXT.md](BUILT_IN_TEXT.md)): `ixDurationMinutes`,
  `ixDurationHours`, `ixDurationDays`, `ixDurationJoin`, `ixRatingOf`, `ixYes`, `ixNo`, `ixPriceWas`,
  `ixDiscountOff`, `ixSelectedCount`, `ixSelectedCountOf`, `ixSelectAtLeast`, `ixSubmitSelection`, `ixShowMore`,
  `ixShownOfTotal`, `ixRateLimited`, `ixInvokeNothing`, `ixBackToList`, `ixSent`, `ixIssuedOn`. Reused: `send`,
  `cancel`, `messageCopy`, `messageCopied`, `ixStateExpired`, `ixChosen`, `ixVoiceViewOnly`, `duiDisabled` (409
  `not_invokable`), `audioBusyInCall` (409 `voice_session`), `ixSendFailed` (an invoked call that failed).
- An accepted `invoke` or `more` whose answer says `invoked.interaction_id: null` presents nothing by itself. The
  card then shows one inline line under the list or detail, and the control is usable again (nothing is sent again
  by the SDK): `ixInvokeNothing` ("Nothing to show for this.", neutral colour) for `invoked.status: "succeeded"`,
  `ixSendFailed` (error colour) for `"failed"`. Only these two exact values: the status set is open, so any other
  value (or none) shows nothing, because the result may still arrive as an event. The line goes on the next answer,
  and as soon as an interaction of that tool call is presented after all.

### Not decided by the contract (verify on a live session)

- The `client_message_id` of the user turn a `submit` or a multi-selection creates is not stated. Only the Draft 8
  `select-itx_` turn is hidden from the chat; the others are shown as ordinary messages until that is known.
- `outcome.selected` of a multi-selection is read as `{item_ids, action_id, at}`; a detail's as `{action_id, at}`.
- An `interaction_updated` without an outcome never removes a recorded choice or submission (the contract says a
  choice is "recorded once"; it does not say what a later update carries).

## Security rules

- Every answer names the exact `revision` and `payload_version` the user saw (answer route and voice approval
  route). The platform refuses a mismatch; the SDK never retries an answer on its own.
- Execution is authorised by the platform only (`presented → approved` once, one execution); the SDK never treats a
  local state as approval and never computes amounts.
- Nothing is logged but ids, states, codes and counts: never documents, values, addresses, notes, message text or
  tokens.
