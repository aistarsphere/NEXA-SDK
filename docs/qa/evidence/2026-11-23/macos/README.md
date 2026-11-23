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
| Island at the physical notch | NOT TESTED: the retest build needs the microphone allowed again (new ad-hoc signature) and the Mac locked at 11:03 | — |
| Real human voice wake | NOT TESTED | — |

Note: a browser tab was playing audio during call 1; the server heard it as user speech (several barge-ins).
