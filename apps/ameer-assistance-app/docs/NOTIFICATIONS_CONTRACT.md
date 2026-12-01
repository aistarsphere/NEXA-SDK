# AMEER notifications contract (mobile side)

**Status: confirmed.** The authority is AMEER Backend's *AMEER Mobile
Notifications Integration Handoff* (contract `ameer.notification/1`, release
`5e6f409`, DB schema 9, deployed 2026-11-30). The live OpenAPI
(`https://52.58.22.19/ameer/openapi.json`) has the same routes and request
schemas. This page records how the app uses the contract, and answers the
handoff's §11 checklist. The earlier mobile proposal is replaced: its
`priority`, `status` object, `expires_at`, `recipient_id`, `icon`, flat
`title`/`body` strings, `read_at`, delete route and `installation_id` /
`app_version` / `tz` registration fields do not exist and are not used.

## Routes the app calls

All of them use `Authorization: Bearer <AMEER access token>`, renewed on
`401 session_expired` by `AmeerAuthSession.authorized` (code:
`lib/notifications/notification_backend.dart`, `AmeerNotificationsApi`).

| Call | When | Body / query |
|---|---|---|
| `GET /v1/notifications?limit=50` | First load for an account (no stored cursor) | – |
| `GET /v1/notifications?limit=50&before=<next_before>` | "Show older" | – |
| `GET /v1/notifications?after=<cursor>&limit=50` | Sync, repeated while `has_more` | – |
| `POST /v1/notifications/read` | An item opened or removed / "Mark all as read" | `{"ids": […]}` (≤ 500) / `{"all": true}` |
| `GET /v1/notifications/preferences` | Notification settings opened | – |
| `PUT /v1/notifications/preferences` | A switch changed | `{"categories": {"<c>": {"push": <bool>}}}` (always with `push`) |
| `POST /v1/push/devices` | Every cold start once signed in, FCM token refresh, app language change, retried on resume after a failure | `{"platform", "token", "locale", "app_id"}`, nothing else |
| `DELETE /v1/push/devices/current` | Sign-out, before `POST /v1/auth/logout` (last access token; failure ignored, logout covers it) | – |

Request bodies are strict on the server, so the app sends only the fields
above. A wire test checks every body:
`test/notifications/notification_api_test.dart`.

## Object → app

| Contract | App |
|---|---|
| `schema` other than `ameer.notification/1` | Item skipped (also in push data) |
| `id` | Merge key (upsert) |
| `cursor` (item) | Kept, never used as the sync cursor |
| `title` / `body` `{ar, en}` | Shown in the app language, else `en`, else `ar` |
| `read` | Read state; a local read not yet sent stays read until the server agrees |
| `stale` | Dimmed, "Earlier update" chip, no unread dot, not counted, details say a newer update exists |
| `occurred_at` | List order (as an instant, newest first, ties by `id`), day groups, relative time |
| `created_at` | 180-day retention: older items are dropped on the device too |
| `resource.number` | Outlined chip (`R-000260`, `RSV-000146`). `resource.status` is never shown; other resource fields are kept as opaque `attributes` |
| `category` | Icon for the contract's categories, else generic; preferences list every category the server returns |
| `type`, `source` | Stored, never interpreted |
| `data` | Stored, not shown (the text already says it) |
| History `unread_count` | Badge (pushes carry no badge) |

## Sync rules

* The sync `cursor` and the list are stored per account
  (`ameer_notifications_<fnv64(user id)>.json`, version 2).
* The cursor moves only from history and sync responses, never from a
  push's `data.cursor` or the read response's `cursor` (the API client does
  not even return the latter).
* Sync runs on sign-in, every app start and resume, a push received while
  open, a tap, the Center opening, pull to refresh, and after mark read.
  There is no network-reconnect trigger (no connectivity plugin in the app);
  resume and pull to refresh cover it.
* Items are upserted by `id`; a newer copy replaces the stored one.
* "Delete" (swipe) hides the item **on this device only**: there is no
  delete route. It is marked read so the badge agrees, and sync does not
  bring it back. Undo restores it.

## Tap mapping (§6) onto this app

| `destination.kind` | Opens |
|---|---|
| `order`, `reservation` with `conversation_id` | That conversation, `/c/<conversation_id>` (the SDK recovers one that is gone) |
| `order`, `reservation` without it | The notification's details in the Notification Center (the app has no order or booking screen) |
| `conversation` | `/c/<conversation_id or id>` |
| `restaurant`, `none`, unknown | The Notification Center (details) |

Then the item is marked read and synced. The rules live in one table
(`ameerNotificationV1Destinations`) and use only generic metadata; they
change with the contract version, never per provider. A screen added later
registers its kind with `NotificationDestinations.register` (it takes
precedence over the table).

Push taps use only the push `data` (`notification_id`, `destination_kind`,
`destination_id`, `conversation_id`; empty strings mean absent):

* Background tap (`onMessageOpenedApp`): opened at once.
* Launch tap (`getInitialMessage`): held up to 5 minutes until the session
  is ready and the first sync is done, then opened **only if that
  `notification_id` is in the signed-in account's notifications**; otherwise
  the Center opens. Pushes carry no recipient, so this is how a tap meant
  for a previous account is kept away from the next one.

A push is never stored by itself: the full item comes from sync.

## Locale

`locale` is the SDK's language tag (`ar` / `en`, as chosen in the app's
settings). The device registers again when it changes, so pushes arrive in
the app language. Before the signed-in app reports it, the build's initial
language is used.

## §11 checklist, answered

* **Paths and bodies (§5):** as in the table above; no extra fields.
* **Cursor rules (§5–6):** per account; never from a push or a read
  response.
* **Tap mapping (§6):** as above, `conversation_id` first.
* **`locale`:** the app language; re-registered on change.
* **`stale`, unknown types and kinds, 180-day retention:** handled as
  above.
* **Firebase and app items (§8):** Android app registered in `ameer-agent`
  (`1:818556813421:android:0e0a1fb5388e3a9d1dbf64`); the default channel
  metadata (`ameer_updates`) and `POST_NOTIFICATIONS` are in the build. The
  app initialises Firebase from `lib/firebase_options.dart`, not from
  `google-services.json` (see `NOTIFICATIONS.md`). iOS: app registered, APNs
  key and Push Notifications capability still missing.
