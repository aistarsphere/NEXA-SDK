# Incoming calls v1 (proposed)

**Status:** proposed by NEXA SDK, 2026-12-09. The client side (Android) is implemented and device-tested against
pushes sent by hand. The Engine sends nothing today.
**Owners:** the Star Sphere Engine starts calls and sends invitations. The SDK rings, reports what the user did and
joins the call.

## 1. The invitation push

**Android (FCM HTTP v1):** a **data-only** message, `android.priority: HIGH`, `android.ttl` no longer than the ring
time. No `notification` block: the system would show it itself, and the app would never ring.

**iOS (APNs, PushKit VoIP):** `apns-push-type: voip`, topic `<bundle id>.voip`, `apns-expiration` = the expiry, with
the same keys at the top level of the payload. Apple requires the app to report a call to CallKit for every VoIP push,
so send VoIP pushes **only** for `call.invite`. A `call.cancel` goes as a normal alert/background push or over the
open connection (§4).

All values are strings.

| key | required | value |
|---|---|---|
| `ss_kind` | yes | `call.invite` or `call.cancel` |
| `call_id` | yes | opaque invitation id, at most 128 characters, unique per invitation |
| `conversation_id` | no | the conversation the call belongs to; the app opens it on Answer |
| `caller_name` | no | name shown on the ringing screen, at most 64 characters (the app's default otherwise) |
| `reason_kind` | no | why it rings, for display only, for example `order.delivered`. The details stay on the server; the AI tells them after Answer |
| `expires_at` | yes for invite | when ringing stops: Unix time in **milliseconds** |

Example:

```json
{"ss_kind":"call.invite","call_id":"inv_7Qk…","conversation_id":"conv_…","caller_name":"أمير","expires_at":"1796768410000"}
```

## 2. What the device does

- **Ringing:** at most 60 s, whatever `expires_at` says. An invite that arrives after `expires_at` does not ring; it
  is reported as `missed`.
- **Duplicates:** a second invite with a known `call_id` is ignored. FCM can deliver twice, and a late repeat never
  rings again.
- **States:** each call ends in exactly one of
  - `answered`, then `ended`;
  - `declined`;
  - `missed` (expired);
  - `cancelled` (a `call.cancel` arrived while it rang).

  A late cancel or expiry never changes a call that was already answered or declined.
- **Answer:** the app opens on the call screen of `conversation_id` and joins (§3). If the app is not opened within
  60 s (for example the user never unlocks), the device ends the answered call.
- **Logging:** the device logs `call_id` only, never `caller_name`, tokens or the payload.

## 3. Joining after Answer

**Today, with no Engine change (implemented):** Answer starts an ordinary call, `POST /v1/sdk/voice/sessions` with
`conversation_id`. The Engine cannot yet tell that this session answers invitation `call_id`.

**Proposed** (the client switches to it when it exists):

| call | body | answer |
|---|---|---|
| `POST /v1/sdk/voice/invitations/{call_id}/accept` | the same body as `POST /voice/sessions` (`language_tag`, `conversation_id`, `tools`, `client_tools`, `requested_capabilities`), so the call has the same tools | `201`, the same grant as `POST /voice/sessions` (`voice_session_id`, LiveKit URL and token). `410 invitation_ended` when it was cancelled or expired, or answered on another device. |
| `POST /v1/sdk/voice/invitations/{call_id}/decline` | `{}` | `204`, idempotent |

Both are authenticated as the signed-in user. The invitation must belong to that user; anything else answers `404`
**with the code `invitation_not_found`**. A plain `404 not_found` means "no such route" to the SDK.

**Implemented in the SDK (2026-12-15):**
- `accept` is used when the host passes the answered `call_id`.
- A gateway without the route (`404` with no code or `not_found`, `405`, `501`) gets the ordinary create.
- `410` stops the call (`ServerException`, `serverCode` `invitation_ended`); nothing retries automatically.
- `decline` is best effort. A Decline made while the app's Flutter side is not running (decided natively) may never
  reach the Engine, so the Engine treats expiry as the fallback: the call is then missed, not declined.

## 4. Cancelling

When the caller withdraws, or another of the user's devices answered, the Engine sends `call.cancel` with the same
`call_id`. On iOS, see §1 (not a VoIP push).

## 5. Push tokens

**Proposed and implemented in the SDK (2026-12-15):** `PUT /v1/sdk/push-tokens`
`{"platform": "android"|"ios", "kind": "fcm"|"voip", "token": "…"}`, using the signed-in user's SDK token, so that
Star Sphere can ring this installation (`X-Nexa-Installation-Id` is already sent).
- `DELETE /v1/sdk/push-tokens` removes this installation's tokens. The app calls it before sign-out, so a phone
  never rings for an account that left it.
- Best effort: a gateway without the route is ignored.
- The token is never logged.

The questions below remain for the Engine owner.

The device's FCM token is already registered with the AMEER Backend for notifications (`ameer.notification/1`).
Open questions for the Engine and Backend owners:

- **Android:** can invitations use that registration, or should they use a separate one tagged `voip`?
- **iOS:** the PushKit VoIP token is a different token from the APNs alert token and needs its own registration
  field. The SDK exposes it to the host.

## 6. Who sends the invitation (open)

The AI calls the user about an earlier request (for example an order that arrived), then speaks first with its
status. See `docs/plans/pending/server-initiated-calls.md`. Owner's choice: the client backend (AMEER) asks Star Sphere
"call this user about this" through a general Client API contract; the Engine creates the invitation, pushes to the
phones and runs the call. Not agreed with the Engine yet.

## 7. Not covered yet

- Video calls.
- Several invitations ringing at once. The device rings each one, but Telecom on Android 13 refused a second
  concurrent self-managed call, so the second one rings without Telecom.
- Call waiting while a voice call is live.

## 8. Engine answer: voice-calls/v1 draft.2 (2026-12-15)

The Engine's draft.2 replaces §3 and §5 where they differ. The SDK follows it.

- **Push tokens:** `PUT /v1/sdk/push-tokens {installation_id, platform, tokens: [{kind, token}]}`.
  - Kinds: `fcm`; `apns_voip` and `apns` on iOS.
  - Needs scope `push:register`.
  - Remove with `DELETE /v1/sdk/push-tokens/{installation_id}`.
- **Accept:** body `{language_tag, locale?, client_tools?, requested_capabilities?}`. The conversation comes from
  the invitation. Errors: `410 invitation_ended`, `409 voice_session_active`, `402`/`503`.
- **Decline:** `204`, repeatable; `410` means the call had already ended.
- **Push:** keys unchanged, plus an optional `cancel_reason`.
  - iOS `call.cancel` arrives as a background push on the regular APNs token.
  - While an iPhone rings, it also reads `GET /v1/sdk/voice/invitations/{call_id}`.
- **Lock state:** `client_info` carries `device_locked` and `app_foreground`. Until the phone reports it is unlocked,
  spoken approvals on an answered invitation are refused.

**SDK status:**
- Implemented: tokens, accept, decline and `client_info`.
- Not yet: the iOS regular-token cancel and the `GET` while ringing (iOS is compile-only); `device_locked` comes
  from the host, and AMEER does not set it yet.

## 9. Engine: voice-calls/v1 draft.3 (2026-12-15), all six SDK requests accepted

1. An unknown invitation, or someone else's, answers `404 invitation_not_found` on GET, accept and decline. The SDK
   already throws it (no fallback).
2. The accept `201` includes `conversation_id`. The SDK does not read it yet: the host opens the push's
   conversation. It's needed when a push has no `conversation_id` (open item).
3. If accept answers `409 voice_session_active`, the Engine ends the invitation as `cancelled` with reason
   `user_busy`, sends `call.cancel` to the user's other phones, and tells the client backend `call.cancelled`
   (`user_busy`). The SDK shows the error and stops.
4. A missing `device_locked` counts as locked on invitation calls (fail closed).
5. `PUT /push-tokens` without the `push:register` scope answers `403` with code `forbidden` (the SDK API's existing
   code; Engine correction, 2026-12-15). The SDK ignores any failure there.
6. Only iOS reads the invitation while it rings; Android does not.
