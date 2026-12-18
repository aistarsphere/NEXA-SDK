# Android echo cancellation audit (voice calls), 2026-11-23

Trigger: AMEER call `vs_ajKkKhZpKCn4LinSMlvKKw` (app sdk `nexa_flutter`, Xiaomi 25010PN30G, Android 16, route `speaker`). The
assistant's own loudspeaker output was transcribed as user speech and caused `event.interrupted`. In the same call, the app ended
the call (`DELETE /v1/sdk/voice/sessions/{id}`) 0.3 s after a recoverable TTS failure (`event.error {code: pipeline_error,
retryable:false}`). Spec: nexa-integration `docs/team/CONTRACTS_VOICE_STABILITY.md` §2–§4.

Versions (root `pubspec.lock`): `livekit_client 2.13.1`, `flutter_webrtc 1.6.2+hotfix.4`, `audioplayers 6.8.1` /
`audioplayers_android 5.3.0`. Dependency paths below are relative to each package's root in the pub cache.

## 1. Verdict

The capture path is **configured correctly for AEC** on Android, speakerphone included. Every layer asks for voice-communication
processing, and nothing in the SDK or its plugins competes with it. Echo removal on Android depends on the **device's platform
(hardware/HAL) AEC**. *Inferred, not read from source:* with the default `automatic` mode, WebRTC's software AEC is off whenever
the device reports a platform AEC. The resolution lives in LiveKit's WebRTC AAR, which cannot be read here. The inference rests on
the nubia read-back of `platform` and on upstream WebRTC behaviour; the enum also has `softwareAndPlatform`. The Xiaomi
25010PN30G's effective value can only be read on the device. If its platform AEC lets residual echo through at loudspeaker
volume, the server hears the assistant. The code cannot detect this; only a device test can. So the default is **not** changed. A QA-only switch is added to compare
platform and software AEC on the device (§4).

## 2. How capture is configured (file:line)

| Layer | What happens | Where |
|---|---|---|
| SDK capture options | `echoCancellation`, `noiseSuppression`, `autoGainControl`, `highPassFilter`, `typingNoiseDetection` all `true`; `echoCancellationMode` = `automatic` unless the QA define is set (§4). | `packages/nexa_realtime/lib/src/livekit_audio_setup.dart:47` (modes `:29`, `:34`) |
| Used for the room default and for every mic enable | `Room(roomOptions: LiveKitAudioSetup.roomOptions())`; `setMicrophoneEnabled(…, audioCaptureOptions: LiveKitAudioSetup.capture)` | `packages/nexa_realtime/lib/src/livekit_voice_transport.dart:39`, `:142`; `livekit_audio_setup.dart:76` |
| Constraints sent to WebRTC | `googEchoCancellation`/`echoCancellation`/`googNoiseSuppression`/`googAutoGainControl`/`googHighpassFilter` = requested values (no bypass) | `livekit_client-2.13.1/lib/src/track/options.dart:413-445` |
| WebRTC init | The SDK never calls `LiveKitClient.initialize` (grep: no call in `packages/` or `apps/`), so flutter_webrtc initializes lazily with **defaults** on its first method call | `flutter_webrtc-1.6.2+hotfix.4/lib/src/native/utils.dart:27-31`, `:91-97`; `livekit_client-2.13.1/lib/src/livekit.dart:28-33` |
| Audio device module | Defaults: `bypassVoiceProcessing=false`, `androidUseHardwareAudioProcessing=true` → `JavaAudioDeviceModule` with `setUseHardwareAcousticEchoCanceler(true)` and `setUseHardwareNoiseSuppressor(true)` on API ≥ 29, low latency; no `androidAudioConfiguration` → WebRTC's own defaults (`AudioRecord` source `VOICE_COMMUNICATION`, playout `USAGE_VOICE_COMMUNICATION`) | `MethodCallHandlerImpl.java:479-487`, `:300-312`, `:275-293`, `:366-369`, `:373-377` |
| Software vs platform AEC | Per component the mode is `auto`/`platform`/`software`; the SDK's default is `automatic`. Resolution is inside LiveKit's WebRTC Android AAR (binary, not readable here). Effective value read back via `getAudioProcessingState` | `livekit_client-2.13.1/lib/src/track/options.dart:249-257`, `:388`; `android/…/LiveKitPlugin.kt:335-358`, `:370-416` |
| Effective value reported by the SDK | `aec`/`ns`/`agc` = `…effective.value` (`platform`, `software`, `softwareAndPlatform`, `disabled`, `unknown`) | `packages/nexa_realtime/lib/src/call_audio.dart:457-466` |
| Audio mode / attributes / focus | LiveKit owns the Android session (flutter_webrtc's own audio management is disabled at registration). Defaults: `MODE_IN_COMMUNICATION`, `STREAM_VOICE_CALL`, `USAGE_VOICE_COMMUNICATION`, `CONTENT_TYPE_SPEECH`, focus `GAIN`; started on `Room.connect`, stopped on disconnect/failed connect | `livekit_client-2.13.1/android/…/LiveKitPlugin.kt:65`; `LKAudioSwitchManager.kt:53-63`; `lib/src/core/room.dart:354`, `:397`, `:1121`; `lib/src/track/audio_management.dart` |
| Speaker toggle | `NexaCallAudio` → `AudioManager.setSpeakerOutputPreferred` → `setAndroidSpeakerphoneOn` → LiveKit audioswitch **preferred-device list**. On API 31+ (`CommDeviceAudioSwitch`) routing uses `setCommunicationDevice` inside the communication session; it is not the legacy `setSpeakerphoneOn` in `MODE_NORMAL` | `call_audio.dart:452-455`; `livekit_client-2.13.1/lib/src/audio/audio_manager.dart:303-331`; `LKAudioSwitchManager.kt:154-162`, `:164-185`, `:212-240` |
| Speaker before the room exists | `NexaCallAudio.beginCall` applies the speaker before `transport.connect`. LiveKit only stores the preference while no switch exists (`audioSwitch ?: return`) and applies it at `start()`. Benign | `call_audio.dart:283-289`; controller `nexa_voice_controller.dart:803-805`; `LKAudioSwitchManager.kt:154-162`, `:115-126` |
| Mode repair | After a phone call, `reassertCommunicationMode` puts `MODE_IN_COMMUNICATION` back. It never sets a mode during a normal call | `packages/nexa_realtime/android/src/main/kotlin/com/nexa/realtime/NexaRealtimePlugin.kt:137-143` |
| Observer focus | The plugin takes its own `USAGE_VOICE_COMMUNICATION` focus request, only to observe other apps. It does not change the mode or route | `NexaRealtimePlugin.kt:98-122` |

**Is AEC active during speakerphone playback?** In code, yes. Mode is `in_communication`, both directions use
voice-communication attributes, and AEC is requested. With `automatic` the engine reports `platform`. On-device evidence agrees:
the Xiaomi 2ba15772 (Android 16 / HyperOS 3.0) showed `VOICE_COMMUNICATION`, `client='aec' 'ns'`, `dev='aec' 'ns'` in `dumpsys
audio` (`docs/qa/android-voice-acceptance.md`, update 2026-10-30), and the nubia NX679J reported AEC/NS/AGC =
`platform/platform/software` (`docs/qa/evidence/2026-11-19/voice-audio/nubia-NX679J/README.txt`). So the far-end reference is
the platform AEC's. WebRTC's software AEC is not running on these devices.

## 3. Competing configuration: none found on the call path

* `audioplayers` (the voice-preview tile, `packages/nexa_sdk/lib/src/features/tools/labeeb_audio_player.dart:22-26`, used by
  `labeeb_tool_call_card.dart:658`). Its Android side writes the global `audioManager.mode` / `isSpeakerphoneOn` only when an
  `AudioContext` is set (`audioplayers_android-5.3.0/…/player/WrappedPlayer.kt:159-172`, global `AudioplayersPlugin.kt:69-72`).
  The SDK never sets one (grep: no `setAudioContext`), so the mode is untouched. **Residual risk:** if a user taps Play on a voice
  preview *during* a call, `MediaPlayer` plays with `USAGE_MEDIA`. It also requests `AUDIOFOCUS_GAIN`
  (`AudioContextAndroid.kt:24-32`), which our observer reports as `otherApp` and which turns the mic off. That media stream may
  not be in the platform AEC's echo reference. This is not the AMEER case: the agent's voice is the WebRTC remote track.
* Wake listener / enrollment use `VOICE_RECOGNITION` `AudioRecord`, but yield while the mode is `in_communication`
  (`packages/nexa_assistant/android/src/main/kotlin/com/nexa/assistant/WakeListenerService.kt:274-275`). One capture during
  calls was confirmed on device (2026-10-30).
* There are no other `setMode` / `setSpeakerphoneOn` / `MediaPlayer` / `SoundPool` writers in `packages/` or `apps/`.
* Rejoin: `LiveKitVoiceTransport.connect` tears the old room down first (`livekit_voice_transport.dart:84`). LiveKit stops the
  session (mode restored) and starts it again for the new room. There is a brief non-communication window during a full rejoin
  only.

## 4. Changes made in this branch

1. **No default change to capture.** A QA-only, Android-only compile-time switch selects the AEC implementation for A/B device
   tests: `--dart-define=NEXA_AUDIO_PROCESSING=software` (or `platform`, `off`; since the merge with `main` on 2026-11-28 this
   is the one switch, `NexaAudioProcessingPolicy`; the earlier `NEXA_ANDROID_AEC_MODE` flag is gone). Unset means `automatic`,
   today's behaviour, in every release build. The mode reaches native at capture start. `LocalAudioTrack.startCapture`
   passes `processing.toMap()`, `echoCancellationMode` included, to `startLocalRecording` on Android. In native code that
   becomes `prewarmRecording(options)` (`livekit_client-2.13.1/lib/src/track/local/audio.dart:88-99`,
   `android/…/LiveKitPlugin.kt:260-300`). The read-back (`impl.aec` in the `aec` event, or the debug panel) is how to tell the
   define took effect. The requested mode is reported as `impl.aec_mode` (§5).
   * Risk of `software` on Android: the software AEC runs WebRTC's APM on mobile, and is often weaker than a good platform AEC.
     It can also double-process on devices that apply platform AEC anyway. Validate per device; never ship it blind.
2. **Effective AEC is re-read when it means something.** It used to be read once in `afterConnect`, which runs before the
   microphone track exists, and was never re-read. Now `NexaCallAudio.refreshProcessing()` (`call_audio.dart:324`) runs after the
   mic is enabled and after every route/mode change. The values are sent as the `aec` client event.
3. **Recoverable errors no longer end the call.** Only an agent `error` with `fatal:true` that is neither `recoverable` nor
   `retryable` ends the call (`RealtimeAgentError.endsCall`, `packages/nexa_core/lib/src/transport/realtime_voice_transport.dart:82`;
   controller `nexa_voice_controller.dart:980-1001`). Any other error, including the AMEER `pipeline_error retryable:false`,
   keeps the call and the microphone. It sends no `DELETE`. It sets a passing `NexaVoiceState.agentIssue` (warning banner "Sorry, I
   couldn't answer that. Please say it again.", cleared after 6 s or when the user or the assistant speaks again; never
   `state.error`, so no "Try again") and emits `NexaVoiceAgentIssueOccurred`. User hang-up is unchanged: `DELETE`, then leave
   the room. (Since the merge with `main`, 2026-11-28: the reply in progress is dropped and the call returns to listening, a
   non-retryable error triggers one status `GET`, and three errors in a row with no reply played end the call once.)
   **Difference from the gateway client doc, for the lead to decide:** that doc makes `fatal` the only deciding field
   (`retryable` is a UI hint), so `fatal:true, retryable:true` would end the call there. This SDK keeps the call in that case,
   following the task rule "`recoverable:true` or `retryable:true` must not end the call". It is a one-line change in `endsCall`
   if the lead prefers the doc.

## 5. Client signal `nexa.voice.client_event` (contract §3), as implemented

Shapes follow the gateway team's client doc (nexa-integration `feature/vs-gateway`, `docs/mobile/voice-stability-contract.md`).
The worker side is in progress, uncommitted, in `feature/vs-worker`. It is behind `NEXA_VOICE_CLIENT_EVENT_SIGNAL=1`, and its
validator allow-lists fields (`contracts.py` `validate_client_event`). **NOT VERIFIED end to end.**

* Gating: sent **only** if `agent_ready.capabilities.client_signals.client_event` is present. The value is the RPC method name,
  or `true` for the default `nexa.voice.client_event`. `UNSUPPORTED_METHOD` stops it for the session. Like the other signals,
  the SDK reads the advertisement from `agent_ready` only (not from `session_state` / the `resume` answer).
* Payload `{v:1, type, …, at_ms}`. `at_ms` is client-monotonic milliseconds since the call was created. The payload never
  carries text, audio or identifiers.
  * `playback {state: started|stopped}`. Source: `RemoteAudioTrack.getReceiverStats().totalAudioEnergy` of the agent's track,
    polled every 200 ms (`packages/nexa_realtime/lib/src/playback_monitor.dart`, wired in `livekit_voice_transport.dart`
    `_startPlayback`). WebRTC accumulates this energy as decoded audio is pulled for playout, so it follows what the device
    renders, at 200 ms resolution, plus the output device's own buffer. It is neither track subscription nor the SFU's
    active-speaker level. `getReceiverStats()` fills `totalAudioEnergy` from the `inbound-rtp` report
    (`livekit_client-2.13.1/lib/src/track/remote/audio.dart:106-133`). `stopped` waits `NexaVoiceOptions.playbackStopHangover`
    (400 ms) so word gaps do not flap it. It is kept short because the worker's half-duplex gate reopens listening only after
    `stopped` plus its own tail.
    Unsubscribing the track stops it at once. `tts_req` is omitted (the agent supplies none today).
  * `route {route: speaker|earpiece|bluetooth|headset}`. Wired and USB map to `headset`; an unknown route is not sent. Sent at
    call start and on every route change.
  * `aec {aec:{requested, effective}, ns:{…}, agc:{…}, impl:{aec, ns, agc, aec_mode}}`. `effective` is `true` for `platform` /
    `software` / `softwareAndPlatform`, `false` for `disabled`, and `null` when the engine cannot tell (never guessed). `impl`
    carries the engine's own strings and the requested AEC mode. **Today's worker validator drops `impl`**: ask the worker team
    to keep it, since platform-vs-software is the key echo fact. Sent at call start, after the mic is enabled, and after route
    changes.
  * `net`: `{state: connected}` once per `agent_ready`. No RPC can reach the agent while the link is down. So after an engine
    reconnect or a full rejoin, the SDK sends the last down transition (`reconnecting` or `disconnected`) with the `at_ms` it
    happened at, then `{state: reconnected, down_ms}`. Today's worker validator drops `down_ms`; the two `at_ms` values carry
    the outage.
* Rate limit: one request in flight, 600 ms apart (≤ 1 per type per 250 ms). The newest value is kept per type, so a burst of one
  type never drops another. `playback` goes first. A value equal to the last one sent (ignoring `at_ms`) is dropped. One retry on
  failure, none for the best-effort down transition.

## 6. What only a real device can verify

Run these on the Xiaomi 25010PN30G (Android 16) first, then the nubia, on the loudspeaker at 70 % and 100 % volume. The user
stays silent while the assistant speaks for 30 s or more (test sheet T1).

1. `adb shell dumpsys audio`: one `VOICE_COMMUNICATION` capture by the app, effects `aec`/`ns` present, mode
   `IN_COMMUNICATION`, communication device `BUILTIN_SPEAKER`.
2. The call-audio panel or the `aec` client event shows `effective` for AEC/NS/AGC after the mic is on (expected
   `platform/platform/software`).
3. Echo A/B: the same script with a default build, then with `--dart-define=NEXA_AUDIO_PROCESSING=software`, then with
   `=platform`. Record the worker's `vad.start` / `interrupt.candidate` / `event.interrupted` counts and empty-transcript
   segments per minute, plus whether near-end speech still interrupts quickly. Decide the default per device only from this data.
4. Whether the platform AEC reference includes the WebRTC playout stream at full volume on the Xiaomi (residual echo level).
   This can only be heard or measured on the device.
5. The `playback` timing against the worker's `agent.audio.published` / `agent.speaking`, and against the audible output (a
   recording of the speaker), to confirm `getReceiverStats().totalAudioEnergy` advances on Android during playout. Check also
   that a 200 ms `getStats` poll costs no noticeable CPU or battery. The half-duplex tail (`NEXA_VOICE_HALF_DUPLEX_TAIL_MS`,
   400 ms) should cover the device buffer.
6. A recoverable TTS failure in a live call (e.g. a QA profile with an exhausted TTS key): the call stays up, the warning banner
   shows and clears, the next turn works, and hang-up still sends `DELETE`.
7. A voice-preview tap during a call (the audioplayers path in §3): focus and echo behaviour.
