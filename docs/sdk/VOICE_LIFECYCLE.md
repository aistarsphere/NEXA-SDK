# Live voice: who owns a call, and when it ends

For engineers who integrate live voice. It states the rules the SDK follows from the moment a call is created until
it is over, what a host has to mount for them, and which cases rely on the platform's own expiry.

Setting up voice (capability, token scope, microphone permission): [FLUTTER_SDK_INTEGRATION_GUIDE.md](FLUTTER_SDK_INTEGRATION_GUIDE.md), section 6.5.
A call's reviews, forms and cards: [DYNAMIC_INTERACTIONS.md](DYNAMIC_INTERACTIONS.md), "Voice".

## 1. The rule

**A live call belongs to the client's voice controller (`StarSphereClient.voice`), never to a widget.**

- There is one `NexaVoiceController` per client. It holds the voice session, the room and the microphone track.
- A call view (`client.voiceView()`, `assistantView().callPage()`, `NexaCompactVoicePanel`) only *shows* the call.
  Closing, popping, replacing or disposing it changes nothing in the call.
- Opening a call view while a call runs **attaches** to it: the same voice session, the same room, the same
  microphone track. No second `POST /v1/sdk/voice/sessions`, no second join, no second track.
  (`voice.start()` returns at once when a call is already active.)
- A call ends only by: the user's hang-up, a failure, the platform, or the app's genuine exit (section 4).

## 2. What the host mounts

```dart
MaterialApp.router(
  routerConfig: router,
  builder: (context, child) => StarSphereCallOverlay(   // once, above the navigator
    client: client,
    onOpenCall: () => router.push('/call'),
    child: child!,
  ),
);
```

`StarSphereCallOverlay` floats the call pill (`StarSphereCallPill`) at the bottom of every route while a call is
live:

| The pill shows | |
|---|---|
| State | Connecting, reconnecting, weak connection, the live phase (listening, thinking, speaking), muted, on hold |
| Time | `Call · mm:ss` from the moment the call became live (the same clock as the call page) |
| Mute | Disabled while connecting and reconnecting |
| Hang-up | Always there, from the first moment |
| Tap on the body | `onOpenCall`: the host opens its call route |
| A request is waiting | A mark and "A request is waiting for you" (section 5) |
| A call that failed | The error, "Call again" and "Dismiss". A hang-up by the user leaves nothing behind |

Rules of the overlay:

- **No second control.** It hides while a call view, the compact panel or the chat's own call pill is on screen
  (they have the same buttons) and comes back when that screen is covered by another route, hidden (an inactive tab
  of an `IndexedStack`) or closed. A sheet or dialog over the call view does not bring it back. The SDK's views
  report their visibility themselves; wrap a call screen of your own in `StarSphereCallSurface(voice: …, child: …)`.
- **Position.** Bottom, above the bottom safe area. **With the keyboard up it sits directly above the keyboard**
  (it never goes under it). `bottomOffset` lifts it over a host bar (a bottom navigation bar).
- **Space.** `StarSphereCallControlInsets.of(context)` (or `.listenableOf(context)`) tells the surfaces under it
  what it takes: `visible`, `height` (the control with its margins) and `bottom` (from the lower edge of the
  overlay up to the control's upper edge: height + keyboard or safe area + `bottomOffset`). It is
  `StarSphereCallControlInsets.zero` when no control floats. A screen with an input or buttons at the bottom keeps
  `bottom` free. The SDK's chat and interaction surface read it: the composer, the docked surface, a Sheet and
  Focus end above the control (see DYNAMIC_INTERACTIONS.md, "The surface").
- **Accessibility.** Each button has a name and a 48 px target. The state is a live region that changes only when
  the *kind* of state changes (connecting, reconnecting, in progress, muted, a request is waiting, disconnected):
  the timer and the listening / thinking / speaking turns are not announced. Text grows to 130 % inside the 56 px
  pill; at a text scale of 2.0 nothing overflows. It follows the SDK's language and direction and the host's theme
  (`inverseSurface`, `primary`, `error`).
- **Motion.** Fades and slides in and out with the SDK's motion tokens; none under reduced motion.

Without the overlay a host that closes its call view leaves a live call with **no control in the app** (on Android
the call notification still has "End call"). The SDK records `voice.call_without_control` then. Mount the overlay, or
keep the earlier behaviour with `assistantView(endCallOnPop: true)`.

### The call route

```dart
GoRoute(
  path: '/call',
  builder: (context, state) => client
      .assistantView(brand: brand)
      .callPage(onClose: () => context.pop()),   // closes the page; the call goes on
),
```

The page starts a call when none is active and attaches to the running one otherwise. Its close button, the system
back button and a route replacement all keep the call. The hang-up button ends it.

## 3. What ends a call, and what does not

| Event | The call | What the SDK does | Fallback |
|---|---|---|---|
| Back navigation, the call page's close button, the route popped or replaced, the widget tree disposed | **continues** | nothing; the overlay shows the control on the next screen | – |
| The chat that showed the call's pill is closed | **continues** | nothing | – |
| The call view is opened again | **continues** | attaches: same session, room and track | – |
| App to the background, a call service holds it (`keepAliveInBackground` true) | **continues** | nothing; the foreground service holds the microphone | – |
| App to the background, nothing holds it | ends after `NexaVoiceOptions.backgroundGrace` (25 s), `endReason: background` | `DELETE`, leaves the room | – |
| Back to the foreground | **continues** | cancels the grace timer; a stalled reconnect is retried at once; views re-attach to the controller's state | – |
| Screen rotation, dark mode, font scale, locale (a configuration change the activity handles) | **continues** | nothing (the Flutter engine and the controller live on) | – |
| The activity is recreated or destroyed (section 4.1) | see 4.1 | see 4.1 | platform expiry |
| The hang-up button (call view, pill, overlay), `voice.end()` | **ends**, `endReason: user` | microphone silenced, `DELETE`, leaves the room, forgets the stored voice session | with a voice session store, a `DELETE` that could not be made is repeated before the next call; else platform expiry |
| "End call" in the Android notification | **ends**, `endReason: notification` | the service tells Flutter and waits; the host's binding ends the call, then releases the service | service timeout 5 s |
| The task is swiped away (Android) | **ends**, `endReason: task_removed` | as above (section 4.2) | stored voice session, then platform expiry |
| The engine is detached with nothing holding the call (`AppLifecycleState.detached`) | **ends**, `endReason: detached` | `DELETE`, leaves the room, best effort | stored voice session, then platform expiry |
| `client.dispose()`, `client.signOut()` | **ends** (`signed_out` on sign-out) | `DELETE`, leaves the room | – |
| Network loss | **continues** in `reconnecting` (the pill says so) | asks the platform for the session's state, then rejoins with the same identity or ends | the platform's reconnect grace |
| The platform ends the session (cap, quota, agent lost, expiry) | **ends**, `endReason: server:<reason>` or a typed error | `DELETE` (idempotent), leaves the room; when it is an error the pill shows it with "Call again" | – |
| Process death: force-stop, crash, the system kills the process | nothing can run | at the next call: the stored voice session is `DELETE`d first (section 4.3) | **platform expiry** when no store is given, or the kill came before the create answered |
| A new call after an earlier one | starts cleanly | waits for the earlier teardown; its own tool session is followed; the earlier call's late answers are ignored | – |

## 4. Genuine exit and cleanup

### 4.1 The Android activity

- The call survives a configuration change only when the activity handles it. Declare, as the Flutter template and
  the example app do:
  `android:configChanges="orientation|keyboardHidden|keyboard|screenSize|smallestScreenSize|locale|layoutDirection|fontScale|screenLayout|density|uiMode"`
  and keep `android:launchMode="singleTop"` so a tap on the call notification returns to the running activity.
- An activity that is **destroyed** (the system reclaims it, "Don't keep activities", Back on the root route of a
  host that lets the activity finish) takes its Flutter engine with it unless the host keeps the engine itself. The
  call cannot outlive the engine. The SDK then ends it (`detached`, best effort) when nothing holds it; the plugin
  stops the call service when the engine that asked for it detaches (another engine of the app never does). A host that wants a call to survive the root Back keeps the activity
  (`moveTaskToBack(true)` instead of finishing) or its engine.

### 4.2 The task is removed (Android, `star_sphere_assistant`)

`CallForegroundService.onTaskRemoved` → the plugin sends `NexaCallEndRequested('task_removed')` → the host ends the
call → the host calls `callEnded()`. The service **waits** for that `callEnded` (at most 5 s) before it stops, instead
of stopping at once, so the process is not released before the host could end the call. With no Flutter engine to
tell, it stops at once. It does not rely on `onDestroy`.

This is **best effort**: Android may destroy the activity and its Flutter engine with the task before Dart has sent
the `DELETE`. The stored voice session (4.3) and then the platform's expiry are the fallback. Not verified on a
device.

`NexaCallServiceBinding` is this wiring, once:

```dart
final service = NexaCallServiceBinding(
  assistant: NexaAssistant(),
  call: client.voice.state,
  isCallActive: () => client.voice.state.value.isActive,
  endCall: (reason) async {
    await client.voice.end(reason: reason);
    await client.voice.whenIdle();
  },
  title: () => 'Call in progress',
  endLabel: () => 'End call',
);
client.voice.keepAliveInBackground = () => service.holding;
```

Call `service.sync()` after the microphone permission was granted or the app returned to the foreground, when
`service.lastStart?.reason` was `permission_denied` or `not_foreground`.

### 4.3 Process death: the stored voice session

A call that dies with its process leaves its voice session open on the platform. Until that session expires there,
the platform refuses the next create with `429 rate_limited` (observed: about 60 to 75 s). So the client remembers it:

```dart
await StarSphere.initialize(
  // …
  sessionStore: JsonFileSessionStore.forAccount(dir, applicationId: appId, accountKey: userId),
  voiceSessionStore: JsonFileVoiceSessionStore.forAccount(dir, applicationId: appId, accountKey: userId),
);
```

- **Written** when the create answered: the voice session id and the time by which the platform has ended it by
  itself (`limits.max_seconds` + 2 minutes). Nothing else: no token, room, transcript or conversation.
- **Removed** when the `DELETE` of that session was answered. A `DELETE` that could not be made keeps the entry.
- **Before every create** (and whenever the host calls `client.voice.endRememberedSessions()`, e.g. at launch once
  the user is signed in): each listed session is `DELETE`d once, best effort, all within
  `NexaVoiceOptions.rememberedSessionEndTimeout` (4 s). Then the create is sent, once.
- If the create is refused all the same, the call fails with the typed error as before
  (`RateLimitedException` with `retryAfter`); there is no retry loop.
- An entry past its time is dropped without a request. At most 8 entries are kept.
- One file per application and account (`voice_open_<app hash>_<account hash>.json`), with the same rules as the
  chat session's file. `JsonFileVoiceSessionStore.deleteAll(dir)` removes them at a sign-out without a client.

**Platform expiry remains the only cleanup** when: no `voiceSessionStore` is given; the process died while the
create was still in flight (the id was never known); the stored `DELETE` cannot be made and the user does not call
again before the entry's time; or the host uses another device.

## 5. Requests during a call belong to the conversation

A call's tool calls live in the client's `toolCalls` controller and its reviews, forms and cards in
`callInteractions`; neither is owned by a view. With the call view closed:

- **Nothing is answered, approved, cancelled or dropped.** A tool approval (for example the location consent)
  stays `awaiting_approval`; a review stays open with its revision. The platform's own deadline applies as always.
- **Where they are drawn.** Tool cards of a call: the call page (`assistantView().callPage()`) and the compact
  panel. A call's reviews: the call view (`voiceView()`, the call page) and the chat (as "from the call"). The chat
  and a bare `voiceView()` do **not** draw a call's tool cards; the compact panel does not draw its reviews.
- **The control signals it.** While a request waits and no surface on screen draws it, the pill shows a mark and
  "A request is waiting for you"; tapping it opens the call view. (`client.voice.attention`, a `ValueListenable<bool>`
  with `waiting`.)
- **Diagnostics, ids only** (`kind` is `tool_approval` or `review`), once per request:
  `voice.request_unseen {kind, id}` when it waits with no surface drawing it;
  `voice.request_shown {kind, id, was_unseen}` when a surface that draws it is on screen.
- A device tool that needs a screen (camera, picker) while no SDK screen is mounted waits (`awaitingUser`); the
  platform's deadline decides. Unchanged.

When a call ends, its open interactions are closed on the device as `cancelled` / `session_ended` and stay in the
conversation as history chips; receipts stay as they are (see [DYNAMIC_INTERACTIONS.md](DYNAMIC_INTERACTIONS.md)).
Unchanged by this work.

## 6. Diagnostics added

| Event | Fields | When |
|---|---|---|
| `voice.call_without_control` | `phase`, `voice_session_id` | A live call and no call view, pill or overlay on screen |
| `voice.request_unseen` | `kind`, `id` | Section 5 |
| `voice.request_shown` | `kind`, `id`, `was_unseen` | Section 5 |
| `voice.remembered_sessions_ended` | `found`, `ended`, `ms` | Stored voice sessions were `DELETE`d before a create |
| `voice.session_store_failed` | `error` (type name) | The host's store threw; the call goes on |
| `voice.app_detached` | `phase`, `held` | The engine lost its view during a call |

## 7. Not verified on a device

Everything above is covered by unit and widget tests with mock transports. On a device, check: Back on the call
page keeps the call and the pill appears; the pill above the keyboard on a host screen; a force-stop during a call,
then a call at once (no `429`); the task swiped away during a call (a voice session `DELETE` in the platform log); a
location consent that arrives while the call page is closed.
