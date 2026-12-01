# Star Sphere Flutter SDK + AMEER Mobile — audit tracker (2026-11-30)

> **The AMEER app moved out of this repository on 2026-12-01 (`98bad11`): it is now `app/` in `aistarsphere/ameer`. Every path below that starts with `apps/ameer-assistance-app/` refers to that folder there; app-side rows (AUTH-*, AMEER copy, QA build rules, iOS / macOS identity, notifications) are now owned by that repository. This tracker stays as the record of the SDK audit.**
>
> **Read the sections "Follow-up 2026-12-01" and "Follow-up 2 (2026-12-02)" at the end first.** It closes many rows that the tables below still show as OPEN or "no change until decided".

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
| CO-01 | DECISION | S3 | Branch `worktree-agent-a3a6880c048e00815` (8 commits, 2026-11-26: "Remove the wake word and always-on listening") was never merged. It edits `packages/nexa_assistant/**`, now a shim, so it cannot be merged (ARCH-05) | Owner decided 2026-12-01: remove. Redone on current paths (`62906b3`, `d5fd369`, `74b696e`, `5e5ee2c`); the old branch is obsolete | FIXED |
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

### Opened during the fixes (found by the fix streams; all OPEN)
| ID | Class | Sev | Finding |
|---|---|---|---|
| FX-01 | DEBT | S3 | Stale docstrings: `gateway_chat_transport.dart` ("No production gateway exists yet"), `nexa_gateway_api.dart` ("STATUS: PROPOSED"), `core/.../transport/chat_transport.dart`, header of `star_sphere_sdk.dart`; `core/.../config/contract_ids.dart` cites a non-existent ADR 0009 |
| FX-02 | DEBT | S3 | `features/tools/labeeb_record_sample.dart:168` asks for the microphone through the `record` plugin, not the host handler (same as VOICE-20); a host without a handler still gets the plugin prompt for voice messages |
| FX-03 | DEBT | S3 | `outcome.raw` of an interaction is stored without a size bound (AUTH-19 covers documents only) |
| FX-04 | DEFECT | S3 | VOICE-05 gaps: an audio tile already playing when a call starts is not paused; a host-supplied `playback` implementation is not gated; preview tiles in the in-call panel cannot play until the call ends |
| FX-05 | PLATFORM | S3 | VOICE-01: on a fast restart the second `create` can be answered `voice_session_active` until the first one returns and is deleted |
| FX-06 | DEBT | S3 | QA-02: after a failed cache write an identical re-record is skipped, so the file stays stale until the next real change |
| FX-07 | DEFECT | S3 | `GatewayErrorDto` reads a missing `retryable` as false, so `internal_error`, `voice_unavailable`, `unavailable` are non-retryable when the body has no flag (needs the platform's rule first) |
| FX-08 | DEBT | S3 | Gap doc: section 0 still says the arming fill is missing; the "Style tokens" row names `armingHold` and "No motion tokens" |
| FX-09 | DEFECT | S3 | UI: review totals row overflows at 200 % text in a ~200 dp card (`star_sphere_proposal_body.dart:172`); at 200 % the second Peek row is cut by the "Show all" bar (device); a review minimised then approved by voice stays a pill through its failure; tapping a list chip while a review runs gives no feedback |
| FX-10 | DEBT | S3 | QA-09: the chat view shows no visible error / retry for a failed first history page (logic fixed, UI not) |
| FX-11 | DEBT | S3 | Not covered by a test: the native VOICE-03 permission guard (Kotlin), the `wipeLocalData` wiring in `main.dart`, the three early returns after `create` in VOICE-01 |
| FX-12 | DEBT | S3 | AUTH-07 remainder: import sources (camera / picker copies) are not deleted after upload (`star_sphere_device/lib/src/media_store.dart`); QA-16 remainder: recorder tick rebuilds the composer |
| FX-13 | DEBT | S3 | ARCH.md corrections: the app depends on `star_sphere_realtime` directly (only `dev/aec_lab.dart` imports it); `star_sphere_device` calls `Geolocator.requestPermission` itself; three SDK test files are unformatted at baseline |

Review depth: every fix has a red-then-green test written by its stream. The coordinator read in full the diffs of the interaction controller /
active interaction (AUTH-19, UI-03), the upload timeout (QA-14), the assistant event change (VOICE-02, reworked), the in-call playback gate
(VOICE-05) and `ameer_session_controller.dart` at the merged HEAD. The other diffs were checked by their tests, the full suites and the device pass only.
Totals: 43 code findings fixed (several partially, as stated per row), 4 documentation findings, 1 rejected, 1 deferred in full.

### Owner decisions (no change until decided)
| ID | Question | Recommendation |
|---|---|---|
| ARCH-05 / CO-01 / ARCH-04 / AUTH-16 / AUTH-17 | Keep or remove wake word + always-on listening (still shipped; makes the assistant package AMEER-specific; device state survives sign-out) | Remove (redo on current paths), or move the models into the app |
| AUTH-03 | iOS Keychain session survives uninstall: clear on first launch? | Yes, with a marker existing installs already have; needs an iPhone check |
| AUTH-04 / AUTH-05(b) | Android backup includes chat caches (the notifications work, `a3abee9`, excluded only its own push files); history files keyed by app, not account | `allowBackup=false`; per-account files |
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


## Follow-up 2026-12-01 (owner decisions applied; baseline `318f5d1`)
Work ran in five isolated worktrees, merged on `followup/integration`. This section supersedes the rows it names above.
Regression at the merged HEAD: analyze 0 issues; core 292, ui 137, realtime 60, assistant 8, device 30, sdk 1036 (12 skipped),
AMEER app 334 (with the notifications commit `0ef898c` merged in), star_sphere_example 1, legacy_consumer 3, reference gateway 28 (6 skipped); Kotlin 5. All pass.
Test counts fell where the removed feature's tests were deleted (assistant 50 → 8, Kotlin 53 → 5, app wake / setup / panel / island tests).

### Closed
| ID | Status | Commit | Note |
|---|---|---|---|
| ARCH-05 / CO-01 / ARCH-04 / AUTH-16 / AUTH-17 | FIXED | `62906b3`, `d5fd369`, `74b696e`, `5e5ee2c` | Wake word, owner voice, Android default-assistant role and panel, boot receiver, ONNX runtime and models, macOS wake helper and island, `tools/wake_training` removed. `star_sphere_assistant` is now only the in-call foreground service. One-time cleanup deletes the stored voice profile, its Keystore key, clips, prefs and two notification channels. Public API removed on the owner's order (list: `MIGRATION.md` §8). Release APK 163.5 MB → 64.8 MB. |
| iOS identity (new, owner-reported) | FIXED | `b84da37`, `e1634be` | Name AMEER / أمير (`InfoPlist.strings` en + ar), official icon generated by `tool/branding/generate_ameer_assets.py`, launch screen. Bundle id and Firebase unchanged. Evidence `docs/qa/evidence/2026-12-01/ios-identity/`. |
| macOS icon | FIXED (not built) | `6746f4b` | Template icon replaced. NOT TESTED. |
| UI-07 | FIXED | `104ddc3`, `4b7e3a9`, `a1eb44c`, `0b80ac2`, `bcc9cb0`, `12a2679` | 26 SDK Arabic strings moved to MSA; additive override seam `NexaLocale.delegatesWith`; AMEER overrides the 26 back to Iraqi wording. Table: `docs/sdk/BUILT_IN_TEXT.md`. |
| AUTH-04 | FIXED | `272ec0d` | `allowBackup=false` + exclude-all rules (cloud backup, device transfer, legacy). Verified in the built APK and on the Nubia (`ALLOW_BACKUP` flag absent). |
| AUTH-05(b) | FIXED | `0deb1bf` | History / pending files keyed by AMEER user id + application id; old files wiped. |
| AUTH-03 | FIXED (no iPhone check) | `505db47` | iOS / macOS: Keychain session cleared on a fresh install (marker: installation-id file). |
| AUTH-11 (app part) | FIXED | `e664172` | No Dart logging in builds without dev tools. SDK `$e` lines, the FCM background isolate and native logs are not covered: OPEN. |
| AUTH-12 | FIXED (Android) | `b7cec19` | Gradle refuses a release-key build or any bundle with `NEXA_DEV_TOOLS=true`. iOS archive check: OPEN. |
| AUTH-18 | FIXED | `7dae7ca` | "This build is not configured" screen instead of a blank one. |
| FX-01, FX-02, FX-03, FX-04, FX-06, FX-08, FX-09, FX-10, FX-11 (Dart part), FX-12(a), FX-13 | FIXED | see `git log --grep 'FX-'` | FX-02 covers a mounted chat view only (voice-only host still gets the plugin prompt). FX-12(a): `importImage` / `importFile` delete a source under the app temp / cache directory. |
| QA-06(a) | FIXED (not run) | `92eff21` | CI workflow pins Flutter 3.47.7. Workflow still not enabled. |
| QA-06(b) | FIXED | `f112df2` | Skipped live / LiveKit tests state their reason and how to run them. |

### Still open after the follow-up
| ID | Why |
|---|---|
| FX-05, FX-07, ARCH-18, ARCH-19, UI-21, AUTH-15, AUTH-19 limit, QA-05 mismatches, QA-10, CO-03 | Platform / contract: coordinate with the Engine owner; no client change |
| FX-12(b), QA-16 remainder | Needs new public API |
| FX-11 remainder | Kotlin VOICE-03 guard and `main.dart` wipe wiring have no test |
| AUTH-12 (iOS), AUTH-11 remainder | Xcode archive check; SDK lines that log `$e`; FCM background isolate |
| AUTH-04 `cross-platform-transfer` | Android 16 QPR2 section not added (needs team id); behaviour unverified |
| VOICE-04, VOICE-18, AUTH-03 device proof | Need a physical iPhone (none online) |
| VOICE-06/07/15, CO-02, VOICE-13 | Measure first; ICE restart not approved |
| UI-06, UI-09, UI-12, UI-13, UI-16, VOICE-16, ARCH-01/02/03/07/08/14/16/17, QA-06(c,d), QA-08 | Unchanged from the tables above |
| New: macOS bundle id `com.nexa.ameer`, `MainMenu.xib` placeholders; iOS `NSLocalNetworkUsageDescription` says "NEXA reference gateway"; `ameer_gate.dart` uses `NexaLocale.delegates`; README / MIGRATION cite ADR 0009 | Small leftovers, reported not fixed |

### Decisions still required from the owner
| Topic | Question |
|---|---|
| AMEER shell text | About 100 Arabic strings of the app's own shell (`lib/assistant/app_strings.dart`: settings, sign-in, account) are MSA, while the brief asks for an Iraqi experience. Nothing was rewritten; a copy pass needs the owner's wording |
| Upgrade cleanup scope | Besides the voice profile and clips it deletes the Keystore key `nexa_assistant_voice_profile`, the external `models/` folder and two old notification channels |
| FX-12(a) | `importImage` / `importFile` now delete a source file that lies under the app temp / cache directory, also for hosts that call them directly |
| AUTH-12 | A machine that has `android/key.properties` can no longer build a dev-tools release, even with `NEXA_DEBUG_SIGN=1` |
| macOS | Bundle id is `com.nexa.ameer` (iOS / Android: `com.starsphere.ameer`); keep the macOS target at all? |
| SDK strings left as they were | `ixBackToChat`, `callPillOpen`, `vmTranscribing` and four more were judged acceptable MSA (`docs/sdk/BUILT_IN_TEXT.md`) |
| Unchanged from above | VOICE-04, ICE restart, VOICE-13, VOICE-16, UI-09/12/13/16, ARCH-01/02/03, QA-08, enabling CI |

### Device, Nubia `bf5c6761`, build from `e0f6908` (all follow-up branches + `0ef898c`), production backends, 2026-12-01
| Check | Result |
|---|---|
| Upgrade install over the previous build (no uninstall, no data clear): session kept, conversation list loaded | PASS |
| `legacy assistant cleanup: done` on first start | PASS (the phone held no voice-setup files, so the deletion itself was not observable) |
| App does not hold the assistant role (`settings get secure assistant` = Google before and after) | PASS |
| No `ALLOW_BACKUP` package flag; only `CallForegroundService` (in a call) and the geolocator service | PASS |
| Open an existing conversation: messages load (GET messages 200) | PASS |
| Call: `CallForegroundService isForeground=true`, `MODE_IN_COMMUNICATION`; continues 8 s in background | PASS |
| Microphone captures in a call: `mic_dbfs` -18 to -27 while the Mac played sounds, -120 in silence (suppressor); recorder "not silenced" | PASS |
| AMEER Iraqi override on screen: composer shows "المايك مشغول بالمكالمة" during a call (SDK default is now "الميكروفون مشغول بالمكالمة") | PASS |
| End call: `voice.ended {reason: user}`, DELETE 200, `MODE_NORMAL` | PASS |
| Sign-out: push device deleted, logout 204, "signed out everywhere", sign-in page | PASS |
| Sign-in with Google: new grant, SDK initialised, list loaded, push device registered | PASS |
| A spoken turn with the agent; FX-04 / FX-09 / FX-10 / FX-12 on screen; TalkBack; 200 % text; file deletion on sign-out | NOT TESTED |

### iOS simulator (iPhone 18 Pro, iOS 27), build from `e0f6908`
| Check | Result |
|---|---|
| Built `Info.plist`: `CFBundleDisplayName` / `CFBundleName` = AMEER, id `com.starsphere.ameer`, localizations en + ar; `AppIcon` and `ar.lproj` in the bundle | PASS |
| Home Screen shows the AMEER icon and "AMEER" (`docs/qa/evidence/2026-12-01/ios-identity/home_en_merged_e0f6908.png`); Arabic "أمير" was checked on the `followup/ios` build (`home_ar.png`) | PASS |
| App launches with the reinstall guard in place | PASS (launch only) |
| Physical iPhone, release / archive build, App Store icon validation, AUTH-03 reinstall behaviour, macOS | NOT TESTED |

## Follow-up 2 (2026-12-02): app-owned cleanup and release infrastructure (baseline `7024526`)
Five isolated worktrees, merged on `fu2/integration` together with the notifications commit `6e3f43d`.
Gate (`tool/ci.sh`, Flutter 3.47.7) at the merged code: PASS at `e40dc4e`: format, analyze, 1974 Dart / Flutter tests (18 skipped by design), every test folder listed, generated files in sync, debug APK, 5 Kotlin tests, Android build rules (12 dry runs).

### Closed
| Topic | Status | Commits | Note |
|---|---|---|---|
| AMEER Arabic copy (Iraqi) | FIXED | `c34bfdd`, `414a0b6`, `26e0f22`, `97360fe`, `2fea745`, `f5d75fa`, `25bce5f` | 35 shell strings; AMEER now overrides 184 SDK strings (SDK ARB untouched, still MSA); iOS permission text in light dialect. Glossary, old → new tables and back-translations of every security / permission / deletion / error string: `apps/ameer-assistance-app/docs/ARABIC_COPY.md`. The privacy note now names every microphone use (it contradicted the iOS prompt). A native reader should review the doc. |
| AUTH-12 QA path | FIXED | `96a1407`, `94658d2`, `c34e9f2` | `NEXA_DEBUG_SIGN=1` forces the debug key even when `key.properties` exists; dev tools allowed only in a debug-signed APK (version name ends `-qa`); any bundle or release-key build with dev tools is refused. 24-row truth table proven (dry runs; 7 rows as real builds; certificates checked). `tool/build_qa_apk.sh`. Note: `NEXA_DEBUG_SIGN=1` now beats the release key also without dev tools (the result is debug-signed, which a store rejects). The rules run in the gate (`e40dc4e`). |
| AUTH-12 iOS | FIXED | `94a0d15` | Build phase "Check Dev Tools": an archive with `NEXA_DEV_TOOLS=true` fails, a tethered release build still works. Proven with `xcodebuild archive CODE_SIGNING_ALLOWED=NO`. Signed `flutter build ipa`: NOT TESTED. |
| DEV marker on sign-in | FIXED | `f1ca4e7` | |
| FX-12(a) ownership | FIXED | `d869707`, `f407671` | Deletion is by ownership, not location: only a copy made by the SDK's own picker / camera adapter, and only when it lies under the app temp / cache directory. A host path given to `importImage` / `importFile`, or returned by a host picker, is never deleted. `discardSource` (unreleased) removed. Picker results are registered only on Android / iOS, where the plugin returns a copy; on desktop the path is the user's own file (`e40dc4e`). Also fixed: `NexaMediaStore.delete` could match a sibling directory by prefix. |
| macOS target | FIXED | `4c9d63b`, `94691fe`, `54242f9`, `a74288e` | Classified as a development / QA target (not distributed; no Google sign-in, Firebase or signing team configured). Bundle id `com.starsphere.ameer`, Star Sphere copyright, AMEER menus; built, launched and inspected. Nothing removed. Evidence `docs/qa/evidence/2026-12-02/macos/`. |
| QA-06 CI | FIXED locally | `596fcc3`, `7371ff6`, `bbe385d` | Finding corrected: CI was already running on `origin/main` (last run at `e4ec119`, Flutter 3.44.4, actions by tag). New gate: every stage runs and a PASS / FAIL summary names the failed stage; toolchain must be 3.47.7 (`tool/flutter-version`); actions pinned to SHAs; reports uploaded. Six deliberate failures (Dart test, Kotlin test, format, analyzer, stale generated file, wrong Flutter) each exit 1 in a clean clone. The new workflow has NOT run on a runner (needs a push). |
| Test stability | FIXED | `4f9a9b9` | `record_sample_permission_test` waited a fixed 30 ms; now polls for the tool run (a fixed 50 ms settle before dispose remains: flakiness reduced, not excluded). |

### Still open
| ID | Why |
|---|---|
| CI first run | Needs the owner's approval to push and open a PR to `main`; `main` has no visible branch protection, so a red gate does not block a merge today |
| QA-21 | `call_interactions_test` ("a network failure is offline until followed again") uses timed waits; failed once under load, not reproduced in 6 loaded reruns |
| CO-02 / VOICE-06 | Reproduced again on 2026-12-02 on the Nubia: two calls in a row failed with the uplink (publisher) ICE stuck in "checking" while the downlink connected; the third connected. No client change (mitigation not approved) |
| Observation | During that failure the chat showed the "not connected to the internet" banner while the phone was online (ping OK). Not investigated |
| Notifications text | `lib/notifications/**` is still MSA (other session's files); proposed wording is in `ARABIC_COPY.md` |
| Temp files | Camera retake / cancel leaves the capture in the cache; Android image_picker leaves its unscaled copy when it resizes; a host-injected recorder's output is deleted by the SDK (its contract says so) |
| macOS | No `ar.lproj`; native RunnerTests did not finish; Keychain session store under ad-hoc signing untested |
| iOS | Signed archive / `flutter build ipa`, any physical iPhone: NOT TESTED |
| Platform / contract (Engine owner) | Unchanged: FX-05, FX-07, ARCH-18, ARCH-19, UI-21, AUTH-15, AUTH-19 limit, QA-05 mismatches, QA-10, CO-03 |

### Device, Nubia `bf5c6761`, QA APK built by `tool/build_qa_apk.sh` from `e40dc4e` (call checks on the `4f9a9b9` build), production backends
| Check | Result |
|---|---|
| Upgrade install (no uninstall); `versionName=0.1.0-qa`; session kept; list loaded | PASS |
| Iraqi wording on screen (settings, call screen, failure text, retry) | PASS |
| Call: uplink connected on the third attempt (see CO-02), `CallForegroundService isForeground=true`, microphone -17 to -33 dBFS with sound | PASS |
| End call: `voice.ended {reason: user}`, DELETE sent, `MODE_NORMAL` | PASS |
| Attach a gallery image (system photo picker → preview → add): stored and shown in the conversation | PASS (this deployment keeps images on the device only; no upload happened) |
| Sign-out (push device deleted, logout 204, storage cleared) → sign-in page with the `DEV` badge and Iraqi text → Google sign-in → list loaded | PASS |
| The picker copy is really gone from the cache (a release build's private cache cannot be listed); file / camera attach; truncation of the longer Arabic strings; TalkBack | NOT TESTED |

### iOS simulator, build from `e40dc4e`
| Check | Result |
|---|---|
| `flutter build ios --simulator --debug` with the new "Check Dev Tools" phase and the edited `ar.lproj/InfoPlist.strings` (`plutil -lint` OK; built bundle has `CFBundleDisplayName` = أمير) | PASS |
| Arabic Home Screen label seen on this build | NOT TESTED (icon page not reached; seen on the 2026-12-01 build, name keys unchanged) |

## Closure (2026-12-02)
The audit workstream is closed at `a19a097` plus this note. No further audit or cleanup phase is planned.
Ownership: the AMEER Mobile application session owns notifications, Firebase, the Notification Center and application-specific localization;
none of that was reviewed or changed for the closure.

| Decision | Result |
|---|---|
| GitHub | Branch pushed and a pull request to `main` opened for the first run of the new gate; not merged. Result and branch-protection status are in the pull request |
| Privacy wording | Verified, no SDK change needed. The SDK's built-in microphone text covers only what the SDK does today: live calls (`permissionMicrophoneBody`, mute, `voiceStateMicrophoneDenied`), voice messages (`vm*`, `composerMicBusy`) and the requested voice sample (`recMicDenied`). No built-in string or README presents the removed wake phrase, owner-voice check or assistant role as available (the assistant package README documents the removal and the one-time cleanup). `voiceIdentityApplied` / `tcToolVoiceProfile` refer to the platform's voice profile used for replies, which is a current server feature, not the removed on-device owner voice |
| Localization | SDK Arabic stays Modern Standard Arabic (guarded by `packages/star_sphere_ui/test/l10n/` dialect test); hosts override through `NexaLocale.delegatesWith` (`docs/sdk/BUILT_IN_TEXT.md`). The SDK ships no application wording |
| QA signing | Unchanged: `NEXA_DEBUG_SIGN=1` forces the debug key; dev tools only in a debug-signed APK; bundles and release-key builds with dev tools refused; iOS archive guard. Covered by the gate stage "android: build rules" |
| CO-02 | Stays OPEN as a separate voice-diagnostics issue (uplink ICE stuck in "checking", downlink connected; reproduced 2026-12-02). No audio or networking change |

### Independent SDK items that remain open
| ID | Item |
|---|---|
| CO-02 / VOICE-06 / VOICE-08 | Intermittent uplink ICE failure; needs the voice server's ICE logs (platform) before any client change |
| VOICE-04, VOICE-18 | iOS: call ends 25 s after lock; no measurement on a physical iPhone |
| Platform contract | FX-05, FX-07, ARCH-18, ARCH-19, UI-21, AUTH-15, AUTH-19 limit, QA-05 mismatches, QA-10, CO-03 (Engine owner) |
| QA-21 | Timed waits in `call_interactions_test` (failed once under load) |
| ARCH-01/02/03/07/08 | Legacy public tool model, naming generations and shim packages (deprecation plan, next minor) |
| Residual naming | `NexaOrbMode.wake` and the panel's `activationSource == 'wake'` are public rendering API (a start animation); kept to avoid a breaking change |
| FX-12(b), QA-16 | Recorder tick rebuild needs new public API |
