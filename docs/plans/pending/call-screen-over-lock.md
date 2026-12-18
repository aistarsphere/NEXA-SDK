# One call screen, two ways in, shown over the lock screen

Phase 5 of `incoming-voip-calls.md`. Drafted 2026-12-15 (Fable planning agent, reviewed). **Status: waiting for the
owner's answers (section 7) and approval.**

**Owner's request:** one call screen whether the AI calls you or you call from inside the app. From it you can go to
the chat and come back. Answering on a locked phone shows the call screen without unlocking, as WhatsApp does. The
rest of the app (chat, list, settings) still needs the unlock.

Two things in this plan are not verified and decide whether it holds:
- **Microphone service over the lock screen.** Whether Android 17 lets the microphone service start while the app is
  shown over the lock screen is unknown. Phase 0 tests it before anything else is built.
- **Flutter eviction behaviour.** The claim that a second activity on the cached engine leaves `MainActivity` blank
  (which rules out option A) is from memory of the Flutter embedding, not confirmed in sources.

## 1. What exists today

- **One activity, one engine.** AMEER has `MainActivity` (`singleTop`, cached engine) and one GoRouter. The call is
  the route `/c/:id/call`, which hosts the SDK's `callPage()`. The voice call starts when that page builds.
- **Three Dart entries to the same route** in `lib/assistant/labeeb_router.dart`: `openLabeebCall` (button),
  `reopenLabeebCall` (floating control) and `openIncomingCall` (Answer).
- **Answer on a locked phone.** `IncomingCallActivity` requests the unlock, then `openHost()` fires the bare
  launcher intent.
- **Ongoing-call notification.** `CallForegroundService` also opens the bare launcher intent, so tapping it lands
  wherever the app was, not on the call.
- **Private content around the call route:**
  - the chat sits under it;
  - in-app banners and the floating control draw on every route;
  - the call page body shows approval cards, tool results, transcript lines and the attach sheet.
- **Package boundary.** `star_sphere_sdk` does not depend on `star_sphere_assistant`; the host wires them together.

## 2. Architecture

| | A. Second `CallActivity` on the cached engine | B. `MainActivity` shown over the lock screen during an answered call (chosen) | C. Second FlutterEngine or FlutterFragment |
|---|---|---|---|
| Lock screen | Works | Works; the SDK plugin sets the flag on the host activity | Works |
| Engine and state | Same widget tree and router, so it isolates nothing; `MainActivity` is evicted | Same engine, client, call and router | Separate isolate: no shared sign-in or call |
| Back and chat | Activity switch on every chat/call move | Ordinary routes, as today | Needs cross-isolate messaging |
| Complexity | High | Low: no host Kotlin, no manifest change | Very high |

**Chosen: B.** Every workable option draws the same Flutter tree, so the privacy boundary has to be a Dart gate
above the Navigator, not a separate activity.

### 2.1 Native (SDK, `star_sphere_assistant`)

- **New `CallScreenOverLock.kt`** holds one flag, `armed`.
  - Armed in `answer()` when the keyguard is locked.
  - Disarmed on the first of: the call ends (this covers the existing pickup guards), the unlock
    (`ACTION_USER_PRESENT`), or the process dying.
- **Applying the flag.** The plugin calls `setShowWhenLocked(armed)` on its activity.
  - It applies only from a plugin instance that has an activity (never the push library's background engine).
  - It applies at arm time for an existing activity and in `onAttachedToActivity` for a cold start.
- **`IncomingCallActivity` Answer when locked:** arm, tell Dart `locked=true`, open the host, finish. No unlock
  request. The unlocked path is unchanged.
- **One call intent.** `openHost` becomes the launcher intent plus extras `ss_open_call` and `ss_call_id`.
  - Answer and the ongoing-call notification both use it.
  - The plugin consumes it once and emits `call / open_requested`.
- **New channel methods:** `callScreen.lockState` and `callScreen.requestUnlock`. New event: `device / lock`.

### 2.2 Dart

- **`NexaAssistant`:**
  - `deviceLocked` (`ValueListenable<bool>`): fail-closed (`true` until the first native reply) on Android; always
    `false` elsewhere.
  - `requestUnlock()`.
  - `callOpenRequests`.
- **`StarSphereLockedCallGate` (`star_sphere_sdk`):**
  - Locked: the app (navigator, banners, floating control) is kept offstage and only the locked call page is drawn,
    or a plain cover when no call is live.
  - It has its own `Overlay` and unfocuses on lock.
- **`NexaAssistantView.lockedCallPage({onUnlock, onOpenChat})`:** the voice view with no transcript, plus the title
  and timer. The offstage route page still starts the call, so there is one start path.

### 2.3 What the call screen shows while locked

- **Shown:** assistant name, call state, timer, mute, speaker, hang-up, "Unlock" (with a dot when a request is
  waiting) and "Chat" (which unlocks first).
- **Hidden until unlock:** transcript, approval and tool cards, results, media, places, the attach sheet,
  device-tool prompts and in-app banners.

## 3. Outgoing calls, chat, and coming back

- **One Dart entry, `showCall(router, client, {conversationId})`,** for all four ways in: the button, Answer, the
  floating control and the notification tap.
- **Chat while locked:** ask for the unlock. On success, show the chat with the call control; if cancelled, stay on
  the call screen.
- **Chat while unlocked:** as today. The floating control leads back to the call.

## 4. iOS

- CallKit's own screen is the lock-screen UI; iOS never shows the app over the lock screen, so the gate does nothing.
- To match Android, three gaps must close:
  1. On `answered`, start the voice call directly and set the route, so the page attaches when the user opens the
     app.
  2. `didActivate` hands the audio session to the voice transport.
  3. CallKit mute is mapped to the call.
- The CallKit call stays active for the whole call, unlike Android.
- Still compile-only.

## 5. Phases

### Phase 0: probe (risk first)

**Step 0.1 (Size S): over-lock and microphone service.**
- **Acceptance:**
  - `MainActivity` is resumed over the keyguard after Answer, with no unlock.
  - The microphone service starts.
  - The call survives screen-off and comes back over the lock screen on wake.
  - No old-route frame appears in a screen recording.
- **Verification:** a debug build with step 1.1 only, on both phones.
- **Gate:** if Android 17 refuses the service, stop and decide with the owner.

### Phase 1: SDK

**Step 1.1 (Size M): native arm and call intent.**
- **Acceptance:** section 2.1; the flag is cleared on every end path; an unlocked Answer behaves as today.
- **Verification:** `./gradlew :star_sphere_assistant:testDebugUnitTest` with a new `CallScreenOverLockTest`.
- **Files:** `CallScreenOverLock.kt` (new), `StarSphereIncomingCalls.kt`, `IncomingCallActivity.kt`,
  `NexaAssistantPlugin.kt`, `CallForegroundService.kt`.

**Step 1.2 (Size S): Dart surface.**
- **Acceptance:** `deviceLocked`, `requestUnlock` and `callOpenRequests`; inert with no plugin.
- **Verification:** `flutter test packages/star_sphere_assistant`.

**Step 1.3 (Size M): gate and locked call page.**
- **Acceptance:**
  - Locked: only the locked page shows; unknown state: the cover.
  - No transcript or cards on the locked page.
  - The offstage route still starts exactly one call.
- **Verification:** `flutter test packages/star_sphere_sdk` with new widget tests.
- **Files:** `nexa_assistant_view.dart`, new `star_sphere_locked_call_gate.dart`, and MSA strings in `nexa_en.arb`
  and `nexa_ar.arb`.

### Phase 2: AMEER

**Step 2.1 (Size S): wiring.**
- **Acceptance:**
  - The gate is the outermost wrapper in `MaterialApp.builder`.
  - `showCall` is the single entry, and `callOpenRequests` leads to it.
  - The microphone service is retried on unlock.
  - Iraqi overrides exist for the new strings.
- **Verification:** `flutter test`.
- **Files:** `lib/main.dart`, `lib/assistant/labeeb_router.dart`, `lib/assistant/device_assistant.dart`,
  `lib/brand/ameer_sdk_strings.dart`.

**Step 2.2 (Size S): device acceptance on the Nubia (Android 13) and the Xiaomi (Android 17).**

| # | Check | Expected |
|---|---|---|
| L1 | Locked, Answer | Call screen over the lock screen, no unlock prompt; speaker and earpiece switch |
| L2 | Not running and locked, Answer | Same as L1; no frame of the list or chat |
| L3 | Background on a chat, locked, Answer | No old chat frame |
| L4 | Chat, then cancel the unlock | Stays on the call screen |
| L5 | Chat, then unlock | Chat with the call control; tapping it returns to the call |
| L6 | Back, or an AMEER push arriving | Nothing private drawn |
| L7 | Screen off, then wake | Call alive, call screen over the lock screen |
| L8 | Hang up, or the remote side ends | Lock screen returns, `MODE_NORMAL`, no service, no notification |
| L9 | Approval waiting | Not visible until the unlock |
| L10 | Unlocked, Answer | Same as today |
| L11 | Outgoing call | Unchanged |
| L12 | Tap the ongoing-call notification | Opens the call screen |
| L13 | Microphone permission not granted | Asks for the unlock, no dead screen |

### Phase 3: iOS (compile-only)

**Step 3.1 (Size M):** close the three gaps in section 4. Verification: `flutter build ios --no-codesign`.

## 6. Risks and what is not yet specified

- **Microphone service over the lock screen on Android 14+** is unproven (step 0.1).
- **Old frame on re-show.** An old frame could show before the gate; L2 and L3 check it.
- **Anyone can answer a ringing locked phone and talk to the owner's assistant.** The screen is restricted, but the
  voice is not. Voice-only actions while locked need an Engine rule (question 5).
- **Microphone permission prompt.** Android will probably not show it over the lock screen (L13).
- **Screen timeout during a locked call.** No keep-screen-on and no proximity handling are planned.
- **Xiaomi (MIUI/HyperOS)** has its own "show on lock screen" permission, which may block the host activity.

## 7. Questions for the owner

1. **One call intent:** answered 2026-12-15: the same call screen for both ways in; incoming calls are the AI calling about an earlier request (see `server-initiated-calls.md`).
2. **Locked call screen:** controls only (recommended), or also live transcript lines?
3. **A call that is already running when the phone locks:** stays hidden as today (recommended), or every live call
   shows over the lock screen?
4. **Android 17 refuses the microphone service over the lock screen:** stop and decide (recommended), or accept that
   the call ends when the screen turns off?
5. **Actions by voice alone while locked:** no; anything needing approval waits for the unlock (recommended)?

Answers 2026-12-15: Q2 controls only, Q3 stays hidden, Q4 stop and decide. Q5 is an assumption in
`server-initiated-calls.md` §6.

## Progress

| Phase | Status |
|---|---|
| 0 Probe | waiting for approval |
| 1 SDK | not started |
| 2 AMEER | not started |
| 3 iOS | not started |
