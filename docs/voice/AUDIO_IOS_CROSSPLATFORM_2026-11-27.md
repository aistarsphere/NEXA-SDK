# iPhone audio and cross-platform validation (2026-11-27)

This continues `MIC_DISTORTION_2026-11-26.md` and `MIC_DISTORTION_FIX_2026-11-26.md`. The investigation was not
restarted.

**Labels.**
- PASS / FAIL / BLOCKED / NOT TESTED.
- **MEASURED** means a number from a device.
- **CODE** means read from source, with a file and line.
- **HYPOTHESIS** means an inference not yet measured.

**Status.** The distortion is **not resolved**. All iPhone measurements and real calls are **BLOCKED** (§3). This
document records:
- what the code and the small amount of runtime evidence say about the iOS pipeline;
- the comparison across the Android phones already measured;
- the strategy assessment the owner asked for.

## 1. Device and toolchain

| Item | Value | Status |
|---|---|---|
| iPhone | "LMS-QS", iPhone 15 (`iPhone15,4`), iOS 27.0.1 (24A446), UDID `00008120-00127596216A601E`, cable, paired, Developer Mode on | MEASURED (`devicectl list devices`) |
| Xcode | 27.0 (27A266a) | MEASURED |
| Signing | automatic, team `BT38KR7Z5C`, bundle `com.nexa.nexaExample`; `flutter build ios --debug` and `--profile` both signed and built | **PASS** |
| CocoaPods | not used: the project uses Swift Package Manager (no `ios/Podfile`) | MEASURED |
| Microphone permission | tccd `AUTHREQ_RESULT … authValue=2` (allowed) for the lab app, 2026-11-27 00:41 local | **PASS** (syslog) |
| Local Network permission | `Info.plist` has `NSAllowsLocalNetworking` and `NSLocalNetworkUsageDescription` (checked by the parent); no prompt or denial seen in syslog | not a blocker found |
| Lab app install and launch | first `devicectl device install` and launch: PASS (00:31–00:41) | PASS, then BLOCKED (§3) |

## 2. The iOS audio pipeline

Runtime read-back of AEC / NS / AGC is BLOCKED: no call or lab session could be measured.

**AVAudioSession** (CODE):
- Category `playAndRecord`.
- Options `allowBluetooth`, `allowBluetoothA2DP`, `allowAirPlay`.
- Mode `videoChat` when the speaker is preferred, otherwise `voiceChat`.
- Source: livekit_client 2.13.1 `lib/src/audio/audio_session_policy.dart:34-45` and the native default
  `shared_swift/LiveKitPlugin.swift:1130-1143`.
- The app prefers the loudspeaker, so a call runs `playAndRecord` + `videoChat`.

**Capture device: AVAudioEngine with Apple voice processing.**
- WebRTC's iOS audio device is `AudioEngineDevice`.
- At start the lab app logged `(audio_engine_device.mm:188): AudioEngineDevice::voice_processing_bypassed 0`.
  **MEASURED:** voice processing (VPIO) is not bypassed.

**AEC / NS: Apple VPIO, as one coupled path** (CODE).
- In `media/engine/audio_processing_controller.cc` (`m150_release`, see the investigation for the build caveat),
  `ApplyCoupledEchoNoiseProcessingOptions`, lines about 195–260:
  - VPIO exposes AEC and NS as one path;
  - it is enabled all-or-nothing;
  - WebRTC APM AEC/NS are used only if VPIO cannot be enabled.

**AGC** (CODE). The same function, lines about 281–309:
- Apple AGC is used when VPIO is active and its switch is available.
- Otherwise WebRTC software AGC1 runs (the same `AgcManagerDirect` path as on Android, investigation §1.3).
- Which one an iPhone 15 resolves to is **NOT TESTED**.

**Mute** (CODE). `beginCall()` sets `MicrophoneMuteMode.inputMixer` on iOS (`livekit_audio_setup.dart:94-100`). The
SDK's own mute disables the WebRTC track, as on Android (`d3764d8`).

**Sample rate, channels, gain stages, interruptions, route changes:** NOT TESTED on the device.

**Pre-APM tap on iOS.**
- The lab's tap uses `addAudioRenderer` on the local track. On iOS that comes after the VPIO output.
- Whether it comes before or after WebRTC's APM on iOS is **not verified**.
- It would not be presented as an internal WebRTC point.

## 3. Why the iPhone measurements are BLOCKED (chronology, UTC+3)

| Time | Event |
|---|---|
| 00:31 | Lab profile build installed and launched over a LAN lab server on the Mac (`server-lan.yaml`, Mac 192.168.1.100) |
| 00:32–01:10 | No participant joined. The lab screen showed "AEC lab: failed TransportException" (seen by the parent). **Cause:** the iPhone was on a different network. An ARP scan of 192.168.1.0/24 found no iPhone, but the iPhone was reachable over the USB link (169.254.44.200) |
| 01:10–01:20 | Switched to the USB link (`server-usb.yaml`, Mac 169.254.65.150). From then on **every `devicectl device install` / launch hung with no output** (killed after 150–280 s), including a `flutter run --profile` stuck at "Installing and launching…". `devicectl list devices` and `info apps` still answered |
| about 01:28 | The owner moved both devices onto the same Wi-Fi (Mac en0 192.168.0.180); `server-lan.yaml` rebound and checked (HTTP 200). Install/launch still hung for more than 8 min, so the lab could not be put on the phone with the new address |

**Blocker:** CoreDevice install/launch to the iPhone hangs. Likely causes:
- a stuck CoreDevice service after the earlier killed `devicectl` processes;
- a dialog on the iPhone screen. The screen cannot be seen from here: `idevicescreenshot` needs the developer disk
  image service.

**Needed to resume:**
1. Check the iPhone screen (unlock, dismiss any dialog).
2. Reconnect the cable, or restart CoreDeviceService / Xcode's device connection.
3. Rebuild the lab profile app with `NEXA_AEC_LAB_URL=ws://<en0>:7880`, then rerun the plan.

**Not done on the iPhone, all BLOCKED:**
- A/B captures (§4 of the plan);
- the 13 real-call checks, including the mic-reopen check (item 9);
- the AEC/NS/AGC read-back;
- the route and interruption tests.

## 4. Cross-device comparison

Normalised definitions:
- the same stimuli (macOS `say -v Majed` MSA TTS, word list and consonant sentences, loud and −15 dB);
- the loudspeaker route;
- far end only (S30) and double-talk (DT60);
- 20 ms metrics as in `tools/aec_lab/analyze*.py`.

**Incompatible conditions.**
- Call volume: Nubia 3/5, Huawei 6/10.
- Rooms: the Nubia session-2 room and parts of the Huawei run were noisy.

So **absolute levels are not comparable across phones**, only within a phone.

| | Nubia NX679J (Android 13) | Huawei CTR-L81 (Android 12, EMUI) | iPhone 15 (iOS 27.0.1) |
|---|---|---|---|
| Capture path | VOICE_COMMUNICATION / VOIP_TX + Qualcomm Fluence ECNS (HAL) | same route and the same Fluence effects (OS read-back) | AVAudioEngine + VPIO (runtime log); read-back BLOCKED |
| Driver levelling (15 dB quieter talker comes out …) | 4.6–5.1 dB quieter (strong) | 10.4 dB quieter (mild) | NOT TESTED |
| Word onsets before WebRTC (emphatics, against body) | **−18 to −20 dB** (strong loss) | −4 to +0.9 dB (kept) | NOT TESTED |
| Software AGC added (WebRTC) | +1.3 to +4.8 dB, wander 0.7–1.5 dB, lifts gaps and residual echo 4–10 dB | +0.7 to +3.8 dB, residual echo +1.5 dB (n=1–2) | NOT TESTED (Apple AGC or AGC1: CODE only) |
| Double-talk (shipped path) | 0.68–0.71 | 0.91 | NOT TESTED |
| Alternative source (VOICE_RECOGNITION + AEC3) | onsets kept; echo BLOCKED; double-talk 0.49–0.72 | **rejected**: double-talk 0.63–0.64, about 25 dB less level | n/a |
| Mic after end of call | released (2 calls) | **reopened 2–3 s after end**, kept while the "call ended" screen is open (FAIL) | NOT TESTED |
| Connect time (production gateway) | not timed | 12–24 s, 3 of 3 | NOT TESTED |

**Attribution.**

| Behaviour | Attributed to | Basis |
|---|---|---|
| Onset loss, level compression, vowel dulling | **OS / driver processing**, device-specific: Nubia only, not Huawei | MEASURED (pre-APM tap) |
| Extra wandering gain, gap and residual-echo lift | **Flutter/WebRTC config:** software AGC1 on top of a platform AEC | MEASURED on Android, both phones |
| Opus 48 kbps + HPF tilt of −1 to −2 dB in 2–8 kHz | **LiveKit transport / WebRTC** | MEASURED, all configurations |
| Huawei mic reopen after end | **SDK lifecycle** (Flutter/LiveKit layer) | MEASURED; mechanism HYPOTHESIS: LiveKit's `startCapture` → Android `prewarmRecording()` running again after teardown (`livekit_client` `track/local/audio.dart:89-99`, `LiveKitPlugin.kt:260-298`) |
| What the server STT hears after Hush | **backend** | NOT TESTED; no access |

**Common to every Android phone tested:** the software AGC adds gain and lifts noise and echo between words, and
double-talk does not change with it off. **Device-specific:** whether the driver path damages consonant onsets.

## 5. Strategy (owner policy: no model lists)

**Commit `7f069c2` conflicts with the policy.** It disables software AGC on a Nubia allow-list. It was not changed in
this phase.

**Capability-based replacement.**
- "Software AGC off when the engine reads back the **platform AEC as running**" (`aec=platform` with the platform
  path active) is a **runtime capability**. The code already reads it back (`readLiveKitAudioProcessing`). The
  helper in `7f069c2` already gates on it; only the device list would go.
- **Evidence for it:**
  - **Nubia:** clear benefit; no AEC, double-talk or clarity cost (3 repeats).
  - **Huawei:** same direction, smaller; 1–2 samples.
  - **iPhone:** none. On iOS the code path picks Apple AGC with VPIO, and software AGC1 only without it.
- **Risk:** on a phone whose platform path does **not** level the voice, the software AGC is the only make-up gain.
  Removing it lowers quiet speakers by up to about 11 dB (measured on the Nubia without driver processing).
- **Verdict: the evidence does not yet support a universal switch.** Two Android phones from one chipset family
  (Qualcomm Fluence on both) are not "hundreds of devices".

**Safer capability option (HYPOTHESIS; would need building and testing):**
- Keep software AGC by default.
- Drop it only when **both** of these hold:
  - the platform AEC reads back as running;
  - the speech level measured during the call before the software gain (WebRTC `media-source` `audioLevel` /
    `totalAudioEnergy`, already sampled) is already inside the target band.
- This replaces "which phone" with "what the phone delivers".
- It needs a cross-device run (at least 5 Android OEMs, with and without driver levelling) and iOS read-back first.

**Other recommendations.**
- **Platform-native first:** keep the platform/VPIO AEC as default; the alternative-source experiments failed
  double-talk twice.
- **No duplicated NS:** platform NS only when the platform AEC is active. That is already the coupled path.
- **Microphone release (highest priority, privacy):** after the end of a call the SDK must call LiveKit's
  `stopLocalRecording` / not re-prewarm, and assert in tests that no recording is active after `endCall()`. The
  Huawei defect has to be root-caused before any audio tuning.
- **Telemetry instead of model lists:** per call, report the read-back (`aec/ns/agc` implementation), the speech level
  and the gap level, so device behaviour is learned from the field, not hardcoded.

## 6. Iraqi Arabic and production STT

- **Iraqi speech: UNVERIFIED.** No consented real Iraqi speech is available, and MSA TTS is not a substitute.
- **Production STT:** now `openrouter · google/gemini-3.5-transcribe`, with noise isolation "off · bypassed" (read in
  the app settings on the Huawei, 2026-11-26 21:09 UTC). No backend access.
- **What the backend should run:**
  - STT on the aligned local clips (`stt_clips_manifest.json`, `samples_fix_manifest.json`) for each phone and
    configuration, with word timestamps;
  - the same clips after Hush when Hush is on;
  - post-decode / pre-STT capture with timestamps (spec in `MIC_DISTORTION_FIX_2026-11-26.md`, Phase 4,
    UNVERIFIED).

## 7. Status

| Item | Status |
|---|---|
| iOS build and signing | PASS |
| Mic permission (lab app) | PASS |
| iOS pipeline from code | done (CODE) |
| VPIO active (runtime log) | MEASURED (`voice_processing_bypassed 0`) |
| iOS AEC/NS/AGC runtime read-back | BLOCKED |
| iPhone A/B captures | BLOCKED |
| iPhone 13 real-call checks | BLOCKED |
| iPhone mic release / reopen | BLOCKED |
| Capability-based AGC rule | not supported universally by current evidence; option described |
| Iraqi speech, production STT | UNVERIFIED / NOT TESTED |
