# Tool calling live check — Nubia NX679J, debug build, production gateway, 2026-11-24 (UTC 23:06–23:10 on 11-23)

Location services turned on for the test, then back off. Location permission already granted.
Fresh conversation `conv_skwSCjj-jmgAqad7DKb85Q`. No message text or coordinates recorded.

| # | Case | Result | Evidence |
|---|---|---|---|
| 1 | Text chat: "What are the nearest restaurants to me?" | FAIL (server): POST 202, then `message_failed` `tool_inference_unsupported` (retryable=false). No tool call. The chat screen shows nothing (no error shown to the user). | session `ses_FpzbLjS289FsR_HQl3fIaA` events: session_started, user_message_accepted, assistant_message_started, message_failed |
| 2 | Voice: Arabic "nearest restaurant" (Mac TTS, speaker) | FAIL (server): call `vs_959eIh2Ikoy18F5Gun84Hw` declared `client_tools=device.location.get_current,…`; no `tool_call_requested`; agent error `llm_error` (llm, retryable=false) 29 s after the question. No transcript appeared. | app log 02:08:31–02:09:17 local |
| 2b | App after the server error | FAIL (client): a new voice session `vs_iNC1IWO_GDoloNrur0u52w` was created and DELETEd 2 s later, but the screen stayed on "Reconnecting… waiting for the assistant" with the timer running (47 s+) while no call existed (audio mode NORMAL). Ended by hand. | `voice_stuck_reconnecting.png` |
| — | User's own call just before (02:0x local) | Agent replied with the text "Call the `device.location.get_current` tool to get your current location." instead of calling the tool | seen on screen; not captured (user's conversation) |

Unchanged from 2026-11-23 (`../../2026-11-23/permissions/nubia-NX679J/README.md`).
