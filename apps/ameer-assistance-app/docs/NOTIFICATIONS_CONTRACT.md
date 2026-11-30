# AMEER notifications contract: PROPOSED (mobile side)

> **Status: PROPOSAL, not confirmed by AMEER Backend.** This is what the
> mobile app parses today (`AmeerNotification.fromJson` / `fromPush`) and the
> shape it would like for history and device routes. Route names, methods and
> fields are suggestions for the backend team to accept or change. The app
> makes **no** calls to these routes until they are confirmed.

## 1. Notification object `ameer.notification/1`

```json
{
  "id": "ntf_01J…",
  "type": "order.status_changed",
  "category": "order",
  "priority": "normal",
  "title": "Your order is on its way",
  "body": "Estimated arrival in 20 minutes.",
  "status":   { "code": "out_for_delivery", "label": "في الطريق", "tone": "info" },
  "resource": { "type": "order", "id": "1042", "service": "restaurant", "label": "الطلب 1042" },
  "destination": { "kind": "resource" },
  "icon": "delivery",
  "created_at": "2026-11-30T10:00:00Z",
  "read_at": null,
  "expires_at": null,
  "recipient_id": "usr_…"
}
```

| Field | Required | Meaning |
|---|---|---|
| `id` | yes | Stable and unique per account. The same id in history and in the push. |
| `title`, `body` | at least one | Already localised for the locale the device registered with. |
| `type` | no | Defined by the service, dotted. Opaque to the app. |
| `category` | no | A coarse family used for the icon: `chat`, `order`, `reservation`, `delivery`, `payment`, `account`, `security`, `reminder`, `promotion`, `system`, `alert`. Unknown values get a generic icon. |
| `priority` | no | `low` (history only, no in-app banner), `normal`, `high`, `urgent`. Unknown values read as `normal`. |
| `status` | no | `code` plus an optional localised `label`. `tone` is one of `neutral`, `info`, `success`, `warning`, `error` and picks the chip colour. **The backend chooses the tone**, so the app never interprets a service's status codes. |
| `resource` | no | What the notification is about: `type` and `id` are required, `service` and `label` are optional. |
| `destination` | no | Where a tap leads (§2). Without one: the resource handler if the app has one, else the details. |
| `icon` | no | A name from the category list, overriding `category`. |
| `created_at` | yes (history) | ISO-8601 UTC. Epoch milliseconds are accepted too. |
| `read_at` | history | null while unread. |
| `expires_at` | no | After this the app shows details only and never navigates. |
| `recipient_id` | push | The AMEER user id the push is for. The app drops pushes for any other account. **Please always send it.** |

## 2. Destinations

| `kind` | Fields | The app opens |
|---|---|---|
| `conversation` | `id` = conversation id | `/c/<id>`. The SDK recovers a conversation that is gone on the server. |
| `chat` | none | A new conversation |
| `resource` | none (uses `resource`) | The page registered for `resource.type`. None exists today, so it shows details. |
| `route` | `path` | An app path. Only `/settings` and `/notifications` are allowed. Anything else shows details. |
| `center` | none | The Notification Center |
| anything else | none | Details (forward compatible) |

`params` (a string map) is passed through to handlers.

## 3. Push (FCM HTTP v1)

Send a **notification + data** message, so the system shows it when the app is
in the background or closed:

```json
{
  "message": {
    "token": "<device token>",
    "notification": { "title": "…", "body": "…" },
    "data": {
      "ameer_notification": "<the §1 object as a JSON string>"
    },
    "android": {
      "priority": "HIGH",
      "notification": { "channel_id": "ameer_updates" }
    },
    "apns": { "payload": { "aps": { "sound": "default" } } }
  }
}
```

* `channel_id`: use `ameer_important` for `high` and `urgent` (heads-up),
  else `ameer_updates`.
* FCM `data` values must be strings. The app also accepts flat keys
  (`id`/`notification_id`, `title`, `destination` as a JSON string, …).
* `collapse_key` / `apns-collapse-id`: set to the resource, so that only the
  latest status of one order is shown.

## 4. Routes (suggested)

All routes use `Authorization: Bearer <AMEER access token>` and the existing
error shape `{"error": {"code", "message", "retryable"}}`.

| Method & path | Body / query | Response |
|---|---|---|
| `PUT /v1/me/devices/{installation_id}/push` | `{provider: "fcm", token, platform: "android"/"ios", app_version, locale, tz}` | 204. Idempotent: replaces this installation's earlier token. |
| `DELETE /v1/me/devices/{installation_id}/push` | none | 204. Idempotent. Called at sign-out **before** `/v1/auth/logout`, and must also work with an access token that has just expired. |
| `GET /v1/me/notifications` | `?cursor=&limit=30&unread_only=false` | `{items: [§1], next_cursor: string/null, unread_count: int}`, newest first |
| `POST /v1/me/notifications/read` | `{ids: [..]}` | 204. Idempotent. |
| `POST /v1/me/notifications/read-all` | `{before?: ISO}` | 204 |
| `DELETE /v1/me/notifications/{id}` | none | 204, or 404 if already gone (treated as success) |

The backend should also:

* drop push tokens when a refresh session is revoked or the account is
  disabled (the app's unregister is best effort);
* resolve and authorise every resource itself. The app never treats a
  notification as proof of access, and the destination page loads the
  resource with the user's own token.
* write history rows and send pushes from the same event, with the same `id`,
  so read state and deduplication line up.
