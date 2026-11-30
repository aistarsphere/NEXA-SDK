# Star Sphere Flutter SDK + AMEER Mobile — audit tracker (2026-11-30)

Branch `feature/dynamic-interactions`, baseline `a27c49d`.
Baseline: `flutter analyze packages apps` 0 issues; tests core 278, ui 122, realtime 60, assistant 49, device 20,
sdk 852 (13 skipped), AMEER app 244, star_sphere_example 1 — all pass.

Classes: DEFECT (confirmed in code/evidence) · DEBT · DESIGN-GAP · PLATFORM (needs Star Sphere / backend) ·
ENV (environment / network dependent) · DECISION (owner must decide).
Status: OPEN · FIXED (commit) · WONTFIX (reason) · DEFERRED (reason) · REJECTED (finding not confirmed).
Severity: S1 blocks release · S2 should fix before release · S3 improvement.

Per-area findings: `ARCH.md`, `UI.md`, `VOICE.md`, `AUTH.md`, `QA.md` in this folder (IDs `ARCH-nn`, `UI-nn`, …).

## Coordinator rows
| ID | Class | Sev | Finding | Action | Status |
|---|---|---|---|---|---|
| CO-01 | DECISION | S3 | Branch `worktree-agent-a3a6880c048e00815` (8 commits, 2026-11-26: "Remove the wake word and always-on listening") was never merged; 160 commits behind | Owner decides: merge / redo / drop | OPEN |
| CO-02 | ENV | S2 | Intermittent voice uplink ICE failure on Wi-Fi "CTW" (`../../qa/evidence/2026-11-30/token-lifecycle/README.md`) | Proposed one ICE restart; not approved, not implemented | OPEN |
| CO-03 | PLATFORM | S2 | Voice messages live path needs gateway switch `NEXA_CHAT_VOICE_MESSAGES` | Wait for platform | OPEN |
| CO-04 | — | S3 | Account switch to a *different* Google account NOT TESTED on device (one account on the Nubia) | Needs a second account | OPEN |

## Consolidated triage
Full text of each finding (evidence `path:line`, proposed fix, risk) is in the area file. 105 findings: ARCH 20, UI 23, VOICE 20, AUTH 20, QA 22.
Rule for fixes: reproduce with a failing test first; if it cannot be reproduced the row becomes REJECTED and nothing changes.
One commit per ID (or per tightly coupled pair). Status is updated here as work lands.

### Fix now — results (branch `audit/integration`, merged from six streams)
Every FIXED row has a test that failed before the fix; test file names are in the commit of the ID (`git log --grep '<ID>'`).

| ID | Status | Note |
|---|---|---|
| QA-01 | FIXED | Idle stream closes no longer use up the reconnect budget (clean close, stream lived > 5 s). A mid-flight drop still counts. |
| QA-02 | FIXED | History cache: unchanged writes skipped, written when a message completes, writes chained. |
| QA-03 | FIXED (partial) | "Load older" runs outside the event queue. Sending and the first resume page still wait inside it. |
| QA-09 | FIXED (logic) | A failed first history page is retried on reconnect / "load older". The chat view still shows no visible error: OPEN (UI). |
| QA-13 | FIXED | ±20 % jitter on the chat reconnect back-off. |
| QA-18 | FIXED | One post-call reconcile at a time. |
| QA-20 | FIXED | `refresh()` during `loadMore()` no longer lands a stale page. |
| AUTH-08 | FIXED | History is not re-written after sign-out. |
| ARCH-06 | FIXED | Shared files are named `file_<id>`. |
| ARCH-10 | FIXED | Concurrent `initialize` refused; a half-built client is disposed. |
| AUTH-06 | FIXED | `StarSphere.deleteTemporaryFiles()`; the app's sign-out wipe calls it. |
| AUTH-09 | FIXED | `dispose()` always clears the static client. |
| AUTH-10 | REJECTED | Not a defect: the 401 retry re-sends the upload body (test pins it). |
| AUTH-11 | FIXED (SDK part) | Server-supplied error text is no longer logged. App part: owner decision. |
| AUTH-19 | FIXED | Interaction documents above 256 kB are not parsed or stored; Confirm is refused on any document that could not be shown. The limit needs platform agreement. |
| QA-05 | FIXED | Contract snapshot test added. It records mismatches (see Platform dependencies). |
| QA-14 | FIXED (interim) | Upload send timeout 60 s + size at 8 kB/s (a stalled 10 MB upload fails after ~22 min). A stall watchdog is the proper fix: OPEN. |
| VOICE-01 | FIXED | A stale `create` is deleted and never adopted by the next call. |
| VOICE-02 | FIXED | A failed service start is reported on `NexaAssistant.callServiceFailures` (own stream; no new sealed subtype). |
| VOICE-03 | FIXED | The call service starts only with the microphone permission. Native guard has no unit test; device check needed on Android 14+. |
| VOICE-05 | FIXED | No SDK playback starts during a call; Play shows "Not available during a call". A host-supplied player is not gated. |
| VOICE-20 | FIXED (partial) | Recorder asks through the host handler when the host gave one; otherwise the plugin still asks. |
| QA-04 | FIXED | Stale skipped test rewritten to the voice-v1 end order and unskipped. |
| UI-01 | FIXED | End-call shows the icon only when the label does not fit. |
| UI-02 | FIXED | Sheet / Focus block the chat for screen readers; call pill stays reachable. |
| UI-03 | FIXED (partial) | A running / failed review wins over a pinned list. A review minimised and then approved by voice still stays a pill: OPEN. |
| UI-04 | FIXED | Price + badges no longer overflow the row. |
| UI-05 | FIXED | Min heights on interaction pills; call pill text clamped to 130 %. Review totals row at 200 % in a ~200 dp card: OPEN. |
| UI-06 | DEFERRED | Composer measuring is not a small change (touches detents and many layout tests). |
| UI-08 | FIXED | One state table for pill and state chip. |
| UI-10 | FIXED | Voice surface: failed review button says "Dismiss". |
| UI-11 | FIXED | Generic failure text no longer promises "nothing was changed". |
| UI-14 | FIXED | One end-call colour. |
| UI-17 | FIXED (assigned parts) | Busy buttons named; "Expires in" shown when it fits. |
| UI-18 | FIXED | Snapshot sheet uses the surface colour and header. |
| UI-22 | FIXED | Neutral Arabic noun in "more items". |
| UI-23 | FIXED | Three paddings mirror in RTL. |
| QA-12 | FIXED | Thumbnails decode at shown size. |
| QA-16 | FIXED (partial) | Only the playing bubble rebuilds. Recorder tick scope: DEFERRED (needs new public API). |
| AUTH-01 | FIXED | Sign-out during connect no longer ends signed in; plus two related races (stuck second sign-in; old session signing out the new account). |
| AUTH-02 | FIXED | A late profile answer cannot write tokens back after the wipe. |
| AUTH-05(a) | FIXED | A signed-out start wipes leftovers. Per-account file keys: owner decision. |
| AUTH-07 | FIXED (partial) | Sign-out clears app temp files and the image cache. Deleting import sources is SDK code: OPEN. |
| AUTH-13 | FIXED | Dev-tools builds: QA log and records are removed on sign-out (pull evidence first). |
| AUTH-14(a) | FIXED | No automatic retry loop on non-retryable 400/404/422. |
| ARCH-09, ARCH-12, ARCH-20 (reference), UI-19 | see commits | Documentation corrections. ARCH-15(b): OPEN. |

### Owner decisions (no change until decided)
| ID | Question | Recommendation |
|---|---|---|
| ARCH-05 / CO-01 / ARCH-04 / AUTH-16 / AUTH-17 | Keep or remove wake word + always-on listening (still shipped; makes the assistant package AMEER-specific; device state survives sign-out) | Remove (redo on current paths), or move the models into the app |
| AUTH-03 | iOS Keychain session survives uninstall: clear on first launch? | Yes, with a marker existing installs already have; needs an iPhone check |
| AUTH-04 / AUTH-05(b) | Android backup includes chat caches; history files keyed by app, not account | `allowBackup=false`; per-account files |
| AUTH-12 / AUTH-18 | Fail store builds that carry `NEXA_DEV_TOOLS=true`; show a "not configured" screen | Yes (touches Gradle / `main.dart`, which have other uncommitted work now) |
| AUTH-11 (app part) | Silence `debugPrint` in builds without dev tools | Yes |
| VOICE-04 | iOS: call ends 25 s after background / lock | Keep calls alive while the audio session is active; needs an iPhone check |
| VOICE-07 / VOICE-15 / CO-02 | Uplink ICE restart / one rejoin | Measure first (VOICE-06), then publisher-only restart, default off |
| VOICE-13 | Bound the `DELETE` wait when ending a call (~3 s) | Yes after lab numbers |
| VOICE-16 | One device model in the SDK's "no software AGC" list | Move the list to the host |
| UI-07 | Arabic register: MSA vs Iraqi dialect in the generic SDK | MSA in the SDK, dialect as AMEER overrides |
| UI-09, UI-12, UI-13, UI-16 | "You can also say yes" in text chat; legacy tool cards for built-in lists; call layout vs board; digit style | See UI.md |
| ARCH-01, ARCH-02, ARCH-03 | Deprecate the legacy tool model (restaurant type), legacy surfaces, second client-tool stack | Deprecate ARCH-01 in the next minor; others document only |
| ARCH-07, ARCH-08, ARCH-14, ARCH-16, ARCH-17 | Naming generations, shim packages, host glue into SDK, app version source, richer generic example | After release; see ARCH.md |
| QA-06, QA-08 | Enable CI on the current Flutter; golden tests | Yes |

### Platform dependencies (for coordination; no client change)
ARCH-18 (interaction/v1 cannot express availability, sections, multi-select, old price, fact icons) · ARCH-19 (tool display titles) ·
UI-21 (obsolete lists stay active until the agent supersedes them) · AUTH-15 (refresh error codes; SSE on token expiry) · AUTH-20 (gateway by IP with a short certificate) ·
VOICE-08 (LiveKit ICE logs, TCP 7881, TURN) · QA-05 mismatches (retryable flag of `token_expired`, `session_ended`, `session_expired`, `voice_session_ended`; error bodies without `retryable`; four interaction / voice-config routes missing from the 2026-10-28 snapshot) · AUTH-19 size limit · QA-10 (SSE keep-alive interval, needed for an idle watchdog) · CO-03.

### Measure first / device work (no code change proposed)
VOICE-06, VOICE-09, VOICE-10, VOICE-11, VOICE-12, VOICE-14, VOICE-17 (Huawei mic reopen check), VOICE-18 (iPhone never measured), VOICE-19 (test sheet T3–T5),
QA-11, QA-17, QA-19, QA-22, UI-20 (device proof of the design work), QA-07 and QA-21 (test quality), ARCH-11, ARCH-13, UI-15 (refactor only when next touched).

