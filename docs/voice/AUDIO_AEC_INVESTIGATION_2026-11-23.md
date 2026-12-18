# Mobile echo cancellation and noise suppression: investigation (2026-11-23)

> **Update 2026-11-24.** The device measurements are now in
> [`AUDIO_AEC_LAB_2026-11-24.md`](AUDIO_AEC_LAB_2026-11-24.md). They were made with a deterministic lab: a local
> LiveKit server, fixed reference speech, and capture of the phone's outgoing (post-AEC) track. The LLM-driven
> runs of 2026-11-23 (20:53–21:09 UTC) are **invalid** as echo-canceller comparisons; that document lists them.
> The sections below that say "BLOCKED (no device)" are superseded by that document. The architecture audit and the
> code changes below still hold. The decision is now made from measurements: the default stays `automatic` and the
> software-AEC device list stays empty.

Branch `feature/phase5-3b-voice-contract-v1`. Scope: mobile only. The aim is to remove the agent's loudspeaker
echo before it reaches the server's VAD, STT and barge-in, without losing real user barge-in. Noise, routes and
device coverage are included.

**Short version.** No Android phone was connected during this whole session (`adb devices` was empty at every
check, the last one just before this report was written). No iOS device was expected. **No on-device echo number
exists yet, so this report claims none.** The work shipped in this session:

- a selectable echo-canceller path, with a device policy and a safe fallback;
- echo instrumentation based on energy, numbers only;
- a QA echo report;
- a scripted device test, ready to run.

The default behaviour is **unchanged** (the engine's automatic choice). The default stays as it is until a device
measurement justifies a change.

Status labels: PASS / FAIL / BLOCKED / NOT TESTED / NOT IMPLEMENTED.

---

## 1. Actual architecture

### Versions (confirmed from the lockfile, pub cache and Gradle cache)
| Component | Version |
|---|---|
| Flutter / Dart | 3.44.4 / 3.12.2 |
| livekit_client | 2.13.1 |
| flutter_webrtc | 1.6.2+hotfix.4 |
| Native WebRTC (Android AAR and iOS pod) | `io.github.webrtc-sdk:android:150.7871.01` / `WebRTC-SDK 150.7871.01` (LiveKit's fork) |

### Microphone path (Android)
1. **Audio source.** The microphone is opened by `JavaAudioDeviceModule` → `WebRtcAudioRecord`, with
   `AudioRecord` on audio source **VOICE_COMMUNICATION**. This is the builder default, and the field is `final` in
   the AAR. flutter_webrtc only switches to `MIC` with `bypassVoiceProcessing`, which we do not set.
2. **Platform effects.** `WebRtcAudioEffects` attaches `AcousticEchoCanceler` and `NoiseSuppressor` to that
   recorder when the engine resolves the *platform* path.
3. **Software APM.** WebRTC's APM runs next: AEC3, NS, AGC and HPF. Echo cancellation and noise suppression run
   on **one** path, platform or software. The native library contains the strings "Platform echo cancellation
   cannot be combined with software noise suppression" and "Platform automatic gain control requires the shared
   AEC/NS platform path".
4. **To the server.** Opus encoder → LiveKit publisher peer connection.

The audio mode is set by LiveKit's `LKAudioSwitchManager`: `MODE_IN_COMMUNICATION`, stream `VOICE_CALL`, usage
`VOICE_COMMUNICATION`, and LiveKit holds audio focus. Our plugin only reads that state. It also takes an observer
focus request, and re-asserts communication mode after a phone call.

### Agent audio path
LiveKit subscriber → Opus decoder → WebRTC playout through `WebRtcAudioTrack` (usage VOICE_COMMUNICATION) →
loudspeaker or earpiece. This playout is the **only** far-end reference that WebRTC's software AEC sees.

### iOS
- **Session.** LiveKit owns `AVAudioSession`: category `playAndRecord`, mode `videoChat` with the speaker and
  `voiceChat` with the earpiece (`audio_session_policy.dart`).
- **Capture.** WebRTC captures through Apple voice processing (VPIO), the platform AEC/NS/AGC.
- **Mute.** `MicrophoneMuteMode.inputMixer` is set per call (`LiveKitAudioSetup.beginCall`).
- **Not verified.** That VPIO is actually active at runtime on a device is unverified. See section 8.

### Who owns the audio session, and who else touches the microphone
| Owner | What it does | Evidence |
|---|---|---|
| LiveKit | Owns the audio mode, focus and routing during a call | Confirmed: code |
| `NexaRealtimePlugin` | Reads state; one repair (re-assert `MODE_IN_COMMUNICATION` after a phone call) | Confirmed: code |
| `WakeListenerService` (nexa_assistant) | Records with `VOICE_RECOGNITION`. Releases the microphone while it is paused, or while the mode is `IN_CALL` / `IN_COMMUNICATION` (checked in its loop) | Confirmed: code. Runtime release is now observable as `capture.recorders` / `sources` |
| `VoiceSetup` / voice-print recorder (nexa_assistant) | `VOICE_RECOGNITION` recorders. Pauses the wake listener ("enrollment"); not used during calls | Confirmed: code |
| `record` plugin (nexa_device `PluginMicrophoneRecorder`) | Separate recorder with `echoCancel` / `noiseSuppress`; not used during calls | Confirmed: code |
| `audioplayers` (`LabeebAudioAssetTile`, voice-profile previews) | Plays **outside** WebRTC. If played during a call, it is **not** in the software-AEC reference | Hypothesis: risk, see section 2 |

### What is active at runtime versus requested
The only runtime source of truth is LiveKit's experimental `getAudioProcessingState()`. For each component it
reports what was requested, the software path (resolved, active), the platform path (available, resolved, active)
and the effective result. Earlier diagnostics recorded only the effective value, once, at connect.

- **Before this session (confirmed).** Nubia NX679J, Android 13, records from 2026-11-19 and 2026-11-21:
  `apm_aec=platform`, `apm_ns=platform`, `apm_agc=software`, mode `in_communication`, route `speaker`.
- **Now (implemented).** The full per-stage state is recorded, and it is re-read on every poll. That covers
  microphone publish, unmute, reconnect and route change.
- **Also now (implemented, Android).** The OS's own view: `AudioManager.getActiveRecordingConfigurations()` gives
  the client audio source, the silenced flag, client effects versus device (HAL) effects on API 29+, the number of
  visible recorders, and the voice-call volume index.

---

## 2. Root causes

What is known without a device, separated by confidence:

**Confirmed (code / binary)**
- **One engine-wide choice.** The automatic path picks the platform AEC/NS when the device has it. On the Nubia it
  did. So echo suppression on such phones depends entirely on the OEM's `AcousticEchoCanceler` and HAL. Its
  quality varies by vendor, by route and by volume, and WebRTC cannot measure it: there is no ERLE under the
  platform path.
- **Before this session.** There was no client-side measurement of echo leakage. `mic_level` was a single snapshot
  per second, and nothing related it to the agent's audio.
- **The processing state was read once**, at connect. It was not re-read after microphone publish, unmute,
  reconnect or a route change.

**Hypotheses (need device data; the test plan in section 5 decides them)**
- **H1.** On loudspeaker at medium/high volume, the Nubia's platform AEC leaves residual echo that the server VAD
  hears. This would produce `user_speech_started` / `interrupted` while the user is silent.
- **H2.** WebRTC AEC3 (software) on the same capture suppresses echo more consistently, at some CPU cost and with
  some risk to double-talk.
- **H3.** Sounds played outside WebRTC (`audioplayers` previews, system sounds) are not cancelled by software AEC3.
  Platform AEC may or may not include them, depending on the device.

**Weak retrospective evidence (uncontrolled; whether the user was silent is unknown)**
- Two Nubia records had the agent speaking: `qa_20261119-154146_voice_9edf` and `qa_20261121-094611_voice_39cc`
  (platform AEC, speaker).
- They contain **15** server active-speaker updates with the agent speaking, **0** with the local participant also
  active, and **0** `user_speech_started` while the agent spoke.
- This does **not** show that echo is absent. The volume, the speech and the room are unknown, and in run 39cc the
  publisher may not have been sending.

---

## 3. Original AEC / NS / AGC behaviour

| Item | Android (Nubia NX679J, Android 13), observed in earlier records | iOS |
|---|---|---|
| Audio mode | `in_communication` (confirmed) | `playAndRecord` + `videoChat` / `voiceChat` (requested by LiveKit's policy; runtime NOT TESTED in this session) |
| Capture source | VOICE_COMMUNICATION (code; runtime NOT TESTED until the new `capture.source`) | VPIO (code; runtime unverified) |
| AEC | platform (effective) | not recorded on iOS before this session |
| NS | platform | not recorded |
| AGC | software | not recorded |
| HPF | requested `true` (`LiveKitAudioSetup.capture`) | same |
| ERL / ERLE | unavailable (platform path) | unavailable |

---

## 4. Configurations considered and tested

| # | Configuration | Justification | Status |
|---|---|---|---|
| C0 | **automatic** (shipped): platform AEC+NS, software AGC on the Nubia | Baseline | Device test BLOCKED |
| C1 | **software**: AEC3 + software NS + software AGC + HPF | Measurable (ERLE), the same algorithm on every OEM, the strongest candidate against a weak OEM AEC | Implemented; device test BLOCKED |
| C2 | **platform** (forced): platform AEC+NS, AGC automatic | A/B control; equals C0 where platform is available | Implemented; device test BLOCKED |
| C3 | **off**: no AEC, no NS, gain control kept (control run, silent windows only) | Gives the raw echo level, so suppression can be stated as a difference, and validates the post-APM energy tap | Implemented as the diagnostics-only `NexaAudioProcessingMode.off` (dev panel / option; never chosen by the policy); device test BLOCKED |
| — | Platform AEC + software NS | **Rejected by the engine** (native string above); never offered | n/a |
| — | Platform AEC + software AEC3 stacked | Excluded by design (no stacked AECs). Note that on Android C1 still captures from VOICE_COMMUNICATION, and the HAL may process below WebRTC. That layer cannot be read from the app, so C1 is "WebRTC AEC3 + whatever the HAL does", **not** "software only" | n/a |
| — | `androidUseHardwareAudioProcessing:false` in `WebRTC.initialize` | Process-wide, first-initialize-only, and it removes the platform path for the whole process. That would kill both the A/B tests and the fallback. Kept in reserve, only if per-track `software` leaves `aec_pf` active | Not used |
| — | Neural or on-device ML noise and echo models | Out of scope by the spec | Not used |

For every configuration, these columns are BLOCKED (no device): echo suppression, double-talk, false speech
detection, CPU, memory, latency, thermal and battery, per route.

---

## 5. Before / after measurements per change

**No device measurements exist.** Every device cell is BLOCKED (not connected). Retrospective baseline: see
section 2 (weak).

| Metric | C0 before | C0 after | C1 | C2 |
|---|---|---|---|---|
| Residual mic level while the agent speaks (`mic_db_p50`, dBFS) | not instrumented | BLOCKED | BLOCKED | BLOCKED |
| Coupling `mic − agent` (dB, p50 / p90) | not instrumented | BLOCKED | BLOCKED | BLOCKED |
| Above room floor (dB) | not instrumented | BLOCKED | BLOCKED | BLOCKED |
| ERLE (dB) | unavailable | unavailable (platform path) | BLOCKED | unavailable |
| `user_speech_started` while the agent speaks, user silent (test A) | 0 in 2 uncontrolled records | BLOCKED | BLOCKED | BLOCKED |
| `interrupted` while the agent speaks, user silent | 0 in 2 uncontrolled records | BLOCKED | BLOCKED | BLOCKED |
| Real barge-in accepted («لا», «وقف», «مو هذا قصدي»; TTS) | NOT TESTED | BLOCKED | BLOCKED | BLOCKED |

**How each number is produced** (implemented, unit-tested). No audio is stored.
- **`mic_dbfs`.** Mean power over each stats interval, from WebRTC `media-source` `totalAudioEnergy` and
  `totalSamplesDuration` deltas. It is the audio as sent, after the echo canceller.
- **`agent_dbfs`.** The same, from the agent's `inbound-rtp`: the decoded agent audio, i.e. the echo reference
  before the device volume.
- **Unavailable values.** These are `null`, never 0. Digital silence is clamped at −120 dBFS.
- **Echo report.** `QaAnalysis._echo` groups samples by processing configuration and volume. It skips 2 s after
  each microphone publish or switch. It counts the server's `user_speech_started` / `interrupted` and the
  server-side active-speaker "local while agent".
- **Run it.** `dart run tool/qa.dart report <record.jsonl>`.
- **Caveat.** That `media-source` energy is measured after the APM in this WebRTC fork matches upstream libwebrtc
  (the send-stream audio level is computed on the processed frame). It is **not verified on the fork**. The C3
  control run would confirm it: under C3, `mic_dbfs` should rise while the agent speaks.

### Test protocol, ready to run: `apps/ameer-assistance-app/tool/aec_device_test.sh <device-label> [serial]`
- **Gate.** The gate fails closed. It installs only when every check positively matches:
  - `dumpsys audio` shows `Actual mode = MODE_NORMAL`;
  - a `Mode owner:` line is present, empty, and the next line names no owner;
  - no `mCallState` in `telephony.registry` is non-zero.

  The script prints the matched lines and asks the operator to type `install`. The parser was checked against 7
  synthetic `dumpsys` shapes: idle, in communication, an owner on the same line, an owner on the next line, no
  owner line, empty output, and ringing. It has **not** been checked against a real phone. There is never an
  uninstall or force-stop.
- **Build.** A debug build with `NEXA_STATS_INTERVAL_MS=250`.
- **Test A / B.** Its **own call** per configuration: one TTS request for a long story, then 40 s silent windows
  at low, medium and high voice-call volume (`cmd media_session volume --stream 0`). There is no other test speech
  in that call. The `off` control runs only this call. The original volume is restored on exit.
- **Tests C–F.** These run in a second call per configuration, at medium volume.
- **Test C.** Double talk: a long TTS sentence over the agent.
- **Test D.** «لا», «وقف», «مو هذا قصدي» during agent speech.
- **Test E.** Backchannels «إي», «تمام», «ممم».
- **Test F.** 30 s of synthetic pink noise from the Mac.
- **Tests G / H / I.** Manual prompts for routes (earpiece, wired, Bluetooth), route switches during agent
  speech, and 5× start/stop, 5× mute/unmute, plus one airplane-mode reconnect.
- **Configuration switch.** Done live from the debug panel ("[ switch echo canceller ]"), with no reinstall.
  The cycle is policy → software → platform → automatic → off. Use `automatic` for the baseline: switching back
  to "policy" does not change a running call. Defaults to `CONFIGS=automatic,software,off`.
- **TTS cues.** `say -v Majed`. **This is test speech from TTS, not a human.**
- **Timestamps.** Every cue is time-stamped (UTC, ms) in `cues.tsv`.
- **Performance.** CPU %, RSS/PSS, battery temperature, level and thermal status every 10 s in `perf.tsv`.
- **Output.** QA reports (JSON, numbers and voice session ids only) go to
  `docs/qa/evidence/2026-11-23/audio-aec/<device-label>/`.

---

## 6. Code changes and commits

| Commit | What |
|---|---|
| `20e9b8f` | **Selectable echo canceller.** `NexaAudioProcessingMode` (automatic / platform / software; AEC and NS always together). `NexaAudioProcessingPolicy` (default automatic; Android device list for software AEC, **empty**; option; dev override; build flag `NEXA_AUDIO_PROCESSING`). `LiveKitAudioSetup.captureFor`. The transport resolves the policy per room join from the device model, publishes with it, applies it explicitly to the track, and **falls back to automatic once** if the engine rejects it (`voice.audio_processing_fallback`). Live dev switch: `switchAudioProcessing` restarts the capture. `NexaVoiceOptions.audioProcessing`; DI wiring (the generated config was re-run and matches). Diagnostics: `voice.audio_processing_choice`, `voice.audio_processing` (requested / software / platform per component), `voice.audio_processing_state` on every change. |
| `644e75a` | **Measurement.** `mic_dbfs`, `agent_dbfs`, `erl`, `erle` in `voice.audio_stats`, and `NEXA_STATS_INTERVAL_MS`. Android `capture` facts: source, silenced, client and device effects, recorders, voice-call volume. iOS `capture` facts: category options, sample rate, IO buffer, input and output latency, output volume, input port. QA echo report per configuration. Dev panel rows (requested·sw·pf, capture source, effects, volume, IO latency) and the A/B switch. |
| `9e9ef98` | `tool/aec_device_test.sh` (tests A–I, gated install, TTS cues, performance sampling, reports); `qa.dart report <file.jsonl>`. |
| `72bca9d` | **Review fixes.** A lost-update race in `NexaCallAudio.refresh`: a speaker choice made during a poll could be overwritten (regression test red→green). `applyProcessingWithFallback` (the fallback, now unit-tested). `voice.audio_processing_mismatch`: LiveKit does not tell "applied" from "stored", so `track_result` is `accepted` and the state read decides. `NexaAudioProcessingMode.off` (control). Script: fail-closed gate, separate silent-window calls, temporary noise file, volume restore, this run's reports only. |

### Validation (device-independent)
- `flutter analyze packages apps tools`: 0 issues.
- Tests: nexa_realtime **36** pass (20 new), nexa_sdk **411** pass (13 skipped, pre-existing), nexa_example
  **138** pass (3 new echo-metric tests; the panel test was extended). `tool/check.sh`: ALL CHECKS PASSED.
- `flutter build apk --debug`: PASS (the Kotlin compiles).
- `flutter build ios --no-codesign --debug`: PASS (the Swift compiles).

---

## 7. Android results, including the Nubia

| Test | Nubia NX679J | Other OEMs / low-end |
|---|---|---|
| A: agent speaks, user silent (speaker), per configuration | BLOCKED (not connected) | NOT TESTED (no device) |
| B: low / medium / high volume | BLOCKED | NOT TESTED |
| C: double talk | BLOCKED | NOT TESTED |
| D: «لا», «وقف», «مو هذا قصدي» (TTS) | BLOCKED | NOT TESTED |
| E: «إي», «تمام», «ممم» (TTS) | BLOCKED | NOT TESTED |
| F: background noise or music | BLOCKED | NOT TESTED |
| G: routes (speaker, earpiece, wired, Bluetooth) | BLOCKED | NOT TESTED |
| H: route switches | BLOCKED | NOT TESTED |
| I: start/stop, mute, reconnect ×N | BLOCKED | NOT TESTED |
| Fallback when software is rejected | Logic unit-tested (`applyProcessingWithFallback`); device NOT TESTED. On Android, LiveKit swallows prewarm failures during publish, so the **track-stage** path is the one expected to fire | NOT TESTED |
| Wake listener releases the mic during a call (`capture.recorders` = 1) | BLOCKED | NOT TESTED |

One phone is not representative. The device list stays empty until each entry is backed by measured evidence from
that model.

---

## 8. iOS: implementation and validation status

- **Implemented.** The same mode selection on iOS (LiveKit's Swift plugin maps
  `echoCancellationMode` / `noiseSuppressionMode`). The policy's device list applies to **Android only**. iOS stays
  on automatic (VPIO) unless a developer forces otherwise.
- **Implemented.** iOS diagnostics: processing state (requested / software / platform), plus session category
  options, sample rate, IO buffer, input and output latency, output volume and input port.
- **Compile check.** `flutter build ios --no-codesign --debug`: PASS.
- **Unverified.** All of the following lack a device:
  - that VPIO is active in calls;
  - what `getAudioProcessingState` reports on iOS;
  - echo leakage on speaker (`videoChat`) versus earpiece (`voiceChat`);
  - interruption and restoration behaviour with the new reads;
  - any effect of forcing `software` on iOS. Not recommended: it would need VPIO bypassed, and that was not
    tested.
- **No iOS echo performance is claimed from Android tests.**

---

## 9. CPU, memory, latency, thermal

| Metric | C0 | C1 | C2 |
|---|---|---|---|
| CPU % of the app process | BLOCKED | BLOCKED | BLOCKED |
| RSS / PSS | BLOCKED | BLOCKED | BLOCKED |
| Battery temperature / thermal status | BLOCKED | BLOCKED | BLOCKED |
| Battery drain per 10 min | BLOCKED | BLOCKED | BLOCKED |
| Added latency | Not measurable with the current instruments (no loopback reference); NOT TESTED | — | — |

The script samples all of these every 10 s. AEC3 on a phone is generally cheap compared with the Opus codec and
networking, but **no number is claimed**.

---

## 10. Double-talk and interruption behaviour

- **Client.** Unchanged. "Speaking" holds until the server confirms `interrupted`
  (`NexaVoiceOptions.waitForInterruptConfirmation`). Server interruptions are **not** disabled, and nothing in this
  work suppresses them.
- **Measured per configuration** (all BLOCKED):
  - whether TTS «لا» / «وقف» / «مو هذا قصدي» produce `user_speech_started` and then `interrupted`;
  - whether backchannels interrupt (server policy; reported, not changed);
  - whether double talk is preserved, i.e. AEC3 does not over-suppress the near end. Read from
    `speech_starts_during_agent` in test C.
- **Backend coordination.** After the device run, give the backend the voice session ids and UTC timestamps from
  `cues.tsv` together with the report's `*_at_ms` lists. They can then check their VAD, STT and interruption logs
  for self-interruptions in the silent windows (test A). There are no such ids yet: no run happened.

---

## 11. Remaining device limitations

- **Not readable from the app on Android.** Whether the HAL applies its own AEC/NS below WebRTC on
  VOICE_COMMUNICATION. Only `device_fx` on API 29+ hints at it, and only if the vendor reports it.
- **Not covered by software AEC3.** Sounds played outside WebRTC (`audioplayers`, system sounds). This is H3.
- **Volume.** `agent_dbfs` is measured before the device volume, so coupling depends on volume. Compare at the
  same `vol` (the report groups by `vol`).
- **Sampling.** The 1 s default is too coarse for short words; use the 250 ms build flag for tests.
- **Mid-call switches.** These restart the capture (a short mute). Ignore the first ~2 s; the report does.
- **Media-source energy.** It is assumed to be measured after the APM (upstream behaviour). The `off` control run
  confirms it.
- **"Policy" mid-call.** Switching the dev override back to "policy" does not re-resolve a running call.
- **Record ids.** The script's report filter assumes the QA record ids are UTC-stamped (as seen in earlier records).

---

## 12. Production readiness

| Item | Status |
|---|---|
| Default behaviour | Unchanged (automatic). **Safe to ship**: no behavioural change unless a host sets `audioProcessing` or the device list gains an entry |
| Software-AEC option and fallback | Implemented; the selection, policy and fallback logic are unit-tested; **device-unverified**. Do not enable by default until test A shows a measured improvement on the Nubia **and** at least one other OEM, with test C/D showing no lost barge-in |
| Diagnostics | Implemented. Numbers and enums only; no tokens, text or audio |
| Raw audio capture | NOT IMPLEMENTED, deliberately. Not needed; energy statistics suffice. Any reference recording would need the owner's explicit consent |
| C3 control (echo cancellation off) | Implemented as a diagnostics-only mode (`off`), never chosen by the policy. Device NOT TESTED |
| Recommendation once data exists | If C1 lowers `speech_starts_during_agent` in test A without raising missed barge-ins in D, add the measured models to `defaultSoftwareEchoCancellerDevices`, or switch the default to `software` on Android if it holds on two or more OEMs. Keep iOS on VPIO |

### Separation of claims
- **Confirmed findings.** The engine's single-path rule (native strings); automatic means platform on the Nubia
  (earlier records); the VOICE_COMMUNICATION source (bytecode); the competing recorders and how they release
  (code).
- **Implemented fixes.** Commits `20e9b8f`, `644e75a`, `9e9ef98`, `72bca9d`.
- **Tested improvements.** None on a device. Unit and compile checks only.
- **Hypotheses.** H1–H3, the efficacy of C1, and the post-APM energy tap.
- **Unverified platform behaviour.** All iOS runtime behaviour, HAL processing on Android, and other OEMs.

### What the owner needs to provide
1. **Connect the Nubia** (and ideally one more OEM / low-end phone), keep the screen unlocked, and run
   `apps/ameer-assistance-app/tool/aec_device_test.sh nubia-NX679J`.
2. **A human tester** for a short confirmation pass after the TTS runs. TTS is not human speech.
3. **Backend.** Check self-interruptions for the voice session ids and timestamps the run produces.
4. **An iPhone**, for any iOS echo claim.
