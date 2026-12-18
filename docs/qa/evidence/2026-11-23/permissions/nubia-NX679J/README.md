# Runtime permissions, Android RELEASE build — Nubia NX679J (Android 13), 2026-11-23

Builds: `apps/ameer-assistance-app/tool/build_release_apk.sh` (internal test release, R8 on,
debug-signed) on `feature/phase5-3b-voice-contract-v1`; final build includes
`9029363`, `aadf263`, `e0b42a6`, `f1e5726` (and the macOS agent's uncommitted
working-tree changes of the shared checkout). Installed only after the call gate
(`Actual mode = MODE_NORMAL`, empty mode owner). Production gateway.

No coordinates and no conversation text are recorded here. Log lines are
trimmed to event, tool, status and tool-call id.

## Manifest of the built APK (`aapt2 dump badging`)

See `release_apk_permissions.txt`. Location: `ACCESS_FINE_LOCATION`,
`ACCESS_COARSE_LOCATION`; no `ACCESS_BACKGROUND_LOCATION`.
`READ_EXTERNAL_STORAGE` is only implied by the merger (camerax adds
`WRITE_EXTERNAL_STORAGE maxSdk=28`); nothing requests it.

## Why the owner saw no location dialog

1. **Primary (server, not fixed here):** the voice agent answers "I need your
   location, can you share it?" without calling `device.location.get_current`,
   although the call declares it (`client_tools=device.location.get_current,…`).
   Seen in the owner's conversation and reproduced on this phone. It calls the
   tool only when the user says "use my device location". A plain "nearest
   restaurant" by voice still gets a spoken question after this fix.
2. **Client (fixed in `9029363`):** when the tool did run, `LabeebLocationTool.run`
   (packages/nexa_sdk/lib/src/features/tools/labeeb_device_tools.dart, lines
   124-126 before the fix) answered `unavailable` as soon as location services
   were off, before the permission step, with no way to fix it from the app. This
   phone had location services off and the permission already granted.
3. **Client (fixed in `aadf263`):** the fix used high-accuracy GPS; with the card,
   the Android dialog and a cold GPS the result missed the 30 s `deadline_at`
   (409 `expired`). Now a balanced fix unless `accuracy=fine`.

Baseline (release, before the fix, location services off):
```
tool_call_requested tool=device.location.get_current status=awaiting_approval
POST …/approval -> 200; tool_call_updated status=awaiting_client
POST …/result   -> 200; tool_call_updated status=failed   (no dialog, no recovery)
```

## Results

| # | Case | Result | Evidence |
|---|---|---|---|
| 1 | Location, first request (not granted, location on), voice | PASS on the final build: Android dialog right after Allow in the card, granted, result `succeeded` 4.2 s after the request, assistant reply `completed` in the same conversation. (Before `aadf263`: dialog shown but result 409 `expired`, call dropped by the agent.) | `01_location_first_request_os_dialog.png`, log A |
| 2 | Location, already granted, voice | PASS: no dialog, one approval + one result, `succeeded`, assistant answered in the same call | log B |
| 3 | Location denied in the Android dialog, voice | PASS: one result `failed` (`permission_denied`), no fix read; assistant said the permission was not granted (it did not offer a typed city: model behaviour) | log C |
| 4 | Location services off, model-driven call | BLOCKED (voice agent `llm_error` / no tool call); unit-tested | — |
| 4b | Location services off, "Share my location" (user-started) | PASS after `e0b42a6`: "Location services are off" + Open settings opens `LocationSettingsActivity` (before: the app page) | `06_share_location_services_off_recovery.png` |
| 5 | Microphone, first request (voice) | PASS: Android dialog | `02_microphone_first_request_os_dialog.png` |
| 6 | Microphone denied | PASS: "Microphone access is off" + Open settings, typing still offered | `03_microphone_denied_fallback.png` |
| 7 | Camera, first request | PASS: Android dialog after the consent card | `04_camera_first_request_os_dialog.png` |
| 8 | Camera denied once | FAIL before `f1e5726` (a second dialog appeared; two denials made it "don't ask again", `USER_FIXED`). PASS after: one dialog, flags `USER_SET` only, "Camera access is off" + Open settings | `05_camera_denied_open_settings.png` |
| 9 | Text chat (any tool) | BLOCKED: gateway answers every message with `message_failed` (`tool_inference_unsupported`, or `inference_unavailable` without toolCalling) | — |

Log A (first request, final build):
```
02:14:03.071 tool_call_requested tool=device.location.get_current status=awaiting_approval id=tc_Q3vR…
02:14:04.130 POST …/approval            (Android dialog shown and granted after this)
02:14:04.530 tool_call_updated status=awaiting_client
02:14:07.247 POST …/result
02:14:07.369 tool_call_updated status=succeeded
```
Log B (already granted):
```
01:57:31.713 tool_call_requested status=awaiting_approval id=tc_ucPin…
01:57:40.839 POST …/approval
01:57:43.278 POST …/result
01:57:43.406 tool_call_updated status=succeeded
```
Log C (denied):
```
02:18:30.006 tool_call_requested status=awaiting_approval id=tc_AICb…
02:18:30.342 POST …/approval
02:18:33.862 POST …/result
02:18:34.188 tool_call_updated status=failed
```

## Not verified on this phone

- The location tool card's own "Open settings" (location off / refused for
  good): unit-tested only; the model did not call the tool while location was off.
- POST_NOTIFICATIONS (asked when the wake word is turned on; a denial is not
  explained in the UI; wake-word code is out of scope here).
- BLUETOOTH_CONNECT (asked during a call only when a Bluetooth headset is present).
- The voice-print microphone sample (`record` asks through `hasPermission()`;
  denied sheet offers Open settings; source-checked only).

## Server-side findings (not app defects)

- Voice agent asks for the location in words instead of calling the declared tool.
- Once it called `places.search_nearby` with a position that did not come from
  this device.
- After a client tool `expired`, the voice agent failed with `llm_error`; later
  calls also failed with `llm_error`, network timeouts and "a voice session is
  already active".
- It said "the available tools lack the desired functionality", and in one test
  conversation it repeated raw coordinates from an earlier result as assistant
  text (now stored in that conversation's history on the server and in the app's
  local cache; left for the owner to delete).
- Text chat: `tool_inference_unsupported` for every message.

Phone state restored afterwards: location services off, location granted,
camera not granted, microphone granted.
