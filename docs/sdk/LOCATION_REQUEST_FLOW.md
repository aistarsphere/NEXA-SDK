# Location request flow (`device.location.get_current`)

One approved location request is a small state machine in the SDK
(`StarSphereLocationRequest`, `packages/star_sphere_sdk/lib/src/features/tools/star_sphere_location_flow.dart`).
The tool-call controller owns one per `tool_call_id`. The platform call stays `awaiting_client` until the request
answers **once**. Where the user can fix the device, the request **waits** and **resumes by itself**; it never
answers `failed` while it is recoverable and the user has not declined, and it never invents or reuses a location.

## States

| State (`StarSphereToolActivity.location`) | Card (chat and in-call panel) | Sent to the platform |
|---|---|---|
| consent (`awaiting_approval`, unchanged) | "Use your current location" · **Allow** / **Not now** | `POST …/approval` `granted: true/false` |
| `checking`, `requestingPermission` | "Working…" (the OS permission dialog, at most once per request) | nothing |
| permission denied in the dialog | "Access was denied…" (terminal) | at once: `permission_denied` / `permission_denied_by_user` |
| `permissionBlocked` (waits) | "Location access is off for this app" · **Open app settings** / **Not now** | nothing while waiting |
| `servicesOff` (waits) | "Turn on location services" · **Open location settings** (iOS: **Open settings**) / **Not now** | nothing while waiting |
| `gettingFix` | "Getting your location…" | nothing |
| `fixFailed` (waits) | "Couldn't get your location." · **Try again** (once) / **Not now** | nothing while waiting |
| fix read | "Done" | `result {latitude, longitude, accuracy_m, timestamp}` |

How a wait ends (exactly one):

| End | What happens | Sent |
|---|---|---|
| resumed | The obstacle is gone (app `resumed`, a 2 s poll while the app stays in front, or the plugin's service-status stream). Only while the app is in front: nothing is read from the background. The call is read again (`GET …/tool-calls/{id}`); only a call still `awaiting_client` gets a fix. No new consent, no system dialog. | the result, once |
| "Not now", or the in-call panel's close button on the prompt | declined by the user | `cancelled`, `message` = the state's reason |
| wait bound reached | answered with the state's own code shortly before the deadline | `servicesOff`: `unavailable` / `location_services_off` (retryable) · `permissionBlocked`: `permission_denied` / `permission_blocked` · `fixFailed`: `unavailable` / `timeout` (retryable) |
| `deadline_at` already passed (the app was suspended) | no fix is read; the call is read again and its status shown | nothing |
| the platform closes the call (cancelled, expired, failed, reply cut) | the prompt goes at once | nothing |
| the chat session ends, the voice call ends (`voiceCallEnded()`), the conversation changes, sign-out | the prompt goes at once | nothing |

## Wait bound

`deadline_at` of the tool call minus `StarSphereLocationTool.answerMargin` (3 s). The contract gives
`device.location.get_current` `deadline_seconds: 30` and enforces it on the server ("an unanswered call becomes
`expired`"). A call without `deadline_at` (the contract always sends one) is bounded by
`StarSphereLocationRequest.maxUserWait` (90 s). Every wait is bounded and has a visible state and a way out.

## Wire codes

Only codes the client already sent: `permission_denied`, `unavailable`, `cancelled`, `device_error`
(`NexaDeviceErrorCodes`). The reason travels in `error.message` (`StarSphereDeviceReasons`):
`location_services_off`, `permission_blocked`, `permission_denied_by_user`, `permission_prompt_unavailable`,
`timeout`. There is no `location_services_off` *code* in `labeeb.sdk/1`; the diagnostics event `tool.answered`
now carries `device_reason` next to `device_code` for the location tool.

## Diagnostics (ids and states only, never coordinates)

`tool.location_state {tool_call_id, state}`, `tool.location_resumed {tool_call_id}`,
`tool.location_wait_ended {tool_call_id, reason}` with `reason` one of `declined`, `wait_bound`,
`deadline_passed`, `cancelled`, `closed`, `session_ended`, `reset`.

## Host notes

- Nothing to do for the default card. A custom card reads `StarSphereToolActivity.location` /
  `locationCanRetry` and calls `openLocationSettings(id)`, `retryLocation(id)`, `declineLocation(id)` on
  `StarSphereToolCallController`.
- A custom `LocationPlatform` may also implement `LocationServiceEvents` so a switch change resumes at once;
  without it the poll and the app-resume check cover it.
- `StarSphereToolCallController.sessionEnded(sessionId)` stops the waits of a session; the SDK calls it for the
  chat session. `voiceCallEnded()` stops the waits of the call's requests; whoever owns the call calls it when
  the call ends.
- While a request waits, `StarSphereToolActivity.phase` is `awaitingUser` (status `awaiting_client`): the compact
  call panel shows "open to continue" and the chat's active interaction gives way to the prompt.
- In a call, a request that waits for the user counts as a waiting request: `client.voice.attention` is true and the
  floating call control shows "A request is waiting for you" while no surface on screen draws the prompt
  (`voice.request_unseen {kind: location_action}`). The mark goes when the request resumes, is declined or ends.
- iOS: the same state machine; "Open settings" opens the Settings app (there is no page for the switch alone and
  no programmatic toggle).
