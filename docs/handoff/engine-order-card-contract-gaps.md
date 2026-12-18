# Engine handoff: conversation-bound order cards (2026-12-03)

**Audience:** Star Sphere Engine (gateway, interaction/v1) and the AMEER Backend owner.
**From:** NEXA SDK / AMEER Mobile.
**Status:** the client side is implemented and device-verified with what the platform sends today. This note lists
what the client **cannot** do without a contract change. Nothing here asks the client to guess.

## What the client does today (no contract change)

- A receipt is shown as a card in the conversation (interaction/v1 `receipt`, Draft 9).
- The receipts of one order are grouped into one card: the latest is the order's card, earlier ones its status
  history. The order is identified **only** from the receipt's own tool result (`food.place_order`, `food.orders`,
  `food.cancel_order`: `data.order.order_id`, `data.order.is_terminal`; a cancellation's `data.order_id` with
  `cancelled: true`), linked through the receipt's `tool_call_id`.
- A terminal order (`is_terminal`, or a cancellation) is read-only history.
- The order id is stored on the device with the receipt's snapshot, because of gap 1.

Device result (Nubia, production, sandbox restaurant):
- order placed, then status asked twice, then cancelled: one card for the order, three status-history lines, a
  final read-only card;
- a second conversation showed only its own order;
- a restart restored the grouping.

## Gaps

| # | Gap | Effect on the client | What would close it |
|---|---|---|---|
| 1 | The conversation history of an **approved write** (seen on the device for `food.place_order`; `food.cancel_order` follows the same code path) keeps the part written while the call awaited approval (the proposal marker). The final result (`data.order`) and the receipt's `interaction_id` are not written back. A **read** (`food.orders`) keeps both. | After a reinstall, or on another device, the receipt of a placed order cannot be tied to its order, so it shows as a separate card. The same device keeps the link in its snapshot store. | Update the message part when an approved call completes: final status, `result`, and `result.interaction {interaction_id, kind, shown}`. |
| 2 | A receipt has **no machine entity identity**. `reference.value` is display text (the order number), not the order id. | The client depends on the tool result (gap 1) and may never group on display text. | An optional receipt member, for example `entity {type, id}`, from the provider's own id. |
| 3 | A receipt has **no version, `updated_at` or terminal flag**. The status tone mapping is AMEER-private. | The client takes "latest" to mean "seen last" on the device, and "final" from the tool result's `is_terminal`. | An optional `entity.version` (or `as_of`) plus `entity.terminal` on the receipt. |
| 4 | **Every status read creates a new interaction.** A receipt is never updated in place. | Correct, but the history accumulates one receipt per read; the client folds them into status-history lines. | Either keep this (the client handles it) or `interaction_updated` on the same receipt id. The client accepts both. |
| 5 | **No status push to the conversation.** Status changes reach the user only through AMEER notifications (`resource {type, id, version, status}`), which the conversation does not receive. | A card shows the status as of its last read ("not live"). It refreshes only when the user asks again. | An Engine event (or a receipt update) for the entity, or a documented rule for the host to combine the notification feed with the conversation card. |
| 6 | **No sandbox control to move an order forward** (accepted, preparing, delivered). Only cancellation reaches a final state. | The client verified active → cancelled on a device; active → delivered/completed only with fixtures. | A sandbox operator action or test endpoint. |
| 7 | **Context text in assistant replies.** A stored assistant message contained the gateway's tool-digest block (`[Earlier tool results (use only what is written here; …)] … -> succeeded {"data": …}`), repeated by the model. | The user sees internal context in the chat. The client does not strip model text. | Keep context blocks out of the stored or streamed reply (output filter or prompt change). |

## Not affected

Approvals stay on the platform: the shown revision, the user's explicit tap, rejection relayed. Nothing here
changes or needs a change to the approval flow. The client never answers, re-arms or cancels an interaction because
of a card.
