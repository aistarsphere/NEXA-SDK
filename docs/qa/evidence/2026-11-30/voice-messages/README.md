# Voice messages — device check (2026-11-30)

Nubia NX679J, AMEER, QA build of `feature/dynamic-interactions` at `37e4231` (rows 1–9) and `a097c31` (rows 10–11).

**Engine status (live):** the app requests `voiceMessages`; the production gateway does NOT grant it
(`session.started … not_granted: richResults,liveVoice,voiceMessages`) — the switch `NEXA_CHAT_VOICE_MESSAGES` is off.
**No live end-to-end voice message was sent or processed.** Rows 2–9 use the developer-only STUB preview
(Settings → Voice messages preview (dev)): recording and playback are real on the device; upload, acceptance,
transcript, failures and the agent reply are simulated locally and never reach a server.

| # | Check | Result | Evidence |
|---|---|---|---|
| 1 | Live AMEER chat, capability not granted: composer unchanged (no mic) | PASS (live) | `01-live-not-granted-composer-unchanged.jpg` |
| 2 | Empty field → mic is the primary action | PASS (stub) | `02-stub-preview-mic-in-empty-field.jpg` |
| 3 | Tap to record: 🗑 · ● timer + live level waveform (real mic) · ■ · ↑ | PASS (stub, real recording) | `03-recording-tap-mode-real-mic.jpg` |
| 4 | ■ → preview: ▶, waveform from the take's peaks, duration, 🗑, ↑ | PASS (stub, real recording) | `04-preview-real-peaks.jpg` |
| 5 | Send → user bubble with upload ring + ✕ and "يرفع 75%" | PASS (stub) | `05-uploading-ring-stub.jpg` |
| 6 | Sent ✓, "عرض النص" toggle, (stub) agent reply in the same conversation | PASS (stub) | `06-sent-bubble-stub-reply.jpg` |
| 7 | Playback of the real recording: ❚❚, played bars advance, elapsed 0:02, speed chip 1× | PASS (real audio) | `07-playing-real-audio-speed-chip.jpg` |
| 8 | Transcript inside the same bubble ("النص · تحويل تلقائي", copy) while audio keeps playing | PASS (stub transcript) | `08-transcript-in-bubble-audio-kept.jpg` |
| 9 | Transcription failed: audio kept and playable, "تعذّر النص · إعادة" | PASS (stub) — low-contrast error tint found here, fixed in `a097c31` | `09-transcription-failed-retry-stub.jpg` |
| 10 | After the fix: readable error tone + ↻ icon | PASS (stub) | `10-transcription-failed-readable-after-fix.jpg` |
| 11 | Retry → same recording resent (no re-upload) → transcribed + reply | PASS (stub) | `11-retry-same-asset-transcribed-stub.jpg` |
| — | Hold mode / slide-to-cancel / lock, near-limit auto-stop, permission-denied banner, offline queue, deleted audio, history restore | NOT TESTED on device (unit/widget-tested) |
| — | Live end-to-end (gateway upload, `user_message_transcribed`, agent reply from the transcript, history playback) | BLOCKED: capability not granted by the server |
