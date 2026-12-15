# The AI calls the user about a request (server side and deployment)

Drafted 2026-12-15. **Status: waiting for the owner's answers (section 6) and approval.** No server code is written
or changed by this plan without a separate yes for each server step.

## 1. What the owner wants (confirmed 2026-12-15)

- **Two ways in, one call system.**
  - The user calls the AI from the app, as today.
  - Later the AI calls the user about an earlier request, for example "your order has arrived".
- **On Answer the AI speaks first** and gives that request's status, from server data only.
- **The user can carry on in the same call:** ask about the request, cancel it if still allowed (with the usual
  approval), or ask for something new.
- **The same call screen as an outgoing call.** Over the lock screen only the call controls show (owner's answer to
  `call-screen-over-lock.md` Q2).
- **The server decides when to call,** never the phone.

## 2. What the servers do today (read 2026-12-15, AMEER `origin/main` `3e4bd3b`, SDK voice contract 1.0.0)

| Need | Today | Where |
|---|---|---|
| Know that something happened to the request | **Yes.** MAIDA sends signed order and booking webhooks; a worker maps them to per-user notifications | AMEER Backend `notifications/maida.py`, live since 2026-11-30 |
| Know the user and their phones | **Yes.** AMEER accounts, push devices and FCM credentials (project `ameer-agent`) | AMEER Backend `notifications/` |
| Know the conversation where the request was made | **Yes.** `resource_origins` records the conversation each AMEER order or booking came from | AMEER Backend `accounts.py` |
| Ring the phone | **No.** Pushes carry a `notification` block, 6 h TTL and 8 retries: right for a notification, wrong for a call. The phone only rings for a data-only `call.invite` | AMEER Backend `notifications/fcm.py`, handoff §7 |
| Ring an iPhone | **No.** iOS rings only through a PushKit VoIP push sent straight to APNs, with its own VoIP token; FCM does not send those | (to build) |
| Start a call that the AI opens with a reason | **No.** `POST /v1/sdk/voice/sessions` takes only `language_tag` and `chat_session_id`. The Client API (server to server) has no voice or invitation route. The only opening line is the fixed greeting in the agent definition | voice contract 1.0.0 §3.1; `client-api/v1/openapi.yaml` |
| Let the AI read the status and cancel inside the call | **Yes.** The `food.*` tools read fresh order status and cancel with approval | AMEER Backend `restaurant/` |

**Not checked:** the Star Sphere Engine's source is not on this machine. The Engine's "no" above is read from its
published contracts; the Engine owner must confirm it (question E1).

**So the gap is two pieces:**
1. AMEER Backend must **send a ringing push** for chosen events.
2. The Engine must **start a call that knows why it rings** and lets the AI speak first.

Everything else exists.

## 3. Proposed design

```
MAIDA ──webhook──▶ AMEER Backend (event mapped, user known, origin conversation known)
                     │ 1. policy: does this event ring? (section 6, Q2)
                     │ 2. POST Star Sphere Client API: create invitation
                     │      {subject, conversation_id, reason, expires_in}  → {call_id}        [Engine, new]
                     │ 3. push call.invite (FCM data-only HIGH, TTL = ring time; APNs VoIP for iOS) [AMEER, new]
                     ▼
phone rings ── Answer ──▶ SDK POST /v1/sdk/voice/invitations/{call_id}/accept  → voice grant  [Engine, new]
                          the AI joins knowing the reason and speaks first: "Your order … has arrived."
            ── Decline / missed ──▶ AMEER Backend sends the normal notification instead (nothing is lost)
```

- **Who owns what:**
  - AMEER Backend owns the decision to call, the push, and the fallback to a notification. It already owns
    events, users, tokens and the sender, and the notification design says Star Sphere holds no business mapping.
  - The Engine owns the invitation, the AI's opening, and the call itself. It stays provider-agnostic: it never sees
    push tokens or Firebase.
  - The SDK rings and joins (done on Android).
- **What the reason is:** a short structured fact the AMEER Backend already has (`order.delivered`, order number,
  restaurant name), passed to the Engine. The AI reads the live status with its tools before it speaks. The
  device never makes up the status.
- **Cancel and "answered elsewhere":** when one phone answers, the other phones must stop ringing. The Engine knows
  first. It needs to tell AMEER Backend, by a signed callback or by AMEER asking. Open question E4.
- **The push payload stays as in `incoming-call-v1.proposed.md`,** plus one optional display field, `reason_kind`.
  The ringing screen can say "About your order". The order details stay on the server.

**Interim (no Engine change, QA only):** AMEER Backend sends `call.invite` with its own `call_id`. Answer starts an
ordinary call in the origin conversation, which works today. The AI greets with the fixed greeting and does not know
why it rang; the user has to ask. Useful to prove the ringing pipeline end to end, not good enough to release.

## 4. Phases (risk first; every server step needs its own yes)

### Phase 0: agree the contract (no code)
#### Step 0.1: send the Engine enquiry (Size XS)
- Acceptance: the Engine owner answers E1 to E5 (section 5).
- Verification: written answers recorded in this file.
- Blocked by: owner approval of this plan.

### Phase 1: ringing from the AMEER Backend (interim, QA accounts only)
#### Step 1.1: call sender and policy in AMEER Backend (Size M, **needs authorization: AMEER Backend change**)
- Acceptance:
  - for an event that rings, a data-only `call.invite` goes to the user's Android devices;
  - TTL equals the ring time, with no retry after `expires_at`;
  - missed or declined leads to the normal notification;
  - limited to an allow-list of QA users behind a flag that is off by default.
- Verification: backend tests plus a MAIDA sandbox order on the QA account ringing the Xiaomi and the Nubia.
- Files: AMEER `backend/src/ameer_backend/notifications/` (new call sender beside `fcm.py`, policy in `maida.py`).
- Blocked by: 0.1 for the field names, Q1 and Q2.

#### Step 1.2: deploy to the AMEER host behind the flag (Size S, **needs authorization: production deploy**)
- Acceptance: flag off means behaviour unchanged (notifications as today); flag on for QA users rings.
- Verification: the same checks as the 2026-11-30 deploy (§8 of `notifications.md`), plus one QA ring.

### Phase 2: the AI speaks first (Engine)
#### Step 2.1: Engine invitation API (Engine team; we do not change the Engine)
- Acceptance: create invitation (Client API), accept and decline (SDK API); the AI opens with the reason.
- Verification: the Engine's own tests, then step 2.3.

#### Step 2.2: SDK uses accept and decline (Size S)
- Acceptance: Answer calls `accept` when the push came from an invitation; `410` stops the call screen
  cleanly; the interim path stays as a fallback.
- Verification: SDK unit tests against fixtures from the Engine.

#### Step 2.3: AMEER Backend creates the invitation before ringing (Size S, **needs authorization**)
- Verification: on a QA ring, Answer leads to the AI telling the order status first, then a cancel by voice works
  with approval.

### Phase 3: app release (Android)
- Includes incoming calls plus the call screen over the lock screen (`call-screen-over-lock.md`).
- **Play Console:** declare the full-screen-intent use (calling feature) before release. Google may refuse it for an
  app that is not a calling app (risk R1).
- An in-app setting "Calls about my requests" (Q4).
- **Needs authorization:** push, merge, release.

### Phase 4: iOS
- APNs VoIP key and push entitlement, a direct APNs sender in AMEER Backend, and VoIP token registration.
- Then the three CallKit gaps listed in `call-screen-over-lock.md` §4.
- Fog until there is a key and an iPhone.

## 5. Questions for the Engine owner (enquiry, step 0.1)

- **E1.** Confirm that no route today lets a server start a voice call or seed the AI's opening line.
- **E2.** Will you add an invitation API?
  - **Create** (Client API, AMEER Backend's key): `{subject, conversation_id, reason{kind, facts}, expires_in}` →
    `{call_id, expires_at}`.
  - **Accept and decline** (SDK token) as in `incoming-call-v1.proposed.md` §3.
- **E3.** Does the AI speak first with the reason? And does it first read live status with the client's tools?
- **E4.** How does AMEER Backend learn that a call was answered, declined or expired, so it can cancel other phones
  and fall back to a notification? A signed callback, or a status read?
- **E5.** Is the call in the original conversation (history visible), billed like a normal call, and refused with
  `409 voice_session_active` if the user is already in a call?

## 6. Questions for the owner (one gate)

1. **Who rings the phone:** AMEER Backend (recommended), or the Engine?
2. **Which events ring:** only the ones the user must hear about now (recommended):
   - `order.delivered`;
   - `order.ready` for pickup;
   - `order.rejected`;
   - `order.delivery_failed`;
   - a restaurant-side `order.cancelled`.

   A call replaces the push, and the normal notification follows if the call is missed or declined.
3. **Before the Engine is ready:** run the interim ring on QA accounts only and release nothing until the AI speaks
   first (recommended), or release the interim too?
4. **User already in a call, or late at night:** don't ring; send the normal notification instead (recommended).
   Calls only between 09:00 and 22:00 Baghdad time, and users can turn calls off in Settings (default on).

**Assumptions (correct me or I proceed):**
1. Voice-only actions on a locked phone are refused; anything needing approval waits for the unlock (Q5 of the lock
   plan).
2. One call per request event; a repeat of the same event never rings twice.
3. Ring time 30 s.
4. Android first; iOS after phase 4's key exists.

**Out of scope:** any Engine code; any MAIDA change; video; calls not tied to a request (marketing).

## 7. Risks

- **R1. Google Play may refuse full-screen intents for AMEER,** because it is not mainly a calling app. Without them a
  locked phone shows a heads-up notification instead of the full ringing screen.
- **R2. Anyone holding a locked, ringing phone can talk to the owner's assistant.** Covered by assumption 1, but the
  Engine must enforce it for voice-only actions.
- **R3. Being called about an order may annoy some users.** Covered by the setting, the quiet hours and the small event
  list.

## Decision log
| Decision | Chosen | Why |
|---|---|---|
| Who decides to call | proposed: AMEER Backend | Already has events, users, origin conversation, tokens and the FCM sender; the Engine stays provider-agnostic |
| Where the reason lives | Server only; the push carries `reason_kind` for display | The device must not invent the status; less data through Google |

## Progress
| Phase | Status |
|---|---|
| 0 Contract | waiting for approval |
| 1 Interim ring | not started |
| 2 AI speaks first | not started (Engine) |
| 3 Android release | not started |
| 4 iOS | fog |
