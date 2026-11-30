> Provenance: verbatim copy of NEXA-Backend `docs/sdk/VOICE-MESSAGES.md` at commit `4344ccc` (copied 2026-11-30 for the Star Sphere Flutter SDK voice-messages work). Authoritative for wire fields, formats, limits, errors, history and playback; do not edit here — update from the backend.

# Voice messages in text chat - for the SDK client

Feature `chat.voice_messages` (contract `labeeb.sdk/1`, additive; decision D241). A user records a short voice note
("push to talk") inside a text chat. The platform transcribes it and answers it exactly like a typed message: same
agent, tools, context, quotas and conversation history, and live voice calls on the same conversation see it as text.

## Availability

- The deployment switch `NEXA_CHAT_VOICE_MESSAGES` (gateway) is **off by default**. While it is off nothing changes:
  `voiceMessages` is never granted and `voice_asset_id` is ignored.
- Ask for the capability when you create the chat session:
  `requested_capabilities: ["textChat", "voiceMessages", ...]`. It is granted together with `textChat` while the
  switch is on. Show the microphone button only when `granted_capabilities` contains `voiceMessages`.
- The session must belong to a conversation (`conversation_id`), because the recording is a conversation asset.
- Uploading needs the token scope `assets:write` (as for any attachment).

## Recording format and limits

| | |
|---|---|
| Format | WAV (RIFF), 16-bit PCM, mono (stereo accepted), 8-48 kHz. 16 kHz mono is recommended (about 32 KB per second). |
| Length | at most 60 s (deployment setting `NEXA_CHAT_VOICE_MAX_SECONDS`) |
| Size | at most 10 MB (`NEXA_CHAT_VOICE_MAX_BYTES`, and the general asset limit) |
| Per message | one recording; no text and no `ui_event` with it (other `attachments` are allowed) |

m4a/AAC, Opus/Ogg, WebM, MP3 and FLAC are **not** accepted as voice messages: the gateway has no audio decoder and the
platform's speech recognition paths take WAV. Record WAV on the device (for example Flutter `record` with
`AudioEncoder.wav`, 16 kHz, 1 channel).

## 1. Upload the recording

```
POST /v1/sdk/conversations/{conversation_id}/assets
Content-Type: audio/wav
X-Nexa-Filename: note.wav          (optional)
<raw WAV bytes>

201 {"id": "ast_7Qe...", "kind": "audio", "mime": "audio/wav", "size_bytes": 32044, "origin": "upload",
     "filename": "note.wav", "conversation_id": "cnv_...", "message_id": null, "created_at": "..."}
```

## 2. Send it as the message

```
POST /v1/sdk/sessions/{session_id}/messages
Idempotency-Key: cm-42
{"client_message_id": "cm-42", "text": "", "voice_asset_id": "ast_7Qe...", "language_tag": "ar"}

202 (empty body)
```

Same idempotency rule as typed messages: the same key with the same body is a replay (202, nothing re-run); the same
key with another body is `409 idempotency_conflict`.

## 3. Events (SSE or long-poll), in order

```json
{"type": "user_message_accepted", "sequence": 7, "message_id": "msg_U1", "client_message_id": "cm-42",
 "voice_message": {"type": "voice_message", "asset_id": "ast_7Qe...", "mime": "audio/wav",
                   "size_bytes": 32044, "duration_ms": 1000, "status": "pending"}}
{"type": "assistant_message_started", "sequence": 8, "message_id": "msg_A1", "in_reply_to": "msg_U1"}
{"type": "user_message_transcribed", "sequence": 9, "message_id": "msg_U1", "client_message_id": "cm-42",
 "text": "شنو حالة الطقس باچر",
 "voice_message": {"type": "voice_message", "asset_id": "ast_7Qe...", "mime": "audio/wav",
                   "size_bytes": 32044, "duration_ms": 1000, "status": "transcribed",
                   "transcript": "شنو حالة الطقس باچر", "language": "ar"}}
... tool events, if the agent uses tools ...
{"type": "assistant_message_completed", "sequence": 12, "message_id": "msg_A1", "finish_reason": "stop",
 "full_text": "..."}
```

(Envelope fields `event_id`, `session_id`, `occurred_at` omitted.) Show the user's bubble as a voice note with a
"transcribing" state at `user_message_accepted`, then the transcript at `user_message_transcribed`. Old clients
ignore the unknown event and field; they still get the reply.

## 4. Failures

A failed transcription produces **no** `user_message_transcribed` and **no** reply. The reply ends with the normal
`message_failed` (see CHAT-FAILURE-EVENT.md):

| `error.code` | retryable | meaning |
|---|---|---|
| `voice_transcription_failed` | usually yes | Speech recognition failed (provider or model service). `retryable: false` when speech recognition is not available on the platform (no active AI profile/STT model): do not offer a retry. |
| `voice_transcript_empty` | yes | No speech was recognised. Ask the user to record again, or resend. |

Retry = send the SAME `voice_asset_id` again with a NEW `Idempotency-Key` (no re-upload). This is allowed while no
reply to a message carrying that recording has completed; once answered, the recording is single-use like any
attachment (`404 asset_not_found`). The failed user message keeps its audio reference (part `status: failed`,
`error_code`), and the message quota of a failed reply is released as for any failed reply.

Synchronous refusals of `POST /messages` (nothing is accepted):

| HTTP | code | when |
|---|---|---|
| 403 | `capability_not_granted` (`quota_kind: voiceMessages`) | the session was not granted `voiceMessages` |
| 404 | `asset_not_found` | unknown, another user's, another conversation's, or an already answered recording |
| 413 | `voice_message_too_long` / `voice_message_too_large` | over the length / size limit |
| 415 | `voice_format_unsupported` | not 16-bit PCM WAV |
| 422 | `voice_asset_not_audio` | the asset is an image or file |
| 422 | `validation_failed` | text or `ui_event` sent with a voice message; the recording also listed in `attachments` |
| 422 | `conversation_required` | the session has no conversation |

## 5. History

`GET /v1/sdk/conversations/{id}/messages`: the voice message is a normal user message (`channel: "chat"`) whose
`text` is the transcript, so search, titles and context work unchanged:

```json
{"id": "msg_U1", "role": "user", "channel": "chat", "status": "accepted", "text": "شنو حالة الطقس باچر",
 "parts": [
   {"type": "text", "text": "شنو حالة الطقس باچر"},
   {"type": "voice_message", "asset_id": "ast_7Qe...", "mime": "audio/wav", "size_bytes": 32044,
    "duration_ms": 1000, "status": "transcribed", "transcript": "شنو حالة الطقس باچر", "language": "ar"}
 ], ...}
```

Part `status`: `pending` (not transcribed yet, or the turn was cancelled before), `transcribed`, `failed` (with
`error_code`). `language` appears only when speech recognition reported a language tag. An old client that renders
only the `text` part shows the transcript.

## 6. Playing the audio

`GET /v1/sdk/assets/{asset_id}/content` (scope `chat:read`, owner only; `Cache-Control: private, no-store`, always a
download). `GET /v1/sdk/assets/{asset_id}` gives the metadata. `DELETE /v1/sdk/assets/{asset_id}` deletes the
recording; the message keeps its transcript text and the part becomes `{"type": "deleted_asset"}`.

## Privacy and retention

- A voice message is a user-sent asset: stored privately per the asset rules (owner-only access, deleted with the
  conversation, with the asset, or with "delete my data"). It is not a call recording; the call-recording policy and
  its settings (D180-D240) do not apply to it.
- The transcript is stored as the message text. Transcripts are not written to logs. Speech recognition runs with the
  platform's active AI profile (the same STT model and settings a live call uses); the client cannot choose it.
- Speech-recognition usage is recorded per message like other STT usage; the message quota applies as for a typed
  message. As with live-call STT, that usage row carries no token counts, so `GET /conversations/{id}` reports the
  conversation's `usage.status` as `partial` once it contains a voice message (one more `invocations`).
