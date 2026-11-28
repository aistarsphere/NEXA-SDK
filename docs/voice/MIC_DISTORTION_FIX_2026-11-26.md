# Microphone distortion: fix and evidence (Nubia NX679J, 2026-11-26)

This continues `MIC_DISTORTION_2026-11-26.md` (the investigation). The investigation was not restarted.

**Labels.**
- PASS / FAIL / BLOCKED / NOT TESTED.
- **MEASURED** means a number from a capture.
- **HYPOTHESIS** means an inference not yet measured.

**Scope.**
- **Device.** One phone, on the loudspeaker route at volume 3.
- **Stimulus.** macOS `say -v Majed`: TTS, Modern Standard Arabic, played from the Mac speaker at 100 %.
- **Not covered.** No human or Iraqi speech, no iOS.

## Summary

| Configuration | Speech clarity (measured) | Gain added by WebRTC | Echo p90 / VAD-risk | Double-talk (near-end corr) |
|---|---|---|---|---|
| **Current** (platform AEC/NS + software AGC) | **HAL path:** word onsets lost against the word body. Emphatics −17.6 to −19.8 dB (median), fricatives −9.1 to −10.9, stops −5.8 to −6.2. Envelope corr 0.65–0.74. WebRTC's own part ≤ 1 dB. | **+1.3 to +4.8 dB**, slowly wandering (std 0.7–1.5); noise between words +4 to +5 dB | Quiet room (runs 1–2): −69 / −71 dBFS, 3.9 / 5.2 %. Residual echo after APM +3.2 to +10.5 dB over pre-APM | 0.68–0.71 (quiet room; session 2 clean 0.70) |
| **AGC OFF** (fix, shipped for the Nubia) | Same as current (the HAL dominates). WebRTC consonant/vowel, onset and 2–8 kHz changes not distinguishable from current | **−0.3 dB** (Opus only); no gap lift; wander 0.3–0.6 | Quiet room: −64 dBFS, 4.6 % (single runs, within variation). Residual echo after APM −0.1 to −0.8 dB over pre-APM | 0.59–0.68 (quiet room); 0.63 / 0.68 (session 2 clean) |
| **Alternative source** VOICE_RECOGNITION + WebRTC AEC3 (lab only) | **Onsets kept:** emphatics +0.4 to +1.2 dB, fricatives +3.2 to +5.7, stops −2.8 to −3.8. Envelope corr 0.74–0.92. No HAL levelling | Needs AGC: +11.5 dB (pre −29.5 loud / −39.7 quiet) | **BLOCKED** (room noise): one borderline-clean segment −63.7 dBFS / 0.6 %; others noise-dominated | **Inconclusive:** 0.49–0.72 (borderline-clean 0.60 / 0.70) |

**Confirmed root cause (MEASURED).** The distortion is created **before WebRTC**, by the Qualcomm Fluence ECNS of the
Nubia HAL on the VOICE_COMMUNICATION / VOIP_TX route. It:
- levels speech (+12 to +18 dB; a 15 dB quieter talker comes out only 4.6–5.1 dB quieter);
- limits peaks by about 4 dB;
- dulls vowels in 2–8 kHz;
- **suppresses word onsets.** Emphatic onsets are about 18–20 dB down against the stimulus; fricative onsets about
  9–11 dB, stop onsets about 6 dB.

The same words captured through VOICE_RECOGNITION, which has no HAL processing, keep their onsets. WebRTC's software
AGC adds slowly wandering gain on top and lifts noise and residual echo between words. It does not change consonant
or vowel balance.

**Uncertain.**
- Whether this is what users hear as "unclear consonants". That needs human Iraqi speech and production STT; both are
  NOT TESTED.
- Echo and double-talk with the alternative source: the room was noisy.
- Other phones.

**Best configuration now: AGC OFF on the measured Nubia.** It removes a redundant gain stage. Turning it off was
measured not to change:
- the AEC, which is upstream on the platform path;
- clipping;
- consonant or vowel balance.

It **does not** fix the HAL distortion. The alternative source fixes the clarity measures, but is not adopted, for
three reasons:
- its echo result is BLOCKED;
- its double-talk result is inconclusive;
- it needs a forked flutter_webrtc.

**Fix implemented.**
- **Commit** `7f069c2`.
- **Scope:** Android, listed device (`nubia nx679j`), automatic mode.
- **Trigger:** once the engine reports the platform AEC with the software AGC, the running microphone is switched to
  the same options with the AGC off and read back. The read is retried for up to 3 s after a publish.
- **Unchanged:** publish options, iOS, forced modes, mute, playback and interruption.
- **Revert:** `NEXA_SOFTWARE_AGC_WITH_PLATFORM_AEC=true`.
- **Tests:** unit-tested in `packages/nexa_realtime/test/software_agc_test.dart`.
- **Real calls:** two, on the production gateway (`docs/qa/evidence/2026-11-26/mic-distortion/real_call_2026-11-26.md`).

**Scope decision for the owner.** The device list holds only the measured phone. On phones whose platform path does
not level the voice, the software AGC is the only make-up gain: on quiet input it added +11 dB. Extending the list
needs a measurement per device; this lab does it in about 30 minutes.

---

## Phase 1: review of the existing captures (quiet room, runs 1–3, nothing re-run)

**A (AGC on) against B (AGC off).**

| Point | Result | Label |
|---|---|---|
| Gain | A +1.3 to +3.8 dB, B −0.3 dB (Opus); A rises about 1.5 → 5 dB over 30 s on quiet speech | MEASURED |
| Clipping | none (A: ≤ 1 sample ≥ 0.999 in one 36 s segment) | MEASURED |
| Compression / dynamics | slope post on pre 0.96–1.02 (A) and 0.99–1.07 (B); gain wander 0.5–1.0 against 0.1–0.5 dB | MEASURED |
| Clarity, consonant-like against vowel-like frames (paired, level-independent) | WebRTC change −0.5 to −1.4 dB (A) and −0.8 to −1.4 dB (B): no difference | MEASURED |
| Clarity, 2–8 kHz tilt post − pre | A −0.2 to −2.4, B −1.0 to −2.0 dB: no difference (Opus/HPF in both) | MEASURED |
| Stop bursts | too few onset frames in those stimuli (8–9) | NOT TESTED there (done in phase 2) |
| Residual echo | post − pre: A +3.2 / +4.5 dB, B −0.3 to −0.8 dB. Absolute p90 A −69 / −71, B −64 dBFS; VAD-risk 3.9 / 5.2 % against 4.6 % (single runs, within run-to-run variation) | MEASURED |
| Noise between words | post − pre gap: A +1.3 to +5.6 dB (one outlier, +21.5), B −0.3 to −1.4 dB | MEASURED |
| HAL distorts before WebRTC | level compression, peak limiting, vowel 2–8 kHz dulling, envelope (investigation §2.3) | MEASURED |
| HAL causes unclear consonants | from the old stimuli: consonant frames kept their level against vowels; onsets were not testable | HYPOTHESIS then (onsets measured in phase 2/3) |

## Phase 2: A against B on the Nubia (`20261126-091957-mic-p2ab`, `20261126-101755-mic-p2echo`)

**Design.**
- Fresh capture per block, as at call start (`A!` / `B!` = `lab.set_capture` with `restart`), alternated
  A!, B!, A!, B!, A!, B!.
- Run p2ab: 6 blocks of isolated words (stops, emphatics, fricatives), loud and −15 dB; consonant-dense sentences,
  loud and −15 dB; echo (S30); double-talk (DT60).
- Run p2echo: 6 more blocks with echo and double-talk only.

**HAL ECNS state per capture.** All 12 blocks had Fluence AEC and NS enabled (`yyn`, OS read-back of the first
segment) and pre-APM levels in the "on" range. No ECNS-off capture occurred, so none was excluded.

**Session effect.** The quiet clips arrived at −22.2 dBFS before WebRTC, against −19.5 in the investigation
session. Compare A/B within this session only.

**Room.** The room was not quiet in this session: pre-roll floors −24 to −56 dBFS in many segments, people talking.
Echo and double-talk segments are therefore split into **clean** (floor ≤ −55 dBFS) and **noisy**.

**Results** (mean [min..max] over the 3 blocks per config, `ab_stats.json`):

| Metric | A (AGC on) | B (AGC off) | Beats run-to-run variation? |
|---|---|---|---|
| Gain, loud words / loud sentences | +2.4 [1.8..3.6] / +1.5 [1.4..1.7] | −0.3 / −0.3 | yes |
| Gain, quiet words / quiet sentences | +4.8 [4.4..5.6] / +4.8 [4.7..4.9] | −0.3 / −0.3 | yes |
| Gain wander (500 ms std) | 0.7–1.5 | 0.3–0.6 | yes |
| Noise between words, post − pre | +4.4 to +5.3 (1.7..8.2) | −0.4 to +1.6 | yes |
| Consonant-like against vowel-like (WebRTC part) | −0.7 to −1.7 | −1.1 to −1.4 | no difference |
| 2–8 kHz tilt (WebRTC part) | −0.7 to −2.2 | −1.2 to −1.9 | no difference |
| Word onsets against word body (WebRTC part), stops / emphatics / fricatives, median | +0.1 / −0.8 / −0.8 | −0.4 / −0.9 / −0.5 | no difference |
| Clipping (≥ 0.98) | ≤ 0.001 % (peak −0.0 dBFS once) | 0 | — |
| Residual echo, post − pre (room-independent) | +4.0 to +5.7 (p2ab), +6.3 to +10.5 (p2echo) | −0.1 to −0.5 | yes |
| Echo, clean segments: post p90 / VAD-risk | −48.0 / 10.9 % (n=1) | −50.8 / 9.2 % (n=2) | — (absolute echo in this room: BLOCKED) |
| Double-talk, clean segments | 0.70 (n=1) | 0.68, 0.63 (n=2) | no significant difference; noisy 0.51–0.72 for both |

**Stop-burst claim.** The quiet-words burst-against-vowel figure (A −2.57 against B −0.56) did not replicate on the
alternative source. That claim is now a **HYPOTHESIS**, not a reason for the fix.

## Phase 3: alternative capture source (`20261126-094939-mic-p3vr`)

**How it was built (lab only).**
- `tools/aec_lab/lab_source_build.py` builds a lab APK with a temporary, never-committed `pubspec_overrides.yaml`
  pointing at a patched copy of flutter_webrtc 1.6.2+hotfix.4. The copy sits outside the repository and is deleted
  after the build, and `pubspec.lock` is restored.
- The patch adds `androidAudioSource` → `JavaAudioDeviceModule.Builder.setAudioSource`.
- The lab app passes `voiceRecognition` with `androidUseHardwareAudioProcessing: false`.
- The released plugin ignores the key, so there is no production effect.

**Read-back (PASS).**
- **OS:** source `AUDIO_SOURCE_VOICE_RECOGNITION` (6), back mic, flags NONE (no VOIP_TX). The Fluence AEC and NS
  effects are registered but not enabled (`ynn`).
- **Plugin log:** "NEXA LAB: audio source 6".
- **Echo cancellation actually running:** engine AEC / NS = **software / software**, i.e. WebRTC AEC3. AGC was
  software in A! and G, disabled in B!.

**Results.**
- **Clarity: better on every proxy (MEASURED).**
  - Word onsets against body: emphatics +0.4 to +1.2 dB (HAL path −17.6 to −19.8). Fricatives +3.2 to +5.7 (HAL −9.1
    to −10.9). Stops −2.8 to −3.8 (HAL −5.8 to −6.2).
  - Pre-APM envelope correlation 0.74–0.92.
  - 2–8 kHz against stimulus −2.5 to +0.4 dB (HAL path −3 to −7).
- **Level.** −29.5 dBFS loud and −39.7 quiet before WebRTC, with no levelling: a 15 dB step stays about 10 dB. With
  the AGC on it adds +11.5 dB; without it, quiet talkers arrive at about −40 dBFS. **AGC is needed on this source.**
- **Echo: BLOCKED.** AEC3 was running, but the room floor was −44 to −64 dBFS during the run. One borderline-clean
  segment (B!, floor −60.8) gave post p90 −63.7 dBFS and VAD-risk 0.6 %. The noisy segments gave −40 to −60 dBFS and
  2–27 %.
- **Double-talk: inconclusive.** 0.49–0.72; the borderline-clean ones 0.60 / 0.70. This is not the 0.33–0.40 failure
  of software AEC on the HAL path, nor clearly at the production level of 0.68–0.71.
- **Verdict: NOT ADOPTED.**
  - Echo is BLOCKED and double-talk inconclusive.
  - It needs a flutter_webrtc fork, or an upstream option for the audio source.
  - Next step: repeat p3vr against A! in a quiet room (the floor must stay ≤ −70 dBFS), with 3 repeats.

## Phase 4: LiveKit path, measured on the same aligned segments

For every segment above, these are compared on one timeline:
- the pre-APM tap (AudioRecord after the HAL, before WebRTC);
- the phone's outgoing track as the LiveKit server receives it (post-APM, post-Opus 48 kbps, decoded by the Mac
  agent).

**What the step from tap to outgoing track adds:**
- WebRTC gain: AGC as above; −0.3 dB without it.
- A 2–8 kHz tilt of −1 to −2 dB (Opus/HPF).
- A −0.5 to −2 dB change in consonant against vowel, and in onset against body, in every configuration.

Nothing in this step comes close to the HAL's onset loss.

**Backend capture spec (UNVERIFIED; no backend access).** The backend should capture, per voice session:
- the user track after LiveKit Opus decode and before Hush / VAD / STT, mono PCM at the native rate;
- the same audio after Hush;
- the server receive UTC of the first frame and the RTP timestamps;
- the STT input format;
- the deepgram/nova-3 transcripts with word timestamps.

Compare them with the aligned clips in the manifests (`stt_clips_manifest.json`, `samples_fix_manifest.json`). No
independently recorded microphone stream was used or labelled as WebRTC output.

## Phase 5: fix and real-call verification

The fix and the real-call checks are summarised above. Real-call details:
- **AGC:** read back disabled at +1 s in call 1, after mute and unmute, and on call 2 once the microphone was on.
- **Route unchanged:** VOICE_COMMUNICATION / VOIP_TX with Fluence AEC/NS.
- **Mute:** silence only (+0 packets/s).
- **End of call:** microphone released (`MODE_NORMAL`, no recording).
- **Two-way turns:** server speech starts and agent replies were present.
- **Quiet-utterance recognition:** NOT TESTED. The room speech made attribution impossible.

## Before / after samples (local, git-ignored, never committed)

All files are in `tools/aec_lab/captures/samples_fix/`. Each clip comes as `.post.wav` (what the server receives) and
`.pre.wav` (tap). Only segments with a pre-roll floor ≤ −60 dBFS (no room speech) are included; `manifest.json` gives
the reference text and offsets.

**Before / after the fix** (same session, consonant-dense sentences):
- **Before** (current), quiet: `20261126-091957-mic-p2ab__0_A!__NCQ30_v3.post.wav`
- **After** (AGC off), quiet: `20261126-091957-mic-p2ab__1_B!__NCQ30_v3.post.wav`
- **Before**, loud: `…__2_A!__NC30_v3.post.wav`
- **After**, loud: `…__3_B!__NC30_v3.post.wav`

**Alternative source** (VOICE_RECOGNITION + AEC3, AGC off):
- `20261126-094939-mic-p3vr__1_B!__NCQ30_v3.post.wav`
- `…__1_B!__NWQ30_v3.post.wav`
- For the HAL path, the matching quiet-words clip with a clean floor is `…p2ab__4_A!__NWQ30_v3`.

## Status

| Item | Status |
|---|---|
| Phase 1 review | PASS |
| A/B repeats with the ECNS state per capture (12 captures, all ECNS on) | PASS |
| A/B gain, noise and residual-echo difference beyond run-to-run variation | PASS |
| A/B clarity difference | none measured (AGC is not the clarity problem) |
| A/B absolute echo in this session | BLOCKED (room noise); quiet-room runs 1–2 used |
| Double-talk with AGC off | PASS (no significant change; B never higher than A, watch item) |
| Alternative source, read-back of software AEC | PASS |
| Alternative source, clarity | PASS (measured better) |
| Alternative source, echo | BLOCKED (room noise) |
| Alternative source, double-talk | inconclusive |
| UNPROCESSED source | NOT TESTED (VOICE_RECOGNITION already bypassed the HAL processing; echo blocked first) |
| Fix implemented (AGC off, Nubia only) | PASS: commit `7f069c2`, `tool/check.sh` PASS |
| Real call: AGC off read-back, mute, end-call release | PASS |
| Real call: quiet utterance recognised | NOT TESTED (room speech) |
| Production STT accuracy, human / Iraqi speech, other phones, iOS | NOT TESTED |

## Quiet-room retest of the alternative source: BLOCKED (2026-11-26, about 13:00 UTC)

**Requested.** VOICE_RECOGNITION + AEC3 against the shipped configuration (automatic, AGC off, `7f069c2`), 3 repeats
each, in a quiet room. UNPROCESSED was to follow once if VOICE_RECOGNITION passed.

**What was ready.**
- Lab APKs for all three runs were built and then deleted:
  - the normal route with the fix;
  - VOICE_RECOGNITION;
  - UNPROCESSED.
- They were built with `lab_source_build.py`, which patches a plugin copy outside the repository; the checkout and
  `pubspec.lock` are unchanged.
- **Room-noise gate:** `lab.py --max-floor -65` (commit `f891a1d`). It re-records any segment whose silent pre-roll
  (post-APM capture or pre-APM tap) is louder than −65 dBFS. In earlier captures, the HAL path gates the tap to
  digital silence, about −110 dBFS, so on that path the gate only catches room sound loud enough to open it. In the
  noisy session the VOICE_RECOGNITION tap pre-roll was −40 to −62 dBFS.

**Why BLOCKED.**
- **Nubia gone:** the Nubia NX679J (`bf5c6761`) dropped off USB before the first gated install. It did not come back
  within about 15 minutes.
- **Wrong phone attached:** another phone (Xiaomi `25010PN30G`, Android 16, `2ba15772`) is attached instead. It was
  only identified, read-only, and was not used: the comparison has to be on the same device, and that phone was not
  assigned to this task.

**What ran.** No capture was taken, nothing was installed, and no LiveKit server or `adb reverse` was started.

**Verdict for the alternative source: INCONCLUSIVE.** It stays NOT ADOPTED until this retest runs on the Nubia.

**To resume.**
1. Connect the Nubia.
2. Rebuild the three lab APKs.
3. Run `lab.py mic --configs 'B!,B!,B!' --matrix ab --max-floor -65` on the route build.
4. Run `--configs 'A!,A!,A!'` on the VOICE_RECOGNITION build (AEC3, AGC software).
5. Then run one block on the UNPROCESSED build.

## Other phones, same day (later): Xiaomi, then Huawei. Partial; C/D and real calls BLOCKED

The owner asked for the whole plan to be run on one other phone, because the Nubia was unplugged:
- A (production automatic), B (AGC off), C (VOICE_RECOGNITION + AEC3), D (UNPROCESSED);
- the 8 real-call checks.

**Each phone stands alone.** Numbers are compared only within one device; none of them is comparable with the Nubia.

### Xiaomi 25010PN30G (Android 16)

**No measurement.**
- **Attempt 1:** the phone joined the local LiveKit and published. ICE stayed on UDP for about 20 s, then the server
  logged `PEER_CONNECTION_DISCONNECTED` and the lab's RPC timed out. The full app log was saved locally. This resembles
  the "LiveKit gave up about 20 s after the session was created" failures seen on this phone in production calls; it
  is a pointer, not a diagnosis.
- **Attempt 2:** interrupted when the phone was unplugged.
- **State left:** the Xiaomi still has the lab debug build. It could not be restored because it was unplugged.

### Huawei CTR-L81 (Android 12, EMUI)

`docs/qa/evidence/2026-11-26/mic-distortion/huawei-ctr-l81/`

**Route.** The OS read-back is the same as on the Nubia:
- VOICE_COMMUNICATION, VOIP_TX;
- Qualcomm Fluence AEC/NS enabled;
- engine platform / platform, AGC software in A and disabled in B.

**Room.** The room was quiet by the relative guard. This phone's silent floor is stationary at about −42 dBFS, so the
absolute −65 dBFS guard could not be used.

**Coverage.** A: 1 full block plus 4 near-end segments; B: 1 full block. The phone then dropped (screen-off → network
loss).

| Huawei | Speech clarity (measured) | Gain added by WebRTC | Echo p90 / VAD-risk (S30, n=1) | Double-talk |
|---|---|---|---|---|
| **A** production automatic (AGC on) | **Driver keeps word onsets:** onset against body, before WebRTC — stops −3.6 to −5.5 dB, emphatics −2.6 to +0.9, fricatives +2.7 to +4.7. Envelope corr 0.86–0.93. WebRTC consonant/vowel change −0.9 to −2.0 dB | +0.7 dB loud, +2.9 to +3.8 dB quiet (n=2) | −58.3 dBFS / 4.6 %; residual echo after APM +1.5 dB | 0.91 (n=1) |
| **B** AGC off | Same driver behaviour: onsets −1.6 to −3.6 / −2.6 to −4.0 / +2.2 to +3.4. Envelope corr 0.89–0.95 | −0.3 to −0.4 dB (Opus) | −63.6 dBFS / 2.5 %; residual echo after APM −4.0 dB | 0.91 (n=1) |
| **C** VOICE_RECOGNITION + AEC3 | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| **D** UNPROCESSED | BLOCKED (C not tested) | — | — | — |

**Findings (MEASURED, small n).**
- **No onset loss on this driver path:**
  - The Huawei's VOICE_COMMUNICATION path does not show the Nubia's onset loss. Emphatic onsets come out at −4 to
    +0.9 dB against the stimulus, against about −18 to −20 dB on the Nubia.
  - The speech envelope is well kept (0.86–0.95).
  - Level compression is milder: a 15 dB quieter talker comes out 10.4 dB quieter.

  The distortion mechanism measured on the Nubia is therefore **device-specific**.
- **Would AGC-off help this phone? Same direction as the Nubia, smaller in size, not proven.**
  - AGC adds 0.7–3.8 dB, and +1.5 dB to residual echo, against −4.0 dB without it.
  - VAD-risk 4.6 % against 2.5 %, with one sample each, so not significant.
  - Double-talk is the same (0.91).
  - The device list in `7f069c2` stays Nubia-only.

**Is the alternative source safe to adopt on this phone? INCONCLUSIVE** (not tested). Its reason to exist is also
weaker here, because this driver path does not destroy onsets.

**Real-call checks (Part 2), all BLOCKED.**
1. Connect ×3. 2. Two-way. 3. Mute. 4. Barge-in. 5. End-call release. 6. Settings configuration. 7. Background /
foreground. 8. No FATAL.

**Cause:**
- The Huawei lost Wi-Fi at about 18:00 and did not reconnect (`Active default network: none`).
- With no network, both the production gateway and the lab client fail (`NetworkException`).
- **EMUI finding:** turning the screen off ended the lab call within about 20 s.

**State left.**
- Huawei: normal debug build from the main checkout (gated install), idle in `MODE_NORMAL`.
- Screen timeout restored to 5 min; stay-awake setting left as found (7).
- `adb reverse` removed; LiveKit server stopped; lab token and lab APKs deleted.
- Mac output volume restored to 94.

## Huawei CTR-L81: alternative source (C) and real calls, completed (2026-11-26, about 20:30–21:12 UTC)

The Huawei was back on Wi-Fi.

**Run conditions.**
- Screen kept on (`svc power stayon`, 30 min timeout, restored afterwards); app in the foreground.
- Relative room-noise guard (`d449959`). The silent baseline for this run was median −68.8 / p90 −44.9 dBFS. One
  segment was re-recorded; nothing contaminated was kept.

**What C ran on.** VOICE_RECOGNITION through the lab-only plugin patch (copy outside the checkout), 3 fresh-capture
repeats.

**Read-back for every C capture.**
- OS: `AUDIO_SOURCE_VOICE_RECOGNITION`, flags NONE, Fluence AEC/NS registered but **not** enabled.
- Engine: AEC / NS / AGC = **software / software / software**. WebRTC AEC3 ran in all 18 segments.

| Huawei | Speech clarity (measured, level-independent) | Gain | Echo p90 / p99 / VAD-risk | Double-talk |
|---|---|---|---|---|
| **A** production automatic (AGC on), already measured | Onsets against body, before WebRTC: stops −3.6 to −5.5 dB, emphatics −2.6 to +0.9, fricatives +2.7 to +4.7. Envelope after WebRTC 0.87–0.94. High-band tilt against stimulus, end to end, −4.9 to −8.1 dB | Path delivers −10.8 / −21.2 dBFS (loud / quiet); WebRTC adds +0.7 / +2.9 to +3.8 dB | −58.3 dBFS / −40.3 / 4.6 % (n=1; the residual is the room floor) | 0.91 (n=1) |
| **B** AGC off, already measured | Same as A; envelope 0.91–0.95; end-to-end tilt −4.3 to −7.8 dB | −0.3 / −0.4 dB | −63.6 / −42.6 / 2.5 % (n=1) | 0.91 (n=1) |
| **C** VOICE_RECOGNITION + AEC3, AGC on (n=3) | Onsets before WebRTC: stops −4.3 to +1.2, emphatics −1.2 to +1.8, fricatives +1.0 to +6.6, so no better than A. AEC3/NS then lowers fricative onsets by 0.8–4.7 dB. Envelope after WebRTC 0.77–0.91. End-to-end tilt −0.3 to −8.0 dB | Path delivers **−36.2 / −46.4 dBFS, about 25 dB below A**. WebRTC AGC adds only +11.6 dB, so C reaches the server **about 13 dB quieter than A**. Reaching A's level needs about +25 dB | **−86.7 / −61.9 to −83.2 dBFS / 0.03 %** | **0.63–0.64** (0.638 / 0.630 / 0.643) |
| **D** UNPROCESSED | NOT TESTED (C failed) | — | — | — |

**Verdict for the alternative source on the Huawei: NO (rejected).**
- **Double-talk is clearly worse:** 0.63–0.64 over three tight repeats, against 0.91 on the shipped path.
- **Level:** the source arrives about 25 dB lower and would need about +25 dB of make-up gain. The AGC gives 11.6 dB.
- **Clarity:** better by no measure, because this phone's driver path already keeps word onsets.
- **Echo:** suppression with AEC3 is excellent, but that does not offset the above.

UNPROCESSED was not tested, by the rule "only if C passes".

**Is AGC-off worth it on the Huawei?** B is equal or better on every measure (n=1–2), consistent with the Nubia. Not
enough repeats to add the device to the list in `7f069c2`.

### Real production-gateway calls on the Huawei (normal debug build, main checkout `2cfce6b`, gated install)

| # | Check | Result | Evidence |
|---|---|---|---|
| 1 | Connect 3 times; connect time; LiveKit timeout | **PASS:** 3 of 3 connected, no timeout. Tap to first non-"connecting" phase: about 20 s, 12–24 s and 15.5 s (screenshot polling, ±2 s). Slow but within the 25 s handshake window | debug panel phase |
| 2 | Two-way conversation (Mac `say -v Majed`) | **PASS:** speech start → transcribing → thinking → agent speaking; agent replies complete | panel phases; server speech-start counter |
| 3 | Mute: silence only, reply keeps playing | **PASS:** muted during the agent's reply; mic packets +0/s; no interruption; the reply played to the end (transcript completed, phase returned to listening); unmute resumed +50 packets/s | panel |
| 4 | Barge-in; no self-interruption from echo | **PASS:** a 45 s agent reply with interruptions 0 (no echo self-interruption); TTS barge-in raised interruptions 2 → 3 and the agent stopped (phase listening). **Caveat:** people in the room produced two extra interruptions and user turns before the barge-in; those were not echo (transcripts were room speech, not quoted) | panel counters |
| 5 | End call: mic released, `MODE_NORMAL` | **FAIL (finding).** `MODE_NORMAL` was restored, but about 2–3 s after "end call" the app **opened a new VOICE_COMMUNICATION recording** (`rec update riid 327` at 00:03:55, and `rec start riid 351` after call 2), not silenced. It stayed open on the "call ended" screen (more than 4 min after call 1, until the next call). It closed only when the call screen was left (X): `rec stop` at 00:10:19, then no recording. Not seen on the Nubia (released within 5 s, twice). **Hypothesis, not verified:** LiveKit's Android `startCapture` → `prewarmRecording()` path, which is only stopped by `stopLocalRecording`, runs again after teardown | `dumpsys audio` RecordActivityMonitor / audio event log |
| 6 | Settings "Voice call configuration" shows server values | **PASS:** session `vs_GuJrkaIK74hvsjUbDm3KBA`; Platform default, version 31; STT openrouter · google/gemini-3.5-transcribe; LLM openrouter · anthropic/claude-haiku-5.5; TTS openrouter · google/gemini-3.1-flash-tts-preview; voice Leda; noise isolation **off · bypassed**; read 2026-11-26 21:09:45 UTC. Note: STT is no longer deepgram/nova-3 and Hush is bypassed in this server configuration | settings screen |
| 7 | Background / foreground during a call | **PASS** (22 s): process alive, `MODE_IN_COMMUNICATION` held, recording not silenced. Back in the foreground the call was still listening with +48 packets/s. EMUI did not kill or silence it in 22 s. Longer backgrounding NOT TESTED. Earlier finding stands: **screen-off** ended a lab call within about 20 s | `dumpsys audio`, panel |
| 8 | No FATAL | **PASS:** crash buffer empty; one app process (pid unchanged) through all 3 calls | `logcat -b crash`, `pidof` |

**Privacy.** People were talking in the room during the calls. Their speech reached the server as user turns; it is
not quoted or kept here.

**Samples** (local, git-ignored):
- `tools/aec_lab/captures/20261126-144558-mic-hw-ab/0_A!__NCQ30_v3.wav` (A)
- `…/1_B!__NCQ30_v3.wav` (B)
- `tools/aec_lab/captures/20261126-203948-mic-hw-vr/0_A!__NCQ30_v3.wav` (C)

Each has a matching `.pre.wav` tap.

**State left.**
- Huawei: normal debug build (main checkout), home screen, idle, `MODE_NORMAL`, no recording. Screen timeout
  restored to 5 min; stay-awake setting as found (7).
- `adb reverse` removed; LiveKit server stopped; lab token and lab APKs deleted.
- Mac volume 94.
- No production code change; nothing pushed.

## Follow-up 2026-11-28: "mic reopens after end" (Huawei), code analysis

Branch `integration/sdk-hardening`. No device was used; the device check is still open.

**Facts from code.**
- The reopened recording is `VOICE_COMMUNICATION`: WebRTC's audio device module. The `star_sphere_assistant` wake
  listener records with `VOICE_RECOGNITION`, so it is not the source.
- livekit_client 2.13.1 `LocalAudioTrack.startCapture` calls `Native.startLocalRecording` on Android, which is the
  WebRTC ADM's `prewarmRecording`. In webrtc-sdk `150.7871.01` (bytecode read) that starts an `AudioRecord` without
  setting `clientCalledStartRecording` or `nativeCalledStartRecording`. WebRTC's own `stopRecording` runs only after
  its own start, so a prewarmed capture with no sending stream is closed only by `requestStopRecording`
  (`stopLocalRecording`). livekit_client calls that only from its pre-connect buffer.
- `LiveKitVoiceTransport.connect` awaited platform reads before it created the room. A `disconnect()` in that window
  was a no-op, so a join (for example a recovery rejoin) could finish after the call ended and keep a room open.
  Such a late join does **not** publish the microphone (`_startEarlyMic` runs only while connecting or reconnecting),
  so this path alone cannot open a `VOICE_COMMUNICATION` recording.
- Leaving the call page calls `end()`, but on an already-ended call `VoiceEndRequested` emits no command (no
  `DisconnectTransport`). What closed the recording when the page was left is therefore NOT explained by the code.

**Root cause: NOT FOUND.** Two leak paths are closed defensively; neither is proven to be the Huawei trigger. Not
examined: `call_audio.dart` beyond the hold path and the realtime Kotlin plugin (`NexaRealtimePlugin`).

**Defensive changes (commit "Voice: no microphone or room after the call ends").** The join is abandoned when the call is torn
down while it starts. A publish that finishes after teardown releases its capture. After every room teardown the SDK
sends `stopLocalRecording` on Android only (in the engine the stop is conditional, so it never stops a capture that
WebRTC itself started). Between "end" and leaving the room, the track sends silence.

**Device check to run.** Huawei CTR-L81, three calls: end each and stay on the "call ended" screen for 2 minutes.
In `dumpsys audio`, no `VOICE_COMMUNICATION` recording may be active 5 s after end, and `MODE_NORMAL` must be set.
Include the `voice.microphone_late` and `voice.recover_done` (`aborted_by_end`) diagnostics if they appear. Also
re-check the changed end path: mute then end, and a second call (iOS included) starts unmuted with audio.
