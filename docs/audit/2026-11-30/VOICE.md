# Voice & audio audit (2026-11-30)

Worktree `chat-boot-sdk-starsphere`, branch `feature/dynamic-interactions`, read at `a84e0a5` (app folder now
`apps/ameer-assistance-app`). Read-only: no device, no build, no network. Nothing here was run on a phone; every
statement about OS behaviour is marked NOT TESTED.

Short path names used below:
- `transport` = `packages/star_sphere_realtime/lib/src/livekit_voice_transport.dart`
- `controller` = `packages/star_sphere_sdk/lib/src/features/voice/nexa_voice_controller.dart`
- `call_audio` = `packages/star_sphere_realtime/lib/src/call_audio.dart`
- `machine` = `packages/star_sphere_core/lib/src/voice/voice_session_machine.dart`
- `app` = `apps/ameer-assistance-app`
- `lk` = `livekit_client-2.13.1/lib/src` (pub cache), `fw` = `flutter_webrtc 1.6.2+hotfix.4`

## 1. How it works

**Layers.**
- `VoiceSessionMachine` (`machine`): pure `(state, event) → (state, commands)`. The only source of the shown phase.
- `NexaVoiceController` (`controller`): runs the commands against the permission handler, the gateway
  (`GatewayVoiceProvisioner`: create / status / token / DELETE) and the transport. Owns timers and recovery.
- `LiveKitVoiceTransport` (`transport`): one `lk.Room` per join. Publishes the microphone only. Agent audio is a
  remote track played by WebRTC. No client data packets; client→agent signals are LiveKit RPCs.
- `VoiceEventPipeline` (`packages/star_sphere_core/lib/src/voice/voice_event_pipeline.dart`): verify (Ed25519) →
  gapless `seq` → per-reply rules (`response_id`, only when the agent advertises it) → map to transport events.
- `NexaCallAudio` (`call_audio`) + native plugin (`packages/star_sphere_realtime/android/.../NexaRealtimePlugin.kt`,
  `ios/.../NexaRealtimePlugin.swift`): reads mode / route / phone call / focus. It writes only three things: the
  speaker preference (through LiveKit), an observer focus request, and `MODE_IN_COMMUNICATION` after a phone call.

**Start of a call.** `start()` → `connecting` → mic permission (host handler) → `POST /v1/sdk/voice/sessions`
(returns after the agent joined) → `callAudio.beginCall()` (speaker preferred, 1 s poll) → `room.connect` → iOS mute
mode `inputMixer` → `afterConnect` (speaker again, observer focus, processing read-back) → early microphone publish →
handshake (`resume` RPC every 0.3 s for 25 s, or a verified `agent_ready` / `session_state`) → media gate: publisher
connected and audio packets sent, within 15 s → `listening`.

**Audio processing.** Capture asks for AEC + NS + AGC + HPF, mode `automatic` (`livekit_audio_setup.dart:32-38`).
Android: `VOICE_COMMUNICATION` source, platform AEC/NS when the device has them, WebRTC software AGC on top. iOS:
Apple voice processing. One exception: on a listed model (`nubia nx679j`) the software AGC is switched off once the
platform AEC reads back active (`audio_processing.dart:109`, `transport:486-513`).

**Mute, holds.** User mute = the track stays published and sends silence (`mediaStreamTrack.enabled = false`), no
signal. A phone call or another app's audio focus = LiveKit mute (capture stops) + `listening:false` signal; the mic
returns when the hold ends.

**Routing.** LiveKit's device list switches to a wired / Bluetooth headset by itself. The SDK only stores speaker vs
earpiece and re-applies it after every join. Route changes are seen by the 1 s poll and sent as `route` / `aec` /
`client_info` signals.

**Barge-in.** Server-side only. The reply keeps showing "speaking" until `interrupted`. No local flush: WebRTC holds
no SDK-owned audio queue.

**Loss and recovery.**
- Engine-level (`RoomReconnecting` → `RoomReconnected`): LiveKit resumes with an ICE restart by itself; the SDK
  re-handshakes. The machine goes `reconnecting` and mutes the mic meanwhile.
- Room lost (`RoomDisconnected`): `GET` status → ended → finish with the server's reason; active →
  `POST …/token` → new room, same identity → `resume(last_seq)`.
- Backstop timer at `max_seconds + 15 s` → `GET` decides.

**End.** Every path runs one teardown: track silenced → `DELETE` → `room.disconnect` + dispose → Android
`stopLocalRecording` → call-audio poll and focus released. Paths: user, `session_ended`, quota, fatal error, three
agent errors in a row, sign-out (`resetForSignOut`, 5 s bound), background (25 s grace unless the host says the call
is held), Android notification "End call" and task removal.

**Background.** Android: `CallForegroundService` (type `microphone`, in `star_sphere_assistant`) is started by the app
glue when a call becomes active. iOS: `UIBackgroundModes: audio` only.

**Diagnostics.** `NexaDiagnostics` records names, enums, counters and timings. The WebRTC stats sampler runs only
when the sink is enabled (AMEER: dev-tools builds only, `app/lib/main.dart:88`, `:394`).

**Voice messages.** Recording: `record` plugin, WAV 16 kHz mono 16-bit (`packages/star_sphere_device/lib/src/microphone_recorder.dart:40-46`).
Playback: `audioplayers`, default audio context. The chat view stops a recording and pauses playback when a call
starts, and disables the record button during a call.

## 2. Findings

Classes: DEFECT (provable from code or evidence) · DESIGN-GAP · DEBT · ENV · PLATFORM · DECISION.
"NOT TESTED" in a row means the OS-level effect was not observed on a device.

**Where a measurement can be taken.** `voice.*` diagnostics records exist only in dev-tools builds (the AMEER sink
is off in release). So "lab" below means a dev-tools build on a test phone. Release builds expose only
`controller.events` (`NexaVoiceErrorOccurred`, `NexaVoiceEnded` with its reason), `state.error` and the server's
logs. A real field rate for anything in this table needs either the server's numbers or a production diagnostics
sink in the host; adding one is an owner DECISION and is not proposed here.

| ID | Class | Sev | Finding | Evidence path:line | Proposed action (smallest safe change) + how to measure | Risk of the fix | Confidence |
|---|---|---|---|---|---|---|---|
| VOICE-01 | DEFECT | S2 | A call that is ended while `create` is still running, then started again before that `create` returns, adopts the old `create`. The guards compare the phase with `connecting`, and the new call is also `connecting`. Result: the first voice session is joined and then replaced, and it is never `DELETE`d (or the second `create` fails with `voice_session_active` and the retry shows an error). Create takes 12–24 s on some networks, so cancel-and-retry is realistic. Not reproduced; no test covers it. | `controller:859`, `:873`, `:913`, `:951-960`; `controller:317-354`; connect times `docs/voice/AUDIO_IOS_CROSSPLATFORM_2026-11-27.md` §4 | Take a per-start generation number at the top of `_connect`; after each await, a stale generation `DELETE`s the grant it just received and returns. Measure: a unit test with a delayed `create` (end → start → first create returns): exactly one room join, one `DELETE` for the first id. | Low. Touches only the start path. `voice_controller_test.dart` "a new call started while the failed one is still closing" (`:750`) and `voice_early_mic_test.dart` "a second call on the same controller" (`:238`) must still pass. | Medium-high (code trace) |
| VOICE-02 | DEFECT | S2 | The app treats the in-call foreground service as running as soon as the start intent was sent. If `startForeground` then fails inside the service, the service stops itself and only logs. `callServiceHeld` stays true, so the SDK never applies its 25 s background end, while nothing holds the microphone. | `packages/star_sphere_assistant/android/src/main/kotlin/com/nexa/assistant/CallForegroundService.kt:47-54`, `:79-94`; `NexaAssistantPlugin.kt:345-361`; `app/lib/assistant/device_assistant.dart:88-89`, `:148-163` | Report the real state: the service tells the plugin when `begin()` failed (same hook style as `onEndRequested`), and the app sets `callServiceHeld` false. Measure: `voice.app_paused {held}` must be false after a forced failure (revoke the mic permission, start a call). | Low. Worst case a call ends after 25 s in the background, which is today's documented behaviour without a service. | High for the flag; the failure trigger is VOICE-03 |
| VOICE-03 | DEFECT | S2 | The service is started when the call becomes active, which is before the microphone permission is asked on a first call: the state listener fires at `connecting`, the permission request is a later command. On Android 14+ a `microphone` service without a granted `RECORD_AUDIO` is refused. The code then calls `stopSelf()` after `startForegroundService()` without a successful `startForeground`. Confirmed from code: the order (service start before the permission request) and the unguarded `stopSelf()`. Not confirmed: what Android does then (crash, or only no service); NOT TESTED. | `app/lib/assistant/device_assistant.dart:139-146`; `controller:353`, `:727-768`, `:774-782`; `CallForegroundService.kt:79-94`; evidence of the normal case only: `docs/qa/evidence/2026-11-04/README.md:8-15` | Start the service only once the microphone permission is granted (check it in `_startCallService`, try again on the next state change). Measure on a fresh install, Android 14+: first call, `dumpsys activity services` shows the service, no crash in logcat. | Low. If the user leaves the app during the permission dialog the service is not there yet; same as today. | Medium (ordering proven; OS result NOT TESTED) |
| VOICE-04 | DESIGN-GAP | S2 | iOS: a call ends 25 s after the app is backgrounded or the screen is locked. `keepAliveInBackground` is set only by the Android assistant glue (`supported` is Android-only), so on iOS it is null and the grace timer always ends the call. The app declares `UIBackgroundModes: audio`, and the plan says iOS needs nothing. NOT TESTED on an iPhone. | `controller:280-295`; `app/lib/assistant/device_assistant.dart:83`, `:88`; `packages/star_sphere_assistant/lib/src/nexa_assistant.dart:24-26`; `app/ios/Runner/Info.plist:90`; `docs/mobile/MOBILE_MASTER_IMPLEMENTATION_PLAN.md:112` | Owner decides the iOS behaviour. If calls should continue: the iOS host sets `keepAliveInBackground` to true while the audio session is active. Measure: iPhone, lock the screen for 60 s in a call; `voice.background_end` must not appear and audio continues. | Medium: a held iOS call keeps the microphone on with the screen locked; needs the test-sheet T4 run first. | High (code); device NOT TESTED |
| VOICE-05 | DEFECT | S2 | Playing a voice message or a tool audio preview during a call can take the microphone away. Android: `audioplayers` requests `AUDIOFOCUS_GAIN`; the SDK's observer focus request loses focus; the poll reports `otherApp`; the mic is LiveKit-muted and, after a permanent loss, only "Resume" brings it back. The preview case is a known open item; voice-message bubbles added a second, more likely entry (the play button is not disabled during a call). iOS: `audioplayers` calls `setActive(false)` on the shared session when its player stops. Confirmed from code: playback can start during a call and takes focus with `GAIN`. Not confirmed: the resulting hold on a device, and any iOS effect; both NOT TESTED. | `packages/star_sphere_ui/lib/src/components/voice/nexa_voice_message_bubble.dart:199`; `packages/star_sphere_sdk/lib/src/features/chat/presentation/nexa_chat_view.dart:640-648`, `:1600`; `packages/star_sphere_sdk/lib/src/features/voice_messages/star_sphere_voice_playback.dart:34-35`; `audioplayers_android-5.3.0/.../AudioContextAndroid.kt:30`; `audioplayers_darwin-6.5.0/.../AudioplayersDarwinPlugin.swift:386-392`; `NexaRealtimePlugin.kt:40-51`; `call_audio:409-415`; known: `docs/voice/android-aec-audit.md` §3 and §6 item 7 | While a call is active, do not start SDK playback (voice bubbles and the preview tile): ignore the tap or show the existing "busy" state. Measure: test-sheet step "tap play during a call": `voice.audio_hold` must not appear, `mic sending` stays true. | Low. Removes one in-call action; nothing in the call path changes. | Medium |
| VOICE-06 | ENV | S2 | Uplink ICE failure on Wi-Fi "CTW" (tracker CO-02). Not new: the same symptom (publisher stuck in `checking`, no packets) is recorded on 2026-11-21, twice that day. Root cause is not established: one captured call, publisher with host-only pairs and 0 STUN responses, subscriber fine. The client behaves as designed: the media gate ends the call after 15 s with a clear message. | `docs/qa/evidence/2026-11-30/token-lifecycle/README.md:58`, `:64-75`; `docs/voice/FIRST_SECONDS_AUDIO_2026-11-21.md:46-49`; `controller:1038-1086` | No behaviour change yet. First make it countable. Lab: when the gate times out, add the ICE diagnosis to `voice.mic_path_failed` (reuse `IceReport` on a single `getStats`) and keep the QA record of every failing call. Field: the failure already reaches the host as `NexaVoiceErrorOccurred` with the fixed message and `endReason: failed`; the host or the server must count it against call starts. See §3. | None (one extra stats read on a failure that already ends the call). | High that it is not an auth or state-machine fault |
| VOICE-07 | DECISION | S2 | Proposed mitigation for VOICE-06 (one ICE restart / reconnect): technically possible, not safe to ship blind. Evaluation in §3. Recommendation: measure first (VOICE-06), then try the publisher-only restart behind an option that defaults to off. | §3 | §3 | §3 | Medium |
| VOICE-08 | PLATFORM | S2 | For the LiveKit operator: in the failed call the publisher's checks to UDP 7882 got no answer and the ICE-TCP 7881 pair was never tried. Needed from the platform: server-side ICE logs for that session, confirmation that 7881/TCP is reachable from outside, and whether a TURN/TLS relay is offered (the evidence mentions no relay candidate; the raw candidate list is not in the repo). Without TCP or TURN a UDP-hostile Wi-Fi cannot be fixed by the client. | `docs/qa/evidence/2026-11-30/token-lifecycle/README.md:64-75` | Platform row; no client change. | — | Medium |
| VOICE-09 | DESIGN-GAP | S3 | After an engine-level reconnect the screen says "listening" before the microphone is back. `reconnecting` LiveKit-mutes the track (capture stops); `VoiceConnected` then shows `listening` and only afterwards restarts capture. The early-microphone gate does not run on this path (`_earlyMic` is null). This is the first-seconds gap of 2026-11-21 again, on every network blip. Size NOT MEASURED. | `machine:305-308`; `controller:808-815`, `:795-800`, `:1140-1147`; `transport:679-683`; `lk/track/local/local.dart:194-217`; earlier fix `docs/voice/FIRST_SECONDS_AUDIO_2026-11-21.md` | Measure first (lab) with existing records: time from `voice.room_reconnected` to `voice.mic_applied {enabled:true}` on airplane-mode toggles (test sheet T4.3). If it is above ~300 ms: during an engine-level reconnect keep the track and send silence (`setMicrophoneSilenced`) instead of the LiveKit mute. | Medium for the change (touches reconnect, which has no device evidence yet). Measuring is free. | Medium-high (code); size unknown |
| VOICE-10 | DESIGN-GAP | S3 | Media gate coverage. "Microphone audio is flowing" is checked only at the first connect and only when an early publish is pending. A call started muted, a call with `earlyMicrophone: false`, and every reconnect or rejoin reach `listening` without the check. A dead uplink is then silent: the user talks, nothing happens. | `controller:1009-1024`, `:1140-1147`, `:1038-1062` | After any `VoiceConnected` with the mic on, run one flow check in the background; if no packets after the same 15 s, record `voice.mic_path_failed` and show the existing weak-network state rather than ending the call. Measure (lab): count of that record per reconnect in T4.3 runs. | Low if it only records; medium if it changes the UI state. Start with record-only. | High (code) |
| VOICE-11 | DEBT | S3 | Playback monitor cost. From the moment the agent's track is subscribed, the transport reads receiver stats 5 times a second for the whole call, also when the agent does not advertise `client_event`, in which case the result is used for nothing. Cost NOT MEASURED (open item in the AEC audit). | `transport:714`, `:817-823`; `playback_monitor.dart:14`, `:42`; consumer `controller:1201`, `:1474-1498`; `docs/voice/android-aec-audit.md` §6 item 5 | Start the monitor only when `client_event` is enabled (the controller already knows: `_signals.clientEventEnabled`), stop it otherwise. Measure: test sheet T5 (profile build, 10 min call, `top`), before and after; `playback` signals unchanged in a call whose agent advertises the capability. | Low. Two constraints: the capability learned late from a snapshot must also start the monitor; and the gate must not add a method to `RealtimeVoiceTransport` (hosts implement it, `docs/voice/HOST_NOTES_2026-11-19.md` §2). Use an optional side interface, as `RealtimeMicrophoneFlowSource` does. | High (code) |
| VOICE-12 | DEBT | S3 | Call-audio poll cost. Every second of every call, in every build: one native `state()` (device list, active recordings, effects) plus one `getAudioProcessingState`. A route change also triggers an extra processing read and three signals. Route and focus rarely change. Cost NOT MEASURED. | `call_audio:252`, `:304`, `:399-407`, `:481-489`; `NexaRealtimePlugin.kt:80-139`; `controller:61-70` | Measure first (lab, T5 CPU). Keep the 1 s native read (it detects phone calls). Only if the cost shows: read the engine processing state on polls for about 5 s after a microphone publish, an unmute or a route change, then stop until the next such event. Do not drop the per-poll read outright: the software-AGC switch lands 1–3 s after a publish (`transport:486-513`) and the per-poll read is what brings that state into `NexaCallAudioState.processing`. Check: `voice.audio_processing_state` still shows `agc=disabled` on the Nubia and still changes after a route switch (T3). | Low-medium. A late engine change outside the window would be missed until the next event. | High (code) |
| VOICE-13 | DESIGN-GAP | S3 | Ending a call waits for `DELETE` before leaving the room. The order is a decision (ADR 0004 §4) and the track sends silence meanwhile, but the microphone stays open and the OS indicator stays on for up to the HTTP timeouts (connect 10 s, receive 30 s). A call usually ends this way exactly when the network is bad. | `controller:2077-2086`; `packages/star_sphere_sdk/lib/src/data/gateway/gateway_voice_provisioner.dart:152-166`; `packages/star_sphere_core/lib/src/config/nexa_config.dart:42-45`; `docs/adr/0004-phase5-3b-voice-contract-v1.md` §4 | Keep the order. Bound the wait: after about 3 s leave the room and let the `DELETE` finish in the background (it is idempotent and never throws). Measure (lab): `voice.teardown_done ms` distribution; in airplane mode the mic indicator must go off within the bound. | Low-medium: on a slow network the room is left before the server confirmed the end; the server ends an absent user after `grace_seconds` anyway. | High (code); real durations not measured |
| VOICE-14 | DESIGN-GAP | S3 | `reconnecting` has no bound of its own for engine-level reconnects. LiveKit retries up to 10 times (delays 0–7 s plus per-attempt timeouts), which can exceed the server's `reconnect.grace_seconds` (30). The user can watch "Reconnecting…" for a call the server already ended. It resolves only when LiveKit gives up. Also unverified: whether the LiveKit server refreshes the 60 s join token over signalling, which engine-level resumes rely on. | `controller:1150-1152`; `lk/core/engine.dart:56-67`, `:1108-1117`; `docs/contracts/voice-v1/handoff-1.0.0-4cd5247/session-lifecycle.md:41` | Measure first (lab): `voice.room_reconnecting` → `voice.room_reconnected` / `voice.room_disconnected` durations (T4.3 with 10 s and 45 s outages). If long: after `grace_seconds` in `reconnecting`, run the existing `_recover()` (`GET` decides). Ask the platform about the token refresh (PLATFORM question). | Medium: a second recovery path racing LiveKit's own retries. Do not change before the measurement. | Medium |
| VOICE-15 | ENV | S3 | A failed first media connection ends the call at once. `room.connect` throwing `MediaConnectException` (seen on 2026-11-30, first call) goes to `_fail`; there is no retry, although the voice session exists and the agent is waiting. The user must tap again, which creates a new session. Side note: the error mapping matches on the text "ConnectException", so this media (ICE) failure is reported as "Could not reach the voice server", the same message as an unreachable signalling server. | `transport:217-230`, `:838-851`; `controller:783-794`, `:833-834`; `docs/qa/evidence/2026-11-30/token-lifecycle/README.md:58` | Part of the VOICE-07 decision: one rejoin through the existing `_recover()` path for a media-connect failure at start. Measure (lab; field only through server logs): share of calls with `voice.room_connect_failed` followed by a successful second join. | Medium: doubles the wait on a network that truly blocks media; costs one token refresh. | High (code) |
| VOICE-16 | DECISION | S3 | A device model list in `packages/`: software AGC is disabled for `nubia nx679j` only. The owner's policy is "no model lists"; the 2026-11-27 document already says the commit conflicts with it and that the evidence does not support a universal rule. Still open. | `packages/star_sphere_realtime/lib/src/audio_processing.dart:105-109`; `docs/voice/AUDIO_IOS_CROSSPLATFORM_2026-11-27.md` §5 | Owner decides: keep the one measured entry, or empty the default list and let hosts pass `noSoftwareAgcDevices`. No audio change is recommended without the cross-device run described in that document. | Emptying the list brings back +1.3 to +4.8 dB wandering gain on the Nubia (measured). | High |
| VOICE-17 | DEFECT | S2 | Open, carried from 2026-11-26/28 (measured on the device then). Huawei CTR-L81: the microphone reopened 2–3 s after the end of a call. Root cause not found; the defensive changes (abandon late joins, `stopLocalRecording` after teardown, silence before `DELETE`) are in this branch but the device check was never run. Privacy-relevant. | `docs/voice/MIC_DISTORTION_FIX_2026-11-26.md:400-430`; `transport:281-290`, `:637-661`; `local_capture_release.dart:27-38` | Run the written device check (three calls, 2 min on the "call ended" screen, `dumpsys audio` at +5 s). No code change proposed. | — | Medium that the defensive changes cover it |
| VOICE-18 | ENV | S2 | Open, carried from 2026-11-27. iPhone: no call, route, interruption, mic-release or AEC read-back has been measured (all BLOCKED on 2026-11-27). iOS voice behaviour in this audit is from code only. | `docs/voice/AUDIO_IOS_CROSSPLATFORM_2026-11-27.md` §3, §7 | Run test sheet T1–T4 on the iPhone before release; include VOICE-04 and VOICE-05. | — | High |
| VOICE-19 | DEBT | S3 | Test sheet T3 (route switching), T4 (phone call, WhatsApp, background, network drop) and T5 (performance) have no recorded result. The reconnect, hold and background code paths are unit-tested only. | `docs/qa/VOICE_AUDIO_TEST_SHEET_2026-11-19.md:96-148` | Run T3–T5 once on the Nubia and one low-end phone; they also give the numbers for VOICE-09, -11, -12, -14. | — | High |
| VOICE-20 | DEBT | S3 | The voice-message recorder asks the OS for the microphone permission itself (`record`'s `hasPermission()` requests by default), while the SDK rule is that only the host's `NexaPermissionHandler` asks. Two permission paths for the same microphone. | `packages/star_sphere_device/lib/src/microphone_recorder.dart:49`; `record-7.1.2/lib/src/record.dart:147`; rule: `docs/voice/flutter-voice-sdk.md` "Host requirements" | Route the recorder's permission through the host handler, or document the exception. Measure: widget test that recording asks the handler. | Low. | High (code) |

## 3. Evaluation of the proposed uplink mitigation (VOICE-06 / VOICE-07)

**What LiveKit already does.** A publisher connection that reaches `failed` triggers LiveKit's own full
reconnect; `disconnected` triggers a resume with an ICE restart (`lk/core/engine.dart:732-751`, `:1096-1100`,
`:1283-1289`). A publisher that stays in `checking` triggers nothing.
Publishing a track does not wait for the publisher connection (`lk/participant/local.dart:202-226`). Unknown from
code: whether libwebrtc would declare `failed` shortly after our 15 s gate; in the captured call it had not by then.

**Where it would go.** `controller:1038-1091` (`_connectAfterMic`), before the `_fail` at `:1079`. It is the only
place that knows "agent ready, mic published, no packets".

**Trigger data.** In production builds only `microphoneFlow()` exists (publisher state + packets,
`transport:305-344`). The condition in the proposal needs more: "no STUN responses" and "subscriber connected" come
from the stats sampler, which runs only with diagnostics on (`livekit_stats_sampler.dart:88`). `IceReport` is pure
and can be reused on one `getStats` call at trigger time.

**Two possible mechanisms.**

| | A. Publisher-only ICE restart | B. Full rejoin (existing `_recover()` path) |
|---|---|---|
| How | `publisher.createAndSendOffer(iceRestart: true)`: an internal LiveKit member. The public `engine.negotiate({iceRestart})` ignores its argument (`lk/core/engine.dart:349-355`). | `GET` status → `POST …/token` → new room, same identity → `resume`. Public API, already tested with mocks. |
| Keeps the working downlink | Yes | No: the agent sees the user leave and return |
| Server cost | None | One of the 30 token refreshes; a 429 ends the call |
| Extra time | A few seconds | Join + handshake again (2–5 s typical, 12–24 s seen on the Huawei) |
| Main risks | Breaks silently on a LiveKit upgrade; offer glare with the publish still negotiating; does nothing if the server does not answer on 7882 | Audio session stops and restarts (route re-applied by `afterConnect`); held events are dropped (`controller:1093-1098`); later failure message for networks that truly block media |
| Helps when | The cause is candidate gathering or a NAT mapping | Same, plus a bad first join |

**What the evidence can and cannot say.** One captured failure plus the 2026-11-21 note. The README says the
failed publisher "only formed host-candidate pairs" and the retest connected with `local=srflx`. The raw candidate
records are not in the repo, so whether the failed publisher had gathered a server-reflexive candidate at all is
not known. Inference only: if it had none, that fits a gathering or mapping problem (a restart could help); 0 STUN
responses also fits a server or path that did not answer (a restart would not help). The data does not separate
them. The QA record of the next failing call (`voice.ice_candidates` for `pub` and `sub`) would.

**Recommendation.**
1. Measure first (VOICE-06). Lab: `voice.mic_path_failed` with publisher state, packets, the ICE diagnosis,
   whether a srflx candidate existed, and subscriber state; keep the QA record of each failing call. Field: there
   is no client channel for this today (see the note above the table); the rate must come from the server's count
   of sessions whose user track never sent audio, or from a host sink if the owner approves one.
2. If the rate matters, implement A behind a `NexaVoiceOptions` flag, default off: fire once, at about 6–8 s of
   `checking` with zero packets and a connected subscriber, keep the total limit at 15 s so a blocked network fails
   no later than today. Record `voice.uplink_restart {outcome, ms_to_flow}`.
3. Success = restart outcomes "flowing" (lab records, or the server's count from step 1 going down), with no rise
   in failed calls, time to `listening` unchanged
   for healthy calls (the trigger never fires before 6 s), and `voice.early_mic_failed` unchanged.
4. It cannot be reproduced on demand today. A unit test with a fake flow source covers the logic; a device test
   needs the platform to drop the publisher's checks for one session (ask in VOICE-08).

## 4. Checked and fine

- **No audio or text in diagnostics.** Agent events are recorded with an allow-list of scalar fields; transcript
  text is recorded only when the QA sink's capture switch is on (default off, dev-tools builds only)
  (`voice_event_pipeline.dart:329-372`, `app/lib/dev/qa/qa_recorder.dart:60`, `:84`). Signals carry no text. Tool
  events log names and ids only (`controller:1269-1276`).
- **Join token is not logged or put in a URL.** On mobile LiveKit sends it in the `Authorization` header
  (`lk/core/signal_client.dart:165-167`); LiveKit exception messages contain no URL. `NexaException.toString` omits
  the cause.
- **Local addresses.** Host candidates are recorded as address family only; the public address only in debug builds
  (`ice_report.dart:139-159`).
- **Stats sampler** does not run in release builds of AMEER (sink disabled) (`livekit_stats_sampler.dart:87-92`).
- **Capture configuration** matches `docs/voice/android-aec-audit.md`: nothing competes with LiveKit for mode or
  routing on the call path; the plugin writes the mode only after a phone call (`NexaRealtimePlugin.kt:204-210`).
- **AEC default** (`automatic`, empty software-AEC list) is the measured choice (`AUDIO_AEC_LAB_2026-11-24.md` §7).
  No change proposed.
- **Mute** reaches the microphone in every live state, survives republish and reconnect, and does not carry into
  the next call (`machine:96-118`, `transport:258-272`, `:292`, `controller:341-343`).
- **iOS mute mode** `inputMixer` and "no LiveKit mute at end" guard against the silent-second-call bug
  (`livekit_audio_setup.dart:99-106`, `controller:808-815`).
- **Recoverable agent errors** keep the call; three in a row end it once; own-disconnect echoes are ignored
  (`controller:1157-1163`, `:1997-2036`), as decided in `VOICE_ERROR_HANDLING_2026-11-25.md`.
- **`response_id` handling** follows `docs/handoff/flutter-response-ids.md` §4: capability latched once, cancelled
  and finished sets bounded at 200, per-reply "audio started once", replacement replies accepted, v1 rules
  untouched without the capability (`voice_event_pipeline.dart:219-273`, `:382-393`).
- **Event integrity.** Sender identity is never trusted; packets on another topic are ignored; unknown types are
  rejected and counted; nothing is applied past a `seq` gap (`transport:733-742`, pipeline `:150-172`).
- **Signals.** One RPC in flight, 600 ms apart, newest value per type, `unsupported` stops the signal; no client
  data packets (`nexa_voice_signals.dart:173-316`).
- **Stale joins and late publishes** after a teardown undo themselves (`transport:194-198`, `:231-235`, `:281-290`).
- **Timers and subscriptions** are cancelled on teardown and dispose: watchdog, playback hangover, agent notice,
  config follow-up, cap backstop, background grace, call-audio poll, stats sampler, room listener
  (`controller:700-723`, `:2062-2100`; `call_audio:386-396`; `transport:637-661`). Transcript is capped
  (`controller:1969-1971`). No unbounded growth found for long calls.
- **Sign-out** ends the call first, bounded at 5 s, and clears transcript and configuration (`controller:393-408`).
- **Voice-message recording vs calls.** A recording is stopped into its preview when a call starts and the record
  button is disabled during a call (`nexa_chat_view.dart:640-648`, `:1600`). Format matches the backend handoff
  (WAV, 16 kHz, mono).
- **Manifest / plist.** `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS`, `BLUETOOTH_CONNECT` in the app manifest;
  `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MICROPHONE`, `POST_NOTIFICATIONS` and the `microphone` service type come
  from the `star_sphere_assistant` manifest; `NSMicrophoneUsageDescription` present.

Not examined: the wake-word listener's own capture (`WakeListenerService`), visual call UI, auth.
