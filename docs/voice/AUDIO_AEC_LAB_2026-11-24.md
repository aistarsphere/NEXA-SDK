# Echo cancellation on the Nubia NX679J, measured with the AEC lab (2026-11-23/24)

This document **replaces the measurement part** of `AUDIO_AEC_INVESTIGATION_2026-11-23.md`. The architecture audit,
the code changes, and the diagnostics described there still hold. The device runs that let the LLM produce the agent
speech are **invalid as echo-canceller comparisons** (section 1).

- **Device.** Nubia NX679J, Android 13. App: debug build, so the CPU numbers include JIT overhead.
- **Route.** Loudspeaker only.
- **Runs.** 2026-11-23, 21:17–22:01 UTC.
- **User speech.** All "user" speech in the lab was a fixed WAV of Arabic text-to-speech (macOS `say -v Majed`),
  played from the Mac speaker next to the phone. **It was not a human.**

Status labels: PASS / FAIL / BLOCKED / NOT TESTED / NOT IMPLEMENTED.

---

## 1. Earlier results that are INVALID (old method)

**Why they are invalid.** In these runs the LLM decided what was said and for how long:

- it often refused or gave answers of only 5–8 s;
- some calls hit server errors;
- people were talking in the room during the "silent" windows.

Some segments had almost no agent audio, and the speech the server detected came from people in the room, not from
echo.

**What remains usable from those runs:**

- the facts about the processing actually applied (section 3);
- the finding that the server's `user_speech_started` events in those calls happened while the agent was **silent**,
  so they were room speech, not echo.

The cues and performance files are kept in `docs/qa/evidence/2026-11-23/audio-aec/nubia-NX679J/invalid-llm-runs/`.

| UTC (2026-11-23) | Run | voice_session_id | Server events | Status |
|---|---|---|---|---|
| 20:53:02–20:53:48 | accidental call, no plan | `vs_-zlGuPYM1rgNBuPn_mM9aA` | 1 speech start | INVALID |
| 20:54:48–20:56:37 | Q-automatic (story prompt) | `vs_de1o2RhZ8N7IU08Nd_jymg` | 7 speech starts, 3 interrupted, 1 error | INVALID |
| 20:56:41–20:58:33 | Q-software | `vs_bi57R4hoCTynghbuGqhh4A` | 1 / 0 | INVALID |
| 21:00:12–21:02:06 | Q2-automatic (counting prompt) | `vs__B98oTIPyG02e0Ay56-BgQ` | 10 / 4, 1 error | INVALID |
| 21:02:10–21:03:39 | Q-off | `vs_p3g1GsvF3_1EVDF9_Keaaw` | 5 / 3 | INVALID |
| 21:03:43–21:05:24 | Q2-software | `vs_9a-CkTN2gHuvWwlMz2KNWw` | 2 / 0 | INVALID |
| 21:05:28–21:07:00 | Q3-automatic | `vs_B888nOCmZ9PfaXbIyD1QtA` | 1 / 0 | INVALID |
| 21:07:04–21:09:48 | S-automatic (TTS cues; stopped on request) | `vs_9Sks4lw9RjeN6J45FDK3IQ` | 13 / 11, 1 error | INVALID |

**Backend.** In the session `vs_de1o2RhZ8N7IU08Nd_jymg`, all three `interrupted` events came while the agent
was *thinking*, not playing audio. Each was preceded by a loud sound at the microphone (−8 to −15 dBFS) 2.5–4 s after
the agent's audio had stopped. This was not echo.

---

## 2. Harness (commit `a415aae`)

**How it works.**
- **Server.** A local LiveKit dev server (`tools/aec_lab/server.yaml`) runs on the Mac. The phone reaches it through
  `adb reverse` with ICE over TCP. That changes the network path only.
- **Phone side.** The app's audio path is the production one: `LiveKitVoiceTransport`, `NexaCallAudio` and the
  `NexaAudioProcessingPolicy`, called in the voice controller's order. That means WebRTC playout, communication
  mode, the loudspeaker route, and the same echo canceller and noise suppression. This runs only in the dev-build lab
  entry `lib/dev/aec_lab.dart`.
- **Mac agent.** `tools/aec_lab/lab.py` joins as `nexa-agent-aeclab`. It publishes deterministic reference speech
  (`refs/refs.sha256`: exact 30, 60 and 120 s files at 48 kHz, normalised to −20 dBFS) as the remote track. It records
  the phone's **outgoing** track, which is what the real server would receive after on-device processing. It plays
  near-end speech from the Mac speaker for double-talk, sets the voice-call volume through adb, and samples CPU, PSS
  and thermal data. It switches the echo canceller over RPC (`lab.set_processing`), with no reinstall.
- **Controls.**
  - **off:** the production capture source (VOICE_COMMUNICATION) with no AEC or NS.
  - **raw-microphone:** a separate lab-only build (`NEXA_AEC_LAB_RAW`, `bypassVoiceProcessing`). It uses the MIC
    source with no platform effects and no HAL voice processing, run in mode `off`, so it captures the unprocessed
    echo. This is the denominator for the attenuation figures.
- **Privacy.** Raw captures stay in `tools/aec_lab/captures/` (git-ignored, local only). Only metrics and hashes are
  committed (`docs/qa/evidence/2026-11-23/audio-aec/nubia-NX679J/lab/`).

**Playback complete: PASS for every segment.**
- The Mac fed exactly 30.0, 60.0 or 120.0 s of reference.
- The phone's inbound-rtp received the whole segment duration.
- Concealed samples were at most 0.01 s and 0 packets were lost.

**Echo path delay.** 1.36–1.38 s, measured from the raw-microphone run (Mac queue + network + jitter buffer +
playout + capture). In the processed runs the residual is too small to correlate, so the analysis uses that delay.

---

## 3. Processing actually applied (read back from the engine and the OS)

| Config | AEC / NS / AGC (engine) | Platform AEC (available / resolved / active) | Client effects | Device (HAL) effects | Mode / route |
|---|---|---|---|---|---|
| automatic (shipped) | platform / platform / software | 1/1/1 | aec, ns | aec, ns | in_communication / speaker |
| software | software / software / software | 1/0/0 | none | none | in_communication / speaker |
| off | disabled / disabled / software | 1/0/0 | none | none | in_communication / speaker |
| raw-mic (control) | disabled / disabled / software, MIC source | — | none | none | in_communication / speaker |

Processing errors, fallbacks and mismatches: **none** in any lab segment.

---

## 4. Results: far end only, phone user silent (residual echo)

**What the columns mean.**
- **Residual.** Capture level over the frames where the far end is speaking: the 50th / 90th / 99th percentile of
  20 ms frames, in dBFS. Lower is better.
- **VAD-risk.** The % of those frames louder than −50 dBFS. This is a proxy for "loud enough for a server VAD", not a
  VAD.
- **Atten. vs raw.** Raw-microphone residual minus config residual, in dB, given for both the mean power and p90.
- **Floor.** The capture level during the 3 s pre-roll.

| Config | Vol (of 5) | Dur | Residual p50 / p90 / p99 | VAD-risk | Atten. vs raw (mean / p90) | Floor |
|---|---|---|---|---|---|---|
| **raw-mic** | 1 | 30 s | −69.8 / −57.2 / −44.2 | 2.9 % | — | −77.1 |
| raw-mic | 3 | 30 s | −44.7 / −36.3 / −30.2 | 70.2 % | — | −70.1 |
| raw-mic | 3 | 60 s | −49.3 / −41.6 / −30.8 | 53.8 % | — | −78.2 |
| raw-mic | 3 | 120 s | −51.9 / −44.2 / −31.5 | 40.4 % | — | −78.5 |
| raw-mic | 5 | 30 s | −35.0 / −26.7 / −18.2 | 98.4 % | — | −79.0 |
| **automatic** | 1 | 30 s | −82.1 / −61.0 / −41.8 | 2.5 % | † / 3.8 | −51.6 † |
| automatic | 3 | 30 s | −87.9 / −73.4 / −48.1 | 1.3 % | 22.3 / 37.1 | −94.1 |
| automatic (repeat, end of run) | 3 | 30 s | −96.2 / −73.8 / −46.0 | 2.2 % | 16.6 / 37.5 | −109.5 |
| automatic | 3 | 60 s | −91.4 / −75.0 / −48.3 | 1.2 % | 13.0 / 33.4 | −104.0 |
| automatic | 3 | 120 s | −87.1 / −70.0 / −44.2 | 2.1 % | 6.7 / 25.8 | −86.8 |
| automatic | 5 | 30 s | −89.8 / −70.3 / −48.1 | 1.2 % | 29.1 / 43.6 | −95.5 |
| **software** | 1 | 30 s | −94.8 / −91.3 / −61.5 | 0.5 % | 10.2 / 34.1 | −60.8 † |
| software | 3 | 30 s | −101.5 / −86.5 / −52.8 | 0.7 % | 22.2 / 50.2 | −109.1 |
| software | 3 | 60 s | −93.8 / −79.8 / −39.3 | 2.3 % | 3.7 / 38.2 | −101.7 |
| software | 3 | 120 s | −92.8 / −78.3 / −41.4 | 2.1 % | 2.0 / 34.1 | −93.0 |
| software | 5 | 30 s | −99.7 / −91.9 / −75.2 | 0.1 % | 43.6 / 65.2 | −108.4 |
| **off** (VOICE_COMM, no AEC/NS) | 1 | 30 s | −91.3 / −67.8 / −38.7 | 4.7 % | † / 10.6 | −56.2 † |
| off | 3 | 30 s | −103.0 / −76.2 / −41.6 | 2.3 % | 13.1 / 39.9 | −109.4 |
| off | 3 | 60 s | −91.5 / −65.6 / −34.8 | 5.8 % | 5.3 / 24.0 | −104.1 |
| off | 3 | 120 s | −89.4 / −55.5 / −32.5 | 7.4 % | 0.7 / 11.3 | −109.2 |
| off | 5 | 30 s | −89.6 / −46.2 / −29.8 | 12.5 % | 12.4 / 19.5 | −74.0 |

† **Volume-1 rows (`S30_v1`) in the main run.** The pre-roll floor was raised in all three configurations at that
step, to −51 to −61 dBFS. The most likely cause is the phone's volume-change sound: the step comes right after a
5 → 1 volume change with only 1 s of wait. The raw run waited 3 s and its floor was normal. Mean-power attenuation
is not meaningful for these rows; p90 is less affected.

**What the numbers say (Confirmed, for this phone, on the loudspeaker route, at these volumes):**

1. **The HAL does most of the work.** The Nubia's audio HAL suppresses most of the echo on the VOICE_COMMUNICATION
   capture by itself. Even `off`, with no WebRTC or platform AEC/NS, is 10–40 dB (p90) below the raw microphone.
2. **automatic** (the shipped default) adds the platform AEC/NS on top. Compared with `off`, it brings VAD-risk down
   from 2.3–12.5 % to 1.2–2.5 % and p90 from −46…−76 to −70…−75 dBFS.
3. **software (AEC3 + NS) lowers the typical residual further.**
   - p90 is 5–22 dB lower than automatic at every volume.
   - VAD-risk is 0.1–0.7 % on the 30 s segments.
   - On the 60 s and 120 s segments, its p99 peaks (−39 to −41 dBFS) and VAD-risk (2.1–2.3 %) are **not better**
     than automatic (−44 to −48 dBFS, 1.2–2.1 %).
   - Mean-power attenuation is dominated by those peaks (2–4 dB on the long segments).
4. **No configuration removes the echo completely.** Every one leaves short loud frames: p99 is around −40 to
   −50 dBFS, and about 1–2 % of far-active frames are above −50 dBFS.
5. **Run-to-run variation.** The repeated automatic segment differed by 0.4 dB in p90, 8 dB in p50 and 0.9 points in
   VAD-risk. Differences smaller than that are not significant. Every cell is a single run.

---

## 5. Results: double-talk and near-end preservation

**What the columns mean.**
- **Near-end only (NE).** The 30 s near-end clip is played from the Mac with the far end silent.
- **Double-talk (DT).** The same clip is played 15 s into the 60 s far-end reference.
- **Envelope correlation.** The correlation of the capture's per-frame energy envelope with the near-end reference,
  over the frames where both sides speak (1 = the speech shape is fully preserved).
- **DT power − NE power.** The capture power on those same frames in double-talk minus in the near-end-only run.

| Config | Vol | NE-only corr (same frames) | DT corr | DT power − NE power | Clipping |
|---|---|---|---|---|---|
| raw-mic | 1 / 3 / 5 | 0.79 / 0.78 / 0.79 | 0.74 / 0.56 / 0.47 | −0.2 / −0.1 / +0.8 dB | 0 % |
| automatic | 1 / 3 / 5 | 0.71 / 0.71 / 0.72 | 0.63 / 0.66 / 0.71 | +0.3 / +0.2 / −0.2 dB | 0 % |
| automatic (repeat) | 3 | 0.68 | 0.72 | +0.9 dB | 0 % |
| **software** | 1 / 3 / 5 | 0.62 / 0.62 / 0.65 | **0.36 / 0.33 / 0.62** | −0.2 / 0.0 / 0.0 dB | 0 % |
| off | 1 / 3 / 5 | 0.57 / 0.57 / 0.57 | 0.60 / 0.70 / 0.63 | +0.5 / +0.5 / +0.3 dB | 0 % |

**Reading.**
- The near-end level was high: about −13 to −14 dBFS at the phone with the Mac speaker close by. In this setup no
  configuration lowered the near-end energy in double-talk, and nothing clipped.
- **automatic** keeps the near-end shape during double-talk (0.63–0.71, against 0.71–0.72 with the near end alone).
- **software** keeps it at volume 5 (0.62). At volumes 1 and 3 it **halves** the correlation, from about 0.62 to
  0.33–0.36: the speech arrives with similar energy but distorted. Its single-talk correlation (0.62) is also lower
  than automatic's (0.71).
  - This is a measured risk for barge-in recognition with software AEC3 on top of the Nubia HAL.
  - Whether the server's STT and VAD would actually miss words was **NOT TESTED**: this harness bypasses STT by
    design.
- **Not covered.** A quieter or more distant user, and a human voice instead of text-to-speech, are NOT TESTED.

---

## 6. CPU, memory, thermal (debug build, sampled every 5 s)

| Config | CPU % of the app (mean, min–max per segment) | PSS max | Battery temp max | Thermal status |
|---|---|---|---|---|
| automatic | 44.8 (40.0–50.3); repeat 39.8 | 522 MB | 35.4 °C | 0 (none) |
| software | **56.3** (49.7–61.4) | 517 MB | 35.0 °C | 0 |
| off | 43.5 (40.2–45.6) | 518 MB | 34.8 °C | 0 |
| raw-mic build | 47.3 (43.3–49.6) | 573 MB | 34.8 °C | 0 |

- **Software CPU cost.** Software AEC3 costs about **+11 percentage points** of one core in this debug build.
- **Release builds.** Absolute numbers are lower in release builds; release was NOT TESTED.
- **Battery drain.** Not measurable: the phone was charging (100 %).
- **Latency.** The echo path was 1.37 s end to end in the lab. The on-device processing latency of each config was
  not isolated: NOT TESTED.

---

## 7. Recommendation (from these numbers)

- **Keep `automatic` as the default on Android, and do not add the Nubia NX679J to the software-AEC device list.**
  - Software AEC3 lowers the typical residual. But on the long segments it does **not** reduce the peak residual or
    the VAD-risk proxy, which is what drives false barge-ins.
  - It measurably degrades the shape of near-end speech during double-talk at low and medium volume.
  - It costs about 11 points of CPU.
  - The shipped automatic path (HAL + platform AEC/NS) preserves near-end speech and keeps VAD-risk at 1–2.5 %.
- **The policy, fallback and diagnostics from the earlier commits stay as they are.** `defaultSoftwareEchoCancellerDevices`
  stays empty.
- **Echo is not "fixed".** About 1–2 % of far-active frames still carry residual echo above −50 dBFS. Whether that
  triggers the server's VAD is a backend question; see the next point.
- **Next steps.** Run the lab on at least one more OEM, ideally a low-end phone, plus the earpiece and Bluetooth
  routes, and repeat each cell 3× for variance. Optionally replay the lab's captured outgoing tracks through the
  server's VAD/STT offline. That would turn "VAD-risk" into a measured false-trigger rate without involving the LLM;
  the backend team would have to run it.

## 8. Real-LLM end-to-end regression (after the lab, normal debug build)

**Result: PASS.** One short call, `vs_4RHPD7dZUJ9fDz_C6ixfCA`, 2026-11-23 22:02:50–22:03:31 UTC.
- **Config.** Default policy: automatic, platform AEC/NS, on the loudspeaker at volume 3.
- **Speech.** One text-to-speech question.
- **Events.** `user_speech_started` 1, `transcript` 1, `assistant_audio_started` 1, `assistant_turn_ended` 1,
  `interrupted` 0, errors 0.
- **After the call.** The phone returned to `MODE_NORMAL` with no mode owner.

## 9. Status

| Item | Status |
|---|---|
| Deterministic lab over the real playout path | PASS (implemented, used) |
| Playback complete, all segments | PASS |
| Echo suppression, automatic, speaker, vol 1/3/5, 30/60/120 s | Measured (section 4). Residual peaks remain: not "fixed" |
| Echo suppression, software | Measured; lower typical residual, peaks not better on long segments |
| Near-end preservation in double-talk | automatic PASS; software FAIL at vol 1 and 3 (envelope correlation halved) |
| Server false-interruption rate from residual echo | NOT TESTED (needs the backend VAD on the captured tracks) |
| Earpiece / wired / Bluetooth routes, route switches | NOT TESTED |
| Other OEMs / low-end phones | NOT TESTED (no device) |
| iOS | NOT TESTED (no device) |
| Human (non-TTS) speech | NOT TESTED |
| Default change / device-list entry | Not made, based on the evidence above |
