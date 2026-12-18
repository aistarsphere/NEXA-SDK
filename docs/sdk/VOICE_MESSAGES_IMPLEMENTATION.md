# Voice messages: SDK implementation (branch `di/voice-messages`)

Sources, in order of authority:

1. Engine guide `docs/handoff/voice-messages-engine.md` (NEXA-Backend `docs/sdk/VOICE-MESSAGES.md` @ `4344ccc`):
   wire fields, formats, limits, errors, history, playback.
2. Design handoff "Star Sphere SDK — Voice Messages" (canvas page 7, boards 01-10). Where its illustrative API (§6)
   differs from the Engine guide, the Engine guide wins.

## Engine integration status

| Item | State |
|---|---|
| Capability | `NexaCapability.voiceMessages` (wire `voiceMessages`) is requested only when the host adds it to `StarSphereConfig.requestedCapabilities` (the AMEER app does). The default request list is unchanged. |
| Gate | The microphone shows only when the host set `client.voiceMessages`, the session's `granted_capabilities` contain `voiceMessages`, and the chat belongs to a server conversation. Otherwise the composer is exactly the text composer (`NexaComposer.voiceMessage == null`). |
| Server switch | `NEXA_CHAT_VOICE_MESSAGES` (gateway) is **off by default**; while off, `voiceMessages` is never granted and nothing changes in the app. No server flag was enabled for this work. |
| Upload | `POST /v1/sdk/conversations/{id}/assets`, `Content-Type: audio/wav`, raw WAV bytes, `X-Nexa-Filename: voice-message.wav`, with send progress and cancel (`StarSphereSdkClient.uploadVoice`). Needs scope `assets:write`. |
| Send | `POST /v1/sdk/sessions/{id}/messages`, `Idempotency-Key` = `client_message_id`, body `{"client_message_id","text":"","voice_asset_id","language_tag"}`. |
| Events | `user_message_accepted.voice_message` (bubble "transcribing"), `user_message_transcribed` (text + part), `message_failed` with `voice_transcription_failed` (respects `retryable`) / `voice_transcript_empty`. Both voice members are parsed tolerantly: a malformed `voice_message` is dropped without losing the acceptance; an unknown `status` is `pending`; an old gateway's acceptance without the member still settles the bubble. |
| Synchronous refusals | 403 `capability_not_granted`, 404 `asset_not_found` (retry re-uploads the local file), 413 `voice_message_too_long` / `voice_message_too_large`, 415 `voice_format_unsupported`, 422 `voice_asset_not_audio` / `validation_failed` / `conversation_required`: shown on the bubble; 413/415/422/403 are not retryable. |
| Retries | Upload failed → upload again, then send under the original key. Send failed with an unknown outcome → same key, same body (safe replay). Transcript failed (when `retryable`) or empty transcript → the SAME `voice_asset_id` under a NEW idempotency key; the bubble keeps its place (`ConversationReducer.rekeyVoiceMessage`). No STT endpoint, no re-upload. |
| History | `parts[type=voice_message]` → voice bubble (also without a transcript). `deleted_asset` carries no kind, so it is shown as "audio unavailable" only for messages this device knows as voice messages (`StarSphereVoiceNotes`); otherwise the row is the transcript text as before. |
| Playback | `GET /v1/sdk/assets/{id}/content` with the SDK's authorized Dio, written to a private temp file (deleted on dispose and on sign-out). Recordings sent from this device play from their local file. No URL, token or audio is logged. |

### Assumption to verify against a live gateway

`message_failed` for a voice transcript: the Engine guide says "the reply ends with the normal `message_failed`", which in
the backend snapshot available here names the **reply's** `message_id`. The reducer accepts either: the user message's
id, the reply's id (then its `in_reply_to`), or, failing both, the newest voice message still waiting for its
transcript. An empty reply placeholder is removed (the voice bubble shows the failure); a reply that already had content
keeps its error row. Tests cover both shapes (`star_sphere_core/test/conversation/voice_message_test.dart`).

## Implemented

* **Core** (`star_sphere_core`): `VoiceMessagePart` on `ChatMessage.voice` (wire part + local recording: `localId`,
  `localPath`, `peaks`, upload phase / progress), `ChatMessage.inReplyTo`, `UserMessageTranscribedEvent`,
  `UserMessageAcceptedEvent.voiceMessage`, reducer mapping (accepted / transcribed / failed / merge / session end keeps
  a local recording retryable), `OutgoingMessage.voiceAssetId`, WAV helpers (`WavInfo` walks RIFF chunks — iOS puts
  chunks before `data`; `VoiceWav.validate/truncate/peaks/resample`; `VoiceRecordingLimits` 60 s / 10 MB / min 1 s).
* **SDK** (`star_sphere_sdk`): `ChatBloc` voice events (send, retry, discard, upload progress / finished / resumed),
  client-side format and limit checks before any upload, upload outside the event queue, "waiting for the network"
  (only the user's own pending send resumes automatically, with back-off, at most 5 attempts), error codes kept;
  `StarSphereVoiceRecorderPort` (`record` plugin, WAV 16 kHz mono, trim to the limit, 30 peaks, drafts per
  conversation in the SDK temp dir); `StarSphereVoicePlaybackController` (one player per chat, download, 404 →
  unavailable, 1× / 1.5× / 2× remembered, pause on app hide / OS interruption / a call / a new recording);
  `StarSphereVoiceNotes`; `StarSphereVoiceMessageOptions`; chat-view wiring (bubble rows, cancel upload → back to the
  preview, delete unsent, a call stops a recording into its preview); `starSphereErrorText` knows the voice codes.
* **UI** (`star_sphere_ui`): `NexaComposer.voiceMessage` (empty field → mic, text → send; tap records; hold mode with
  slide-to-cancel past 40 % and slide-up 60 px lock; recorder bar 🗑 · ● timer 15/700 tabular + live level waveform ·
  ■ · ↑; preview bar ▶ / scrub · 🗑 with 2 s undo · ↑; too-short hint; last-10-s banner and auto-stop into preview;
  microphone-blocked banner with Settings; disabled "المايك مشغول بالمكالمة" during a call);
  `NexaVoiceRecorderController`; `NexaVoiceWaveform`; `NexaVoiceMessageBubble` (+ transcript panel);
  `NexaVoicePlayback` interface; `NexaVoiceMessageStyle` (`voiceBubbleWidth` 280, `waveformBars` 30,
  `recordColor` #D93A2F, `maxVoiceDuration` 60 s, `maxVoiceBytes`, `warnBefore`); 47 strings in en + ar.
* **AMEER app**: requests `voiceMessages`, sets `client.voiceMessages` (Settings opener), iOS microphone string updated
  (Android `RECORD_AUDIO` was already declared). Developer-only "Voice messages preview (dev)" (Settings → developer
  section, `ExampleConfig.devTools` builds only): real recorder / reducer / bubbles / player on a clearly labelled STUB
  platform (scenarios: transcribed, STT failed with retry, STT unavailable, empty transcript, audio deleted, upload
  fails, offline then online). No route to any server.

## Design fidelity

Matches the boards for: composer states (page 07), lifecycle states (page 08: uploading ring with ✕, upload failed ↻
with "tap to retry" and long-press delete, waiting for network, transcribing spinner / skeleton, completed collapsed,
long transcript clamp + "عرض الكل" + copy, audio unavailable, transcription failed "تعذّر النص · إعادة", playing with
speed chip and elapsed time, mixed text / voice timeline), tokens (play 40, recorder buttons 44, send 48, chip 26 h,
bubble 280 / 84 %, radius 20 + 6 px tail, padding 8/10/6/8, 30 bars × 3 px, 2 px gap, radius 2, played accent /
unplayed 32 %), motion (morph 200 ms, status cross-fade 150 ms, transcript height 200 ms + text fade, bubble enter
280 ms emphasized-decelerate, reduced motion → 120 ms fades, haptics on start / send / cancel), accessibility (bubble
group "رسالة صوتية، المدة m:ss", تشغيل / إيقاف مؤقت, position announced on pause, toggle exposes expanded, recording
status announced every 5 s, ≥ 44 px targets, tap alternative to hold, 16 bars at large text, wrapping meta row, media
row LTR in RTL).

Gaps / deviations:

* **Tint**: the bubble uses the theme's `userBubble` (solid primary in Mocha), like typed messages; the accent (▶ and
  played bars) is therefore the bubble's ink (`NexaVoiceMessageStyle.accent` overrides it). The boards show a light
  `accentSoft` tint with a dark accent.
* **FLIP**: the bubble enters with a 280 ms fade + rise, not a true FLIP from the composer's position.
* **Field ↔ recorder morph**: a 200 ms cross-fade (no width-preserving size morph, which would clip the lock above the
  microphone).
* **Screen kept awake while recording**: not implemented (no keep-screen-on helper in the workspace — searched Dart,
  Kotlin, Swift for wakelock / FLAG_KEEP_SCREEN_ON / isIdleTimerDisabled; not worth a new dependency). A hands-free
  recording longer than the screen timeout may be cut by the OS.
* **Playback progress** follows the plugin's position events (~200 ms), not per-frame interpolation.
* **Audio focus**: the SDK sets no global audio context (the live call's LiveKit session shares it); an OS pause of the
  player is reflected, an Android focus-loss pause depends on the plugin defaults. Verify on device.
* **Digits**: times use Western digits in both languages (the boards show Arabic-Indic in AR).
* **Lock affordance**: shown above the held microphone; it is reached by sliding up (the visual is outside the hit area,
  tap mode is the hands-free alternative). A cancelled hold gesture (system gesture, permission dialog) falls back to
  the locked tap-mode bar; it never sends or discards on a guess.
* **Waiting for the network** is entered when the upload fails with a network error; it is not driven by a
  connectivity listener.
* **Draft storage** lives in the SDK temporary directory (the OS may clear it; sign-out deletes it).
* **Local retention**: sent recordings and `voice/notes.json` (peaks, durations, file paths per message id) stay in
  the SDK temporary directory until sign-out (or the OS clears it); deleting a conversation or "clear cache" does not
  remove them yet.
* **Transcript retry after a reload**: the retry needs the recording's local id, so a failed transcript loaded from
  history (another session / device) shows the failure without "إعادة".
* **Server history after a transcript retry**: the platform keeps the failed message (part `status: failed`) and adds
  the retried one; after a reload both appear. The live chat shows one bubble.
* **Offline at send time**: the composer is disabled while the chat is disconnected, so a take stays in the preview
  (never dropped; ↑ disabled). "بانتظار الاتصال" appears only when the upload itself fails with a network error.
* **No transcript**: when the reply ends (stop, another failure, session end) or a stored turn is still `pending`, the
  bubble stops showing "transcribing" (client code `voice_not_transcribed`); a late transcript still lands.

## How to verify

* Tests: `star_sphere_core/test/conversation/voice_message_test.dart` (events, reducer, history parts, WAV),
  `star_sphere_ui/test/components/voice_message_test.dart` (recorder state machine: tap / hold / cancel threshold /
  lock / too short / near-limit auto-stop / undo / drafts; composer gating; bubble play / seek / speed / transcript /
  clamp / a11y / RTL media row / large text / all states), `star_sphere_sdk/test/features/voice_message_bloc_test.dart`
  (request shapes: `audio/wav`, empty text, `voice_asset_id`, `Idempotency-Key`; every retry path; refusals; limits;
  waiting for network; cancel), `chat_voice_message_view_test.dart` (mic hidden when not granted / not opted in),
  `voice_playback_test.dart`, `apps/ameer-assistance-app/test/voice_messages_preview_test.dart`.
* Device without the server: a devTools build → Settings → "Voice messages preview (dev)"; pick a scenario, record
  (tap or hold), play / seek / change speed, open the transcript.
* Device with the server: needs `NEXA_CHAT_VOICE_MESSAGES` on at the gateway and a token with `assets:write`; then the
  AMEER chat shows the microphone in the empty composer. Diagnostics (`chat.voice_send`, `chat.voice_failed`,
  `chat.voice_waiting_network`, `chat.voice_transcript_retry`, `chat.voice_discarded`) carry ids, sizes and codes only.
