# UI & Design audit (2026-11-30)

Branch `feature/dynamic-interactions`, HEAD `a27c49d`. Read-only audit: code, docs, design boards and device evidence.
No device, no build. No test was run; every finding is from the code at HEAD, the design text / boards and the
screenshots already in the repo.

Design sources used (all present): scratchpad `design-pkg/star-sphere-dynamic-interactions-design/HANDOFF.md` (25 boards),
its `screenshots/`, `ref/VOICE_MESSAGES_HANDOFF.md`, `ref/VOICE-MESSAGES.md`, `ref/page-*.png`.
In-repo: `docs/sdk/DYNAMIC_INTERACTIONS_DESIGN_GAP.md` ("gap doc"), `docs/sdk/VOICE_MESSAGES_IMPLEMENTATION.md`,
`docs/qa/evidence/2026-11-30/*`.

Path shorthand: `ix/` = `packages/star_sphere_sdk/lib/src/features/interactions/`,
`ixp/` = `ix/presentation/`, `chat/` = `packages/star_sphere_sdk/lib/src/features/chat/presentation/`,
`voice/` = `packages/star_sphere_sdk/lib/src/features/voice/presentation/`,
`ui/` = `packages/star_sphere_ui/lib/src/components/`, `arb` = `packages/star_sphere_ui/lib/l10n/nexa_ar.arb`.

## 1. How it works

**Chat** (`chat/nexa_chat_view.dart`). One `ListView` timeline: text bubbles (`ui/nexa_message_bubble.dart`), voice
bubbles (`ui/voice/nexa_voice_message_bubble.dart`), tool turns, stored chips, session-end divider. Under it, in a
`Column`: call pill (when a call is live), the docked interaction surface, then `NexaComposer`.
A tool turn (`_toolTurn`, `:1034`) draws either one merged `StarSphereActivityLine` (quiet calls) or the older
`StarSphereToolCallCard` (calls that need the user, assets, built-in list results), followed by reference chips.

**Dynamic Interactions.**
- Source of truth: `ix/star_sphere_interaction_controller.dart` (events, restore, answers, arming, offline).
- `ix/star_sphere_active_interaction.dart`: picks ONE active interaction per surface. Rule: pinned chip, else newest
  open review, else newest open list. Holds: select 600 ms, success 1.2 s, local expiry 1.2 s; failed and
  outcome-unknown stay until read. Detent rule `starSphereDetentFor` (`:29`): cards → Peek; review with high risk /
  requires_tap / form / > 4 lines → Focus; else Sheet.
- `ixp/star_sphere_interaction_host.dart`: wraps the chat layout. Peek is docked above the composer; Sheet is drawn
  over the chat with a scrim; Focus goes to the root `Overlay` through an `OverlayPortal`. Back is handled by a
  `PopScope` (`:735`). Drag-to-resize and the fold flight live in `ixp/star_sphere_surface_motion.dart`.
- `ixp/star_sphere_interaction_surface.dart`: the chip (`StarSphereInteractionReference`, `:295`), the activity line
  (`:453`), the surface chrome (`:635`), minimised pill, executing strip, skeleton, restored-review Peek, snapshot sheet.
- Body renderers, all driven by contract data only: `ixp/star_sphere_interaction_card.dart` (review + footer, notices,
  state chip), `ixp/star_sphere_proposal_body.dart` (summary, lines, totals, facts, warnings, images),
  `ixp/star_sphere_interaction_form.dart` (fields, stepper), `ixp/star_sphere_cards_view.dart` (rows, tiles, actions).
- Style: `ixp/star_sphere_interaction_style.dart` (`StarSphereInteractionStyle` through `StarSphereInteractionTheme`).
  Colours come from `ThemeData` / `NexaColors`. Motion tokens: `StarSphereMotion` (sdk) next to `NexaMotion` (ui).
- Two more renderer families share the chat: `StarSphereToolCallCard` + `StarSphereResultList`
  (`features/tools/labeeb_tool_call_card.dart`) and nexa.ui/1 documents (`features/dynamic_ui/*`, routed through the
  same host by `ixp/star_sphere_ui_document_surface.dart`).

**Voice, in-call UI.** `voice/nexa_voice_view.dart` → `ui/nexa_voice_capsule.dart`: status banners, scrolling captions,
progress pill, the interaction panel (`StarSphereInteractionSurface(voice: true)`, 42 % → 70 %, capped to the space
above the controls), then the bottom panel: state pill + label + controls (mute, output, captions, End).
Over the chat a live call is a 56 px `voice/star_sphere_call_pill.dart`; the call's interactions come through a second
`StarSphereInteractionHost(fromCall: true)` composed around the chat's host (`chat/nexa_chat_view.dart:1424`).
State labels are one function for call page, compact panel and pill (`NexaVoiceCapsule.voiceStateLabel`).

**Voice messages.** `NexaComposer.voiceMessage` switches the composer to `ui/voice/nexa_voice_composer.dart`
(recorder bar, preview bar; controller in `nexa_voice_recorder.dart`). Sent notes are `NexaVoiceMessageBubble` rows
(`chat/nexa_chat_view.dart:1626`). The microphone shows only when the session granted `voiceMessages`
(not granted in production today, tracker CO-03).

**AMEER app** (`apps/ameer-assistance-app/lib`). Shell strings are in Dart (`assistant/app_strings.dart`, English + Modern
Standard Arabic). It sets no `StarSphereInteractionStyle` (defaults; Latin digits). Dev-only pages are behind
`ExampleConfig.devTools`.

**l10n.** `nexa_en.arb` and `nexa_ar.arb` both have 572 keys, same key set, same placeholders.

## 2. Findings

| ID | Class | Sev | Finding | Evidence path:line | Proposed action (smallest safe change) | Risk of the fix | Confidence |
|---|---|---|---|---|---|---|---|
| UI-01 | DEFECT | S2 | The End-call button label is cut off in Arabic on the call screen ("إنهاء المك…") when the output button is shown: three 56 px buttons leave about 124 dp on a 360 dp phone. Visible in the repo's own device shot. | `ui/nexa_voice_capsule.dart:819-856` (width `min(172, box.maxWidth)`, `:826`); `arb:58`; `docs/qa/evidence/2026-11-30/visual-fidelity/after-04-voice-panel.jpg` | When the label does not fit, show the icon only (tooltip and semantics label stay), or use a shorter visible label. | Low. Layout only; keep key `nexa_voice_end`. | High |
| UI-02 | DEFECT | S2 | Sheet and Focus are not modal for assistive technology. No `BlockSemantics` / `ModalBarrier` anywhere in `packages/`; the scrim is a bare `GestureDetector` without a label. A screen reader can reach the conversation, the composer and (Focus in the root overlay) the host app under a full-screen review. | `ixp/star_sphere_interaction_host.dart:623-637` (scrim), `:641-707` (layers), `:735-748`; `grep -rn "BlockSemantics\|ModalBarrier" packages/*/lib` → none | Wrap the scrim layer in `BlockSemantics` while an overlay is up; give the tappable scrim a "Minimize" label. | Low. Semantics only; check the existing overlay widget tests. | High (code); not tested with TalkBack / VoiceOver |
| UI-03 | DEFECT | S2 | A failed review is not always kept visible (confirmed decision). The failed hold starts only if the review is the active one. While it runs as the executing strip the user can tap an open list's chip: the list is pinned, the strip disappears, and the failure (or success) then shows only as a chip. An unknown outcome is also hidden behind the pinned list. The gap doc records "an old failed review never claims the surface" (`docs/sdk/DYNAMIC_INTERACTIONS_DESIGN_GAP.md:33`); this path is different: the review was on screen and running when the user looked at a list. | `ix/star_sphere_active_interaction.dart:278-288` (`open` has no `locked` check), `:342-349` (pinned wins), `:395-400` (`_active == e.id`), `:147-156` | In `_recompute`, let a review that is approved / executing / failed-unread / outcome-unknown win over a pinned list (clear `_pinned`), or refuse `open()` of a list while `locked`. | Low–medium. Selection rule change; add a unit test in `interaction_states_test.dart`. | Medium (code reading; not reproduced in a test) |
| UI-04 | DEFECT | S2 | List rows can overflow sideways in Peek and in the call panel. The meta line is a `Row` where the price and up to two badges are not flexible; only the facts are. Next to a 56 px thumb and the action pill the text column is about 160 dp on a 360 dp phone. | `ixp/star_sphere_cards_view.dart:717-750` (`:719` price, `:729` badges, `:741` facts `Flexible`) | Wrap the badges in `Flexible` (or put price + badges in a clipped `Wrap` with one run). | Low. | Medium (code reading; depends on provider data) |
| UI-05 | DEFECT | S2 | Large text (200 %) is not handled in the interaction, call and chat-dock UI. Fixed heights around scaled text: call pill 56 px with two text lines; action pill and "View" button 36 px; ordinal badge 28 px. The 200 % tests cover the conversation list, an empty chat, the call page without a panel, settings, the base components and the voice bubble (`apps/ameer-assistance-app/test/text_scale_test.dart:88-115`, `ui/test/components/large_text_test.dart`); none pumps the interaction surface, a review footer or the call pill. | `voice/star_sphere_call_pill.dart:136-137,161-185`; `ixp/star_sphere_cards_view.dart:466,501,808` | Use `minHeight` instead of fixed heights (pill, buttons), or clamp the scaler for these chips to about 1.3; add one 200 % widget test per surface (Peek, review footer, call pill, voice panel). | Low–medium. Heights change at large text only. | Medium–High (arithmetic from the text styles; not rendered) |
| UI-06 | DEFECT | S3 | The docked surface assumes a 96 px composer. The composer grows to 5 lines, and to more with large text, the recorder bar or the reference chip. Peek also has a 160 px floor. On a short screen with the keyboard up the column can overflow. | `chat/nexa_chat_view.dart:1311-1317,1327`; `ui/nexa_composer.dart:115`; `ixp/star_sphere_interaction_surface.dart:1048-1053` | Measure the composer (a `GlobalKey` size or a `LayoutBuilder` around the dock) instead of the constant 96; let Peek go below 160 px when space is short. | Medium. Touches detent sizing; covered by `interaction_chat_test.dart`. | Medium |
| UI-07 | DECISION | S2 | Arabic copy mixes two registers in one screen. Older SDK strings are Modern Standard Arabic ("يرجى مراجعة هذا بعناية", "حاول مرة أخرى"); newer ones are Iraqi dialect ("ما گدرنا نشغّل المايك", "هسه", "راح تتفعّل", "بعدين أكّد", "بهذي"). The AMEER shell is MSA. A generic SDK ships one dialect to every host. Same idea, two texts: retry (`ixRetry` / `ixActivityRetry`), working (`panelWorking` "جارٍ" / `ixExecuting` "جاري"). | `arb:437,450,454` vs `arb:492,494,498,500,509,541,572`; `arb:411,493`; `apps/ameer-assistance-app/lib/assistant/app_strings.dart:5-6` | Owner picks the SDK register (MSA is the neutral default); dialect copy moves to host overrides. Then one pass over the `ix*` / `vm*` keys. No key renamed. | Low. Strings only; golden / text tests that match Arabic strings need updating. | High |
| UI-08 | DESIGN-GAP | S3 | Two state mappings, not one. The chip / header pill and the in-body state chip map the same lifecycle state to different tone, icon and label (executing: neutral, no icon vs info + hourglass; superseded: "استُبدلت" vs "استُبدل بنسخة أحدث"). The design asks for one `InteractionStatePill` mapping. | `ixp/star_sphere_interaction_surface.dart:69-140`; `ixp/star_sphere_interaction_card.dart:19-84`; `arb:448,477` | Make `_pill` read label / icon from `starSphereInteractionStateLabel` (one table), keep the pill's own background. | Low. | High |
| UI-09 | DECISION | S3 | In a text chat with no call, a review whose `confirmation.voice` is true shows "You can also say yes". Nothing in the chat can hear a yes (the behaviour is specified in the SDK doc and asserted by tests, so this is a product call). The board shows only the tap / expiry line in the chat footer; the spoken hint belongs to the call. | `ixp/star_sphere_interaction_card.dart:296-303,823-829`; `ixp/star_sphere_interaction_surface.dart:1027` (`inCall: voice \|\| fromCall`); `docs/qa/evidence/2026-11-30/design-audit/after-06-focus-review-sticky-footer-devpreview.jpg`; documented in `docs/sdk/DYNAMIC_INTERACTIONS.md:82` | Show the spoken hint only when `inCall`; outside a call show nothing (or the tap hint when a tap is required). Display only; `answerable` untouched. | Low. Three widget tests assert `ix_hint_voice` outside a call. | High that it shows; the change is a product call |
| UI-10 | DEFECT | S3 | On the call screen a failed review's button says "Back to conversation", but it only closes the call panel (`onDone` is `active.minimise`). It does not open the chat. | `ixp/star_sphere_interaction_card.dart:870-881`; `ixp/star_sphere_interaction_surface.dart:1026`; `arb` `ixBackToChat` | In `voice` mode use a neutral label ("Close" / `duiDismiss`), or wire it to `onOpenChat` when the host gave one. | Low. | High |
| UI-11 | DECISION | S3 | A failed review without a provider message shows two lines that say the same thing in two registers, and the second promises "Nothing was changed on your side". The SDK cannot know that for an arbitrary provider action. | `ixp/star_sphere_interaction_card.dart:718-734`; `arb:494` (`ixFailedGeneric`), `ixStateFailed` | Drop the promise from the generic text (keep "It didn't go through."), and skip the generic line when the state chip already says it. | Low. One test asserts `ix_failed_generic_*`. | High |
| UI-12 | DESIGN-GAP | S3 | Built-in list tools (web, news, sports, video, places) still draw the old bordered tool card with an inline list in the history, parsed per tool name in the SDK. Provider interactions use chip + surface. Two list patterns in one chat; the board says "No tool-call cards". Also a `jira.` title branch in the SDK. | `features/tools/labeeb_tool_call_card.dart:184-189` (`isQuiet`), `:510-517` (`_listKeys`), `:37-70` (`:68` jira) | Decide: keep (they are platform tools) or route them through the surface as read-only lists. Move the `jira.` title out of `packages/` (host title hook or `GET /tools` title). | Medium for the re-route; low for the title. | High |
| UI-13 | DESIGN-GAP | S3 | Call screen layout is not the board's. The state pill and label sit between the panel and the controls, so the panel is not "directly above the controls"; captions are a scrolling transcript, not one live sentence; the control area is taller than the 96 px band. Already listed as Partial in the gap doc; still open at HEAD. | `ui/nexa_voice_capsule.dart:282-306` (panel above `_Panel`), `:536-684`; board `voice-voice_Results.png` vs `visual-fidelity/after-04-voice-panel.jpg` | Owner decision: accept, or move the state pill above the captions when a panel is open. | Medium. Call layout tests check control rects. | High |
| UI-14 | DEBT | S3 | The end-call colour differs between the two call surfaces: `scheme.error` on the call screen (light pink in dark Mocha), hard-coded `0xFFC4342B` + white on the call pill. Another hard-coded red in the voice bubble's error tone. | `voice/star_sphere_call_pill.dart:206-207`; `ui/nexa_voice_capsule.dart:834-835`; `ui/voice/nexa_voice_message_bubble.dart:983` | Add one `NexaColors` "destructive call" token (or reuse `scheme.error` / `onError`) and use it in both. | Low. | High |
| UI-15 | DEBT | S3 | Three unrelated token sets. `NexaMotion.of` turns reduced motion into zero; `StarSphereMotion.reduced` is a 120 ms fade (the design's rule). Design type sizes (15/700, 12.5, 14/700, 17/600) and many durations are literals in the widgets; `armingHold` is a controller argument, not a style field. `NexaShapes.userBubble` (28/8) exists but the text bubble uses 22/6 and the voice bubble 20/6 with 84 % vs 82 % max width. | `packages/star_sphere_ui/lib/src/theme/nexa_motion.dart:7-24`; `ixp/star_sphere_surface_motion.dart:19-59`; `ixp/star_sphere_interaction_surface.dart:927-930,944-947`; `ix/star_sphere_interaction_controller.dart:293-294`; `ui/nexa_message_bubble.dart:47-52`; `ui/voice/nexa_voice_message_bubble.dart:283-288`; `ui/voice/nexa_voice_style.dart:13` | No refactor now. When next touched: one bubble radius constant for text and voice; type sizes into `StarSphereInteractionStyle`. | Low. | High |
| UI-16 | DESIGN-GAP | S3 | Digits are inconsistent if a host turns `arabicIndicDigits` on: prices, ordinals, the stepper, the countdown and the divider follow it; result counts, "Review n", "Show all (n)", the call timer and voice-message clocks stay Latin. AMEER does not set the option, so today everything is Latin while every Arabic board shows Arabic-Indic digits. | `ixp/star_sphere_interaction_text.dart:144`; `ixp/star_sphere_interaction_surface.dart:194,210`; `voice/star_sphere_call_pill.dart:79-85`; `ui/voice/nexa_voice_style.dart:89-92`; no `StarSphereInteractionTheme` in `apps/ameer-assistance-app/lib` outside `dev/` | Owner decides the digit style for AMEER. If Arabic-Indic: pass counts through `starSphereDigits` and give the voice clock / call timer the same switch. | Low. | High |
| UI-17 | DEFECT | S3 | Small accessibility gaps. A sending Confirm / Reject / Select shows only a spinner, so the disabled button has no name. The visible countdown is an icon and "14:56" (the board says "تنتهي خلال"; the words are in semantics only). Spinners keep spinning under reduced motion (activity line, select, busy buttons) while the executing strip swaps to a static icon. The activity line is a live region for the whole run, not once per phase (gap doc: Partial, still open). | `ixp/star_sphere_interaction_card.dart:1187-1192,830-867`; `ixp/star_sphere_cards_view.dart:515-521`; `ixp/star_sphere_interaction_surface.dart:564-568,577-578` | Wrap the busy spinner in `Semantics(label: <button label>)`; show "Expires in" next to the time when width allows. | Low. | High |
| UI-18 | DEBT | S3 | The read-only snapshot is a Material `showModalBottomSheet`, not the surface. It ignores `StarSphereInteractionStyle.surfaceColor`, has a different handle and header (no kind badge, no state pill), so a closed chip opens a different-looking sheet than an open one. | `ixp/star_sphere_interaction_surface.dart:222-289` vs `:1063-1081` | Pass `backgroundColor: starSphereSurfaceColor(context)` and reuse the header row (title, meta, state pill). | Low. | High |
| UI-19 | DEBT | S3 | The gap doc contradicts itself, and one evidence README is stale. Rows "Sheet over the composer" (evidence text says "no scrim"), "Drag between Peek↔Sheet" (Partial), "Confirm arming" (Partial, "No fill animation"), "Cards superseded" (Partial) are all Matched in the motion section and in code (`StarSphereSurfaceGestures`, `StarSphereArmingFill`, `StarSphereReplacedNotice`). `design-audit/README.md` row 10 says the update notice is not shown; `interactions-final/README.md` row 7 and the code show it. Its line refs point at `18cfc61`. | `docs/sdk/DYNAMIC_INTERACTIONS_DESIGN_GAP.md:90,94,129,151`; `docs/qa/evidence/2026-11-30/design-audit/README.md` row 10 | Update the four rows and add a note to the README row. Docs only. | None. | High |
| UI-20 | ENV | S2 | Much of the design work has code and widget tests but no device proof at HEAD: call panel since `a6b731f`, call pill and call-over-chat, "from the call" chips, offline banner, drag-to-resize, executing strip, restored-review Peek, session-end divider, fold flight, arming fill, review block order (the Focus screenshot `after-06` shows the older order, facts before lines). Reviews were seen only in the dev preview (AMEER sends none). Voice messages: stub only. | `docs/sdk/DYNAMIC_INTERACTIONS_DESIGN_GAP.md:221`; `docs/qa/evidence/2026-11-30/design-audit/README.md` (last row); `interactions-final/README.md` (last three rows); `voice-messages/README.md` (last two rows) | One device pass on the release candidate: a spoken AMEER call with a list, chat ↔ call switch, airplane mode with a review open, 200 % text, TalkBack. | None. | High |
| UI-21 | PLATFORM | S3 | Still open and not fixable on the client: an obsolete list stays active with live Select buttons after a text / voice change of subject (needs the agent to cancel or supersede it); unavailable items cannot be dimmed (`item.availability`); facts have no icon; the assistant re-lists results above the chip (prompt guidance). Cited, not new. | `docs/sdk/DYNAMIC_INTERACTIONS_DESIGN_GAP.md:42-54,110,116,68,223-240`; `visual-fidelity/after-01-chat-peek.jpg` (re-listing) | Platform / AMEER backend rows; no client change. | — | High |
| UI-22 | DESIGN-GAP | S3 | `ixMoreLines` in Arabic says "+ n أصناف" (goods / dishes) for any review; the English is the neutral "more items". A review of addresses or bookings reads wrong. Only domain-leaning string found in the SDK. | `arb:522`; `ixp/star_sphere_proposal_body.dart:159` | Use a neutral Arabic noun ("عناصر"). | None. | High |
| UI-23 | DEFECT | S3 | Three paddings / positions do not mirror in Arabic: the compact voice panel's content padding (16 left, 12 right), the map preview label of nexa.ui/1 documents (`left: 12`), and the voice bubble padding (8 left, 10 right; its meta and transcript rows do mirror). | `voice/nexa_compact_voice_panel.dart:497`; `packages/star_sphere_sdk/lib/src/features/dynamic_ui/nexa_surface_view.dart:1278-1280`; `ui/voice/nexa_voice_message_bubble.dart:280` | Use `EdgeInsetsDirectional.fromSTEB` and `PositionedDirectional`. | None. | High |

## 3. Checked and fine

- l10n completeness: 572 keys in each ARB, identical key sets and placeholders; Arabic plurals have all six forms.
  A string-literal grep over `packages/star_sphere_sdk/lib/src/features` and `packages/star_sphere_ui/lib/src` found no hard-coded user-facing text (only separators such as "·", "×", "•"). In the AMEER app the only
  English-only strings are behind `ExampleConfig.devTools` or in `playground/`.
- Genericity of interaction rendering: lists, tiles, reviews, forms, totals, warnings, prices and actions are drawn only
  from contract fields (`kind`, `state`, `layout`, `risk`, `answerable`, labels). No tool, restaurant or AMEER name in
  `ixp/`, `chat/`, `voice/` or `ui/` (grep). The exceptions are UI-12 and UI-22.
- RTL: paddings with different start / end use `EdgeInsetsDirectional`; apart from UI-23 every `EdgeInsets.fromLTRB` /
  `only` in the two packages is symmetric or vertical, and the remaining `Positioned` are symmetric or centred. Bubble tails use `BorderRadiusDirectional`. The voice media row is forced LTR on purpose
  (handoff §5), so its `Alignment.centerLeft` is correct. Chevrons follow the text direction.
- Colours: surfaces, chips, pills, notices and buttons resolve from `ThemeData.colorScheme` / `NexaColors`; the only
  literals are shadows, the scrim and UI-14. Dark surfaces drop the outline as designed.
- Confirmed decisions in code: failed review stays with the reason and a return action (`ix/…active_interaction.dart:395-400`,
  card `:870-881`), except the path in UI-03; update notice once per revision, own edit included
  (`StarSphereValuesChangedNotice`, card `:747-753`); voice panel 0.42 / 0.70 and never above the controls
  (surface `:750-751`, `:1056-1058`; capsule `:297-306`).
- Safety UI: Confirm disabled while arming, while the form has unsent edits, offline and when not answerable
  (card `:681-684`); high risk has a band, a banner with an icon and a red button, never colour alone; Reject and Confirm
  are 52 px high; tap is final, no extra dialog.
- State not by colour alone: chosen, done and unknown pills carry icons; offline, restored, updated and warning notices
  have an icon and text; mute shows a different icon and `isSelected`.
- Reduced motion: surface, host, motion file, skeleton, capsule, voice orb, composer, voice composer and voice bubble
  check `disableAnimations`. Not checked: the 120 ms row tint (`ixp/star_sphere_cards_view.dart:674`) and
  `features/tools/labeeb_record_sample.dart`. Spinners: UI-17.
- Tap targets: header actions 40 px visual with padded targets, select pill 36 px with `tapTargetSize.padded`,
  minimised pill 44 px, stepper 44 × 44 targets (`ixp/star_sphere_interaction_form.dart:852-854`), voice bubble toggles / speed chip 44 px hit area, call controls 56 px.
- Call ↔ chat: state label, hold label and mute state come from the same functions on the call page, compact panel
  and pill; the composer shows "microphone busy" during a call; the call's list is view-only in the chat with the
  reason as tooltip and semantics; the pill moves above Sheet / Focus so mute and end stay reachable.
- Voice message bubble: LTR media row, 44 px hit areas, statuses, transcript panel and 30 / 16 bars read in code. The
  recorder / preview bar sizes (44 / 48) are per the implementation doc and its tests, not re-verified here. The deviations listed in `VOICE_MESSAGES_IMPLEMENTATION.md` ("Gaps / deviations")
  are accurate and still open; none is new.
- Empty list → activity line "No results", no surface; tool error → error line with a visible retry message; pending →
  skeleton shaped like the layout; local expiry → "Expired", nothing answerable.

## 4. Not audited

- `ixp/star_sphere_interaction_form.dart` (fields other than the stepper), `voice/nexa_compact_voice_panel.dart`,
  `ui/voice/nexa_voice_composer.dart` and `ui/voice/nexa_voice_recorder.dart` were scanned by grep only.
- `apps/ameer-assistance-app/lib/ameer/ameer_sign_in_page.dart` was scanned only (localised strings, busy and error
  states with icon + text present); the setup, wake and voice-wizard pages and the desktop island were not read.
- A restored review shown directly in the call panel (the restored Peek is chat-only,
  `ixp/star_sphere_interaction_surface.dart:793`): whether Confirm is held there was not traced.
