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

### Fix now (workstreams, disjoint files)
| Stream | Branch | IDs | Status |
|---|---|---|---|
| W1 chat + history reliability | `audit/chat` | QA-01, QA-02, QA-03, QA-09, QA-13, QA-18, QA-20, AUTH-08 | OPEN |
| W2 client, network, safety | `audit/client` | ARCH-06, ARCH-10, AUTH-06, AUTH-09, AUTH-10, AUTH-11 (SDK part), AUTH-19, QA-05, QA-14 | OPEN |
| W3 voice lifecycle | `audit/voice` | VOICE-01, VOICE-02, VOICE-03, VOICE-05, VOICE-20, QA-04 | OPEN |
| W4 interactions UI | `audit/ui-interactions` | UI-02, UI-03, UI-04, UI-05 (surface part), UI-06, UI-08, UI-10, UI-11, UI-17, UI-18, UI-22 | OPEN |
| W5 call / media UI | `audit/ui-call` | UI-01, UI-05 (call part), UI-14, UI-23, QA-12, QA-16 | OPEN |
| W6 AMEER auth | `audit/ameer-auth` | AUTH-01, AUTH-02, AUTH-05(a), AUTH-07, AUTH-13, AUTH-14(a) | OPEN |
| Coordinator (docs, hygiene) | — | ARCH-09 (descriptions), ARCH-12, ARCH-15(b), ARCH-20, UI-19 | OPEN |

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
VOICE-08 (LiveKit ICE logs, TCP 7881, TURN) · QA-10 (SSE keep-alive interval, needed for an idle watchdog) · CO-03.

### Measure first / device work (no code change proposed)
VOICE-06, VOICE-09, VOICE-10, VOICE-11, VOICE-12, VOICE-14, VOICE-17 (Huawei mic reopen check), VOICE-18 (iPhone never measured), VOICE-19 (test sheet T3–T5),
QA-11, QA-17, QA-19, QA-22, UI-20 (device proof of the design work), QA-07 and QA-21 (test quality), ARCH-11, ARCH-13, UI-15 (refactor only when next touched).

