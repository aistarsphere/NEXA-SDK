# star_sphere_assistant (formerly nexa_assistant)

The Android **in-call foreground service** for Star Sphere SDK host apps. While a live voice call runs, it keeps the
microphone and the call alive when the app goes to the background. Android only; on other platforms the Dart API
calls nothing.

> **Removed 2026-12-01.** This package used to contain an Android default-assistant integration (system assistant
> role, assistant panel, lock-screen session), an on-device wake phrase and an owner-voice check. They are not part of
> the product and were removed, not disabled. See [MIGRATION.md §8](../../MIGRATION.md) for the removed symbols. The
> package and class names are unchanged.

## What it does

* `NexaAssistant.callStarted(title:, endLabel:)` starts `CallForegroundService`: a foreground service of type
  `microphone` with an ongoing notification and an "End call" action. It only holds the process; the call itself
  runs in the SDK. The result says whether the service runs and, if not, why:

  | `reason` | Meaning |
  |---|---|
  | `not_foreground` | Android 14+ allows the start only while the app is on screen. |
  | `permission_denied` | The microphone permission is not granted yet. Ask again once it is. |
  | `fgs_blocked` | Android refused the start. |
  | `unsupported` | Not Android. |

  The call continues without the service in every case; the host decides what a background call without it does.
* `NexaAssistant.callEnded()` stops the service. Safe when none runs.
* `NexaAssistant.events` delivers `NexaCallEndRequested` when the user pressed "End call" in the notification
  (`notification`) or swiped the app away (`task_removed`). The host ends the call.
* `NexaAssistant.callServiceFailures` delivers `NexaCallServiceStartFailed` when Android accepted the start and then
  refused to put the service in the foreground.

The service is not sticky: after a process kill nothing restarts, and the server ends the call by its own timeout.

## Host integration

1. Add the dependency.
2. When a call becomes active, call `callStarted`; when it ends, call `callEnded`. End the call on
   `NexaCallEndRequested`.
3. Optional: ship `drawable/nexa_notification_icon` (white on transparent, 24 dp) for the notification's small icon
   and keep it with `res/raw/keep.xml`. Without it the plugin's microphone glyph is used.

The plugin merges these permissions into the app manifest: `RECORD_AUDIO`, `FOREGROUND_SERVICE`,
`FOREGROUND_SERVICE_MICROPHONE` and `POST_NOTIFICATIONS`. The notification channel id is `nexa_call`.

## Upgrade cleanup

Installs updated from a build that had the removed features still hold their data. On the first start after the
update the plugin deletes it once (`LegacyAssistantCleanup`): the encrypted owner voice profile and its Keystore key,
voice-setup and benchmark recordings in the app's external files folder (`voice_setup/`, `wake_bench/`,
`wake_dry_run`, `models/`), the preferences files `nexa_assistant` and `nexa_voice_setup`, and the notification
channels `nexa_assistant_listening` and `nexa_assistant_activation`. Nothing else is touched.

## Tests

* `android/src/test`: JVM unit tests of the upgrade cleanup. Run them with
  `./gradlew :star_sphere_assistant:testDebugUnitTest` from an app's `android/` folder.
* `test/`: the Dart API with mocked channels.
