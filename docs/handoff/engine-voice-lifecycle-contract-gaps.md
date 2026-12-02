# Voice lifecycle: contract gaps found by the Flutter SDK (2026-12-03)

To: the Star Sphere Engine owner. From: the Flutter SDK (`voice/integration`).

A live call is no longer owned by a page in the SDK: it survives navigation, and its requests wait with the
conversation. That exposed six places where `labeeb.sdk/1` (`docs/contracts/labeeb-sdk-1/contract-1.0.0.json`) is
silent or too tight. The SDK changed nothing on the wire and invented no field, code or route; where the contract is
silent it took the conservative behaviour named below. Each item asks for the smallest contract change that would
let the SDK do better.

Device evidence: `docs/qa/evidence/2026-12-03/voice-lifecycle/README.md` (Nubia NX679J, production platform).
SDK rules: `docs/sdk/VOICE_LIFECYCLE.md`, `docs/sdk/LOCATION_REQUEST_FLOW.md`.

## 1. `device.location.get_current`: 30 s is too short when the user has to open Settings

**Observed.** The tool has `deadline_seconds: 30` and "Deadlines are enforced server-side; an unanswered call becomes
`expired`" (contract, `tool_call.rules`). When the permission is granted but location services are off, the SDK
keeps the call `awaiting_client`, shows "Turn on location services" and resumes by itself when the user returns
(`LOCATION_REQUEST_FLOW.md`, "States"). It must answer before `deadline_at` minus 3 s, so the user has about 27 s to
read the prompt, open Settings, switch location on and come back. On the device the round trip took about 8 s for a
tester who knew the path (evidence, "After" C and "Notes"); a request left alone was expired by the platform at
30 s (evidence: "A location request left unanswered while the call page is closed").

**Why the client cannot solve it.** The deadline is the platform's. The client cannot extend it, and answering late
gets `409 tool_call_closed`.

**Requested.**
- A longer deadline for client tools that wait for the user, or a way to extend one call (for example a per-tool
  "awaiting user" extension the client asks for once, bounded by the platform).
- State whether the 30 s count from the request (`tool_call_requested`) or from the approval. The SDK reads
  `deadline_at` and assumes it is final once sent.

**Then the SDK will** use the new `deadline_at` as its wait bound (it already takes the bound from that field) and,
if an extension route exists, ask for it once when a request enters `servicesOff`, `permissionBlocked` or
`fixFailed`.

## 2. No typed failure for "location services off" and "no fix in time"

**Observed.** The client can only answer with codes it already had: `permission_denied`, `unavailable`, `cancelled`,
`device_error`. "Location services off" and "fix timeout" both go out as `unavailable`; the reason travels in
`error.message` as `location_services_off` or `timeout` (`LOCATION_REQUEST_FLOW.md`, "Wire codes"). Before the wait
existed the device showed exactly this: `tool.answered {ok:false, device_code: unavailable}` (evidence, "Before" 1).

**Why the client cannot solve it.** `error.message` is free text; the agent and the platform cannot rely on it, and
the SDK must not invent codes.

**Requested.** Distinct result codes (for example `location_services_off`, `location_timeout`,
`permission_blocked`), or a documented `error.reason` field with a closed list next to the existing `error.code`.

**Then the SDK will** send them in place of the `message` convention (one mapping in `StarSphereDeviceReasons`).

## 3. No "waiting for the user" signal from the client for a client tool

**Observed.** While an approved location request waits for the user, the platform sees an `awaiting_client` call and
nothing else. In a call the voice agent is silent or carries on unaware until the result or the expiry arrives. The
SDK shows the wait on the phone only (the prompt, and the call control's "A request is waiting for you").

**Why the client cannot solve it.** There is no client → platform event for progress of a client tool; a result
ends the call, and there is nothing between.

**Requested.** A progress or "awaiting user" event for a client tool call (for example
`POST …/tool-calls/{id}/progress {state: "awaiting_user", reason}`) that the agent is told about, so it can say
"turn on location and I will continue".

**Then the SDK will** send it once when a request starts to wait and once when it resumes.

## 4. Do a call's interactions end with the voice session?

**Observed.** When a call ends the SDK stops following the call's tool session and closes its open reviews, forms
and lists on the device as `session_ended` ("interactions end with their session"; `StarSphereCallInteractions.end`
→ `StarSphereInteractionController.sessionEnded`). They stay in the conversation as history. The contract does not
say whether the platform ends the call's tool session, and its open interactions, with the voice session.

**Why the client cannot solve it.** If the platform keeps them open, the client shows "ended" for something that
could still be answered; if it ends them, the client is right. The client cannot tell which.

**Requested.** State it: with `DELETE /v1/sdk/voice/sessions/{id}` (and a platform-side end), the call's tool
session and its open interactions and tool calls are ended (which terminal state?), or they stay answerable for how
long.

**Then the SDK will** keep the local close (if they end), or keep them answerable in the chat (if they stay live).

## 5. Voice session cleanup facts the client relies on

**Observed.** After a process death the SDK ends the stored voice session before the next create
(`VOICE_LIFECYCLE.md` 4.3). On the device: without that, a create right after a force-stop got
`429 rate_limited`, retry-after 30, and a create about 60 s later succeeded (evidence, "Before" 4); with it,
`DELETE` 200 and then create 201 (evidence, "After" J).

**Why the client cannot solve it.** These are platform behaviours the contract does not state; the SDK currently
assumes them.

**Requested.** State each:
- `DELETE` of a voice session that is unknown, already ended or expired: is `404` (or `200`) guaranteed, never an
  error the client should retry? The SDK treats any answer as "gone" and forgets the id.
- The real expiry of an abandoned voice session (no participant, no `DELETE`). The SDK keeps a stored id for
  `limits.max_seconds` + 2 minutes; the device suggests the slot is freed after about 60 to 75 s.
- `429` on `POST /v1/sdk/voice/sessions`: is it "one open voice session per user", and is the slot freed at once by
  `DELETE`? Is `Retry-After` the time until the old session expires?

**Then the SDK will** drop the assumptions that turn out wrong (for example shorten the stored entry's lifetime).

## 6. Does ending the chat session a call is joined to cancel the call's tool calls and interactions?

**Observed.** The voice create sends `chat_session_id` when a chat session is open and the conversation id; the
answer carries `tools.session_id`, the tool session the call's tools and interactions run in. The SDK cannot open
another conversation without ending that chat session (`resumeConversation`, `newConversation` end it), and the chat
session can also expire by itself during a long call. The contract does not say what happens to the call's tool
session, its pending tool calls and its open interactions when that chat session ends or expires.

**Why the client cannot solve it.** If the platform ties them together, ending the chat session silently cancels
what the user is being asked in the call. The client cannot see the link.

**What the SDK does until this is answered.** During a live call it refuses to open or start another conversation
and to delete the call's conversation (`StarSphereClient.conversationSwitchBlock`, `VOICE_LIFECYCLE.md` section 6).
`endSession()` by the host still ends the chat session; the SDK keeps the call's requests on the device and shows
whatever the platform then reports for them.

**Requested.** State whether the call's tool session depends on the chat session named at create: when that chat
session is ended by the client, or expires, are the call's tool calls and interactions cancelled, and with which
event?

**Then the SDK will,** if they are independent, consider allowing another conversation to be viewed during a call
(the call staying in its own); if they are tied, keep the refusal and also warn before a host's `endSession()`.

## Notes (not requests)

- A chat session expires after one hour (`docs/sdk/FLUTTER_SDK_INTEGRATION_GUIDE.md`); a client left open creates a
  new one in the same conversation when it next needs one, so an idle app is seen re-creating its chat session about
  hourly (reported to this work, not measured in it).
- The SDK answers `cancelled` when the user declines a location request **after** approving it ("Not now" on the
  "turn on location" prompt); `denied` stays the answer to the consent itself.
