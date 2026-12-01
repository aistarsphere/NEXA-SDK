# AMEER notifications (mobile)

Status 2026-12-01: connected to AMEER Backend `5e6f409`
(`ameer.notification/1`, see [`NOTIFICATIONS_CONTRACT.md`](NOTIFICATIONS_CONTRACT.md)).
History, sync, read state, preferences and device registration work against
the live backend on the Nubia, and real FCM pushes reach the phone open, in
the background and swiped away. Still open: a push produced by a real
backend event (its sync, read and destination on the phone), and APNs for
iOS.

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

Feature switch: `AmeerConfig.notifications` (AMEER mode only). On in every
Android build (store, internal QA, debug) and in iOS debug and dev-tools
builds; an iOS store build stays off until APNs is set up.
`--dart-define=AMEER_NOTIFICATIONS=true|false` overrides it on any platform
(`false` is the kill switch).

The Center shows only what the backend syncs: there are no sample
notifications, simulated pushes or local-only mode in the app (the service
requires the backend client). The only developer-tools item in the Center's
menu is "Log push token", for Firebase console delivery tests.

### Provider-agnostic by design

The backend owns every provider's event processing and maps it into
`ameer.notification/1`. The app reads only the contract's generic fields:

* **Text and order:** `title`/`body` in the app language, `occurred_at`,
  `read`, `stale`. Nothing is derived from `type`, `source`, `resource.status`
  or `data`.
* **Navigation:** `destination.kind`, `id`, `conversation_id`, through one
  table of the contract's tap rules (`ameerNotificationV1Destinations`:
  `order`/`reservation` → conversation first, `conversation` → it). Every
  other kind, including kinds a new provider brings, opens the Center. A
  screen added later registers its kind; no provider names appear in code.
* **Resource:** `type`, `id`, `version`, `number` (shown), `status` (never
  shown); every other field is kept as `attributes` and round-trips through
  the device cache.
* **Preferences:** the page lists every category the server returns. The
  contract's four are translated; any other is shown by its server name.
* **Icons:** by the contract's category, else a chat icon for a conversation
  destination, else a generic bell.

`test/notifications/notification_provider_agnostic_test.dart` runs a
fictional new provider (new type, category, destination kind, resource
fields and data keys) through parsing, the cache, sync, the badge, read,
navigation, the icon and the preferences page with no code change.

### Background and closed state: no Dart handler

The app registers no `onBackgroundMessage` handler, on purpose:

* The contract needs nothing in the background or closed state: the backend
  always sends a `notification` block (never data-only), the OS shows it
  (Android: the FCM SDK on the default channel `ameer_updates`, replaced per
  resource by `android.notification.tag`; iOS: APNs with `apns-collapse-id`),
  and pushes carry no badge.
* The full item is fetched by sync when the app is next active (start,
  resume, tap), so storing the push in the background would only duplicate
  what sync brings (and earlier builds' push stubs could overwrite synced
  items).
* Taps reach the app through `onMessageOpenedApp` / `getInitialMessage`,
  which do not depend on a background handler.
* Nothing duplicates the OS: no local-notification plugin, no iOS foreground
  presentation options. While the app is open only the in-app banner shows.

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
`GoogleService-Info.plist`** in the Xcode project. Closed-state delivery
was verified without native initialisation (2026-12-01): the FCM SDK posts
the notification and only skips its analytics. QA builds with the `.qa`
suffix are a different package that is not registered in Firebase, so they
get no push.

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
* None of the 12 real items has a `conversation_id` (AMEER did not record
  one for them), so opening a conversation from a real notification was not
  seen on the phone; it is covered by tests.

### Real FCM delivery, 2026-12-01 afternoon

Internal QA build `0.1.0-qa` (installed 12:39 by the audit session, same
notification code), token `eK6KUnmC…JFBCGU` registered at 12:42
(`POST /v1/push/devices -> 200`). Firebase console "Send test message" to
that token, project `ameer-agent`. Evidence from Play services' FCM log
(`dumpsys activity service com.google.android.gms/.gcm.GcmService`),
broadcast history, `dumpsys notification` and logcat:

| App state | Received by the phone | What happened |
|---|---|---|
| Background | 13:26:26 and 13:27:17 | Posted by the OS on `ameer_updates` ("ameer" / "body test"); tapping one opened the app, synced (`GET /v1/notifications -> 200`) and showed the Center |
| Swiped away (process dead, `stopped=false`) | 13:29:43 | Android started the process for the FCM receiver; the OS posted the notification (no native Firebase config needed: the SDK only skips its analytics); the tap cold-started the app: stored session, sync, registration, Center |
| Open | 13:38:45 | No system notification; the app synced at once. No banner: console tests carry no `notification_id`, so they are not contract items |

Why the earlier sends "did not arrive" (FCM message ids `0:<µs>%…` carry
the server's send time; it matches the receipt within ~2 s for the prompt
deliveries):

* Reproduced on the current build at 13:38: with the app **open**, a console
  push without `notification_id` shows no system notification (Android
  design) and no banner (not a contract item); the app only syncs. The
  12:15:25 send (received 12:17:28) arrived the same way, with the app on
  screen (11:58–12:29), so nothing was visible.
* Some sends are delivered late by FCM: 12:15:25 → 12:17:28 and
  13:23:25 → 13:26:26 (the latter two seconds after a heartbeat; Wi-Fi had
  reconnected at 13:17). Network / FCM behaviour, not the app.
* A console campaign ("public" send) was not seen arriving; its send time
  and status were not checked in the console. The direct token test is the
  reliable delivery check.
* No mobile defect was found in the delivery path on the tested build.

Leftover on devices that ran a build before `17c05a1`: the earlier build
registered a background handler, and `firebase_messaging` keeps its handle
in the app's `io.flutter.firebase.messaging.callback` preferences. Each push
then logs `Dart_LookupLibrary … firebase_push_messaging.dart not found` and
holds a wake lock for up to a minute; display and taps are unaffected. Only
internal test phones have it (no store build had the handler), so the app
does not carry cleanup code for it. Fix: uninstall and reinstall, or clear
the app's data.

### Cleaned build on the phone, 2026-12-01 13:49–15:04

QA build of `af743b0` (`0.1.0-qa`, installed 13:49 over the 12:39 build,
data kept):

* The Center's ⋮ menu has only "Log push token"; the sample and simulate
  items are gone. Badge 11 from the server, history unchanged.
* A push in the contract shape (title "تجربة: المطعم قبل طلبك R-TEST01",
  Android tag `order:<id>`, data with `notification_id`, an `order`
  destination and `conversation_id`) arrived at 14:34:01 with the app in
  the background: the OS posted it per resource tag; the tap opened the
  conversation (`order` → `conversation_id`), sent
  `POST /v1/notifications/read -> 200` (after a token refresh) and synced.
  It was a push-only test: no matching item appeared in the history.
* Sign-out on the phone (14:35:40): `DELETE /v1/push/devices/current ->
  204`, "device, tray and history cleared" (no AMEER notification left in
  the tray), `POST /v1/auth/logout -> 204`. A console send to the old token
  then failed with `UNREGISTERED`. Signing in again (15:02) loaded the
  history and registered a new token (`POST /v1/push/devices -> 200`).
* A push to the new token at 15:04:00 with the app open: no system
  notification, immediate sync. The in-app banner was not captured (the
  screen recording failed); console tests without `notification_id` never
  show one by design, and the banner is covered by widget tests.

**Not verified yet:** a push produced by a real AMEER Backend event, i.e.
one whose item is also in the history (the launch tap opening that item,
the badge moving with it); the in-app banner on the phone; iOS.

**Dependency for a real event (MAIDA sandbox / AMEER Backend owners):**
console tests cannot create history items, and the backend's rule is no
artificial notifications for real users. Needed: a sandbox order or booking
owned by the tester's AMEER account, moved by the restaurant side (e.g.
accepted, then preparing, then ready), each within 30 minutes of the event,
with "Orders" push on; one event per app state (swiped away, background,
open). Ideally placed in an AMEER conversation so `conversation_id` is set.

## Send a test push

* **End to end (preferred):** a real sandbox order or booking event for the
  tester's own account that AMEER pushes (for example the restaurant accepts
  an order). `order.created` is history only. Events older than 30 minutes
  are never pushed.
* **Delivery only:** in a developer-tools build, Notification Center → ⋮ →
  "Log push token", read it with `adb logcat | grep "DEV push token"`, then
  Firebase console (`ameer-agent`) → Messaging → "Send test message" to
  that token. Add custom data `schema` = `ameer.notification/1`,
  `notification_id`, `destination_kind` to see the in-app banner while the
  app is open. Its id is not in the history, so a tap opens the Center.
* **Was it delivered?** `adb shell dumpsys activity service
  com.google.android.gms/.gcm.GcmService | grep starsphere` lists every
  message Play services received for the app; `dumpsys notification
  --noredact` shows what the OS posted.

## Verify

```bash
flutter test test/notifications   # model, API on the wire, service, destinations, sign-out hook, Center UI
```
