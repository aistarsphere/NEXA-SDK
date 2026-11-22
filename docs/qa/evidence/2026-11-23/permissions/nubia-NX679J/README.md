# Runtime permissions, Android RELEASE build — Nubia NX679J (Android 13), 2026-11-23

Build: `apps/nexa_example/tool/build_release_apk.sh` (internal test release, R8 on,
debug-signed), commits `9029363`, `aadf263`, `e0b42a6` on
`feature/phase5-3b-voice-contract-v1`. Installed only after the call gate
(`Actual mode = MODE_NORMAL`, empty mode owner). Production gateway.

No coordinates and no conversation text are recorded here. Log lines are
trimmed to event, tool, status and tool-call id.

## Manifest of the built APK (`aapt2 dump badging`)

See `release_apk_permissions.txt`. Location: `ACCESS_FINE_LOCATION`,
`ACCESS_COARSE_LOCATION`; no `ACCESS_BACKGROUND_LOCATION`.

## Root cause (location)

`LabeebLocationTool.run` (packages/nexa_sdk/lib/src/features/tools/labeeb_device_tools.dart,
before `9029363`, lines 124-126) returned `unavailable` as soon as location
services were off, before asking for the runtime permission. This phone had
location services off (`location_mode=0`), so after Allow in the card the result
was posted at once: no Android dialog, the card disappeared (voice) or read
"Error: unavailable" (chat), and the assistant asked for the location in words.

Baseline (release, before the fix), voice:
```
tool_call_requested tool=device.location.get_current status=awaiting_approval
POST .../tool-calls/tc_cXKX…/approval -> 200; tool_call_updated status=awaiting_client
POST .../tool-calls/tc_cXKX…/result   -> 200; tool_call_updated status=failed   (no OS dialog)
```

## Results (fixed release build)

| # | Case | Result | Evidence |
|---|---|---|---|
| 1 | Location, first request (permission not granted, location on), voice | PASS: Android dialog right after Allow in the card; granted "while using". Result POST landed 0.2 s after the 30 s deadline (409 `expired`) with high-accuracy GPS; fixed in `aadf263` (balanced fix unless `accuracy=fine`). | `01_location_first_request_os_dialog.png` |
| 2 | Location, already granted, voice | PASS: no dialog, one approval + one result, `succeeded` 1.9 s after approval, assistant answered in the same call. | log below |
| 3 | Location services off, model-driven tool call | BLOCKED (server voice agent `llm_error`); covered by unit tests | — |
| 3b | Location services off, "Share my location" (user-started) | PASS after `e0b42a6`: "Location services are off" + Open settings opens `LocationSettingsActivity` (before: the app page). | `06_share_location_services_off_recovery.png` |
| 4 | Location denied in the OS dialog | NOT TESTED on device (server voice agent down); unit-tested | — |
| 5 | Microphone, first request (voice) | PASS: Android dialog | `02_microphone_first_request_os_dialog.png` |
| 6 | Microphone denied | PASS: "Microphone access is off" + Open settings, typing still offered | `03_microphone_denied_fallback.png` |
| 7 | Camera, first request (in-app camera) | PASS: Android dialog after the consent card | `04_camera_first_request_os_dialog.png` |
| 8 | Camera denied | PASS: "Camera access is off" + Open settings | `05_camera_denied_open_settings.png` |
| 9 | Text chat (any tool) | BLOCKED: gateway answers every message with `message_failed` (`tool_inference_unsupported`, or `inference_unavailable` without toolCalling) | — |

Case 2 log (release):
```
01:57:31.713 tool_call_requested tool=device.location.get_current status=awaiting_approval id=tc_ucPin…
01:57:40.839 POST …/approval
01:57:41.325 tool_call_updated status=awaiting_client
01:57:43.278 POST …/result
01:57:43.406 tool_call_updated status=succeeded
```

## Server-side findings (not app defects)

- Voice agent often answers "I need your location, can you share it?" without
  calling `device.location.get_current` although the call declares it
  (`client_tools=device.location.get_current,…`); it calls the tool only when the
  user says "use my device location".
- Once it called `places.search_nearby` with a position that did not come from
  this device (no location tool call in the call).
- After a client tool `expired`, the voice agent failed with `llm_error`.
- It then said "the available tools lack the desired functionality", and later
  repeated raw coordinates from an earlier result as text (kept in history).
- Text chat: `tool_inference_unsupported` for every message (see 9).

Phone state restored afterwards: location services off, location granted,
camera not granted, microphone granted.
