# The AI calls the user about a request (server side and deployment)

Drafted 2026-12-15. **Status: owner's answers in (section 6); waiting for plan approval, then the Engine enquiry.** No server code is written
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

## 3. Design (owner's choice, 2026-12-15)

```
MAIDA ──webhook──▶ AMEER Backend (client)
                     │ its own rules: does this event call? quiet hours? user setting?
                     │ POST Star Sphere Client API "call this user"                       [Engine, new]
                     │   {subject, conversation_id, reason{kind, facts}, content, expires_in}
                     ▼
               Star Sphere Engine
                     │ busy (user already in a call)? → answers "busy", AMEER sends a notification
                     │ creates the invitation, pushes call.invite to the user's phones   [Engine, new]
                     │   (FCM data-only for Android, APNs VoIP for iOS, with the client app's credentials)
                     ▼
phone rings (SDK) ── Answer ──▶ POST /v1/sdk/voice/invitations/{call_id}/accept → voice grant
                                 the AI joins knowing the reason and speaks first
                 ── Decline / missed / answered elsewhere ──▶ Engine cancels the other phones and
                                 tells AMEER the outcome (signed callback) → AMEER sends the normal notification
```

- **AMEER Backend (client)** listens to its services (MAIDA today), decides which events call, applies its own rules
  (quiet hours, the user's setting), and asks Star Sphere through a general contract. It sends no call pushes.
- **Star Sphere Engine** owns the call:
  - the invitation;
  - the push to the phones, with the client app's push credentials and the tokens the SDK registers;
  - the busy check, ringing on several phones and cancel;
  - the AI's opening;
  - the outcome callback to the client.
- **SDK** registers the phone's push token with Star Sphere, rings, and joins with `accept`. It stays free of Firebase
  code: the host passes the token.
- **The reason:** structured facts from the client (`order.delivered`, order number, restaurant). The AI reads live
  status with the client's tools before it speaks. The push carries only `reason_kind`, for display.

**Interim (QA accounts only, owner's choice):** ring QA phones with the Mac test sender, as in all device tests so
far. Answer starts an ordinary call in the order's conversation; the AI greets normally. No AMEER Backend sender is
built, because the Engine replaces it.

## 4. Phases (risk first; every server step needs its own yes)

### Phase 0: agree the contract (no code)
#### Step 0.1: send the Engine enquiry (Size XS)
- Acceptance: the Engine owner answers E1 to E6 (section 5), or agrees the proposed contract.
- Verification: answers recorded here; `incoming-call-v1.proposed.md` updated to the agreed shape.
- Blocked by: owner approval of this plan.

### Phase 1: Engine (Engine team; we do not change the Engine)
- "Call this user" (Client API), push credentials per client app, push-token registration (SDK API), invitations,
  accept and decline, the AI's opening with the reason, and the outcome callback.

### Phase 2: SDK (Size M)
#### Step 2.1: register the push token, and accept or decline
- Acceptance: the token is registered after sign-in and on rotation; Answer calls `accept` (`410` stops cleanly);
  Decline calls `decline`; the interim path stays as the fallback.
- Verification: SDK unit tests against Engine fixtures, then a QA call on the Xiaomi and the Nubia.
- Blocked by: phase 1 contract (fixtures).

### Phase 3: AMEER Backend (Size S, **needs authorization: AMEER Backend change and deploy**)
#### Step 3.1: ask Star Sphere to call
- Acceptance:
  - the five important events call (Q2);
  - the client's rules apply (quiet hours, the user's setting);
  - "busy", "missed" or "declined" leads to the normal notification;
  - behind a flag, QA users first.
- Verification: backend tests; a MAIDA sandbox order on the QA account makes the AI call and tell the status, then
  a cancel by voice works with approval.
- Files: AMEER `backend/src/ameer_backend/notifications/` (policy beside `maida.py`), `starsphere.py` (the new
  Client API call), a user setting.
- Blocked by: phase 1.

### Phase 4: app release (Android)
- Includes incoming calls plus the call screen over the lock screen (`call-screen-over-lock.md`) and the setting
  "Calls about my requests".
- **Play Console:** declare the full-screen-intent use before release. Google may refuse it (R1).
- **Needs authorization:** push, merge, release.

### Phase 5: iOS
- The APNs VoIP key is uploaded to Star Sphere for the AMEER app, plus the push entitlement.
- Then the three CallKit gaps in `call-screen-over-lock.md` §4.
- Fog until there is a key and an iPhone.

## 5. Questions for the Engine owner (enquiry, step 0.1)

- **E1.** Confirm that no route today lets a server start a voice call or seed the AI's opening line.
- **E2.** "Call this user" on the Client API (client's key):
  `{subject, conversation_id, reason{kind, facts}, content, expires_in, idempotency key}` →
  `{call_id, expires_at}` or `409 busy`.
  - **Accept and decline** on the SDK API as in `incoming-call-v1.proposed.md` §3.
- **E3.** Push from Star Sphere:
  - where a client app's Firebase and APNs VoIP credentials are stored;
  - how the SDK registers a phone's token (a proposed `PUT /v1/sdk/push-tokens` with `{platform, kind: fcm|voip, token}`);
  - how dead tokens are dropped.
- **E4.** Does the AI speak first with the reason, after reading live status with the client's tools?
- **E5.** The outcome callback to the client (answered, declined, missed, busy, ended): a signed webhook like the
  tool-invocation callback?
- **E6.** Is the call in the original conversation (history visible) and billed like a normal call? Are voice-only
  actions refused while the phone is locked?

## 6. Owner's answers (2026-12-15)

1. **Who rings:** the client backend asks Star Sphere through a general contract; Star Sphere rings the SDK.
2. **Events:** the important ones only:
   - `order.delivered`;
   - `order.ready` for pickup;
   - `order.rejected`;
   - `order.delivery_failed`;
   - a restaurant-side `order.cancelled`.

   A call replaces the push. A missed or declined call is followed by the normal notification.
3. **Before the Engine is ready:** QA accounts only; nothing released until the AI speaks first.
4. **When not to call:** set by the client backend (AMEER decides quiet hours and the user setting). Star Sphere
   refuses only when the user is already in a call.

**Assumptions (not yet confirmed):**
1. Voice-only actions on a locked phone are refused; anything needing approval waits for the unlock.
2. One call per request event; a repeat never rings twice.
3. Ring time 30 s.
4. Android first.
5. The interim uses the Mac test sender, not new AMEER Backend code.

**Out of scope:** any Engine code; any MAIDA change; video; calls not tied to a request (marketing).

## 7. Risks

- **R1. Google Play may refuse full-screen intents for AMEER.** A locked phone then shows a heads-up notification
  instead of the full ringing screen.
- **R2. Anyone holding a locked, ringing phone can talk to the assistant.** The Engine must refuse voice-only actions
  while the phone is locked (E6).
- **R3. Star Sphere holds client push credentials and phone tokens:** new secrets for the Engine to protect and
  rotate.

## Decision log
| Decision | Chosen | Why |
|---|---|---|
| Who decides to call | The client backend (AMEER), by its own rules | It owns the business events and the users' preferences |
| Who rings the phone | Star Sphere Engine, on the client's request (general contract) | Reusable for every client; the Engine knows busy, answered elsewhere and the outcome; matches "Engine owns call initiation" |
| Where the reason lives | Server only; the push carries `reason_kind` for display | The device must not invent the status; less data through Google |

## Progress
| Phase | Status |
|---|---|
| 0 Contract | agreed with the Engine: voice-calls/v1 draft.3 (2026-12-15); SDK follows it |
| 1 Engine | not started (Engine team) |
| 2 SDK | step 2.1 code done 2026-12-15 against the proposed shapes (accept with fallback, decline, push-token registration; tests pass). Host wiring in AMEER and device checks wait for the Engine routes |
| 3 AMEER Backend | not started (needs authorization) |
| 4 Android release | not started |
| 5 iOS | fog |
