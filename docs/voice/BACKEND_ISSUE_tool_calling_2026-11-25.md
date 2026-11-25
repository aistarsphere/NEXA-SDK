# Backend issue: device tools are never called (location), in voice and text chat (2026-11-25)

The mobile app declares its device tools correctly, and runs them correctly when they are called.
The server's model either cannot call tools (text chat) or does not call them (voice).
The fix is on the backend, which the mobile team must not change (AI models, activation settings,
company configuration).

## Evidence (Nubia NX679J, production gateway, no message text or coordinates recorded)

| When (local) | Path | What the app sent | What happened |
|---|---|---|---|
| 2026-11-25 18:41–18:45 | Voice `vs_CafZhl5hhao6eQgwTZDz6g` | Create response: `tools=true client_tools=device.location.get_current,maps.open_directions,device.camera.capture,device.photo.pick,device.file.pick,browser.open` | User: "I want the nearest restaurant". Agent: asked the user to share their location in words. **No `tool_call_requested` event in the whole call.** The call ended normally. |
| 2026-11-24 02:0x | Voice (owner's call) | Same declaration | The agent replied with the text "Call the `device.location.get_current` tool to get your current location." It wrote the tool call as text instead of calling it. |
| 2026-11-24 02:08–02:09 | Voice `vs_959eIh2Ikoy18F5Gun84Hw` | Same declaration | No tool call; agent `error llm_error (llm) retryable=false` 29 s after the question. |
| 2026-11-24 02:07 | Text chat `ses_FpzbLjS289FsR_HQl3fIaA` | "What are the nearest restaurants to me?" | `message_failed` `tool_inference_unsupported` (retryable=false). Every text message fails this way. |
| 2026-11-23 | Voice | Same declaration | When told "use my device location", the agent did call the tool. The app showed the approval, then the Android dialog, and sent the result in 4.2 s (`succeeded`). The client path works. |

## Where to look (NEXA-Backend, `feature/isolation` @ `e9dc908`)

1. **Text chat:** `tool_runtime._decision_error` maps a 422 rejection of the tool-decision request
   by the GPU Manager to `tool_inference_unsupported`. The model configured for this application's
   chat profile rejects the tool request shape. Either use a tool-capable model for the chat
   profile or turn on native tool calling (`llm_native_tools`, commit `13f80ec`).
2. **Voice:**
   - Check that the declared client tools reach the voice LLM as callable tools
     (`voice_tools.plan`; hybrid path at `voice.py` ~line 481; flags `NEXA_VOICE_REALTIME_TOOLS`,
     `llm_native_tools`, `llm_stream_voice`).
   - The agent behaves as if the tools are only described in the prompt: it asks in words, or it
     writes the tool's name as text.
   - The system prompt should tell the model to call `device.location.get_current` rather than ask
     the user for coordinates.
3. **Voice after a failed model call:** `llm_error` with `retryable=false` (e.g. an OpenRouter 429).
   The mobile app now keeps the call in that case (commit `4b6cffb`). The model call still fails,
   and the backend should retry or fall back.
4. **Capacity:** on 2026-11-25 between 18:05 and 18:08 local, 3 call attempts were refused with
   `503` "no voice agent accepted the call".

## Not app defects (checked)

- The app declares the tools on every call, and the server accepts them (create response above).
- The approval card, the Android permission dialog, the location result and the time limit were
  verified on 2026-11-23 (`docs/qa/evidence/2026-11-23/permissions/nubia-NX679J/README.md`).
