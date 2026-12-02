# Star Sphere Flutter SDK + AMEER Mobile — audit and implementation report

Dates: 2026-11-30 to 2026-12-01. Branch `feature/dynamic-interactions`, audit baseline `a27c49d`, final: the commit that contains this report.
Nothing pushed, merged to `main` or released. Engine, AMEER Backend and MAIDA untouched.
Issue tracker: `TRACKER.md` (every finding, status, decision). Area reports: `ARCH.md`, `UI.md`, `VOICE.md`, `AUTH.md`, `QA.md`. Device pass: `DEVICE.md`.

## 1. Current architecture and component system
Full description: `.ai/flutter-architecture.md` (rewritten in this audit) and section 1 of each area report.
- Packages: `star_sphere_core` (models, contracts, credential manager, voice state machine) ← `star_sphere_ui` (theme, components, l10n) ←
  `star_sphere_realtime` (LiveKit transport, native audio) / `star_sphere_device` (device tools) ← `star_sphere_sdk` (client, chat, interactions,
  voice, voice messages, history). `star_sphere_assistant` is the Android device-assistant plugin. `nexa_*` are deprecated re-export shims.
- Apps: `apps/ameer-assistance-app` (AMEER; renamed from `apps/nexa_example`) and `apps/star_sphere_example` (generic host sample).
- Dynamic Interactions are provider-neutral on the client: lists, reviews, forms and confirmations render from `interaction/v1` documents
  through one surface (Peek / Sheet / Focus) shared by chat and calls. No restaurant logic was found in the interaction path.
- Not generic today: a legacy tool model with a restaurant type is still public (ARCH-01); the assistant package bundles AMEER wake models
  (ARCH-04); tool titles are known by name for about 30 platform tools (ARCH-19).

## 2. Findings by review (105)
| Review | Findings | Main themes |
|---|---|---|
| Architecture | 20 | legacy tool model and surfaces still public; assistant package AMEER-specific; three naming generations; voice stack built for text-only hosts; stale architecture doc |
| UI & design | 23 | screen-reader modality; failed review visibility; overflow and 200 % text; RTL paddings; mixed Arabic register; much design work without device proof |
| Voice & audio | 20 | stale session on quick restart; Android call-service ordering; playback during a call; iOS background; uplink ICE is environmental; many measurements never run |
| Auth & security | 20 | sign-out races; leftovers after sign-out; Android backup of chat caches; iOS Keychain survives uninstall; production logging; no guard against dev-tools store builds |
| QA & performance | 22 | reconnect budget; history cache writes; blocked event queue; no contract pin; weak gate (no CI, silent skips); no performance guard |

## 3. Confirmed defects, debt and design gaps
See `TRACKER.md`. By disposition: 43 code findings fixed (several partially, stated per row) and 4 documentation findings, 1 rejected (AUTH-10, not a
defect), 1 deferred in full (UI-06), about 20 owner decisions, 9 platform dependencies, about 20 measure-first / device-work rows, and 13 rows
opened during the fixes (FX-01…13, all open).

## 4. Corrections completed
Each fix has a test that failed before it. One commit per finding (`git log --grep '<ID>'`).
- Chat / history: idle stream closes no longer end in "Lost connection" (QA-01); failed first history page is retried (QA-09); stale page after
  refresh (QA-20); history not rewritten after sign-out (AUTH-08); cache written once per completed message instead of per token (QA-02);
  "load older" no longer blocks the live reply (QA-03); one post-call reconcile (QA-18); back-off jitter (QA-13).
- Client / safety: concurrent `initialize` refused (ARCH-10); `dispose()` always clears the client (AUTH-09); neutral shared file names (ARCH-06);
  `StarSphere.deleteTemporaryFiles()` used by sign-out (AUTH-06); server error text no longer logged (AUTH-11, SDK part); oversized interaction
  documents refused and Confirm refused on anything not shown (AUTH-19); upload send timeout (QA-14, interim); contract snapshot test (QA-05).
- Voice lifecycle: stale `create` deleted, never adopted (VOICE-01); call service only with mic permission and its failure reported
  (VOICE-02/03); no SDK playback during a call, with a reason shown (VOICE-05); recorder permission through the host handler (VOICE-20);
  end-order test restored (QA-04). No capture, processing, routing or ICE change.
- Interactions UI: modal for screen readers (UI-02); running / failed review stays visible (UI-03); row overflow (UI-04); large text (UI-05);
  one state table (UI-08); honest failure text and button (UI-10/11); named busy buttons, "Expires in" (UI-17); snapshot sheet (UI-18);
  neutral Arabic noun (UI-22).
- Call / media UI: End-call label (UI-01); one end-call colour (UI-14); RTL paddings (UI-23); thumbnails decoded at shown size (QA-12);
  only the playing voice bubble rebuilds, 50 → 5 rebuilds per 5 ticks (QA-16).
- AMEER auth: sign-out during connect, plus two related account-switch races (AUTH-01); late profile write-back (AUTH-02); signed-out start
  wipes leftovers (AUTH-05a); temp files, image cache and QA files cleared on sign-out (AUTH-07/13); no retry loop on 400/404/422 (AUTH-14a).
- Docs / layout: architecture doc rewritten (ARCH-12); package descriptions (ARCH-09); gap doc rows (UI-19, ARCH-20); app folder renamed;
  nine merged worktree folders removed.
Behaviour changes a host can notice: Confirm is refused on an interaction document the SDK could not show; tapping a list chip while a
review runs does nothing; `NexaAssistant.callServiceFailures` is new. Checked on the package diff: no enum value and no subtype of an
exported sealed class was added (one internal chat event, `ChatOlderLoaded`; `ChatEvent` is not exported); no public API removed.
Review depth: every fix has a red-then-green test; the coordinator read five of the riskier diffs in full (listed in `TRACKER.md`), the rest
was checked by tests, the full suites and the device pass.

## 5. Remaining platform-dependent limitations
- `interaction/v1` cannot express item availability, sections, multi-select with quantities, an old / discounted price or fact icons (ARCH-18).
- Tool display titles are not in `GET /v1/sdk/tools`; unknown provider tools show "Assistant tool" (ARCH-19).
- An obsolete list stays active until the agent supersedes or cancels it (UI-21).
- Contract snapshot (2026-10-28) vs SDK: retryable flag differs for `token_expired`, `session_ended`, `session_expired`, `voice_session_ended`;
  error bodies without `retryable` read as non-retryable; four interaction / voice-config routes are missing from the snapshot (QA-05).
- SSE keep-alive interval is not documented, so no idle watchdog yet (QA-10); behaviour of an open stream on token expiry (AUTH-15).
- LiveKit: server ICE logs, TCP 7881 reachability, TURN (VOICE-08); gateway reached by IP with a short-lived certificate (AUTH-20).
- Voice messages live path needs the gateway switch `NEXA_CHAT_VOICE_MESSAGES` (CO-03). Interaction size limit 256 kB needs agreement (AUTH-19).

## 6. Tests and device verification
| Suite | Baseline | Final |
|---|---|---|
| core | 278 | 286 |
| ui | 122 | 130 |
| realtime | 60 | 60 |
| assistant | 49 | 50 |
| device | 20 | 20 |
| sdk | 852 (13 skipped) | 995 (12 skipped) |
| AMEER app | 244 | 316 (includes 40 from the separate notifications work) |
| generic example / legacy consumer | 1 / 3 | 1 / 3 |
`flutter analyze packages apps`: 0 issues. Kotlin assistant unit tests: 45 pass (run by the voice stream).
Device (Nubia, production backends): 11 checks PASS, see `DEVICE.md` — startup with token refresh, resume, live chat with an interaction list,
200 % text, call with foreground service, End button, clean call end, quick end-and-restart, sign-out, signed-out start, sign-in.
Checks 1–11 ran on the build before the notifications commits were merged; startup, sign-out and sign-in were rerun on the merged build
(checks 12–14). `tool/check.sh` passes end to end (its format step was fixed to skip `build/` checkouts).
NOT TESTED on device: TalkBack; reviews (AMEER sends none); playback block during a call; failed-service path; first-call permission path;
idle reconnect; offline resume; throttled upload; a second Google account; any iPhone check; audio quality (no audio code changed).

## 7. Production-readiness assessment
Not ready for a store release yet. The code is in a better state (no known S1 defect; the confirmed S2 client defects that were safe to fix
are fixed and tested), but these block a release decision:
1. Owner decisions with privacy impact: Android backup of chat caches (AUTH-04; still open, only push files are excluded), iOS Keychain after uninstall (AUTH-03), wake word and
   always-on listening still shipped (ARCH-05), production logging in the app (AUTH-11), no guard against a dev-tools store build (AUTH-12).
2. iPhone: no call, route, interruption or background measurement has ever been recorded (VOICE-18); calls end 25 s after lock (VOICE-04).
3. Voice field risk: intermittent uplink ICE failure is unexplained (VOICE-06); mitigation not approved (VOICE-07).
4. Gate: CI is off and pinned to an older Flutter; LiveKit tests skip silently; on-device integration tests are in no gate (QA-06).
5. Device proof missing for much of the interaction design work and for the fixes listed as NOT TESTED above.
Suitable now for continued internal / beta testing on Android.
