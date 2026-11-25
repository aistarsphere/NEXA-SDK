# Voice call error handling: recoverable errors no longer hang up (2026-11-25)

## Root cause

The backend reports a failed reply with the voice event `error{code, component, retryable}`.
Its contract (`NEXA-Backend docs/voice/event-contract.md` §3) says this event is **non-terminal**:
the agent drops the reply, goes back to listening and keeps the session. Only `session_ended`,
a lost room or the server's status (`GET /v1/sdk/voice/sessions/{id}`) end a call.

The client treated `error` with `retryable=false` as fatal. `NexaVoiceController` called `_fail`,
which sends DELETE and leaves the room. The backend fills `retryable` from the LiveKit agents
framework's `recoverable` flag (`src/nexa_voice/controller.py` `_on_error`). That flag means
"the framework retries this request itself", not "the call is over". An OpenRouter 429 arrives
as `llm_error` with `retryable=false`, so the phone hung up about 0.3 s later.

Field evidence (Nubia, 2026-11-24 02:09 local): `voice agent error llm_error (llm) retryable=false`,
then DELETE of `vs_959eIh2Ikoy18F5Gun84Hw`.

The app was not on an older SDK. The repo is a pub workspace, so the app always builds the local
`nexa_sdk` (0.1.0). The commits named in the request, `72f7b71` and `7084123`, are not in this
repo, its origin, NEXA-Backend or any local clone, so they could not be integrated.

## Second defect: stuck on "Reconnecting…"

On the phone, a second call screen started a new call about 80 ms after the failure, while the
old DELETE was still in flight. It was started from the app layer (an assistant voice request);
the SDK's own UI does not restart calls (checked with a widget probe). Then:

1. LiveKit delivered the old room's `disconnected: client` after the DELETE returned.
2. The controller took that echo of its own disconnect for a lost connection, so the new call
   went from `connecting` to `reconnecting`.
3. `_recover` had no session yet and returned.
4. The new grant arrived, the call was no longer `connecting`, so the grant was deleted, and the
   screen stayed on "Reconnecting…" with no call behind it.

## Behaviour now

| Event | Behaviour |
|---|---|
| `error` (any `retryable`) | The reply in progress is dropped (`VoiceTurnFailed` → `listening`; playback stops if it was speaking). The call, the room and the microphone stay on. `state.agentIssue` is set and `NexaVoiceAgentIssueOccurred` is emitted; the voice view shows "Sorry, I couldn't answer that. Please say it again." until the user speaks or a reply plays. `state.error` stays null: the call has not failed. |
| `error` with `retryable=false` | As above, plus one `GET` of the session status. If the server says ended, the call ends with the server's reason. |
| 3 `error`s in a row with no reply played in between | The call ends once as failed (`ServerException(code)`), with no restart loop. The count resets when a reply plays. |
| `session_ended(reason)` | Terminal, with that reason. The token is never refreshed (contract §7). |
| Transport failure (`RealtimeFailed`, e.g. authentication) | Terminal, one DELETE. |
| Room lost (not by us) | Reconnect window, as before. |
| `disconnected: client` (echo of our own disconnect) | Ignored. |
| `start()` while the previous call is closing | Waits for the old DELETE and room leave, then creates the new session. |
| `reconnecting` with no session to rejoin | Goes to `disconnected` (retry offered), never left hanging. |
| Late events of a reply that already ended or was interrupted (same `turn_id`) | `assistant_thinking`, `assistant_audio_started`, `assistant_text`, `model_busy` and `model_available` are dropped (`voice.stale_turn_event`). |

## Not implemented (contract does not provide it)

- **Phone-side playback started/stopped events.** LiveKit plays the agent's track; the client has
  only `assistant_audio_started` (the backend began sending audio), which does not prove the phone
  played it.
- **Response ids on playback.** The contract has `turn_id` and `cancel_id` only.

Both need a backend contract change, or native playout statistics on Android and iOS.

## Tests

- `packages/nexa_sdk/test/features/voice_controller_test.dart`, group "agent errors keep the call":
  - LLM 429 not retried by the agent (`llm_error`, `retryable=false`);
  - TTS failure while speaking;
  - provider timeout (`pipeline_error`);
  - an error while muted;
  - the server says the call ended after an error;
  - rapid consecutive errors;
  - fatal authentication failure;
  - `session_ended(revoked)`;
  - a new call started while the failed one is still closing.

  Six of these failed on the old controller; the race test failed with "phase listening (now connecting)".
- `packages/nexa_core/test/voice/voice_session_machine_test.dart`: `VoiceTurnFailed` transitions.
- `packages/nexa_core/test/voice/voice_event_pipeline_test.dart`: late events of an interrupted or
  failed reply are dropped.
- `packages/nexa_sdk/test/features/voice_view_test.dart`: the note is shown, the call stays, and the
  note clears when the user speaks.
- Unchanged and still passing: reconnect and resume, interruption, mute, normal hang-up.

AEC and audio processing are unchanged.

## Device and platform validation

- **Android (Nubia NX679J, debug build of `4b6cffb`, production gateway, 2026-11-25 15:05–15:08 UTC): BLOCKED.**
  - All 3 call attempts were refused at creation with `503`: "No voice capacity or agent is available right now".
  - The app showed "Voice isn't available right now. Try again shortly", the call screen stayed usable and no session was left open.
  - The recoverable-error path still needs one live call in which an `llm_error` occurs and the next spoken turn is answered on the same `vs_` id.
  - A second POST at 18:05:58 local, about 10 s after the first refusal, was not started by a tap. It came from the app layer (assistant voice request); the source is not pinned.
- **iOS:** compiles (`flutter build ios --no-codesign --debug`). Not run on a device.
- **AEC:** unchanged (automatic).
