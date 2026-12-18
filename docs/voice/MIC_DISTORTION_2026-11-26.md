# Microphone distortion on the Nubia NX679J: where it first appears (2026-11-26)

**Question.** Does the Flutter / WebRTC audio-processing chain cause the microphone distortion that users hear in
real calls (amplified, compressed, "echo-like" audio; Iraqi Arabic consonants unclear)?

**Short answer (this phone, loudspeaker route, TTS stimulus).**
- The largest change to the signal happens **before WebRTC**, in the Android audio HAL. The capture route is
  VOICE_COMMUNICATION with the VOIP_TX flag, and the HAL runs Qualcomm Fluence echo and noise processing (ECNS) on it.
- The reference is the **same route with the HAL ECNS off**, a state the HAL fell into on some captures (§2.2). It
  is not an unprocessed microphone: on this route that cannot be reached from an app. The earlier MIC-source raw
  control measured NE30 at −17.0 dBFS after the APM, which lies between the two states.
- Against that reference, ECNS on:
  - lifts speech by **+12 to +18 dB**, lifting quiet speech more than loud speech. A talker 15 dB quieter comes out
    only 4.6–5.1 dB quieter, against 10.6–10.8 dB with ECNS off;
  - lowers the peak-to-RMS ratio of loud speech by about 4 dB;
  - lowers the 2–8 kHz content of **vowel** frames by about 4–14 dB relative to their 0.3–2 kHz content (most on the consonant-dense clip): a duller
    voice;
  - boosts consonant-like frames (fricatives, bursts) almost as much as vowels: a consonant-to-vowel change of −3.4 to
    +3.6 dB. A direct consonant loss is therefore **not shown**; the consonant observations are band-level proxies
    measured on TTS;
  - lowers how well the speech envelope matches the stimulus.
- WebRTC itself adds very little to this. The software AGC adds **+1.3 to +3.8 dB** of slowly adapting gain that is
  close to linear, and about +3 to +4.5 dB to residual echo. Its HPF has no measurable effect, and its NS is not
  active in production.
- **Turning WebRTC's AGC off does not remove the distortion.** The AGC only matters for input that arrives quiet:
  there it adds about +11 dB.

> **Follow-up (2026-11-26, later the same day):** `MIC_DISTORTION_FIX_2026-11-26.md`. It covers:
> - A/B repeats;
> - word-onset analysis by consonant class: the HAL suppresses emphatic, fricative and stop onsets;
> - a lab-only VOICE_RECOGNITION capture source;
> - the shipped fix: AGC off on the Nubia with platform AEC, commit `7f069c2`;
> - real-call verification.
>
> Two statements below are superseded by the follow-up:
> - "a direct consonant loss is not shown": word onsets are now measured, against the stimulus;
> - fix item 1 "not applied": it is now applied, scoped to the measured device.

**Labels.** PASS / FAIL / BLOCKED / NOT TESTED / NOT IMPLEMENTED. One phone; not representative of other OEMs and
not of iOS. Every "user" was macOS text-to-speech played from the Mac speaker; no person was recorded.

**Previous raw-mic control.** The raw-mic control in the 2026-11-24 lab (`NEXA_AEC_LAB_RAW`, `bypassVoiceProcessing`)
used `AudioSource.MIC`, not the production VOICE_COMMUNICATION route. It is a different capture route, so it is not
a same-route control.

---

## 1. Current processing configuration (code + read-back)

### 1.1 What the app requests

`packages/nexa_realtime/lib/src/livekit_audio_setup.dart:27-33` sets `LiveKitAudioSetup.capture`:
- echoCancellation, noiseSuppression, autoGainControl, highPassFilter and typingNoiseDetection are all `true`;
- every mode is `automatic`.

`captureFor(mode)` (`:41-58`) changes the modes as follows:
- `off` turns AEC and NS off only (`:53`); AGC stays on.
- `software` forces AEC, NS, AGC and HPF to software.

**typingNoiseDetection is not used.** It is not part of `AudioCaptureOptions.processing` (livekit_client 2.13.1
`lib/src/track/options.dart:398-407`). The native processing controller has no typing component either: there is no
match for "typing" in `media/engine/audio_processing_controller.cc`.

### 1.2 Android Java side (flutter_webrtc 1.6.2+hotfix.4)

`MethodCallHandlerImpl.java` sets up the audio device module:
- `:307-311` builds a JavaAudioDeviceModule with hardware AEC/NS and low latency.
- `:375` calls `setNoiseSuppressorEnabled(true)`.
- `:347` installs `setSamplesReadyCallback`.
- `:405` installs `setAudioProcessingFactory(ExternalAudioProcessingFactory)`.

The capture source is `WebRtcAudioRecord.DEFAULT_AUDIO_SOURCE = VOICE_COMMUNICATION` (webrtc-sdk
`sdk/android/src/java/org/webrtc/audio/WebRtcAudioRecord.java:67`).

### 1.3 Native APM (webrtc-sdk `m150_release`, commit `7c1a802`)

Caveat: the AAR in use is `io.github.webrtc-sdk:android:150.7871.01`. Its exact source commit could not be mapped,
because the tag exists only in the packaging repository. The strings in its binary (`compression_gain_db`,
`set_mode(GainControl::kFixedDigital) failed.`, `agc_manager_direct.cc`) agree with this source.

**How the APM is built.**
- `sdk/android/src/jni/pc/external_audio_processing_factory.cc:68-74` builds the APM with a **default**
  `AudioProcessing::Config`.
- In that config, `gain_controller1.analog_gain_controller.enabled = true` (`api/audio/audio_processing.h:274`).

**How the AGC options are applied.**
- `media/engine/webrtc_voice_engine.cc:538-546`: the engine defaults turn on AEC, AGC, NS and HPF.
- `media/engine/audio_processing_controller.cc:381-388`: when AGC resolves to software, it sets
  `gain_controller1.enabled` and `mode = kFixedDigital` on Android. It does **not** touch `analog_gain_controller`.
- `:398`: software NS, when used, is set to `kHigh`.

**What actually runs.** Because the analog controller is still enabled,
`modules/audio_processing/audio_processing_impl.cc:1933-1952` skips the fixed-digital branch (target 3, compression
9) and creates **AgcManagerDirect**. `agc_manager_direct.cc` then applies:
- target −2 dBFS with the limiter on (`:532-548`);
- a compression gain that starts at 7 dB and adapts between 2 and 12 dB (`:49-51`, `:384-403`).

**The parent's hypothesis is refuted.** It said "+9 dB fixed gain, target 3, limiter". Both the source and the
measurement show otherwise. The gain is adaptive, rising in integer-dB steps from about 1.5 to 5 dB over 30 s
(`run2/plots/gain_NEQ30_v3.png`).

**Why the measured gain is below the 7 dB starting compression gain.** The digital compressor applies its full
compression gain only at low input levels, and the limiter caps output at −2 dBFS. On speech that already arrives
at −15 to −20 dBFS, the effective gain is therefore smaller. On input at −27 to −38 dBFS it measured about +11 dB
(§2.4).

### 1.4 Publish (Opus)

livekit_client applies `AudioEncoding.presetMusic`, which is 48 kbps (`lib/src/participant/local.dart:175`,
`types/audio_encoding.dart:65`), with DTX and RED on (`options.dart:526-527`).

### 1.5 Read-back per configuration

The engine side comes from LiveKit `getAudioProcessingState`; the OS side comes from `dumpsys media.audio_flinger` and
`dumpsys audio` mid-segment (`run*/route_readback.json`).

**Coverage.** Run 1 has no OS snapshots: the snapshot code was added after run 1 started. Runs 2 and 3 have one
snapshot per configuration block (NE30 segment).

**What the snapshots showed.** In every snapshot (run 2: A!, B, E!, F, A!, G, C!, A!; run 3: C!, A!, C!, E!, C!) the
record thread was the same:
- source `AUDIO_SOURCE_VOICE_COMMUNICATION`;
- device `AUDIO_DEVICE_IN_BACK_MIC`;
- flags `AUDIO_INPUT_FLAG_VOIP_TX`;
- 48 kHz mono.

The engine read-back showed route speaker and mode `in_communication` in every segment.

| Config (lab name) | Requested | Engine AEC / NS / AGC / HPF | Client effects | AudioFlinger effect chain (enabled?) |
|---|---|---|---|---|
| **A** production (`automatic`) | all on | platform / platform / software / software (agc_sw=11) | aec, ns | Fluence AEC **y**, Fluence NS **y** |
| B | AGC off | platform / platform / disabled / software | aec, ns | Fluence AEC y, NS y |
| C (live) / C! (new capture) | AGC+NS off | platform / disabled / disabled / software | aec | C!: Fluence AEC **y**, NS **n** (run 1 C: no snapshot) |
| D | AGC+NS+HPF off | platform / disabled / disabled / disabled | aec | no snapshot (run 1) |
| E (live) / E! (new capture) | everything off | disabled ×4 | none | E!: Fluence AEC **n**, NS **n** (registered, not enabled) |
| F | AEC/NS off, AGC+HPF on | disabled / disabled / software / software | none | Fluence AEC n, NS n |
| G (`software` mode) | AEC3+NS+AGC+HPF in WebRTC | software ×4 | none | Fluence AEC n, NS n |

- **Implementor.** The AudioFlinger read-back names the effects "Qualcomm Fluence", flags *tunneled, offloadable*:
  hardware DSP processing in the HAL.
- **AGC never ran in platform mode.** Platform AGC was not available (`agc_pf=000`), so the AGC was the WebRTC
  software one whenever it was on.
- **No processing errors, fallbacks or mismatches** were recorded in any segment.

---

## 2. Where the distortion first appears

### 2.1 Capture points

- **(1) post-APM.** The phone's outgoing LiveKit track, decoded by the Mac agent. This is after WebRTC's APM and Opus:
  what the server's STT receives before Hush.
- **(2) pre-APM.** The AudioRecord PCM, delivered by `JavaAudioDeviceModule.SamplesReadyCallback`.
  - In `WebRtcAudioRecord.java`, the read is at `:260`, the APM input at `:306` and the callback at `:313` (a copy of
    the same buffer).
  - flutter_webrtc forwards it through `LocalAudioTrack.onWebRtcAudioRecordSamplesReady`
    (`audio/LocalAudioTrack.java:61`) to LiveKit's `addAudioRenderer`, requested at 48 kHz mono int16.
  - It is streamed to the Mac over a socket through `adb reverse`. Nothing is stored on the phone.
  - This point is **after the HAL** (Fluence ECNS) and **before WebRTC**.

**Validation of the tap: PASS.**
- **Same signal as the track.**
  - Waveform correlation between pre and post is 0.6–0.98 in 73 of 81 segments, and 0.24–0.59 in the other 8.
    Those 8 are quiet, double-talk or low-correlation segments: their per-frame gain spread is larger, while the
    medians are unaffected.
  - Lag drift between the first and last 10 s is ≤ 17 ms on near-end segments. The slips of 21–187 ms appear only
    where the 10 s window had no correlation (window correlation 0.003–0.23, far-end-only or silence), so they are
    not measurements.
  - Small drifts are expected from the Mac agent's jitter buffer.
- **No lost audio.** Audio duration matched wall time to within 0.03 s, and the largest gap between delivered frames
  was 73 ms.
- **The tap does not change the output.** In the same state, A with the tap gave −17.1 dBFS near-end level and A
  without the tap gave −16.9.

**Earliest unobservable point.** The raw microphone before the HAL cannot be read on the VOICE_COMMUNICATION route
from an app. The HAL's ECNS is part of that route, so (2) is the earliest point available.

### 2.2 The HAL ECNS has two states; with the production effects the state was always "on"

The two states:
- **ECNS on ("normal").**
  - Pre-APM NE30 is about −15 dBFS.
  - Echo is suppressed: pre-APM residual p90 is −59 to −85 dBFS.
  - It is also present when the client effects are registered but disabled (run 2 E!, F and G).
- **ECNS off.**
  - Pre-APM NE30 is about −27 dBFS, 12–19 dB lower.
  - There is no HAL echo suppression: residual p90 −41 dBFS, VAD-risk about 40 %.

**Production effect set (AEC and NS both enabled): ECNS on in every case.**
- Fresh captures: run 1 start, run 2 A! ×3 and run 3 A! gave pre-APM NE30 between −14.7 and −14.9 dBFS.
- Live switches with these effects, in the ECNS-on state (B, and C and D with NS switched off live), kept it.
- **Exception:** the first, invalid run-2 attempt (tap valid, post-APM recording doubled) started A! at an
  intermediate −19.5 dBFS (NEQ −22.8). The production state is therefore not perfectly stable either.

**NS effect disabled: the state is not deterministic.** ECNS off occurred in 3 of 11 captures or switches:
- live AEC off in run 1 (E); every live switch after it stayed off until the capture was reopened;
- C! once in run 2;
- E! once in run 3.

The same configurations stayed on elsewhere: C! 3 of 4, E! 1 of 2, F and G 1 of 1. **The trigger was not
established**: it is not the effect set alone.

**Side finding (risk).** On this phone, disabling the platform NS, with or without AEC, can leave the capture with
**no HAL echo suppression**. Do not ship "NS off" or live processing switches on Android without re-measuring
(observed 3 times; the trigger is unknown).

### 2.3 The HAL ECNS is where the change happens (run 2, fresh captures, A! against C!)

C! of run 2 (ECNS off) is the same route without the HAL processing: the best available same-route control. Runs 1
(A against E) and 3 (C! against E!, inverse sign) give the same pattern within about 2 dB
(`run*/mic_class_gains.json`, `summary.csv`).

| Stimulus (speech RMS at the Mac) | Full-band gain | 50–300 Hz | 0.3–2 kHz mean / median frame | 2–8 kHz mean / median frame | Crest factor (on / off; stimulus) | Envelope corr (on / off) |
|---|---|---|---|---|---|---|
| NE30 loud (−20 dBFS) | **+12.4 dB** | +14.1 | +12.2 / +13.6 | +11.2 / **+6.6** | 11.8 / 15.7 (13.5) | 0.64 / 0.72 |
| NEQ30 quiet (−35 dBFS) | **+18.4 dB** | +18.9 | +18.3 / +19.0 | +15.9 / **+8.3** | 15.1 / 15.6 (13.5) | 0.65 / 0.79 |
| NC30 consonant-dense, loud | **+12.4 dB** | +14.9 | +12.1 / +14.2 | +9.6 / **−0.2** | 10.6 / 14.8 (14.9) | 0.71 / 0.75 |
| NCQ30 consonant-dense, quiet | **+18.1 dB** | +19.0 | +18.1 / +18.4 | +15.5 / **+3.0** | 15.0 / 14.8 (14.8) | 0.71 / 0.82 |

**Level normalisation (amplified + compressed).**
- A 15 dB quieter talker comes out only **4.6–5.1 dB** quieter with ECNS on, against 10.6–10.8 dB with it off.
- That is about 6 dB of extra level compression, applied slowly (gain within a clip is close to constant).
- Part of the 15 → 10.6 dB with ECNS off may be the Mac speaker limiting at 100 % volume. The same speaker was used
  for every configuration.

**Peak compression.**
- On loud speech the crest factor drops from about 15.5 to 11.8 dB (and to 10.6 on the consonant clip).
- The peaks are limited about 4 dB relative to the signal.

**High band and consonants.** The frames are paired by stimulus index and classified by the stimulus itself:
- consonant-like: 2–8 kHz ≥ 0.3–2 kHz − 3 dB (fricatives, bursts);
- vowel-like: 2–8 kHz ≤ 0.3–2 kHz − 20 dB.

| Run 2, A! against C! | Consonant-like frames: full band / 2–8 kHz gain | Vowel-like frames: full band / 2–8 kHz gain |
|---|---|---|
| NE30 (54 / 211 frames) | +14.4 / +13.6 dB | +12.6 / **+7.4** dB |
| NEQ30 | +18.6 / +14.8 | +17.4 / **+8.4** |
| NC30 consonant-dense (142 / 271 frames) | +10.1 / +10.8 | +12.4 / **+1.7** |
| NCQ30 | +15.2 / +13.4 | +17.4 / **+3.7** |

- **Consonant frames are not suppressed.** They get about the same gain as vowel frames: the consonant-to-vowel
  level change is −2 to −3.4 dB on the consonant clips and +0.6 to +3.6 dB on the others (runs 1–3).
- **The high-frequency part of vowel frames gets 4–14 dB less gain** than their low and mid bands. This is a strong
  per-frame tilt: a duller voice with weaker upper formants and harmonics.
- **The median 2–8 kHz frame** gets 7–15 dB less gain than the 0.3–2 kHz band. That is the same vowel effect, since
  most frames are vowel frames.
- **The long-term 2–8 kHz / 0.3–2 kHz tilt** against the stimulus worsens by 1.2–2.6 dB.
- **Caveat.** These are band-level measures on TTS from one speaker at one distance. They are proxies for
  intelligibility, not measurements of it. "Unclear consonants" is **not demonstrated**: it may come from the duller
  timbre or the level compression, or it may need human Iraqi speech to show up.

**Envelope fidelity.**
- The correlation of the 20 ms speech envelope with the stimulus falls from 0.72–0.82 to 0.64–0.71 with ECNS on.
- The largest drop is on the quiet clips.

### 2.4 What WebRTC adds on top (pre → post)

These are the same pre-APM signals (A against B is the same state, AGC only). Values are the mean over repeats; the
full per-segment tables are in `summary.csv`.

| | A / A! / F (AGC on) | B / C / D / E! (AGC off) |
|---|---|---|
| Median gain, loud clips | **+1.3 to +1.6 dB** | −0.3 to 0.0 dB (Opus) |
| Median gain, quiet clips | **+3.0 to +3.8 dB** (rising about 1.5 → 5 dB over 30 s) | −0.5 to 0.0 dB |
| Slope post-dB on pre-dB (1 = linear) | 0.96 – 1.02 | 0.99 – 1.07 |
| Gain wander (500 ms, std) | 0.5 – 1.0 dB (1.6 on the quiet input of run 1, blocks 5–7) | 0.1 – 0.5 dB |
| Clipping (≥ 0.999 / ≥ 0.98) | < 0.001 %: at most 1 / 3 samples in one 36 s segment (run 1 A NE30, peak −0.0 dBFS) | 0 / 0 samples |
| 2–8 kHz tilt change post − pre | −0.2 to −2.4 dB | −1.0 to −2.0 dB (Opus 48 kbps + HPF) |
| Residual echo (S30) gain post − pre | **+3.2 / +4.5 / +3.4 dB** | −0.3 to −0.8 dB |

- **AGC on quiet input.** In the run-1 blocks 5–7, the HAL was stuck with ECNS off, so the input was at real "quiet"
  levels (−27 / −38 dBFS). There, WebRTC AGC added **+10.7 to +11.7 dB** (slope 0.98–1.04).
- **HPF.** D against C: no measurable change (≤ 0.4 dB in every metric).
- **WebRTC NS** is not in the production chain: NS is the platform one.

---

## 3. Comparison table (A / B / C / D plus controls)

The near-end rows are the loud NE30 and quiet NEQ30 Arabic TTS clips (consonant clips in `summary.csv`). The S30 row
is the far end only (echo). The DT60 row is double-talk.

Volume 3 of 5 on the loudspeaker, Mac at 100 %, the same phone position throughout. Each cell is one run unless n is
given.

| Metric | **A** prod (A!, n=3) | **B** AGC off | **C** AGC+NS off (live) | **D** +HPF off (live) | E! all off (run 2, ECNS stayed on) | C! AEC on, NS off (run 2, ECNS went off) | G `software` mode |
|---|---|---|---|---|---|---|---|
| Pre-APM RMS NE30 / NEQ30 (dBFS) | −14.8 / −19.5 | −15.0 / −19.5 | −14.9 / −19.6 | −15.0 / −19.4 | −14.9 / −19.4 | −27.3 / −37.9 | −14.9 / −19.4 |
| Post RMS NE30 / NEQ30 | −13.3 / −16.2 | −15.3 / −19.8 | −15.2 / −20.0 | −15.0 / −19.4 | −15.0 / −19.5 | −27.7 / −38.2 | −13.4 / −15.9 |
| Post peak NE30 (dBFS) | −0.8 | −1.7 | −1.1 | −2.3 | −2.6 | −12.1 | −1.1 |
| Clipping post (≥ 0.999) | 0 % | 0 % | 0 % | 0 % | 0 % | 0 % | 0 % |
| WebRTC gain median / std, NEQ30 (dB) | +3.6 / 1.3 | −0.3 / 0.5 | −0.3 / 1.5 | 0.0 / 0.3 | −0.1 / 0.9 | −0.4 / 0.5 | +3.8 / 1.1 |
| Crest pre / post NE30 (dB) | 11.7 / 12.5 | 11.9 / 13.6 | 11.8 / 14.1 | 11.9 / 12.7 | 11.8 / 12.4 | 15.7 / 15.6 | 11.8 / 12.3 |
| 2–8 kHz tilt post − pre, NCQ30 (dB) | −0.2 to −2.4 | −1.9 | −1.6 | −1.3 | −2.0 | −1.9 | −2.0 |
| Envelope corr post, NEQ30 | 0.65 | 0.69 | 0.66 | 0.66 | 0.67 | 0.81 | 0.66 |
| S30 residual post p50 / p90 / p99 (dBFS) | −108 / −71 / −39 | −105 / −64 / −43 | −107 / −71 / −46 | −104 / −87 / −50 | −96 / −77 / −47 | −54 / −41 / −39 | −96 / −93 / −53 |
| S30 VAD-risk (> −50 dBFS) | 5.2 % | 4.6 % | 3.0 % | 1.0 % | 2.2 % | 39.8 % | 0.7 % |
| DT60 near-end corr (DT / NE-only frames) | 0.68 / 0.65 | 0.59 / 0.66 | 0.49 / 0.58 | 0.69 / 0.64 | 0.46 / 0.56 | 0.74 / 0.66 | **0.40 / 0.67** |
| STT accuracy (production deepgram/nova-3) | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED |

**Notes.**
- **Sources.** A is from run 2. B is from run 2 (run 1 agrees to within 0.3 dB). C and D are from run 1, applied
  live in the ECNS-on state.
- **Variation.**
  - **Run 2, repeated A! (n=3):** pre-APM level varied 0.2 dB; WebRTC gain varied 0.4 dB.
  - **Residual echo and double-talk:** single runs. The earlier lab saw p50 vary by 8 dB between repeats, so
    differences of a few dB in S30 p90 and of about 0.1 in DT correlation are not significant.
- **G (software AEC3) in double-talk.** It again halves the near-end shape at volume 3 (0.40 against 0.67), as in
  the 2026-11-24 lab (FAIL there). It does not avoid the HAL ECNS: pre-APM −14.9 dBFS.
- **"Listening" notes (objective proxies; nobody listened).**
  - **A:** louder than B by 1.5–3.6 dB. Otherwise the same shape and spectrum as B, with 3–4.5 dB more residual echo
    between words.
  - **B, C, D:** indistinguishable from each other by every metric.
  - **ECNS-off states (run 2 C!, run 1 E, run 3 E!):** keep the stimulus envelope best (0.75–0.82) and keep vowel
    brightness, but carry unsuppressed echo, which would sound like real echo.

---

## 4. Most likely root cause

**1. Primary cause: Qualcomm Fluence ECNS in the Nubia HAL on the VOICE_COMMUNICATION / VOIP_TX route.** It is on in
every production call. Evidence: §2.2–2.3.
- It adds 12–18 dB of level-dependent gain (amplified; quiet speech lifted most).
- It compresses level differences by about 6 dB and limits peaks by about 4 dB (compressed).
- It dulls vowels by 4–14 dB in 2–8 kHz relative to their 0.3–2 kHz band. Consonant frames themselves keep their
  level relative to vowels (−3.4 to +3.6 dB), so "unclear consonants" is plausible but **not demonstrated**.
- It reduces envelope fidelity.

Why it fits what users report:
- The server already receives this audio.
- Hush does not change it, because it happens before Hush.
- A "raw mic" recording (MIC source, no HAL processing) sounds cleaner.
- The "echo-like" quality is plausibly the compressed room tail together with the residual echo peaks that remain
  (p99 −39 dBFS). That last point is inference: neither was measured as a perceived artefact.

**2. Secondary cause: WebRTC software AGC (AgcManagerDirect).** It adds +1.3 to +3.8 dB at the levels the HAL
delivers, close to linear and with no clipping, plus 3–4.5 dB more residual echo. It can add about +11 dB when the
input arrives quiet. It makes things somewhat louder; it causes neither the compression nor the high-band loss. HPF
and Opus (48 kbps, DTX/RED) contribute ≤ 2 dB of high-band tilt in every configuration.

**3. Confidence.** High for "upstream of WebRTC on this phone": measured pre/post on the same signal, three fresh
repeats (plus run 3). Low to medium for anything about consonant intelligibility (band-level proxy, TTS, one
distance). Nothing here covers other phones or
iOS.

## 5. Recommended minimal fix (NOT IMPLEMENTED; nothing in production was changed)

1. **Small, app-side, low risk: turn WebRTC software AGC off on Android when the platform (HAL) path is in use.**
   - The change: `autoGainControl: false` in `captureFor(automatic)` on Android only, or only when `aec=platform`
     is resolved.
   - Measured effect (B against A, same pre-APM state):
     - the APM no longer adds +1.3 to +3.8 dB of gain;
     - the APM no longer adds the 3–4.5 dB it applied to residual echo (post − pre: −0.7 instead of +3.2/+4.5).
   - The absolute post-APM residual echo was **not** lower in B: p90 −64 against −71 dBFS, VAD-risk 4.6 % against
     5.2 %. The pre-APM residual differed between runs, and single runs are within the earlier lab's run-to-run
     variation.
   - Double-talk and clipping did not change in a significant way.
   - What it will **not** do: remove the HAL ECNS compression or the high-band dulling.
   - Re-test quiet and distant users before shipping: without AGC, their level is whatever the HAL delivers.
2. **The real fix needs a different capture route (NOT TESTED).**
   - The route: `AudioSource.VOICE_RECOGNITION` (Android CDD: no AGC/NS, flat) or `UNPROCESSED`, plus WebRTC AEC3/NS.
   - flutter_webrtc 1.6.2 only exposes `bypassVoiceProcessing` → MIC (`MethodCallHandlerImpl.java:300-305`), so this
     needs a plugin change.
   - The echo risk is real: software AEC3 failed double-talk at volume 1–3 in both labs (0.33–0.40).
   - This should be a per-device experiment behind a dev flag first, measured with this lab, not a default change.
3. **Do not disable the platform NS or switch processing live on Android without re-measuring** (§2.2). On this
   phone it left the capture with no HAL echo suppression 3 times out of 11; the trigger is unknown.

## 6. What the backend should capture (no contact made)

To compare with the aligned segments here, capture per voice session:
- **The audio.** The user track **after LiveKit Opus decode and before Hush / VAD / STT**, at 48 kHz (or the native
  rate) mono PCM. This is the same point as this lab's capture point (1).
- **Timing metadata.** The server receive wall-clock (UTC, ms) of the first decoded frame, and RTP timestamps. That
  lets segments be aligned to the client's `utc_end` in the segment JSONs and to the stimulus by envelope correlation.
- **What Hush did.** The same audio **after Hush** (if Hush outputs audio), so Hush's own effect is measured, not
  assumed.
- **STT results.** The STT input sample rate and resampler, and the deepgram/nova-3 transcripts with word timestamps
  for each segment.
- **STT comparison to run.** STT accuracy on the lab's post-APM clips for A against B, and for A against an ECNS-off
  control. Those clips are **prepared**:
  - 59 aligned clip pairs (post-APM and pre-APM), each 30.4 s starting 0.2 s before the stimulus, 48 kHz mono, from
    runs 1–2. They sit in `tools/aec_lab/captures/stt_clips/` (local, git-ignored), made by `tools/aec_lab/stt_clips.py`.
  - `manifest.json` lists for each clip: config, engine read-back, stimulus file, stimulus offset, segment end UTC,
    levels, and the reference text (sentence order and start times; TTS, Modern Standard Arabic).
  - A copy of the manifest, with no audio, is in `docs/qa/evidence/2026-11-26/mic-distortion/stt_clips_manifest.json`.
  - The audio is handed over on request.
- **Privacy.** Capture under owner consent only; no real-user audio retained beyond the test.

## 7. Artifacts

**Tooling** (all in `tools/aec_lab/`):
- `lab.py mic` adds `CAPTURE`, `PROCESSING`, "X!" restart configs, the tap server, dumpsys snapshots and `--stop`.
- `analyze_mic.py` (including `mic_class_gains.json`), `summarize_mic.py`, `route_readback.py`, `stt_clips.py`,
  `make_mic_refs.py` and `refs/mic_refs.sha256`.

**App, dev-only.** `apps/ameer-assistance-app/lib/dev/aec_lab.dart` adds the RPCs `lab.set_capture` (with `restart`),
`lab.tap` and `lab.stop`. These work only with devTools and the lab URL/token defines; the tap also needs
`NEXA_AEC_LAB_TAP_PORT`. **No production code or production default changed.**

**Evidence** (`docs/qa/evidence/2026-11-26/mic-distortion/`): metrics only, no audio.
- `summary.csv` covers runs 1–3, one row per configuration block.
- `stt_clips_manifest.json`.
- `run1/`, `run2/` and `run3/`: `mic_metrics.{json,csv}`, `mic_class_gains.json`, `metrics.json` (analyze.py),
  `route_readback.json` (run 1: empty) and `run.json`.
- `run1/` and `run2/` also hold `plots/gain_*.png` and `plots/spectrum_NEQ30_v3.png`.

**Runs.**

| Run | UTC | Configs (blocks) |
|---|---|---|
| run1 `20261125-233805-mic` | 23:38–00:13 | A, B, C, D, E, then A, B, C (quick), A-notap |
| run2 `20261126-002015-mic-r2` | 00:20–00:57 | A!, B, E!, F, A!, G, C!, A! |
| run3 `20261126-010204-mic-r3` | 01:02–01:15 | C!, A!, C!, E!, C! (quick: NE30, NEQ30, NCQ30) |

- **Invalid attempts (kept local, excluded).** The first run-2 attempt doubled the post recording after a mic
  republish (lab.py recorded the old and the new track); fixed. The second timed out on the tap RPC; fixed by making
  `stop()` non-blocking.
- **Ending the phone session after run 1.** The phone's lab session held `MODE_IN_COMMUNICATION` after run 1. It was
  ended through the app's own `stop()`, triggered by a temporary hot-reload hook that was not committed.
- **Later runs** ended through `lab.stop`.
- **Force-stop:** used once, through the gate (`MODE_NORMAL`, no owner), to relaunch the lab app before run 3.
- **Install gate:** passed before every install.

## 8. Status

| Item | Status |
|---|---|
| Processing read-back, engine, every segment | PASS |
| Processing read-back, OS (AudioFlinger / AudioService) | PASS for runs 2–3, every block; NOT TESTED for run 1 (no snapshots) |
| What makes the HAL ECNS go off | NOT TESTED / unknown (3 of 11 captures or switches with NS disabled; 0 of 5 fresh captures with the production effects, plus 1 at an intermediate level in an invalid run) |
| Pre-APM tap (after HAL, before APM) | PASS (validated) |
| Raw microphone before the HAL on the same route | NOT TESTED (not reachable from an app) |
| Where distortion first appears | Measured: HAL ECNS (pre-APM) |
| WebRTC AGC effect (A against B, F against E!) | Measured: +1.3 to +3.8 dB, linear, raises residual echo 3–4.5 dB |
| HPF effect (C against D) | Measured: none |
| WebRTC NS effect | NOT TESTED in production mode (not active there); in G only together with AEC3 |
| STT accuracy, production deepgram/nova-3 | NOT TESTED (needs backend) |
| STT, local Whisper | NOT TESTED (whisper CLI present, torch missing; nothing was installed) |
| Human / Iraqi speech | NOT TESTED. The stimulus was TTS (`say -v Majed`, Modern Standard Arabic). The only speech in the repo is the wake-word fixtures (`amir_majed.wav`; `packages/nexa_assistant/.../fixtures/enroll_*.wav`, `pos_*.wav`): short wake-word clips whose consent status was not verified, so none was used |
| Quiet / distant talker beyond −15 dB, other volumes, earpiece / Bluetooth / wired | NOT TESTED |
| VOICE_RECOGNITION / UNPROCESSED capture route | NOT TESTED (needs a flutter_webrtc change) |
| Fix applied | NOT IMPLEMENTED (by design) |
| Other OEMs, iOS, release build | NOT TESTED |
