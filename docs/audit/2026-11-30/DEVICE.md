# Audit device pass — Nubia NX679J, AMEER (`com.starsphere.ameer`), 2026-12-01

Build: release mode, debug-signed, dev tools on, from `audit/integration` at `4f63136` (code identical to the merged
result; later commits are docs only). Production AMEER Backend + deployed Star Sphere (`labeeb.sdk/1`, `nexa.voice.v1`).
Wi-Fi. Install gate respected (audio mode NORMAL, no mode owner). App data kept (`install -r`).

| # | Check | Finding | Result |
|---|---|---|---|
| 1 | Cold start with an expired AMEER access token | — (regression) | PASS: `session-token 401 → refresh 200 → rotated pair → session-token 200`, one grant fingerprint through to the SDK |
| 2 | Resume a conversation; session and interactions restore | — | PASS: `session.started`, `GET …/interactions 200` |
| 3 | Live chat message → tool → interaction list in Peek | deployed contract | PASS: `tool.call food.menu succeeded`, `interaction_presented cards`, `assistant_completed` (`device/01-…`) |
| 4 | 200 % system text on the Peek surface | UI-05 | PASS with a note: Select pill and titles grow, no overflow error logged; the second row is cut by the "Show all" bar in Peek (cosmetic) (`device/02-…`). Font scale restored to 1.0 |
| 5 | Voice call starts; in-call foreground service | VOICE-03 | PASS: `connecting → listening`, `CallForegroundService isForeground=true`. Mic permission was already granted, so the first-call (permission not yet granted) path is NOT TESTED |
| 6 | End-call button in Arabic with the output button shown | UI-01 | PASS: icon only, no cut label (`device/03-…`) |
| 7 | End the call | QA-04 order | PASS: `voice.ended {reason: user, rejected_events: 0}`, `DELETE 200`, service gone, audio mode NORMAL |
| 8 | Start, end at once, start again | VOICE-01 | PASS: first `POST /voice/sessions 201` was followed by its `DELETE 200` (stale session released); the second call created its own session and reached `listening` |
| 9 | Sign out from Settings | regression of the sign-out path (it now also runs the AUTH-06/07/13 wipes) | PASS for the flow; file deletion itself NOT OBSERVED (a release build's private files cannot be listed): `session.ended signed_out → auth.signed_out {local_data_cleared: true} → logout 204 → signed out everywhere`; sign-in screen |
| 10 | Cold start signed out (runs the new AUTH-05(a) wipe) | regression | PASS for the flow (deletion not observed): `stored session none`, sign-in screen, no error |
| 11 | Sign in again | regression (the AUTH-01 race itself needs a sign-out during connect: tests only) | PASS: new grant fingerprint, SDK initialised, conversation list shown |

Rerun on the merged result (build from `e8fe383`, includes the notifications commits), same device:
| # | Check | Result |
|---|---|---|
| 12 | Cold start signed in | PASS: stored session, one grant fingerprint to the SDK, `firebase ready`, no crash |
| 13 | Sign out | PASS: `auth.signed_out {local_data_cleared: true}` → `[notifications] signed out: token, tray and history cleared` → `logout 204` → sign-in screen |
| 14 | Sign in again | PASS: new grant fingerprint, SDK initialised, no crash |
This build is the one left on the Nubia, signed in.

NOT TESTED on device in this pass: TalkBack on Sheet / Focus (UI-02); a review (AMEER sends none today; UI-03, UI-10,
UI-11, UI-17 are covered by widget tests only); play blocked during a call (VOICE-05; no voice message or audio preview
in a live chat — voice messages need the gateway switch); the failed-service path (VOICE-02); recorder permission
(VOICE-20); idle 15 min reconnect (QA-01); offline resume (QA-09); throttled upload (QA-14); thumbnails (QA-12);
a different Google account; any iPhone check. No audio quality measurement was made (no audio code changed).
