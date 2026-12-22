# Conversation delivery and questions: what the SDK implements

The Engine publishes both contracts; this page only maps them to the SDK. Source of truth: the Engine repository
(`contracts/conversation-delivery/v1`, Draft 1 Rev 3, and `contracts/interaction/v1` Draft 10, §16). A `404` from
`GET /v1/sdk/conversation-updates` means the platform does not offer deliveries: unread replies are then counted on
the device only.

| Published | SDK |
|---|---|
| `tool_call_updated`, `result.pending {seq, message}` | `NexaToolCall.pending`: one progress line, an older `seq` is dropped, the composer stays usable, the session may end |
| `assistant_message_completed` with `delivery`, no started event | one message (`ChatMessage.delivered`), ends the call's progress, never ends another reply |
| `delivery` on a stored text part | the same message by id; the stored "pending" of its call is over |
| `conversation_updated` | unread of that conversation; the open chat keeps the focus |
| `GET /conversation-updates`, `POST /conversations/{id}/read` | read on sign-in, resume and list refresh; a delivered message on screen in the foreground is acknowledged |
| `kind: form`, `intent: question` (`interactions.question/1`) | question card after the text of `message_id`; one answer; presented again in a new session it replaces the closed copy |

Not implemented: `host_action` of a delivery (the SDK has no host actions).

**Sessions left running.** At most three chats keep a session after the user leaves them. Only a session whose work is
over, or belongs to the platform (`result.pending`, a delivered question), is ended to keep that number. When the
platform refuses a further session, one that only waits for the user may be ended; one with a running call or an open
reply never is.
