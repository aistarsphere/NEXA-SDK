# Huawei CTR-L81 (Android 12 / EMUI): partial quiet-room A/B, alt-source and real calls BLOCKED (2026-11-26)

These are metrics only. No audio, transcripts or tokens are stored here.
- Lab run: `20261126-144558-mic-hw-ab` (local, under `tools/aec_lab/captures/`).
- Device: `2GRYD24313001706`. Voice-call volume 6 of 10, loudspeaker, Mac output at 100 % during the run, same stimuli
  as the Nubia runs.
- Absolute numbers are not comparable with the Nubia.

**Room guard.**
- The 10 s silent baseline was a median of −42.8 dBFS and a p90 of −40.3 dBFS. That is a stationary floor, mostly
  100–1000 Hz energy, with only 4–6 dB between p10 and p90 frames. It is present on both the tap and the post-APM
  capture.
- The absolute −65 dBFS guard (`f891a1d`) therefore flagged every segment. It was replaced by a relative guard:
  pre-roll p90 above the baseline p90 + 6 dB. One segment was re-recorded under it; the set-aside files are not
  analysed.
- Echo and double-talk segments read "noisy" against the absolute guard only because of this floor.

**OS read-back** (3 block snapshots): VOICE_COMMUNICATION, back mic, VOIP_TX, Qualcomm Fluence AEC and NS enabled.

**Engine read-back.**
- A: AEC / NS / AGC = platform / platform / software.
- B: platform / platform / disabled.

**Completed.**
- A: block 0 complete; block 2 has the 4 near-end segments only.
- B: block 1 complete.
- **Disconnect:** the phone dropped at 17:59:37 local, when the screen turned off (`screen_toggled 0`). RPC failed at
  17:59:58, LiveKit reported `PEER_CONNECTION_DISCONNECTED` at 18:00:18, and USB re-enumerated.
- **After it:**
  - Wi-Fi stayed disconnected (repeated `CMD_START_CONNECT` failures; `Active default network: none`).
  - The lab app then failed with `NetworkException`, even though the lab reaches the server through `adb reverse`.
    The client needs an active network.

**Fix attempt.** Applied once, without effect:
- `svc power stayon true`;
- screen timeout 30 min (restored to 5 min afterwards);
- relaunching the app in the foreground.

**Not performed.** Configs C (VOICE_RECOGNITION) and D (UNPROCESSED), and all 8 real-call checks (Part 2): BLOCKED,
no network on the phone.

**EMUI findings (MEASURED).**
- **Screen-off:** stopped the session within about 20 s (screen off → RPC timeout → peer connection disconnected).
- **Wi-Fi:** did not reconnect after it dropped.
- **Mic in the background:** not tested separately; the screen-off drop above is the only observation.

**Xiaomi 25010PN30G.** Two lab attempts:
- First: the phone joined, ICE ran on UDP for about 20 s, then the peer connection was disconnected (the server switched
  to the TCP preference too late).
- Second: interrupted when the phone was unplugged.

No Xiaomi measurement was taken. The Xiaomi still has the AEC lab debug build installed; it could not be restored
because it was unplugged.

## Follow-up (Wi-Fi back): C and real calls

- **C (VOICE_RECOGNITION + AEC3, 3 repeats).** Metrics are in `c-voice-recognition/` (local run
  `20261126-203948-mic-hw-vr`).
  - Echo: p90 −86.7 dBFS, VAD-risk 0.03 %.
  - **Double-talk 0.63–0.64, against 0.91 for A/B.**
  - Level about 25 dB below A.
  - Verdict: **rejected**. D (UNPROCESSED) not tested.
- **Real calls.**
  - PASS: connect ×3 (12–24 s, no timeout), two-way, mute, barge-in, settings values, background/foreground (22 s),
    no FATAL.
  - **End call: FAIL.** The app re-opens a VOICE_COMMUNICATION recording 2–3 s after the call ends and keeps it while
    the "call ended" screen is open. Details are in `docs/voice/MIC_DISTORTION_FIX_2026-11-26.md`.
