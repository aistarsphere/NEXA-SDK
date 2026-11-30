# AMEER notifications (mobile)

Status 2026-12-01: the app side is in place and Firebase is configured
(`ameer-agent`). Still missing: **AMEER Backend notification routes** (history
sync, device registration, sending), and APNs for iOS. Until both exist, the Notification Center
shows what this device received by push. Read state stays on the device.

## What the app does

| Piece | Where | Notes |
|---|---|---|
| Model `ameer.notification/1` | `lib/notifications/notification_models.dart` | Tolerant parsing: unknown priority, tone or destination values fall back to defaults; a newer backend never breaks an older app |
| Service | `lib/notifications/notification_service.dart` | Lives above the sign-in gate. `attach` runs when the AMEER session is ready (user id known). `detach` runs on every sign-out, before AMEER logout |
| Push (FCM) | `lib/notifications/firebase_push_messaging.dart` | Starts only when `lib/firebase_options.dart` has a project. If not, `DisabledPushMessaging` is used and the app runs normally |
| Destinations | `lib/notifications/notification_destinations.dart` | Kind → handler on the app's `go_router`. Built in: `conversation`, `chat`, `route` (allowlist: `/settings`, `/notifications`), `center`. A service adds its own handler with `registerResource('<type>', …)` once the app has a page for it |
| Notification Center | `lib/notifications/ui/notification_center_page.dart`, route `/notifications` | Grouped by day, All/Unread filter, mark all read, swipe to delete with undo, a details sheet, a "notifications are off" card, loading/empty/error states, Arabic RTL, light/dark |
| Bell + banner | `lib/notifications/ui/notification_widgets.dart` | The bell (with unread count) sits in the SDK's `headerBadge` slot on the conversation list. The chat and call headers are too narrow for it: it overflowed on the Nubia. The SDK header has no actions slot for host apps; see "SDK gap" below. Pushes that arrive while the app is open show as an in-app banner (`low` priority: badge only) |
| Settings | Settings → Notifications | Shows On/Off and the unread count; opens the Center |
| Android | `MainActivity.kt`, `AmeerPushChannels.kt`, manifest | Channels `ameer_updates` (default, also the FCM default) and `ameer_important` (heads-up). `POST_NOTIFICATIONS` permission. Default icon and colour. Sign-out clears only the app's push notifications from the tray; the SDK's call and wake notifications are left alone |

Feature switch: `AmeerConfig.notifications`. It is on in AMEER debug and
dev-tools builds. A store build needs `--dart-define=AMEER_NOTIFICATIONS=true`
until the backend contract is confirmed.

### Tap handling (all app states)

* **App open:** FCM shows no system notification. The service adds the push
  to the history and shows the banner. Tapping the banner opens it.
* **Background:** `onMessageOpenedApp` → the service opens it.
* **Closed:** `getInitialMessage` is read at startup. The tap is held until the
  session is ready and the router is mounted, for at most 5 minutes, and is
  opened unless `recipient_id` names a different account (a missing
  `recipient_id` is accepted, so the backend should always send it).

Opening a notification works like this: go to its destination with the app's
router; with no handler, or past `expires_at`, show its details in the Center;
if the destination is no longer valid, show the details with "no longer
available". It is marked read in every case.

### Account isolation and sign-out

* History lives in one file per account, `ameer_notifications_<fnv64(user id)>.json`.
  The file name never contains the user id.
* A push with a `recipient_id` for another account is dropped (foreground,
  background and tap).
* The background isolate files a push only while an account is marked as
  signed in (`ameer_push_account`). While signed out, nothing is kept.
* Sign-out order: SDK sign-out → local data → **notifications** (unregister the
  device with the last access token, `deleteToken()`, clear the app's
  notifications from the tray, wipe every account's history) → AMEER logout →
  Google → secure storage.

## Firebase setup

Done on 2026-12-01 in the **`ameer-agent`** project (number 818556813421), as
you chose. `flutterfire configure` registered:

* Android `com.starsphere.ameer`: `1:818556813421:android:0e0a1fb5388e3a9d1dbf64`
* iOS `com.starsphere.ameer`: `1:818556813421:ios:807da7cdee267e911dbf64`

Both have the display name `nexa_example` (the pubspec name); you can rename
them in the console. `lib/firebase_options.dart` and `firebase.json` are
committed. These are public client identifiers, not secrets.

Not used, on purpose:

* **No `google-services` Gradle plugin and no `google-services.json`.** QA
  builds (`NEXA_APP_ID_SUFFIX=.qa`) would fail with the plugin, and the app
  initialises Firebase with explicit options from `firebase_options.dart`.
* **No `GoogleService-Info.plist` in the Xcode project.** The flutterfire edit
  also rewrote an unrelated Swift package reference, so it was reverted. iOS
  uses the Dart options too.

Still needed:

1. **iOS:** an APNs auth key (.p8) uploaded under Firebase → Project settings →
   Cloud Messaging; the Push Notifications capability on App ID
   `com.starsphere.ameer` (team `86FVQ9663H`) and in Xcode (`aps-environment`).
2. **AMEER Backend:** a service account in `ameer-agent` allowed to send through
   the FCM HTTP v1 API (role "Firebase Cloud Messaging API Admin").
3. **Optional QA app:** register `com.starsphere.ameer.qa` if QA builds need
   push. Its options would also have to be selected at build time.

Send a test push to the phone (debug build): Notification Center → ⋮ → "Log
push token", then read it with `adb logcat | grep "DEV push token"`. In the
Firebase console go to Messaging → New campaign → Notifications → "Send test
message", paste the token, and add custom data `ameer_notification` =
`{"id":"t1","title":"Test","body":"Hello","destination":{"kind":"chat"}}`.

## Backend dependencies

AMEER Backend 0.2.0 (`/openapi.json`, checked 2026-11-30) has **no**
notification or device routes. The app has interfaces only
(`NotificationsRemote`, `PushDeviceRegistrar` in
`lib/notifications/notification_backend.dart`) and does not call invented
endpoints. Once the backend confirms its routes:

1. Implement both interfaces with `AmeerApi` (`AmeerAuthorizedCall` gives a
   renewed access token; unregister gets the last token directly).
2. Pass them to `AmeerNotificationService(remote:, registrar:)` in `main.dart`.
3. Add their tests next to `test/notifications/notification_service_test.dart`.
   The merge, pending-read and failure behaviour is already covered with a fake.

The proposal the app is built against is in
[`NOTIFICATIONS_CONTRACT.md`](NOTIFICATIONS_CONTRACT.md). It is not confirmed.

## SDK gap (reported, not changed here)

`StarSphereClient.assistantView()` offers `headerBadge` (a widget next to the
brand name) but no trailing header actions for the host app. The bell uses
`headerBadge`. A `headerActions` slot in the SDK would let it sit with the
history and settings buttons.

## Verified on the Nubia NX679J (Android 13), 2026-11-30

Debug build, AMEER mode, signed in (before Firebase was configured):

* The app starts and logs `push: not configured in this build`; the session
  restores normally.
* The bell appears on the list header. The Center opens. The empty state shows
  in Arabic and dark.
* Sample data: day groups, unread dots, urgent and status chips, resource labels.
  Tapping an order (no page in this app) opens the details sheet and marks it
  read. Tapping an AMEER reply opens the chat.
* History and unread count survive an app restart.
* The in-app banner appears on a simulated foreground push.
* The chat header no longer overflows (the bell is on the list only).
* With `ameer-agent` configured (2026-12-01): `push: firebase ready` is logged
  and FCM issues a token. Notification permission was already granted on this
  phone.
* Channels `ameer_updates` (importance 3) and `ameer_important` (4) are created
  with Arabic names.

**Not verified** (needs Firebase and/or backend): real FCM delivery, system
notifications in the background or closed state, taps from the tray (`onMessageOpenedApp` /
`getInitialMessage`), token registration, and the tray cleanup on sign-out.
Sign-out cleanup is covered by unit tests only; it was not run on the phone, so
the signed-in session there was kept. Nothing on iOS was verified.

## Verify

```bash
flutter test test/notifications     # model, destinations, service, sign-out hook, Center UI
```

On a device (debug build, AMEER mode): open the Center from the bell or from
Settings. In the ⋮ menu, "Add sample notifications" files sample items from
several services, and "Simulate push while open" shows the banner. Both are in
development builds only.
