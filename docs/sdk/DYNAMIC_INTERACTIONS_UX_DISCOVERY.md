# Dynamic Interactions UX Discovery

Analysis only (2026-11-30). Star Sphere SDK + AMEER Mobile, branch `feature/dynamic-interactions`.
Sources: platform contract `contracts/interaction/v1/README.md` (Draft 7), the SDK code, device runs on the Nubia.
Page version: https://claude.ai/artifact/GSyye4AhfmQr9v59ZtoUpB

Legend: **supported** · **partial** (workaround) · **missing** · **proposed** (not built).

## Summary

The contract already gives one live list at a time (newest cards supersede older ones) and one open review per
session. The SDK ignores that: it draws every interaction inline under its tool-call chip, at full height, and keeps
old lists in the scroll. A single "active interaction" area with a compact reference in the history can be built on
the client with today's contract. Multi-selection, quantities on cards, structured availability, a presentation hint
and anything that survives a session end need contract additions.

## 1. Contract: types, events, actions, states

| Kind | Purpose | Key members | Answers |
|---|---|---|---|
| `cards` | Result list (search results, options); no approval meaning | `title?`, `layout` list \| grid \| carousel, `items` 1–50. Item: `id, title, subtitle?, body?, image?, price?, badges≤4, facts≤6, actions≤3`. Action: `select` or `open_url` (declared media hosts) | `select {item_id, action_id}`, once per document |
| `proposal` | Review of one operation that changes something | `title, summary` (one speakable sentence), `risk` low \| normal \| high, `requires_tap, bulk, facts≤20, lines≤50` (qty, unit price, amount, image), `totals≤8, warnings≤5, images≤4`, labels, optional `form`, `field_errors` | `approve, reject, cancel`; `edit` only with a form |
| `form` | Editable fields, only inside a proposal in v1 | 1–40 fields: text, number, money, quantity (min/max/step/unit), choice and multi_choice (list \| chips \| dropdown \| cards; options with `price_delta`, `disabled`), date, time, datetime, toggle, composite (address / contact) | values travel in `edit`; result is the next revision |

Events and routes (labeeb.sdk/1):

- Capabilities `interactions`, `interactions.proposal/1`, `interactions.form/1`, `interactions.cards/1`, negotiated on
  chat sessions and, since Draft 6, on voice create.
- `interaction_presented` (full view), `interaction_updated` (state, reason, superseded_by, outcome, approved_via; no
  `answerable`), `tool_call_progress` (acknowledged / finished, provider phrase).
- `GET …/sessions/{id}/interactions?open=true`, `GET …/interactions/{iid}`, `POST …/interactions/{iid}/answer`.
  Every answer names the exact `revision` and `payload_version`; 409 `stale_revision` → show the newer one, never
  resend.
- One tool call owns a chain of proposal revisions; at most one open; a new proposal supersedes every open proposal
  of the session. A newly presented cards document supersedes the session's older open cards (`new_cards`).

States:

```
pending   -> presented | cancelled | expired | superseded
presented -> approved | rejected | cancelled | expired | superseded
approved  -> executing | cancelled | outcome_unknown
executing -> succeeded | failed | outcome_unknown | superseded
terminal: rejected, expired, cancelled, superseded, succeeded, failed, outcome_unknown
```

Cards only use `pending → presented → superseded | cancelled`; `select` records `outcome.selected` and leaves the
state `presented`. Interactions end with their session (open ones → `cancelled`); none carry over.

## 2. Rendering today

| Surface | Where | What the user sees |
|---|---|---|
| Chat | Timeline item per tool call: tool-call card, then `StarSphereInteractionList` for that call; interactions without a tool card in one "loose" block at the end | Generic chip "أداة المساعد · تم", then a full interaction card. Cards: title, every item as its own bordered card (image, title, subtitle, price, badges, facts, body, Select). Proposals: title, summary, facts, lines, totals, warnings, inline form, Confirm / Reject with arming delay and state chip |
| Voice (full page) | `StarSphereVoiceCompanion` above the call controls, fed by `callInteractions` | One panel, max 42% of screen height, scrollable, minimize / dismiss; cards display-only; reviews answer on the tool session |
| Voice (compact panel, bare `voiceView()`) | Not wired to call interactions | Only the older `nexa.ui/1` confirmation card and tool status |
| `nexa.ui/1` (older documents, e.g. news) | Separate renderer with `presentation` inlineCard / expandable / bottomSheet / modal / fullscreen | Has a real surface concept; interaction/v1 has no equivalent hint |

## 3. Why expanded interactions become large nested cards

```
Chat scroll
└─ Tool-call card (bordered, generic "أداة المساعد · تم")
└─ Interaction card frame (bordered, radius 20, padding 14)
   └─ Cards title "المطاعم"
   └─ Item card 1 (bordered) image · title · subtitle · price · badges · facts · [اختيار]
   └─ … up to 50 items, no height limit, no "show more"
└─ Assistant text often repeats the same list in markdown
```

1. Three borders deep: tool chip, interaction frame, each item.
2. No height bound in chat; AMEER returns 5–10 items, so one search fills several screens.
3. Superseded proposals are hidden, but superseded cards stay (greyed, state chip): each search adds another list.
4. The model's reply restates the results.
5. One block per tool call: two searches in a turn give two chips.

## 4. Active, superseded, completed and history today

| Situation | Platform | SDK today |
|---|---|---|
| New list | Older open cards → `superseded / new_cards` | Old list stays inline, greyed, "superseded" chip |
| Proposal revised | Old revision superseded, new presented | Old hidden; new takes its place; "review updated" notice, 1.5 s Confirm hold |
| Card selected | Outcome recorded; hidden user turn "[interaction] …" to the model | Card "تم الاختيار", other Selects locked; turn not drawn (`d96f537`) |
| Approved → executing → outcome | `interaction_updated` | State chips: confirmed, in progress, done, failed, outcome unknown |
| Rejected / cancelled / expired | Terminal | Card stays greyed with a chip; countdown before expiry |
| App restart, same session | Events replay; open list restorable | Open interactions restored; closed ones gone |
| History after session end | Not carried over (v1) | Only message text; no cards or reviews; selection turns filtered |
| Card presented while pending | Presented at `pending` (empty `answerable`); update carries none | SDK re-reads the view once (`1706267`), one GET per list |

## 5. Capability matrix

| Need | Contract | SDK renders | AMEER today |
|---|---|---|---|
| Single selection | **supported** (cards select, once per document) | yes | yes (restaurants, meals) |
| Multi-selection | **partial** (form multi_choice inside a proposal only) | multi_choice in forms | no |
| Quantities | **partial** (form quantity; proposal line quantity; none on cards) | quantity stepper in forms | no |
| Availability | **partial** (text badges; `disabled` only on form options) | badges; Select depends on the action | badge "ما ياخذ طلبات", Select still offered |
| Cancel / dismiss a list | **missing** (ends by supersede or session end) | client-only dismiss in the voice panel | n/a |
| Cancel a review | **supported** (reject / cancel) | yes | no reviews yet |
| Final review / checkout | **supported** (proposal: lines, totals, facts, warnings, form, risk, requires_tap, expiry, revisions) | yes | not enabled (ordering off; cart update failed) |
| Running cart across steps | **missing** | no | no |
| Sections, filters, paging | **missing** | no | n/a |
| Presentation hint | **missing** in interaction/v1 (exists in nexa.ui/1) | always inline | n/a |

## 6. Chat vs voice

| | Chat | Voice call |
|---|---|---|
| Session | Chat session | The call's tool session; own controller (`callInteractions`) |
| Cards | Selectable; choice becomes a user turn | Display-only; select → 409 `voice_session`; user says the choice |
| Reviews | Tap Confirm / Reject; form editable | Revision 1 may be approved by voice if policy allows; later revisions, `high`, `requires_tap`, bulk need a tap; forms not editable by voice |
| Placement | Inline in the scroll | One panel above the controls, max 42% height |
| Without renderer grant | Older confirmation card | Relayed `ui_presented` card via the approval route |
| After the call | — | Interactions end with the tool session; chat shows reported turns only |

## 7. Styling ownership

- **SDK (generic):** layout, structure, states; colours from host `ThemeData` and `NexaColors`; hooks in
  `StarSphereInteractionStyle` (card/border colour, high-risk colour, radius 20, padding 14, header image 140,
  thumbnail 44, image builder, Arabic-Indic digits); SDK strings ("تم الاختيار", state chips, default labels).
- **Provider (AMEER Backend):** all content text, action labels ("اختيار"), badges, facts, prices, images, layout.
- **AMEER app:** brand palette and theme (`brand/labeeb_*`) via ThemeData and NexaColors; no
  `StarSphereInteractionStyle`, no interaction-specific tokens.
- Result: the app can recolour interactions but not change their structure, density or placement.

## 8. Limitations and missing contract capabilities

SDK / UX (client-fixable):

- No single active surface; every interaction expands inline at full height.
- Superseded and finished interactions keep full size in the history.
- No compact history reference (title, count, state, chosen item).
- Generic tool chips add a card per tool call with no useful content.
- Compact voice panel and bare `voiceView()` don't show call interactions.
- Two renderers with different surface models (interaction/v1 inline only; nexa.ui/1 with sheets / full screen).

Contract (needs Star Sphere):

- No `presentation` hint on interaction documents.
- Cards: no multi-select, no per-item quantity, no structured availability, no sections, no paging.
- No cart / selection-summary kind; forms only inside proposals, so "choose several items" carries approval semantics.
- No user dismiss answer for cards.
- No history after session end, no message-id anchor: a durable reference must be stored locally.
- `interaction_presented` at `pending` and `interaction_updated` without `answerable` cost an extra request per list.

## 9. Restaurant cases

- **Browse restaurants and menus.** Supported: search → cards → Select → menu tool → new cards supersede the old;
  voice shows them read-only. Proposed: live list in the active area, one-line history reference ("المطاعم · 5 نتائج ·
  اخترت برجر ميكرز"), area closes on choice or replacement.
- **Choose several items.** Workaround only: each pick is a separate Select, model turn and cart call (AMEER cart
  update currently fails). Missing: multi-select and quantities on cards, a running cart. Proposed: contract addition
  such as cards `selection: multiple` with per-item quantity and one `submit`, or a provider cart proposal with
  quantity fields.
- **Checkout.** Supported by the contract: one proposal with lines, totals, facts (address, delivery time),
  warnings, optional form, `risk`, `requires_tap`, 15-minute expiry, edit → new revision, tap is final. Not used by
  AMEER yet (ordering off). Proposed: focused review sheet; outcome as a history reference.

## 10. Current vs desired

| Goal | Today | Needed |
|---|---|---|
| One primary interactive surface | All inline | Client active-surface controller (proposed) |
| Dedicated area, not expanding history | Inline, unbounded | Client dock/sheet above the composer; same component above call controls (proposed) |
| Compact reference in history | Full card or nothing | Client reference chip; durable after session end needs local storage or a contract lookup |
| Close / transition on complete, replace, cancel, submit | Greyed in place | Client transitions (§11) from existing states |
| Focused review / checkout | Inline proposal | Client choice by kind and risk now; provider hint later (contract) |
| Arbitrary business tools | Generic renderers already | Decide on kind, state, risk, answerable only, never tool names |
| Multi-item selection | Not possible on cards | Contract addition |

## 11. Proposed client state model (not built)

Per conversation surface (chat, or one call) at most one **active** interaction, chosen from open ones: an
answerable proposal first, then the newest presented cards. Everything else is a reference.

| Event | Active area | History reference |
|---|---|---|
| cards presented | Opens (or replaces an older list) | New chip: title, item count |
| cards superseded | Swaps to the newer list | Old chip: "replaced" |
| select (chat) | Shows "chosen" briefly, then closes | Chip: chosen item |
| proposal presented | Opens the review; high-risk, bulk or form reviews open focused | Chip: summary |
| approved → executing | Stays, in progress, no buttons | — |
| succeeded / failed / outcome_unknown | Closes | Chip with outcome (outcome unknown stays prominent) |
| rejected / cancelled / expired | Closes | Chip with state |
| superseded proposal | Swaps in next revision with "updated" notice and Confirm hold | One chip for the chain |
| session or call end | Closes; nothing answerable | Chips stay (local only) |

## 12. Constraints for the Cloud Design phase

1. Generic only: key on kind, state, risk, answerable, layout; never on restaurants or tool names. No AMEER logic in
   the SDK.
2. Safety semantics unchanged: tap is final; Confirm follows `answerable`; exact revision answered; stale revisions
   re-shown, never resent; high-risk, requires_tap and bulk need a tap; arming hold after an update stays.
3. Voice: cards read-only; forms not editable by voice; mic, end and speaker controls stay reachable; spoken summary
   and screen agree.
4. Arabic first and RTL: bidi-safe text, optional Arabic-Indic digits, provider's localized labels.
5. Content limits: up to 50 card items, 50 proposal lines, 40 form fields, 4 badges and 6 facts per item; images only
   from declared hosts, loaded without credentials.
6. Interactions end with their session; durable history references are stored on the device, per account and per
   application.
7. Theming through ThemeData, NexaColors and `StarSphereInteractionStyle`; the AMEER look comes from the app, not SDK
   forks.
8. interaction/v1 and nexa.ui/1 should share one active-area pattern.
9. Wire ids and SDK contracts unchanged (`labeeb.sdk/1`, `/v1/sdk`); contract additions go through Star Sphere first.
