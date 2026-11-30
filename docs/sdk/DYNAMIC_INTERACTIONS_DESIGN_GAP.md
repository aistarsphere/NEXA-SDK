# Dynamic Interactions: design-to-Flutter gap assessment (2026-11-30)

Design source of truth: `docs/Star Sphere SDK — Chat & Dynamic Interactions-project.zip` (uncommitted; byte-identical to the `~/Downloads` copy) (25 artboards). It is
identical to the copy packaged earlier (`star-sphere-dynamic-interactions-design.zip`): the only body differences are
`&amp;` escapes in three boards. Text of every board: that package's `HANDOFF.md`; rendered boards: its `screenshots/`.

The component table (section 1 onwards) was produced at baseline commit `18cfc61`; its file:line references point
there. This section lists what changed after it on `feature/dynamic-interactions` (commits `3280065`, `d7bc838`,
`60623c3`, `b86f025`) and the device evidence for it (`docs/qa/evidence/2026-11-30/design-audit/`).

## 0. Changes since the baseline

| Component | Was | Now | Evidence |
|---|---|---|---|
| Sheet 78–85 % over the composer with scrim; scrim tap collapses a list | Missing (docked panel resized) | **Matched**: `StarSphereInteractionHost` draws Sheet/Focus over conversation + composer, scrim 36 % / 56 % (dark) | device `after-01` vs `before-01` |
| Focus | Partial | **Matched** (`di/focus-motion`): painted in the root `Overlay` through an `OverlayPortal`, so it covers the host app's own app bar and navigation (status-bar inset kept, keyboard inset from the window); its own ⌄ app bar (leading ⌄, no kind badge); the surface stays the same element (form drafts, sends in flight, arming survive); back / ⌄ minimise, never dragged closed. Without an `Overlay` it falls back to over the chat | `interaction_motion_test.dart` "Focus …"; `interaction_chat_test.dart` draft test; device check pending |
| Sticky review footer (hint, expiry, Reject + wide Confirm) | Missing | **Matched** (layout); arming *fill animation* still missing | `after-06`, `after-07`, `after-11` |
| Android back | Missing | **Matched**: Sheet → Peek; review → pill; never leaves the chat while an overlay is up | device `after-02`; widget test |
| State across detents (form drafts, sends, arming) | at risk | **Matched**: one element moves between dock and overlay (GlobalKey); size animation only while docked | `after-09`; widget test "draft survives" |
| Keyboard | Matched | Peek takes ≤ 60 % of the space above the composer with the keyboard up | device `after-03` |
| Typing collapses the surface to Peek | Missing | **Matched** (`di/chat-present`): composer focus or the first character calls `noteUserTyping()`: an expanded list (or nexa.ui/1 document) goes back to Peek; never cancels; reviews keep their detent; minimised stays minimised | unit + widget tests (`chat_presentation_test`) |
| Activity line per turn, empty, retry | Partial | **Matched** (`di/chat-present`): see "Chat history & activity line" | widget tests |
| Local list filter (Arabic normalisation) | Missing | **Matched** (`di/chat-present`) | unit + widget tests |
| nexa.ui/1 documents through the surface | Missing | **Matched** (`di/chat-present`), see below | unit + widget tests |
| Lifecycle: a list stays up while another tool call asks the user something (location, approval) | Missing | **Matched (client-only)**: the list steps aside to its pill ("مفتوحة"); nothing is sent; reviews never yield | device `after-04` → `after-05`; unit + widget tests |
| Arming on a same-id revision of an unanswered review | **Safety gap** | **Fixed**: Confirm held again for the arming delay | unit test (fails without the fix); `after-10` → `after-11` (new-id revision path) |
| Confirm while the review's form has unsent edits | Missing (Confirm enabled) | **Matched (safety)**: Confirm unavailable + "أرسل تعديلاتك أولاً، بعدين أكّد." until the edit is *applied* (a failed or refused edit keeps it off, `b86f025`); the "معدّل" pill and the "حدّث" relabel followed on `di/review-states` | `after-07`, `after-14`; widget test |
| Review header vs body title | duplicated title | **Matched**: body starts with the summary sentence (17/600) | `after-06` |
| Dev preview reaches the real surface | inline list only | "Chat layout" in the developer-only interactions preview uses the same host (sample data, local fake platform) | `after-06`…`after-12` |
| English LTR on device | not shown | shown (dev preview) | `after-12` |
| Light theme on device | not shown | shown (real AMEER chat) | `after-13` |
| Executing / approved: no accidental hide | Missing | **Matched**: `StarSphereActiveInteractionController.locked`; ✕ hidden, header swipe off, scrim and Android back do nothing (back stays in the chat); buttons → "جاري التنفيذ…" progress row (static under reduced motion) | `interaction_states_test.dart` (unit + widget) |
| Failed review | closed after 1.2 s | **Matched (decision)**: stays with the provider's `outcome.message` (else "ما تمت العملية…"), "رجوع للمحادثة" sends it to its chip; never auto-closes. An old failed review never claims the surface | `interaction_states_test.dart` |
| outcome_unknown | header ⌄ only | **Matched**: warning card + "فهمت" button in the body (same acknowledge path); chip stays warning | `interaction_states_test.dart` |
| Expiry | no tone; waited for the server | **Matched**: countdown warning tone under 60 s; at local zero "انتهت", nothing answerable, closes to its chip after 1.2 s; the server's `expired` stays authoritative; chip pill "انتهت" | `interaction_states_test.dart` |
| Review-updated notice | only after an answered revision | **Matched (decision)**: subtle "تم تحديث المراجعة · راجع القيم الجديدة" on any revision whose summary / lines / totals / form values changed (own edit included), once per revision (`valuesChangedRevision`); the prominent answered-revision notice is unchanged; arming on every revision kept | unit + widget tests |
| Cart edit affordances | Confirm guard only | **Matched**: "معدّل" / "معدّل: كان ٢" pill on changed fields; submit copy "حدّث" (provider `submit_label` wins, e.g. "حدّث السلة") and filled while edits are unsent; Confirm guard (`onUnsentChanged` / `revisionKey`) unchanged | widget tests |
| Offline | Missing | **Matched**: `ValueListenable<bool> online` into `StarSphereActiveInteractionController` → `StarSphereInteractionController.bindOnline` (a second view on the same controller stacks; the older source is followed again when it goes); chat = `ChatConnection.connected` (offline only after 2 s down, so idle reconnects show nothing), call = tool-session stream (offline only on `NetworkException` offline/unreachable, not idle interruptions or timeouts). The banner keeps the offline text until answers are back. Offline: banner "غير متصل — راح تتفعّل لما يرجع الاتصال", approve / reject / select / edit disabled and refused (`offline`), nothing queued. Reconnect: `GET ?open=true` + `GET /{id}` for open ones no longer listed (skipped when nothing is open: the stream replays from its cursor), retried while failing, then answers re-enabled with the Confirm arming hold | unit + widget tests |
| Pending skeleton | Missing | **Matched**: pending (or no document) → skeleton shaped like the layout (list rows / grid / carousel tiles / review block), "يتم التحميل…" title/meta, pulse static under `disableAnimations`; a presented interaction still without a document is read once. Flutter has no "busy" semantics flag: announced as a live region labelled "يتم التحميل…" | widget tests |

### Lifecycle: what the contract can and cannot decide
* **Reliable client signals (implemented):** a newer list supersedes the old one (`new_cards`, already handled); another
  tool call needs the user (status `awaiting_approval` / device permission) → the list steps aside; a sent message →
  an expanded list returns to Peek; terminal states close the surface; session end closes everything.
* **Ambiguous, deliberately not automated:** a later tool call that presents nothing. An "add to cart" from the same
  menu looks identical to an unrelated tool, so minimising on it would close a menu on a related message.
* **Not decidable on the client:** a text-only change of subject or "خلاص ما ابي". Keyword detection in the SDK
  would be fragile and is not done.
* **Minimal generic mechanism (no new state):** interaction/v1 already has `presented → cancelled` for cards, and the
  SDK closes the surface on it. The agent/platform needs a way to *use* it: when the agent judges an open list
  obsolete (topic change, user abandons), Star Sphere emits `interaction_updated {state: cancelled, reason:
  "no_longer_relevant"}` (or the agent supersedes it). Owner: Star Sphere agent / platform. Until then the user can
  ✕ the list (client-only pill) or a newer list replaces it.

## 1. Component table (baseline `18cfc61`)


### Chat history & activity line
| Component | Artboard | Tag | Status | Evidence | What is missing |
|---|---|---|---|---|---|
| One quiet line per tool call (replaces tool card) | Overview 1; History; Library "Activity line" | SDK | Partial | `srf:362-460`, `chat:424-450`, `tcc:167`; ev1/01 | Done for quiet calls. Calls that need the user (Allow, recovery, assets) keep the card by design. |
| Line text = provider phrase, ✓ + count when finished | Searching; History | SDK | **Matched (SDK side)** (`di/chat-present`) | `StarSphereInteractionController.lastProgressPhrase` keeps the last phrase per tool call (a `finished` phrase wins over the `acknowledged` one); the finished line shows it, else the tool title | Without a provider phrase the title is still "أداة المساعد" for AMEER tools missing from `GET /tools` (AMEER backend). Whether AMEER sends `tool_call_progress` phrases is still unverified on device. |
| Several calls in a turn merge into one line (latest phrase + count) | Overview 1; Library | SDK | **Matched** (`di/chat-present`) | `chat` `_turns` folds adjacent `NexaToolCallItem`s into one `_ToolTurn`; `StarSphereActivityLine.merged`: spinner + newest live phrase (by `t_ack`) while any runs; ✓ + last call's phrase/title + total count when all finished | A turn is "adjacent tool items with no message between"; an assistant message created between two calls of one turn splits it. Calls that need the user keep their own card (by design). |
| Empty result ("ما في نتائج") as a line | ResultStates "Empty" | ST | **Matched** (`di/chat-present`) | a cards doc with 0 items: the line says "ما في نتائج"; no surface, no chip (`act` `_eligible`) | "Tool finished · no document" cannot be told apart from a tool that never lists anything, so that case still shows ✓ + title. |
| Tool error line + "جرّب مرة ثانية" retry chip (sends a user message) | ResultStates "Tool error" | ST / SDK | **Matched** (`di/chat-present`) | a failed call's error line (status `failed` only; not denied / cancelled / expired) has a retry chip that adds `ChatMessageSent(<previous user text>)`: a normal, visible message, no hidden resend. Only on the newest turn and only while sending is possible | Attachments of the original message are not re-sent (text only). |
| Screen-reader: announced once per phase | Library | SDK | Partial | `srf:426-428` `liveRegion: running` | Live while running only; nothing de-duplicates per phase. |
| Assistant text summarises, never re-lists | Overview 3; ResultsPeek | ST · SDK (board) | Blocked-backend | ev1/01, vf/after-01: the assistant re-lists names above the chip | Owner: AMEER prompt guidance (Implementation board, Phase 3). |

### Reference chip & snapshot
| Component | Artboard | Tag | Status | Evidence | What is missing |
|---|---|---|---|---|---|
| Chip: 52 px, r16, no border, kind icon, title, meta, state pill, 1.5 px live ring | History; Library "Reference chip" | SDK | Matched | `srf:235-356` (minHeight 52 `:288`, ring `:271-273`); ev1/01 | — |
| State pill mapping (open/chosen/in progress/done/failed/unknown/replaced/cancelled/expired), icons on unknown/done/chosen | Library "State pill" | SDK | Matched | `srf:40-95` | Labels differ slightly from the board (e.g. "انتهت المهلة" vs "انتهت"). |
| Chip meta: count, "اخترت X", "مفتوحة بالأسفل", revision | History; Outcome | SDK | Matched | `srf:137-163`; ev1/03 | No "مراجعتين" (revision count) wording; shows "مراجعة n · summary". |
| One chip per proposal chain | Library; Outcome | SDK | Matched | `ctl:_place`/`_hideSuperseded` (`ctl:655`) | — |
| Old list chip → "استُبدلت" | History; ResultStates "Replaced" | SDK | Matched | `srf:92`; ev1/05 | — |
| Tap an open chip → surface focuses it | History | SDK | Matched | `act:155-164`, `srf:277-286` | — |
| Tap a closed chip → read-only snapshot sheet | History; Recovery | SDK | **Matched (code, `di/snapshots`)** | `showStarSphereInteractionSnapshot` (surface); widget test `interaction_snapshots_test.dart` | Works for in-memory and stored chips. Stored or session-ended: "انتهت الجلسة — للعرض فقط" (`ixSnapshotSessionEnded`); closed within a live session keeps "للعرض فقط: لم تعد مفتوحة". Full rows/tiles without any action button in every layout (`cardsHideActions`); the controller refuses every answer. A stored review that was still waiting reads as cancelled by the session end. Known limit: an interaction that finished on the server while the app was closed keeps its last local state (needs the closed-history lookup). Not verified on device. |
| Local snapshot store (per account + app); chips survive restart / session end | History; Recovery; Implementation | SDK · local | **Matched (code, `di/snapshots`)** | `star_sphere_interaction_snapshots.dart` (`InteractionSnapshotStore`, `JsonFileInteractionSnapshotStore`); `ctl` `loadSnapshots` / `_persistSnapshots`; `nexa.dart` (`interactionSnapshots:`, sign-out wipe, deletion hook); AMEER `main.dart` | One file per application + account (`interaction_snapshots_<sha(app)>_<sha(account)>.json`, both hashes checked inside), off the UI isolate, temp-file + rename, corrupt file = empty. Bounded 50 conversations / 200 interactions. Stores ids, kind, state, reason, revision, chain links, document and outcome; never `answerable`, `payload_version`, expiry or form values. Merged per interaction; replaced proposal revisions dropped. Cleared by `signOut()`, by history deletion (per conversation / all) and in AMEER by `wipeLocalData` (all files). AMEER key = hashed AMEER user id; without a user id no store. Null store = old behaviour. Not verified on device. |
| Session-end divider in history; chips "انتهت الجلسة · أمس ٩:١٠ م" | Recovery | SDK | Partial | `ctl` `_closeAll`; `srf` `_pill` / `_meta` | **Chips (`di/snapshots`)**: kept after the end and after a restart from the store; lists say "انتهت الجلسة"; a review cancelled by the end says "أُلغي" + "انتهت الجلسة قبل التأكيد"; a final state reached before the end keeps its own pill. Stored chips whose tool call is not on a loaded page are placed by their first-seen time. **Still missing:** the divider in the history with a timestamp (the end is text in place of the composer). |
| Durable cross-device history | Recovery; Implementation | CX | Blocked-contract | — | `GET ?closed=true` + message_id anchor. |

### Surface (Peek / Sheet / Focus, scrim, drag, dismiss, back, keyboard)
| Component | Artboard | Tag | Status | Evidence | What is missing |
|---|---|---|---|---|---|
| ActiveInteractionController: one active; review beats cards; cards return when the review closes | StateModel | SDK | Matched | `act:57-243` (`:201-238`) | — |
| Detent rule (cards→Peek; proposal high/requires_tap/bulk/form/>4 lines→Focus; else Sheet) | StateModel "Presentation decision" | SDK | Partial | `act:29-43` | No `bulk` condition. Contract v1 has `bulk` (docs/sdk/DYNAMIC_INTERACTIONS_UX_DISCOVERY.md:22), but no `bulk` was found in the client model (`grep -ri bulk packages/*/lib`). Unverified whether core drops it. Carousel / ≤3-item variant not distinguished. |
| Peek: first 2 rows, ≈40 %, "عرض الكل (n)" | ResultsPeek | SDK | Matched | `srf:489,684,690-697,740-759`; vf/after-01 | Carousel is also cut to 2 tiles (`srf:684`); the design shows horizontal tiles. |
| Sheet 78–85 % *over* the composer with a 0→36 % scrim; history visible on top | ResultsSheet | SDK | **Matched** (`3280065`, `d7bc838`) | `chat:802-806` docks the surface above the composer; vf/after-02 shows the composer, no scrim | — (drag-linked scrim opacity: see motion) |
| Focus: full screen, own app bar (⌄), never dragged closed | StateModel; Checkout | SDK | **Matched (code, `di/focus-motion`)** | `StarSphereInteractionHost` (`OverlayPortal`, root overlay); surface header in Focus: leading ⌄, no grabber, no drag; `interaction_motion_test.dart` | Covers the host app bar / bottom navigation; status-bar area painted with the surface colour (status-bar icon brightness follows it). A route pushed later on the root navigator (date picker, dialogs, the form's dropdown) still shows above it; under a nested navigator (not AMEER today: one GoRouter navigator) a dropdown would open behind Focus. A review closing in an overlay while a list waits: the list docks at once (overlay content never lays out in the dock). While a call is live the chat passes `focusOverApp: false` so the call pill (mute / end) stays reachable: Focus then covers the chat area below it. Composed hosts (the call's around the chat's) never show two full-screen layers: the outer one claims it. Known limit: during a route transition of the chat page itself the Focus layer does not slide with the page. Not verified on device. |
| Sticky header; list scrolls inside | ResultsSheet | SDK | Matched | `srf:725-739` | — |
| Sticky review footer (Reject + wide Confirm + expiry + requires_tap) | Checkout; Cart | ST (+AM) | **Matched** (layout + arming fill, `di/focus-motion`) | `card` sticky footer; `StarSphereArmingFill` | The visible label never changes (design); screen readers hear "يتهيأ التأكيد" while armed. |
| Drag between Peek↔Sheet, spring, drag-linked scrim, snap > 800 px/s | StateModel; Transitions "Expand" | SDK | Partial | `srf:558-573` (header fling ±300 px/s only) | No drag-follow height, no spring, no scrim link, wrong threshold. |
| Header: grabber 40×5, 32 px kind badge, title 15/700, meta 12.5, 40 px actions; Peek ⤢✕ · Sheet –✕ · Focus ⌄ | Library "Surface header" | SDK | Partial | `srf:577-671` | The meta line shows for cards only (`srf:623`), so reviews lack "مراجعة ٢". Reviews have no expand action (`srf:557`). |
| ✕ / swipe → 44 px pill above the composer; chip "مفتوحة" | ResultStates "Minimised" | SDK | Matched | `act:134-144`, `srf:799-855`; ev1/04 | — |
| Executing: swipe-dismiss disabled | ReviewStates "Executing"; Outcome | ST | **Matched** (see §0) | `act` `locked`; host scrim / back; surface ✕ / fling | The board's "the user can keep chatting" does not hold: a review is a Sheet/Focus overlay over the composer. |
| Android back: Sheet→Peek, Focus→minimise | (implied by detents) | SDK | **Matched** | no `PopScope` in HEAD `chat` | — |
| Keyboard: composer stays visible; surface shrinks | Searching; Overview 5 | SDK | **Matched** | `chat:663-675` (area − inset − 96) | Peek ≤ 60 % of the space above the composer with the keyboard up (device `after-03`). |
| Typing collapses the surface to Peek | Overview 5 | SDK | **Matched** (`di/chat-present`) | the chat view owns the composer's controller + focus node; `noteUserTyping()` on focus gained / first character (edge-triggered) | — |
| Sending a message never cancels a review | Overview 5; Searching | SDK | Matched | nothing in `chat:_send` touches interactions | — |
| nexa.ui/1 renderer: presentation → detent (inlineCard/expandable→Peek/Sheet, bottomSheet→Sheet, modal/fullscreen→Focus) | Implementation | SDK | **Matched** (`di/chat-present`) | adapter `StarSphereActiveUiDocumentController` + `starSphereDetentForUi`; `StarSphereUiDocumentSurface` (unchanged `NexaUiView` body, mounted once) in `StarSphereInteractionHost`; history chip `StarSphereUiDocumentReference` | An interaction on screen wins over a document: an open list steps aside to its pill when a fresh document arrives or its chip is tapped (client-only); a review on screen never yields, a fresh document waits behind it and its chip opens it as a bottom sheet above the review. A fresh chat document (added live, created within 2 min on the device clock) opens once; a restored history never auto-opens; ✕/back/scrim close it to its chip (no pill: documents have no lifecycle). A device approval makes it step aside (as `_CloseOnApproval` did). Without an interaction controller the inline `NexaUiDocumentCard` path is kept; voice/companion unchanged. `_surfaceRow` (host-local `NexaSurface`, e.g. the theme picker) is untouched: nothing in the SDK or app adds a `NexaSurfaceItem` to the timeline today. |
| Server dismiss answer | StateModel | CX | Blocked-contract | `act:133` (client-only minimise) | `dismiss` → cancelled(user_dismissed). |
| Presentation hint (provider detent, safety floor) | StateModel; Implementation | CX | Blocked-contract | — | — |

### Lists / items
| Component | Artboard | Tag | Status | Evidence | What is missing |
|---|---|---|---|---|---|
| Row: 56 px thumb, 12 gap, title/subtitle/meta, badges, one divider, no borders | Library "Item row"; ResultsPeek | ST | Matched | `cards:342-524`, `style:32`; vf/after-01/02 | — |
| Facts as icon + text | ResultsPeek; Library | ST (fact icons not in v1) | Partial / Blocked-contract | `cards:387-393` joins "label value"; `InteractionFact` has only label/value (core interaction_document.dart:143) | Fact icons need a contract field. |
| First action a tonal pill; extra actions in ⋯; open_url ↗ | Library | ST | Partial | `cards:294-340,500-518` | All actions stack in a column; no ⋯ menu. ↗ is present. |
| Tile (grid 2/3 cols, carousel 148 px) | Library | ST | Matched | `cards:105-148,554-647` | — |
| Chosen: success tint + ✓ "تم الاختيار"; other actions lock | EnglishDark; ResultStates "Selected" | ST / SDK | Matched | `cards:68,402,497-499`; `card:666` | Tint is not animated (120 ms). |
| Loading (sending) row: spinner, others locked | Library | ST | Matched | `cards:323-328`; `ctl:88-94`; vf/after-03 | — |
| Select failed: row back to normal + inline error under *that row* | ResultStates "Select failed" | SDK | Partial | `card:459-501` | One notice under the whole list, not per row. A 409 does refresh (`ctl:1018`). |
| Unavailable: dimmed, action disabled with reason | ResultsSheet; ResultStates | ST + CX | Blocked-contract | badge only; select stays enabled | `item.availability`. AMEER can omit select meanwhile. |
| Filter chips / sections / paging | ResultsSheet; Menu | CX | Blocked-contract | — | — |
| ≤ 50 items, lazily | ResultsSheet | ST | Partial | `cards:96-104` (Column in a SingleChildScrollView) | Not lazy. |
| Local filter with Arabic normalisation (پ→ب, چ→ج, …) | DishSearch | SDK | **Matched** (`di/chat-present`) | `star_sphere_local_filter.dart`: `starSphereNormalizeForSearch` (پ چ ڤ گ ک ی ة ى أ إ آ ٱ ؤ ئ folded; tashkeel, tatweel, bidi marks removed; Latin lower-cased); field under the header in the Sheet of a list with ≥ 6 items; matches title/subtitle/badges/facts in every language sent; "يطابق: …" lists the matching titles; empty state; cleared on Peek; nothing sent | No synonym table (pacha ↔ باچة is the provider's matching, by design). |
| Voice ordinals | Voice Results | SDK | **Matched** (`di/voice-ux`) | `cards` `_Ordinal` → `starSphereDigits` (text) | Follow `StarSphereInteractionStyle.arabicIndicDigits` (١، ٢، ٣ or 1, 2, 3). |

### Reviews & forms
| Component | Artboard | Tag | Status | Evidence | What is missing |
|---|---|---|---|---|---|
| Summary first, then lines, totals, facts, warnings, images ≤4 | Checkout; Library "Review block" | ST | **Partial** | `body:36-169` | Inside the surface the title is not repeated and the summary comes first at 17/600 (`60623c3`); after it: facts → lines → totals → warnings (design: lines, totals, facts, warnings). |
| Lines collapse after 4 ("+ ٣ أصناف") | Library | ST | Missing (mostly moot) | `body:102-105` | Reviews with more than 4 lines already open in Focus, so collapsing rarely applies. |
| Warnings: warning tone + icon | Checkout | ST | Matched | `body:137-168` | — |
| High risk: 4 px danger band + banner, never colour alone | ReviewStates "High risk" | ST | Matched | `card:403-411`, `body:59-83` | — |
| Confirm arming: disabled with a visible 1.5 s fill ("· جاهز بعد لحظة") after present / update / restore | Library "Confirm button"; ReviewStates | ST | **Partial** | `ctl:232,543-573,608-619`; `card:619-621` | Same-id revision hold **fixed** (`d7bc838`). `interaction_updated` never changes the revision in this contract; a same-id revision arrives via `interaction_presented` or a re-read. No fill animation / label. |
| "تم تحديث المراجعة" notice on rev n+1 | Checkout; ReviewStates "Updated" | ST | **Matched (decision)** (see §0) | `ctl` `valuesChangedRevision`, `starSphereValuesDiffer`; card `StarSphereValuesChangedNotice` | Info tone, not the board's blue fill exactly. |
| 409 stale_revision → re-fetch, never resend | StateModel | ST | Matched | `ctl:1018-1021` | — |
| Submitting: spinner, all actions locked; tap is final, no dialog | Library | ST | Matched | `card:606-627`, `ctl:88-94` | — |
| Expiry countdown in the footer; warning tone under 60 s; closes to "انتهت" at zero | Checkout; ReviewStates "Expiring" | ST | **Matched** (see §0) | card countdown; `act` `expiryHold` | — |
| requires_tap / voice hint | Checkout; Voice Review | ST | Matched | `card` `StarSphereConfirmHint` | The voice hint now also needs revision 1 and not `risk: high` (display only, stricter; `answerable` unchanged). In a call see Voice. |
| Cart form: quantity, note, composite address | Cart | ST | Matched (code) | `form:16-300,429,493` | — |
| Stepper 36/40 visual, 44 targets, trash at min 0, long-press repeat, announce | Library "Quantity stepper" | ST | Partial | `form:584-642` | No trash icon, no long-press, no value announcement. |
| "معدّل: كان ٢" pill on edited lines | Cart; CartEnglishDark | ST | **Matched** | form `_editedPill` (per field vs the presented value) | On the form field (the editable line), not on the read-only body line. |
| While edits are unsent: primary = "حدّث السلة", Confirm not offered | Cart | ST | **Matched** | form submit filled while unsent; copy "حدّث" (generic) unless the provider's `submit_label` says "حدّث السلة" | Confirm stays visible but unavailable (not hidden) until the edit is applied. |
| Multi-select + selection bar + running total | MultiSelect; Library "Selection bar" | CX + AM | Blocked-contract | — | `selection: multiple`, `item.quantity`, `submit`. |

### Lifecycle states
| Component | Artboard | Tag | Status | Evidence | What is missing |
|---|---|---|---|---|---|
| Pending → skeleton shaped like the layout, aria-busy, reduced-motion static; GET once | Searching; ResultStates "Loading" | ST / SDK | **Matched** (see §0) | surface `StarSphereInteractionSkeleton`; `ctl` `_readMissingDocument` | No aria-busy equivalent in Flutter (live region + label instead). The GET still fires on the pending→presented update (contract: no `answerable` on pending). |
| Offline: actions disabled with a banner; re-read on reconnect | ResultStates "Offline" | SDK | **Matched** (see §0; not device-verified) | `ctl` `bindOnline` / `setOnline` / `_reread`; chat `_online`; call `online` | Routine chat stream reconnects are debounced: the chat reports offline only after the connection has been down for 2 s continuously (an answer meanwhile is a plain request; a failure is refused as before). |
| Executing: buttons replaced by "جاري إرسال الطلب…" | ReviewStates; Outcome | ST | **Matched** | card `_runningRow` | Provider-neutral copy "جاري التنفيذ…" (the board's "إرسال الطلب" is restaurant wording). |
| Succeeded: holds 1.2 s, folds into the chip with outcome | ReviewStates; Outcome | SDK | Matched (code) | `act:257-262,266-278`; `card:146,169-177` | — |
| Failed: stays open with the reason + "رجوع للمحادثة" | ReviewStates; Outcome | ST | **Matched (decision)** | `act` failed hold (no timer) + card `ix_back_*` | — |
| outcome_unknown: never auto-closes; "فهمت" button; chip in warning tone | ReviewStates | SDK | **Matched** | card `_unknownCard` + `ix_ack_*` | — |
| Rejected / cancelled / expired / superseded → close, chip with state | ReviewStates "Closed" | SDK | Matched | `act:186`; `srf:89-92` | Close is the shared AnimatedSize, not a 220 ms slide. |
| Cards superseded → cross-fade + one-time "استُبدلت القائمة السابقة بهذي" | ResultStates "Replaced" | SDK | Partial | `srf:731-738` (200 ms fade keyed by id); ev1/05 | No 8 px slide and no 3 s notice in the new list. |
| Session end: nothing answerable; chips stay | Recovery; StateModel | SDK | **Matched (code, `di/snapshots`)** | `ctl` `_closeAll`, stored entries (`StarSphereInteraction.stored`, never in the answer path) | Also across restarts through the snapshot store. |
| Restore: GET ?open=true → back in Peek with "استُعيدت" + arming hold, never pre-armed | Recovery | ST / SDK | **Matched (code, `di/snapshots`)** | `ctl` `restore(knownBefore:)`, `acknowledgeRestored`; `act` `restoredPeek`; `srf` `_RestoredReviewPeek` | An open view not on screen before the attach is flagged restored once per interaction: header "مراجعة n · استُعيدت" / "… · استُعيدت" for a list. A review waits in Peek with "رجعنا لمراجعتك المفتوحة · راجعها قبل التأكيد", summary, "إلغاء" (reject/cancel when answerable) and "فتح المراجعة" (opens its own detent and re-arms Confirm); Confirm is never offered in that Peek. pending→presented refresh kept. A stored id that comes back open becomes live. Not verified on device. |
| Restaurant chip "انتهت" vs "انتهت المهلة" | ReviewStates | SDK | **Matched** | `ixStateExpired` ar = "انتهت" | — |

### Restaurant flow boards
| Component | Artboard | Tag | Status | Evidence | What is missing |
|---|---|---|---|---|---|
| Menu as a list cards document, one select | Menu | ST | Matched | `cards:96-104` | — |
| Menu header / meta, dish sections, strike-through offer price | Menu | CX | Blocked-contract | — | `cards.header`, `sections`. Old price comes from provider facts/badges. |
| Dish search across restaurants (dialect matching) | DishSearch | ST · SDK | Blocked-backend | — | The SDK side (local filter) is listed above. |
| Multi-select & quantities | MultiSelect | CX + AM | Blocked-contract | — | — |
| Cart review/edit (proposal + form) | Cart; CartEnglishDark | ST + AM | Matched (code) / Blocked-backend | see Reviews & forms | Ordering is off in AMEER. |
| Checkout focused review | Checkout | ST + AM | Partial (code) / Blocked-backend | `act:29-43`, `body`, `card` | Countdown tone, update notice, full-screen Focus and arming fill done (`di/focus-motion`); the header revision meta remains an SDK gap. Placing orders is AMEER. |
| Placing & outcome + order tracking | Outcome | SDK + AM | Partial / Blocked-backend | see Lifecycle | Tracking needs AMEER status APIs. |

### Voice
Done on `di/voice-ux` (widget tests: `star_sphere_sdk/test/features/voice_presentation_test.dart`, `star_sphere_ui/test/components/voice_capsule_presentation_test.dart`; **not device-verified**).

| Component | Artboard | Tag | Status | Evidence | What is missing |
|---|---|---|---|---|---|
| Speaking: live caption + quiet progress pill with the provider phrase; no panel until presented | Voice Speaking | ST · SDK | **Matched (SDK side)** | `NexaVoiceCapsule.progress` → `_ProgressPill` (under the captions, above the panel, every in-call state incl. speaking); `vv` `starSphereCallProgressPhrase`: newest open `progressMessages` of the call's controller, else `lastProgressPhrase` of a running call tool; else the generic `toolLabel` ("panelWorking + tool title") as before | Phrases come only from the call's tool session (`callInteractions`, i.e. when `interactions` was granted for the call). Whether AMEER sends `tool_call_progress` phrases in calls is unverified. Captions are still a scrolling transcript, not one live sentence. |
| Controls fixed 96 px band, never covered | Speaking; Results | SDK | Partial | `cap` panel capped above `_Panel`; the voice surface now also bounds itself to that space (`srf` `LayoutBuilder` → `bound - 12`, scrolls inside) | Never covered: yes (tests at 360 × 640 and 390 × 844). The control area is still pill + state label + buttons, not a 96 px band. |
| Results panel: read-only, ordinals, 42 % → 70 %, ⌄ to pill, say-hint | Voice Results | ST · SDK | Matched | `srf` voice branch: 0.42 / 0.70 of the screen height, never more than the space above the controls | Confirmed decision verified in code + tests (42 % default, 70 % on demand, controls visible). On a short screen the panel takes less than 42 % rather than covering the controls. |
| Orb 120 → 64 px when the panel opens | Transitions "Voice" | SDK | **Matched** | `cap` `nexa_voice_orb_slot`: `AnimatedContainer` 120 ↔ 64 px, 300 ms `NexaMotion.emphasized`, instant under reduced motion; the state pill scales uniformly inside (`FittedBox`, never wider than the screen); `vv` `compact` = a panel open and not minimised | The "orb" is the existing state pill scaled, not the design's round orb. Controls never move (rect-equality tests before / during / after). |
| Review in a call: summary, voice/tap hint, tap works | Voice Review | ST | Matched (code; not device-tested) | `srf` voice + `card` `StarSphereConfirmHint(inCall:)`: "قل «أكّد» أو «لا»، أو اضغط" | — |
| Forms never editable in a call ("عدّل من الشاشة", opens Focus in chat) | Voice Review | ST | **Matched** | `card` `formReadOnly` (call screen): the form drawn disabled under `IgnorePointer`, "عدّل من الشاشة" + "افتح بالمحادثة" when the host passes `voiceView(onOpenChat:)` (the SDK call page passes its "Chat" action); unsent-form gate ignored there, approve rules unchanged. In the chat the call's form review opens in Focus and is editable | Without `onOpenChat` (bare `voiceView()`) only the note shows. |
| Tap-required in a call: lock + "التأكيد بالصوت متوقف"; notice + arming | Voice Dark | ST | **Matched** | `StarSphereConfirmHint(inCall, revision, highRisk)`: lock + "هذا التحديث يحتاج لمسة — التأكيد بالصوت متوقف" (revision > 1) / "هذا يحتاج لمسة — …" when `confirmation.voice` is false, `requires_tap`, revision > 1 or high risk; also on the call's tool-call confirmation cards (companion, compact panel) | Display only: never more permissive than `confirmation.voice`. Arming and notice are shared with chat (matched). |
| Compact call over chat: call pill 56 px + same surface + "من المكالمة · للعرض فقط" chips | Voice InChat | SDK | **Partial** (SDK done; not device-tested) | `StarSphereCallPill` (state, `callStartedAt` timer, mute, end; tap → `chatView(onOpenCall:)`); `NexaChatView(voice:, callInteractions:)` from `chatView()`: a second `StarSphereInteractionHost(fromCall: true)` composed around the chat's (controllers never merged); surface meta "من المكالمة · للعرض فقط" / "من المكالمة", list `select` → disabled "للعرض" with that reason as tooltip/semantics; chips "من المكالمة · …" under the call's tool call, else by first-seen time; SDK call page: "المحادثة" leaves the call running, and only a call handed to the chat that way ends with the chat page (a compact-panel or bare `voiceView()` call never does); one docked surface at a time: the chat's open list steps aside to its pill when the call's comes (client-only), and both docked together are capped above the composer and scroll | **Deviation:** the pill sits at the top of the chat (outside the hosts) so no Sheet / Focus / scrim ever covers mute and end; the board shows it just above the surface. The composer's "المايك مشغول بالمكالمة" state is not done. `NexaCompactVoicePanel` (system overlay window) does not host the surface: it keeps its tool-call approvals and "open in app". AMEER's router (`/c/:id/call`) gets the "Chat" action through `callPage(onClose:)`; the chat route shows the pill. |
| Call end: panel slides away; chips remain in chat | InChat; Transitions | SDK | **Matched** (no slide) | `StarSphereCallInteractions.end` closes the call's interactions → the call surface closes; chips stay. Call snapshots are written to the same store marked `origin: "call"` (local file only, not a contract field) and drawn by the chat's controller after a restart (one chip per id); the call's controller never draws stored chips; reset with the conversation (not while a call is followed) | The close is the surface's existing size animation, not a slide. |

### Motion / transitions
| Component | Artboard | Tag | Status | Evidence | What is missing |
|---|---|---|---|---|---|
| Open: rise 280 ms emphasizedDecelerate; chip fade 150 ms +80 ms; reduced = 120 ms fade | Transitions "Open" | SDK | **Matched (code, `di/focus-motion`)** | `star_sphere_surface_motion.dart` (`StarSphereMotion`, `StarSphereSurfaceSwitcher`, `StarSphereChipFadeIn`); host overlay presence | Docked Peek rises from the composer edge (slide + size, emphasized-decelerate); Sheet / Focus rise over the chat; the live chip fades in once (never on scroll-back or for snapshots). History auto-scroll to the chip is unchanged (the chat's own scroll). |
| Expand/collapse spring 400/0.9, scrim tied to drag | Transitions | SDK | **Matched (code, `di/focus-motion`)** | host drag-to-resize (`StarSphereSurfaceGestures`); `interaction_motion_test.dart` "drag to resize" | Lists only: the header drag follows the finger between Peek and Sheet, scrim 0 → 36 % (56 % dark) and the composer gap follow the drag; release springs (stiffness 400, damping 0.9); a fling > 800 px/s snaps to the next detent (Sheet → Peek → pill); otherwise the nearest, below half of Peek → pill. Reviews keep the fling-to-minimise; Focus and running reviews never drag. Reduced motion: jump. ⤡ / scrim / back collapse on the same spring; ⤢ and "عرض الكل" open with the overlay rise. While dragged the list is laid out as the Sheet (Peek rows become full rows at the start). |
| Select → tint 120 ms, hold 600 ms, FLIP fold 300 ms into the chip | Transitions | SDK | **Matched (approximation)** | `cards` row `AnimatedContainer` 120 ms; `act` hold 600 ms; switcher fold 300 ms | The fold is a shared-axis approximation (shrinks toward the history while fading, scale 0.94), not a true flight to the chip's position. Reduced: 120 ms fade. |
| Replace: cross-fade 200 ms + 8 px slide + 3 s notice | Transitions | SDK | **Matched (code, `di/focus-motion`)** | switcher replace; `StarSphereReplacedNotice`; `interaction_motion_test.dart` "replace" | Cross-fade 200 ms with 8 px toward the reading direction; "استُبدلت القائمة السابقة بهذي" inside the new list for 3 s, once per list (survives remounts, not repeated after minimise / restore), also in the platform's order (old list superseded first, new list pending, then presented: the surface closes and reopens instead of cross-fading). Reduced: fade only. |
| Revision: changed values flash 150 ms; hold kept under reduced motion | Transitions | ST | **Matched (code, `di/focus-motion`)** | controller `changedValues` (`summary`, `line:<id>`, `total:<i>`) next to `valuesChangedRevision`; `StarSphereValueFlash` in the proposal body | Flashes once per revision; no flash under reduced motion (the hold stays). Confirm arming fill 1.5 s (`StarSphereArmingFill`, drawn from `confirmArmedAt` / `confirmArmStartedAt`); enabling stays with `canAnswer` + the controller's timer. |
| Minimise 240 ms; success 1.2 s fold; close 220 ms slide | Transitions | SDK | **Matched (code, `di/focus-motion`)** | host `_dismissAnimated` (240 ms) for ✕ / ⌄ / back / scrim; docked panel → pill 240 ms; exits in the switcher (docked) or the host's overlay latch (Sheet / Focus) | Success holds 1.2 s (controller) then folds 300 ms; reject / cancel / expire / acknowledged slide down 220 ms; outcome unknown never auto-closes. A programmatic minimise (a prompt of another tool call) is not animated. |

### Tokens / RTL / LTR / dark
| Component | Artboard | Tag | Status | Evidence | What is missing |
|---|---|---|---|---|---|
| Style tokens surfaceRadius 26, chipRadius 16, rowThumb 56, tileImageHeight 92, peek 0.4, sheet 0.85, digits | Library "Tokens" | SDK | Partial | `style:28-37` | `armingHold` lives in the controller ctor (`ctl:232-233`), not the style. No motion tokens. No type tokens (summary 17/600, price 14/700 partly hard-coded in `cards`). |
| Colours from ThemeData / NexaColors; bronze accent; dark elevation by tone | EnglishDark; CartEnglishDark | SDK | Matched | `cards:649-668`; `srf:703-713` | The dark surface adds an outline border (`srf:710-712`); the design says "tone, not borders". |
| RTL/LTR mirroring via directional paddings, chevrons | EnglishDark | SDK | Matched (preview only) | `srf:290,345,590`; `cards:455` | LTR dark was not shown on a device. |
| Arabic-Indic digits option | EnglishDark | SDK | Matched (option) | `style:28,63`; vf/after-02 shows "18,000 IQD" (Latin) | AMEER app setting (host config, not backend). Voice ordinals follow it (`di/voice-ux`). |
| l10n parity | — | — | Matched | `ix*` keys in both nexa_en.arb and nexa_ar.arb | `ixSurfaceRestored` is used since `di/snapshots` (+ `ixSnapshotSessionEnded`, `ixRestoredNotice`, `ixOpenReview`, `ixRefEndedBeforeConfirm`). |

## 2. Design-internal conflicts (resolved by confirmed product decisions)
- **failed — resolved:** stays visible with the failure reason and "رجوع للمحادثة"; never auto-closes (Outcome / ReviewStates boards win over the StateModel's 1.2 s). Implemented on `di/review-states`.
- **Notice after the user's own edit — resolved:** a subtle, non-repeating notice whenever an applied revision materially changes values (lines, totals, form values, summary), the user's own edit included; none when nothing material changed. The prominent answered-revision notice (stale / superseded approve) is kept as is. Implemented on `di/review-states`.
- **Voice expanded height — resolved:** 42 % default, 70 % on demand; call controls always visible (verified in code and tests on `di/voice-ux`; the panel also never takes more than the space above the controls).

## 3. SDK-owned, implementable without a contract change, not yet done (ranked by user impact)
1. ~~**Local snapshot store**~~ done on `di/snapshots` (code + tests; device check pending). Left: the session-end divider with a timestamp.
2. ~~**Review safety polish**~~ — done (`di/review-states`); arming fill done (`di/focus-motion`).
3. ~~**Pending skeleton**~~ — done (`di/review-states`).
4. ~~**Activity line:** merge the calls of one turn into one line; empty-result wording; retry chip on a tool error.~~ Done (`di/chat-present`).
5. ~~**Offline gating**~~ — done (`di/review-states`); to verify on a device (airplane mode with a review open).
6. ~~**Compact call over chat:** call pill in chat hosting the call surface; call chips in history.~~ Done (`di/voice-ux`; device check pending). Left: composer "mic busy" state, pill placement next to the surface.
7. ~~**Voice in-call reviews:** forms read-only in a call ("عدّل من الشاشة"); lock + "التأكيد بالصوت متوقف"; ordinals respecting the digit setting; provider phrase in the progress pill.~~ Done (`di/voice-ux`).
8. ~~**Restore polish**~~ done on `di/snapshots` (code + tests; device check pending).
9. **Motion:** ~~drag-follow detents (spring, 800 px/s snap), drag-linked scrim, open rise, fold of a choice into its chip, replace slide + 3 s notice, value flash, arming fill~~ done (`di/focus-motion`, code + widget tests, device check pending). Left: a true FLIP flight into the chip; orb 120→64 px done on `di/voice-ux`.
10. **Lists:** ~~local filter with Arabic normalisation~~ (done, `di/chat-present`), ⋯ overflow, lazy list, per-row select error, carousel not cut to 2 in Peek.
11. ~~**nexa.ui/1 documents through the surface** (presentation → detent).~~ Done (`di/chat-present`).
12. ~~Typing (not only sending) collapses the surface~~ (done, `di/chat-present`); review header meta ("مراجعة n"); stepper polish; no dark-mode outline border; review body order.

## 4. Blocked
**By contract (Star Sphere, interaction v1.1):**
- `cards.selection = multiple` + `item.quantity` + `submit` (the selection bar)
- `item.availability` (dim/disable with a reason)
- `cards.sections` / `filters` / `paging`
- `cards.header`
- the presentation hint with a safety floor
- the `dismiss` answer for cards
- `answerable` on pending/updated (removes the extra GET)
- the closed-history lookup with a message_id anchor
- a fact icon/kind field, and provider-marked match highlighting

**By the AMEER backend:**
- ordering and cart endpoints (cart proposal, checkout rev n, placing orders)
- an order status / tracking API
- dialect-aware dish search
- prompt guidance: summarise, never re-list (ev1/01 shows re-listing)
- until availability exists, a consistent "unavailable" badge with select omitted

(The AMEER *app* setting for Arabic-Indic digits is host configuration, not a backend block.)
