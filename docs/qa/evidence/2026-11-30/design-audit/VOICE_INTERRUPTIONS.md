# Voice call 12:37–12:41 (2026-11-30): replies cut short — evidence and ownership

Call `vs_2zrvt52CtubvIxahy2XToQ`, Nubia NX679J (Android 13), AMEER build `a6b731f`. Source: the app's own
diagnostics (`[nexa diag]` logcat lines; no audio, no text, no tokens). Nothing in the voice path was changed in this
session (`git diff 18cfc61 -- packages/star_sphere_realtime packages/star_sphere_sdk/lib/src/features/voice/nexa_voice_controller.dart`
is empty).

## What happened
11 assistant turns: 4 completed, 7 ended `interrupted`.
* 4 interrupted **while speaking** (turns 3, 5, 9, 11), 0.8–8.5 s after `assistant_audio_started`, by the platform's
  `user_speech_started` for the next turn.
* 3 interrupted **while thinking** (turns 2, 8, 10; `audio_started: false`) by new user speech.
* Turn 10 shows six `user_speech_started/ended` pairs in 15 s (12:41:12–:27): fragmented speech or room sound.
* The "thinking" label was accurate throughout: every spoken turn had `assistant_audio_started` and the label switched
  to speaking within 1 ms. The 15 s "thinking" at 12:38:40–:55 was the model + TTS after the tools finished
  (an AMEER `food.menu` call failed once at 12:38:37 and was retried).

## Flutter-owned audio evidence
Audio path: route `speaker`, mode `in_communication`, source `voice_communication`, device effects `aec,ns`; WebRTC
APM: `aec: platform`, `ns: platform`, **`agc: software`**, `hpf: software` (automatic choice, no device rule).

Microphone level (`mic_dbfs`, 1 s stats) by call phase:

| Phase / speakers | samples | mic median | mic p90 |
|---|---|---|---|
| assistant speaking, user not detected locally | 53 | −39.0 dBFS | −24.0 dBFS |
| assistant speaking, no active speaker flags | 19 | −43.1 | −25.5 |
| listening (nobody speaking) | 14 | −42.8 | −23.3 |
| thinking | 74 | −66.2 | −30.7 |
| user speaking (detected locally) | 18 | −12.1 | −7.6 |

Reading: while the assistant plays on the loudspeaker the uplink carries energy at about −39 dBFS (p90 −24 dBFS),
close to the "listening" level (−43) and well above the quiet "thinking" level (−66). Its loud tail reaches the level
of quieter user speech. Twice (12:41:11, 12:41:43) the platform reported `user_speech_started` while the phone's own
active-speaker flag for the local user was still false. Both observations fit residual echo and/or room sound passing
the platform AEC with the loudspeaker on; software AGC after the platform AEC can raise that residue. **Not proven**:
there is no reference recording, and the room was not quiet.

No Flutter defect found in capture, playback or interruption handling. The client only reflects
`user_speech_started` / `interrupted` from the agent; it does not decide barge-in. No change made. Suggested next
check (no code): repeat the same call on the earpiece or a headset in a quiet room. If the replies then finish,
the cause is speaker echo. An A/B of APM `agc` (software vs off) on this device can be done later with the existing
AEC lab tooling, but only as a measured experiment, not as a device rule.

## Other items
* `response_id`: no Flutter code reads or writes it (`grep -rn response_id packages --include='*.dart'` → none); nothing
  touched.
* LiveKit `ROOM_DELETED` on hang-up: handled generically by `RoomDisconnectedEvent` in
  `star_sphere_realtime/lib/src/livekit_voice_transport.dart` (recorded with `own_teardown`). This call ended
  `voice.ended {reason: user, rejected_events: 0}`. Unchanged.
* Missing `assistant_audio_started` after an interrupted turn (10:13 call): platform event issue (Star Sphere agent).
  No timer-based fallback added, as requested.

## Owners
| Item | Owner |
|---|---|
| Barge-in sensitivity: short or low-energy sounds stop a reply; fragmented VAD turns | Star Sphere agent (server VAD / barge-in policy) |
| Missing `assistant_audio_started` for a reply after an interrupted turn | Star Sphere agent |
| 15 s between tool completion and speech | Star Sphere agent / model + TTS latency |
| `food.menu` failed once (`tc_ZIlLdTbFa-NVflEx757elw`, 12:38:37) | AMEER Backend |
| Loudspeaker echo residue / AGC choice on Nubia | Flutter (investigation only; needs a measured A/B, no change made) |
