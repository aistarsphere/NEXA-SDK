# Native incoming VoIP calls (NEXA-SDK)

Request: "NEXA-SDK — Native Incoming VoIP Calls" (owner, 2026-12-09). First consumer: AMEER Mobile.
Branches (local until a push is approved): SDK `feature/incoming-calls` (from `feature/interaction-layer-orders`
`d7cf4d4`, the revision AMEER pins); AMEER `app/incoming-calls` (from `app/interactions-orders`), SDK through a
local `pubspec_overrides.yaml`.

## What exists today (researched 2026-12-09)

- Outgoing calls: `client.voice.start()` → `POST /v1/sdk/voice/sessions` (conversation id, tools) → LiveKit join.
  The SDK creates every voice session; the Engine has no "invitation" or "accept" call.
- Android call lifetime: `star_sphere_assistant` ships `CallForegroundService` (type `microphone`, started only
  while the app is on screen) and `NexaCallServiceBinding`. AMEER keeps one cached Flutter engine
  (`MainActivity`).
- Push: AMEER uses `firebase_messaging` 16.7.1 (project `ameer-agent`, no google-services plugin). The plugin
  declares `FlutterFirebaseMessagingService` (`MESSAGING_EVENT`) and a c2dm receiver. The SDK has no Firebase
  dependency and must not gain one (provider-agnostic SDK).
- Core-Telecom: `androidx.core:core-telecom` 1.1.0, minSdk 24 (matches the plugin), adds `MANAGE_OWN_CALLS`.
- iOS: `star_sphere_assistant` has no iOS code; `star_sphere_realtime` has a small Swift plugin.
- Device: Nubia NX679J, Android 13 (API 33). Android 14+ rules (full-screen-intent permission, background
  microphone-service refusal) cannot be observed on it.
- Server: on 2026-12-06 `POST /voice/sessions` timed out after 30 s (Engine-side). Phase 3 acceptance depends on
  that being fixed.

## Design

```
Engine ──FCM v1 data-only, priority HIGH, TTL ≤ ring time──▶ device
  host FirebaseMessagingService (AMEER, ~20 lines, subclass of the plugin's service)
    └─ StarSphereIncomingCalls.handlePush(context, data)   ← SDK, Kotlin, no Firebase types
         ├─ not a call message → false (host passes it on to Flutter as today)
         └─ invite → Core-Telecom addCall(INCOMING) + CallStyle notification
                     (full-screen intent → SDK ringing activity, showWhenLocked/turnScreenOn)
                     + expiry timer; cancel message → end as "missed"
Answer  → launches the host's activity with the call id → Dart `StarSphereIncomingCalls.answered`
          → host (or SDK helper) starts the voice call in the invitation's conversation
Decline / dismiss / expiry / remote cancel → Telecom disconnect, notification removed, Dart event
```

Push payload (proposed contract, all FCM `data` strings, documented in `docs/contracts/incoming-call-v1.proposed.md`):

| key | value |
|---|---|
| `ss_kind` | `call.invite` or `call.cancel` |
| `call_id` | opaque invitation id (Engine) |
| `conversation_id` | conversation the call belongs to |
| `caller_name` | display name shown on the ringing screen (never logged) |
| `expires_at` | Unix time in milliseconds; the device stops ringing then (local cap 60 s) |

Milestone 2 interim (no Engine change): Answer starts the existing `voice.start()` in `conversation_id`.
Proposed Engine follow-up (contract doc only): `POST /v1/sdk/voice/invitations/{call_id}/accept` returning the
same grant as `create`, and `…/decline`.

## Phases

### Phase 0: probes (risk first)
Verified when: a data-only high-priority FCM message sent to the Nubia's token is logged by native code in all four
app states, and after a swipe-away `dumpsys package` shows `stopped=false`.

#### Step 0.1: sender (Size: XS)
- Acceptance: `validate_only` send to project `ameer-agent` answers 200 with the credential from the gate.
- Verification: `scratchpad/fcm_send.sh --validate`.
- Files: scratchpad only (sender script, token never printed). Blocked by: gate answer G3.

#### Step 0.2: wake probe (Size: S)
- Acceptance: native log line `[ss-call] push received` (ids only) when open, background, locked, swiped away.
- Verification: `adb logcat -s ss-call` + `scratchpad/fcm_send.sh <token>`.
- Files: AMEER forwarding service (kept for phase 1). Blocked by: 0.1, G1.

### Phase 1: native ringing on Android (milestone 1)
Verified when: on the Nubia, an invite rings with caller name, Answer and Decline in all four states; locked →
full-screen; Decline, dismissal (swipe of the heads-up = keeps ringing per Android CallStyle; the ringing
screen's Decline), expiry and remote cancel each end the call and leave no notification or Telecom call
(`dumpsys telecom`).

#### Step 1.1: SDK Kotlin core (Size: M)
- Acceptance: `handlePush` parses/rejects payloads (missing id, expired, unknown kind, duplicate id); state
  machine ringing → answered | declined | missed | cancelled, one terminal state per call.
- Verification: `./gradlew :star_sphere_assistant:testDebugUnitTest` (JVM tests for parser and state machine).
- Files: `star_sphere_assistant/android/.../IncomingCall*.kt`, `build.gradle.kts` (core-telecom).
- Test seams: pure Kotlin `IncomingCallPayload`, `IncomingCallStateMachine`. Blocked by: 0.2.

#### Step 1.2: Telecom + CallStyle + ringing activity (Size: M)
- Acceptance: Core-Telecom `addCall` incoming; `Notification.CallStyle.forIncomingCall` on a new
  `ss_incoming_call` channel (high importance, ringtone); full-screen activity on the locked screen; ringtone
  stops on every terminal state.
- Verification: device run (phase check above), screenshots, `dumpsys telecom`, `dumpsys notification`.
- Files: same package + manifest + MSA/English strings. Blocked by: 1.1.

#### Step 1.3: Dart surface (Size: S)
- Acceptance: `StarSphereIncomingCalls` exposes `events` (answered/declined/missed/cancelled with call id and
  conversation id) and `pendingAnswer()` for a cold start; works with no plugin (tests) as empty.
- Verification: `flutter test packages/star_sphere_assistant`.
- Files: `star_sphere_assistant/lib/src/incoming_calls.dart`, export; `star_sphere_sdk` re-export.
  Blocked by: 1.1.

#### Step 1.4: AMEER wiring + device acceptance (Size: S)
- Acceptance: AMEER forwards pushes, Iraqi overrides for the ringing screen, report table for 4 states × 5
  outcomes with screenshots (no personal data).
- Verification: QA APK on the Nubia (install gate), `docs/qa/2026-12-xx-incoming-calls/README.md`.
- Files: AMEER `android/.../AmeerMessagingService.kt`, manifest, strings, `main.dart` listener.
  Blocked by: 1.2, 1.3, G2.

### Phase 2: contract (Engine coordination)
#### Step 2.1: proposed contract doc (Size: XS)
- Acceptance: payload above, ring/TTL rules, accept/decline endpoints proposed, security notes (invitation bound
  to the signed-in user; FCM token registration reuses the existing device registration or a new
  `voip` token kind). Blocked by: none.

### Phase 3: Answer → live call (integration)
Verified when: answering from each of the four states opens the app on the call screen, the voice call connects in
the invitation's conversation, and an outgoing call afterwards still works (audio mode, route, floating control).

#### Step 3.1: connect Answer to `voice.start` (Size: S)
- Acceptance: one voice session per answered invite; Telecom call ends with the voice call; mute/route unchanged.
- Verification: device run + diag log (`voice.start`, `voice.created`, `voice.ended`, audio `MODE_NORMAL` after).
- Blocked by: 1.4, Engine voice-create latency fixed (observed 30 s timeout on 2026-12-06).

### Phase 4: iOS (prepared, not device-verified)
#### Step 4.1: PushKit + CallKit (Size: M)
- Acceptance: `PKPushRegistry` VoIP token surfaced to Dart; every VoIP push reports a CallKit call (Apple rule);
  CXProvider answer/end mapped to the same Dart events; AppDelegate wiring in AMEER.
- Verification: `flutter build ios --no-codesign`; unit tests for the Swift payload parser if the package has a
  test target. Not verifiable without an APNs VoIP key and an iPhone (listed as open).
- Blocked by: 1.3.

## Decision log
| Decision | Chosen option | Why |
|---|---|---|
| Where the push is handled | Native Kotlin in the SDK, called by a thin host `FirebaseMessagingService` subclass | Fast cold start; no Dart isolate; SDK stays free of Firebase types |
| Where the code lives | `star_sphere_assistant` (already owns the Android call service) | No new package; every host already links it |
| Ringing UI | CallStyle notification + full-screen activity; Telecom via Core-Telecom 1.1.0 | Official API; Android has no system incoming UI for self-managed calls |
| Answer before an Engine accept call exists | Start the existing `voice.start()` in the invitation's conversation | Works with today's gateway, no fake endpoint |
| Outgoing calls | Unchanged (not moved to Telecom) | "Preserve existing outgoing calls"; regression checked in phase 3 |
| `expires_at` format | Unix ms string (was RFC 3339) | `java.time` needs API 26, the plugin's minSdk is 24 |
| FCM sender for tests | The Mac's Firebase CLI login, FCM v1 (owner's choice, gate G3) | No service account needed |
| Several engines (push isolate) | Events go to every attached engine that listens | Found on the device: the push library's background engine took over the listener |
| Answer never picked up | Native 60 s guard + Dart 45 s guard end the Telecom call | A Telecom ACTIVE call holds MODE_IN_COMMUNICATION |
| Telecom after Answer | Ended at Answer (Telecom only while ringing) | An active self-managed call owned the audio route; the answered call now routes like an outgoing one |
| iOS launch | Host calls `StarSphereIncomingCalls.shared.start()` in `didFinishLaunching` | The implicit Flutter engine registers plugins only when a scene connects; a VoIP launch has none |

## Not yet specified
- Phase 3: whether the Engine will create the voice session before ringing (accept returns a grant) or after
  Answer (interim). Engine's call.
- Phase 3: how the Engine learns the device's push token for calls (reuse AMEER's notification registration or a
  separate `voip` token). Engine/AMEER Backend's call; the client exposes the token either way.
- Phase 4: fog until a VoIP key and an iPhone are available.

## Always / Never
- Always: ids only in logs (no caller name, token, payload text); MSA in the SDK, Iraqi in AMEER overrides;
  install gate (`MODE_NORMAL`, no mode owner) before any install.
- Never: production Engine/Backend/MAIDA changes; push, merge or release without approval; uninstall or clear
  data of `com.starsphere.ameer`; force-stop as the "process not running" test (it blocks FCM); a permanently
  running service or unofficial wake-up.

## Progress
| Phase | Status |
|---|---|
| 0 Probes | done 2026-12-09 (validate-only send 200; wake from a killed process) |
| 1 Android ringing | done: all 21 device checks PASS after fixes A, B, C, D, E, F, G; ringtone not verified (ringer on Silent); AMEER `docs/qa/2026-12-09-incoming-calls` |
| 2 Contract | done: `docs/contracts/incoming-call-v1.proposed.md` (Engine review pending) |
| 3 Answer → call | interim path PASS in every state (open, background, not running, locked + unlock); outgoing regression PASS |
| 4 iOS | first version, compile check only. Gaps beyond the device check: no pickup guard; CallKit's audio session is not handed to WebRTC (`didActivate` is empty); an answer on the lock screen does not open the app (voice starts only when the Flutter page builds). Also needs a VoIP key, the push entitlement and an iPhone. |
