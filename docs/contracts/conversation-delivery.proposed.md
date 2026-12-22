# Conversation delivery and deferred completion — PROPOSED

> **Status: PROPOSED by the SDK, not published.** `labeeb.sdk/1` 1.0.0 (read from the live
> `GET /v1/sdk/contract` in December 2026) has none of the capabilities below. The SDK parses no field from this
> page. Names are conceptual; the Engine team chooses the wire.

## What the SDK already does with the published contract

| Case | Published interface used |
|---|---|
| Work continues after the turn | `tool_call_*` with `asynchronous: true`, `status: running` → a pending row in the conversation; the composer stays usable |
| The result arrives | `tool_call_completed` / `tool_call_failed` and an assistant message, matched by `tool_call_id` and `message_id` |
| The result arrived while nobody listened | `GET /conversations/{id}/messages`, merged by message id (app resume, outage, renewed session, host hint) |
| Is it still running? | `GET /sessions/{sid}/tool-calls/{tc}` |
| A question left open | the session is not ended; `GET /sessions/{sid}/interactions?open=true` and the answer route on return |

A text that a backend appends to a conversation is shown with no SDK change, once it is a stored message of role
`assistant` with an id. No session and no user turn are needed for that.

## What the Engine must provide

1. **Append.** An authorized client backend adds ready assistant text (and optionally one interaction) to an existing
   conversation: no session, no model call, no invented user turn. Bound to tenant, application, subject and
   conversation; idempotent per delivery key; 404 for a deleted or foreign conversation, never a new one.
2. **Deferred tool completion.** A provider `pending` answer releases the turn; the signed callback completes it
   within its deadline. AMEER's note says the Engine has no callback base URL, so this path is off today.
   The call should be presented as `asynchronous: true, status: running`.
3. **Work that outlives a session.** `DELETE /sessions/{id}` cancels open tool calls, and a question closes with its
   session (interaction/v1 §10). The SDK no longer ends a session with open work when the user leaves the chat, but
   a session still expires after about an hour. A deferred operation must survive that expiry, and a question
   delivered with a late result must be answerable from a new session of the same conversation.
4. **One outcome, one message.** The message id in the event equals the stored message's id (relied on today).
5. **Unread (optional).** `unread_count` and `last_message` on `GET /conversations` rows. The SDK already reads both
   and prefers them; until then it counts on the device, so reading on another device does not clear the count.

## Observed live (2026-12-22, technical environment, made-up questions, test phone)

Four `health.ask` questions, the user leaving each chat (one with the app closed) while the call ran. One returned a
real reply after about 30 seconds. Three ran to the tool's 120-second limit; for those the platform reported the call
`succeeded` (`result_keys: data, fresh_until`) and stored a reply saying the answer is still being prepared. For the
first of them no later message was in the conversation 35 minutes after the question.

A provider's `processing` is presented as a finished call, so no client can tell that a result is still owed: items 1
and 2 are what is missing. Also seen: a reply is dated by its start, so `last_message_at` does not change when it
finishes; and history can lack a reply for some seconds after its completion event.

## Fixture

`packages/star_sphere_sdk/test/fixtures/delayed_job/job.json` (SYNTHETIC) and
`test/features/support/synthetic_platform.dart`: one delayed job in the published shapes, on a local server that
applies the rules above, including "DELETE cancels".
