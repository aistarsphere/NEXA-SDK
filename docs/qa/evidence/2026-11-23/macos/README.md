> **REMOVED 2026-12-01.** The feature this document describes (Android default-assistant role, wake phrase, owner voice, macOS wake helper) was removed from the product and the code. Kept as history only; see `MIGRATION.md` §8.

# macOS live run — 2026-11-23 (MacBook Pro M4 Max, built-in notch + external display)

Release AMEER.app (internal test build), helper started by the app, microphone allowed.
Wake audio: macOS TTS voice "Majed" saying «أمير» through the Mac speaker (not a human voice).
Files: `helper_log.txt` (helper unified log), `call1_timeline.txt` (QA record; no text, ids or paths).

| Check | Result | Evidence |
|---|---|---|
| Helper idle listening CPU | PASS: avg 7.7 % / max 9.5 % of one core over 30 s; RSS 77 MB | ps samples, 10:26 |
| Cold wake (main app quit, helper only) | PASS: detected on first utterance, score 0.99998; AMEER launched without focus | helper_log 10:27:17 |
| Wake → listening | PASS: 7.0 s from call start to `listening` (mic gate: publisher connected, 11 packets) | call1_timeline 7047 |
| Island on screen | PASS on the external (no-notch) display, under the menu bar — the display with the pointer | screenshot (not committed: other apps visible) |
| Call 1 conversation | FAIL (server): `llm_error` (component llm, not retryable) at 23 s; client teardown clean, helper listening again after 1.1 s | call1_timeline 23007 |
| Second wake while the island showed the error | FAIL (app bug, fixed): detected (score 1.0) but the island ignored it; idle timeout closed the app 16 s later. Fix: `IslandSession.begin()` restarts a failed call; regression test added | helper_log 10:28:24 |
| Real human voice wake | NOT TESTED | — |

## Round 2 (11:05–11:13, rebuilt with the fixes)

| Check | Result | Evidence |
|---|---|---|
| Cold wake after unlock | PASS: score 1.0; call listening after 6.5 s (mic gate: 11 packets) | qa …080542 |
| Island follows the pointer | PASS: the user had moved the pointer to the external display; island opened there (display 5, notch=false) | app log 11:05:42 |
| Call 2 conversation | FAIL (server): `llm_error` at 16 s | qa …080542 |
| Wake while the island shows the failed call (fix 1) | PASS: new call started from the same island, listening after 5.8 s | helper_log 11:06:38, qa …080638 |
| That call | FAIL (server): `llm_error` at 12 s (3 of 3 calls today) | qa …080638 |
| Island at the physical notch (built-in display) | PASS: island shown display=1 notch=true, hangs from the notch, "listening" with a live call | app log 11:12:15 |
| Quit during a call (before fix 2) | FAIL (app bug, fixed): no DELETE; the next call got 409 `voice_session_active` | qa …080832 → …080913 |
| Quit during a call (fix 2) | PASS: "ending it first", DELETE 200 in 1.2 s, app gone 2 s after Quit | qa …081215 |
| Next call right after | PASS: listening, no 409; quit again → DELETE 200 | qa …081242 |
| Unexplained relaunch | OPEN: at 11:07:52 AMEER relaunched with a wake that the helper did not send (helper logged no wake/click); seen once | app log 11:07:52 |

Wake audio in both rounds: macOS TTS "Majed" through the speaker. Screenshots are kept out of the repo (other apps visible).

Note: a browser tab was playing audio during call 1; the server heard it as user speech (several barge-ins).
