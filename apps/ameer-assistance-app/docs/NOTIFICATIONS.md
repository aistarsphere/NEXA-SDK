# AMEER notifications (mobile)

Status 2026-12-01: connected to AMEER Backend `5e6f409`
(`ameer.notification/1`, see [`NOTIFICATIONS_CONTRACT.md`](NOTIFICATIONS_CONTRACT.md)).
History, sync, read state, preferences and device registration work against
the live backend on the Nubia. Still open: a real push delivered to the
phone (needs a real restaurant event or a Firebase test message), and APNs
for iOS.

## What the app does

| Piece | Where | Notes |
|---|---|---|
| Model `ameer.notification/1` | `lib/notifications/notification_models.dart` | `{ar, en}` text shown in the app language; `read`, `stale`, `occurred_at`, resource number, destination with `conversation_id`. Other schemas are skipped; unknown types, categories and kinds are accepted |
| Backend client | `lib/notifications/notification_backend.dart` (`AmeerNotificationsApi`) | History, sync, read, preferences, device register/unregister over `AmeerApi` |
| Service | `lib/notifications/notification_service.dart` | Lives above the sign-in gate. `attach` runs when the AMEER session is ready: load the account's cache, sync, the one permission prompt, register the device. `detach` runs on every sign-out, before AMEER logout |
| Push (FCM) | `lib/notifications/firebase_push_messaging.dart` | Firebase from `lib/firebase_options.dart`. No background handler: the OS shows pushes in the background or closed state, and the app syncs when it is next active |
| Destinations | `lib/notifications/notification_destinations.dart` | `order` / `reservation` → their conversation when `conversation_id` is set; `conversation` → it; anything else → the Center. A future screen registers its kind |
| Notification Center | `lib/notifications/ui/notification_center_page.dart`, route `/notifications` | Grouped by day, All/Unread, mark all read, swipe to remove (device only) with undo, details sheet, stale items dimmed, "notifications are off" card, loading/empty/error states, "Show older", Arabic RTL, light/dark |
| Settings | `lib/notifications/ui/notification_preferences_page.dart`, route `/notifications/settings` (the sliders icon in the Center) | Push on/off for orders, reservations, assistant, account (stored on the server for the account) |
| Bell + banner | `lib/notifications/ui/notification_widgets.dart` | The bell (badge = server `unread_count`) sits in the SDK's `headerBadge` slot on the conversation list. A push while the app is open shows an in-app banner with the push's text, then syncs |
| App Settings | Settings → Notifications | On/Off and the unread count; opens the Center |
| Android | `MainActivity.kt`, `AmeerPushChannels.kt`, manifest | Channels `ameer_updates` (default, also the FCM default channel) and `ameer_important`. `POST_NOTIFICATIONS`. Sign-out clears only the app's push notifications from the tray |

Feature switch: `AmeerConfig.notifications`. On in AMEER debug and
dev-tools builds. A store build needs `--dart-define=AMEER_NOTIFICATIONS=true`
until real-device push is signed off.

### Tap handling (all app states)

* **App open:** FCM shows no system notification. The banner shows the
  push's text; the app syncs. Tapping the banner opens it.
* **Background:** `onMessageOpenedApp` → opened at once, marked read, synced.
* **Closed:** `getInitialMessage` is read at startup. The tap waits (at most
  5 minutes) for the session, the first sync and the router, and opens its
  item only if that notification belongs to the signed-in account;
  otherwise the Center opens.

### Account isolation and sign-out

* One file per account, `ameer_notifications_<fnv64(user id)>.json`
  (list, sync cursor, unread count, unsent reads, removed ids). The file name
  never contains the user id. Files of earlier builds (version 1, the old
  sample data, and the old background push inbox) are ignored and deleted
  at sign-out.
* The server binds the push token to the signed-in user and device session;
  a new sign-in moves it.
* Sign-out order: SDK sign-out → local data → **notifications**
  (`DELETE /v1/push/devices/current` with the last access token,
  `deleteToken()`, the app's notifications leave the tray, every account's
  file is deleted) → AMEER logout (which also stops pushes) → Google →
  secure storage.

## Firebase setup

Project **`ameer-agent`** (number 818556813421), chosen by you on
2026-12-01. `flutterfire configure` registered:

* Android `com.starsphere.ameer`: `1:818556813421:android:0e0a1fb5388e3a9d1dbf64`
* iOS `com.starsphere.ameer`: `1:818556813421:ios:807da7cdee267e911dbf64`

`lib/firebase_options.dart` and `firebase.json` are committed (public client
identifiers, not secrets). On purpose there is **no `google-services` Gradle
plugin and no `google-services.json`** (QA builds with
`NEXA_APP_ID_SUFFIX=.qa` would fail with the plugin), and **no
`GoogleService-Info.plist`** in the Xcode project. If closed-state delivery
turns out to need native initialisation, the fallback is the plugin's string
resources (`google_app_id`, `gcm_defaultSenderId`, …) added by hand.

Still needed:

1. **iOS:** an APNs auth key (.p8) under Firebase → Project settings → Cloud
   Messaging, and the Push Notifications capability on App ID
   `com.starsphere.ameer` (team `86FVQ9663H`) and in Xcode
   (`aps-environment`). Without the key iOS pushes fail with
   `THIRD_PARTY_AUTH_ERROR`.
2. **Optional QA app:** register `com.starsphere.ameer.qa` if QA builds need
   push.

## Verified on the Nubia NX679J (Android 13), 2026-12-01

Debug build, AMEER mode, the existing signed-in session, live backend:

* `push: firebase ready`; `POST /v1/push/devices -> 200` on cold start (a
  real FCM token is registered for this account and device session).
* `GET /v1/notifications -> 200`: the account's 12 real items (orders and a
  booking from 2026-11-30) render in Arabic, grouped under "Yesterday", with
  the order and booking numbers; badge 12.
* Tapping an order without `conversation_id` opens its details;
  `POST /v1/notifications/read -> 200` then a sync; the badge went 12 → 11.
* Settings: `GET /v1/notifications/preferences -> 200` (all on), one switch
  turned off and back on (`PUT … -> 200` twice), state restored.
* "Simulate push while open" (dev menu): banner with the push text, then a
  sync.
* None of the 12 real items has a `conversation_id` (AMEER did not record
  one for them), so opening a conversation from a real notification was not
  seen on the phone; it is covered by tests.

**Not verified yet:** a real push delivered to the phone (open, background,
closed) and its tray tap; the sign-out cleanup on the phone (it would end
the session there; unit tests cover it); iOS.

## Send a test push

* **End to end (preferred):** a real sandbox order or booking event for the
  tester's own account that AMEER pushes (for example the restaurant accepts
  an order). `order.created` is history only. Events older than 30 minutes
  are never pushed.
* **Delivery only:** Notification Center → ⋮ → "Log push token", read it
  with `adb logcat | grep "DEV push token"`, then Firebase console →
  Messaging → "Send test message" to that token, with custom data
  `schema` = `ameer.notification/1`, `notification_id`, `destination_kind`
  (and optionally `conversation_id`). Its id is not in the history, so a
  launch tap opens the Center.

## Verify

```bash
flutter test test/notifications   # model, API on the wire, service, destinations, sign-out hook, Center UI
```
