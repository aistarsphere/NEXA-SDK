# Migrating to the Star Sphere SDK (0.2.0)

The NEXA Flutter SDK is now the **Star Sphere SDK**. The old package paths, imports and type names still compile
and run. They produce `deprecated_member_use` infos that point at the new names. Migrate at your own pace; the
aliases stay until at least 1.0.

**Caveat:** `flutter analyze` exits non-zero on infos by default. A CI that runs it needs the import and name
changes below, or `--no-fatal-infos`, or `// ignore_for_file: deprecated_member_use` until it migrates.

## 1. Dependencies

| Before | After |
|---|---|
| `packages/nexa_core` (`nexa_core`) | `packages/star_sphere_core` (`star_sphere_core`) |
| `packages/nexa_ui` | `packages/star_sphere_ui` |
| `packages/nexa_realtime` | `packages/star_sphere_realtime` |
| `packages/nexa_device` | `packages/star_sphere_device` |
| `packages/nexa_assistant` | `packages/star_sphere_assistant` |
| `packages/nexa_sdk` | `packages/star_sphere_sdk` |

The `star_sphere_*` packages depend on each other by relative path. One git or path dependency on
`packages/star_sphere_sdk` (plus `star_sphere_assistant` if you use it) is enough; remove the
`dependency_overrides` you needed for the other packages.

The old `packages/nexa_*` directories are thin re-export packages. Existing pubspecs keep resolving, including
`dependency_overrides` that point at them.

## 2. Imports

```
package:nexa_core/nexa_core.dart       -> package:star_sphere_core/star_sphere_core.dart
package:nexa_core/testing.dart         -> package:star_sphere_core/testing.dart
package:nexa_ui/nexa_ui.dart           -> package:star_sphere_ui/star_sphere_ui.dart
package:nexa_ui/l10n/generated/...     -> package:star_sphere_ui/l10n/generated/...
package:nexa_realtime/nexa_realtime.dart -> package:star_sphere_realtime/star_sphere_realtime.dart
package:nexa_device/nexa_device.dart   -> package:star_sphere_device/star_sphere_device.dart
package:nexa_assistant/nexa_assistant.dart -> package:star_sphere_assistant/star_sphere_assistant.dart
package:nexa_sdk/nexa_sdk.dart         -> package:star_sphere_sdk/star_sphere_sdk.dart
```

`src/` imports were never public. They are **not** shimmed: `package:nexa_sdk/src/...` becomes
`package:star_sphere_sdk/src/...`.

## 3. Type names

| Deprecated alias | New name |
|---|---|
| `Nexa` (`Nexa.initialize`, `Nexa.instance`, `Nexa.isInitialized`) | `StarSphere` |
| `NexaClient` | `StarSphereClient` |
| `NexaConfig` | `StarSphereConfig` |
| `NexaAuthProvider` | `StarSphereAuthProvider` |

Other `Nexa*` types (`NexaCapability`, `NexaException`, `NexaVoiceController`, …), top-level functions and
constants keep their names.

Generated `copyWith` helper types follow the config rename (`$NexaConfigCopyWith` is now
`$StarSphereConfigCopyWith`); no alias exists for them.

## 4. Things that are a real change

- **Fonts package.** The bundled fonts are now declared by `star_sphere_ui`. If your code passes
  `package: 'nexa_ui'` to a `TextStyle`, change it to `'star_sphere_ui'`, or use `NexaTypography.package`. Otherwise
  Flutter silently falls back to the default font.
- **Native plugin names.** The plugins register as `star_sphere_assistant` and `star_sphere_realtime`. That is the
  Gradle project name, the CocoaPods pod and the SwiftPM package. Plugin classes (`NexaAssistantPlugin`,
  `NexaRealtimePlugin`), Android namespaces (`com.nexa.*`) and channel names did not change. Update any reference to
  the Gradle project `:nexa_assistant` (for example `./gradlew :star_sphere_assistant:testDebugUnitTest`). Run
  `pod install` once after upgrading on iOS.
- **Auth provider failures** (see CHANGELOG): a provider exception is now retried (1 s, 3 s) before it reaches you,
  and the resulting `AuthenticationException` has `retryable: true`. Throw `StarSphereSignedOutException` for a
  signed-out user. Pass `NexaOverrides(authRetryDelays: [])` to keep the old timing.
- **`X-Nexa-Sdk-Version`** now sends `0.2.0`.

## 5. Unchanged (frozen; ADR 0009)

`X-Nexa-*` headers, `nxs_`/`nxk_`/`ssak_` token prefixes (tokens are opaque to the SDK), `labeeb.sdk/1`,
`nexa.ui/1`, `nexa.voice.v1`, `nexa.voice.events`, `nexa.voice.resume`, `nexa.client_tool.v1`, `nexa.places.v1`, the
`/nexa/api/` base path and the `/v1/sdk/*` routes, native channels (`nexa_assistant/methods`, `nexa_assistant/events`,
`nexa_realtime/call_audio`), Android namespaces `com.nexa.*`, plugin class names, and every on-device storage key
(`nexa_media/`, history and pending file names, the `nexa_call` notification channel). The SharedPreferences
`nexa_assistant` / `nexa_voice_setup` belonged to the removed assistant features and are deleted on upgrade (§8). Upgrading keeps stored state. `packages/star_sphere_sdk/test/contract/frozen_identifiers_test.dart`
pins them.

## 6. Client-neutral names (`Labeeb*` → `StarSphere*`)

The public API no longer carries the name of one client. Every exported `Labeeb*` type and `labeeb*` function has a
Star Sphere name; the old names are `@Deprecated` aliases (same type, same function) until at least 1.0. Replace the
prefix: `LabeebX` → `StarSphereX`, `labeebX` → `starSphereX`.

| Deprecated | New |
|---|---|
| `LabeebAssetView` | `StarSphereAssetView` |
| `LabeebAssistantProfile` | `StarSphereAssistantProfile` |
| `LabeebAudioAssetTile` | `StarSphereAudioAssetTile` |
| `LabeebCameraTool` | `StarSphereCameraTool` |
| `LabeebConversation` | `StarSphereConversation` |
| `LabeebConversationPage` | `StarSphereConversationPage` |
| `LabeebConversationsApi` | `StarSphereConversationsApi` |
| `LabeebDeviceReasons` | `StarSphereDeviceReasons` |
| `LabeebDeviceTool` | `StarSphereDeviceTool` |
| `LabeebDirectionsTool` | `StarSphereDirectionsTool` |
| `LabeebFilePickTool` | `StarSphereFilePickTool` |
| `LabeebLocalPhase` | `StarSphereLocalPhase` |
| `LabeebLocationTool` | `StarSphereLocationTool` |
| `LabeebMessage` | `StarSphereMessage` |
| `LabeebMessagePage` | `StarSphereMessagePage` |
| `LabeebNetworkTool` | `StarSphereNetworkTool` |
| `LabeebOpenUrlTool` | `StarSphereOpenUrlTool` |
| `LabeebPendingCall` | `StarSpherePendingCall` |
| `LabeebPendingState` | `StarSpherePendingState` |
| `LabeebPendingStore` | `StarSpherePendingStore` |
| `LabeebPhotoPickTool` | `StarSpherePhotoPickTool` |
| `LabeebRecordSampleSheet` | `StarSphereRecordSampleSheet` |
| `LabeebRecordSampleTool` | `StarSphereRecordSampleTool` |
| `LabeebRecoverableTool` | `StarSphereRecoverableTool` |
| `LabeebRecovery` | `StarSphereRecovery` |
| `LabeebResultList` | `StarSphereResultList` |
| `LabeebSampleCancelled` | `StarSphereSampleCancelled` |
| `LabeebSampleDenied` | `StarSphereSampleDenied` |
| `LabeebSampleFailed` | `StarSphereSampleFailed` |
| `LabeebSampleOutcome` | `StarSphereSampleOutcome` |
| `LabeebSampleRecorded` | `StarSphereSampleRecorded` |
| `LabeebSdkClient` | `StarSphereSdkClient` |
| `LabeebSessionResolver` | `StarSphereSessionResolver` |
| `LabeebSettingsTool` | `StarSphereSettingsTool` |
| `LabeebShareTool` | `StarSphereShareTool` |
| `LabeebThemeApplyTool` | `StarSphereThemeApplyTool` |
| `LabeebThemeResetTool` | `StarSphereThemeResetTool` |
| `LabeebToolActivity` | `StarSphereToolActivity` |
| `LabeebToolCallCard` | `StarSphereToolCallCard` |
| `LabeebToolCallController` | `StarSphereToolCallController` |
| `LabeebToolCatalogue` | `StarSphereToolCatalogue` |
| `LabeebToolEntry` | `StarSphereToolEntry` |
| `LabeebToolRunContext` | `StarSphereToolRunContext` |
| `LabeebTools` | `StarSphereTools` |
| `LabeebVoiceCompanion` | `StarSphereVoiceCompanion` |
| `LabeebVoiceTurn` | `StarSphereVoiceTurn` |
| `labeebDeviceTools` | `starSphereDeviceTools` |
| `labeebErrorText` | `starSphereErrorText` |
| `labeebToolTitle` | `starSphereToolTitle` |
| `labeebWorkingLabel` | `starSphereWorkingLabel` |
| `labeebRecoveryOf` | `starSphereRecoveryOf` |
| `labeebMaxUploadBytes` | `starSphereMaxUploadBytes` |

Unchanged on purpose: the contract constants `labeebContractId` / `labeebSdkContractV1` (they name the wire contract
`labeeb.sdk/1`), tool names (`device.location.get_current`, ...), widget keys (`labeeb_*`) and every storage key. The
`src/` file names did not move.

One command for a host codebase (it touches only the names above, not your own `Labeeb*` types; review the diff):

```sh
perl -pi -e 's/\bLabeeb(AssetView|AssistantProfile|AudioAssetTile|CameraTool|Conversation|ConversationPage|ConversationsApi|DeviceReasons|DeviceTool|DirectionsTool|FilePickTool|LocalPhase|LocationTool|Message|MessagePage|NetworkTool|OpenUrlTool|PendingCall|PendingState|PendingStore|PhotoPickTool|RecordSampleSheet|RecordSampleTool|RecoverableTool|Recovery|ResultList|SampleCancelled|SampleDenied|SampleFailed|SampleOutcome|SampleRecorded|SdkClient|SessionResolver|SettingsTool|ShareTool|ThemeApplyTool|ThemeResetTool|ToolActivity|ToolCallCard|ToolCallController|ToolCatalogue|ToolEntry|ToolRunContext|Tools|VoiceCompanion|VoiceTurn)\b/StarSphere$1/g; s/\blabeeb(DeviceTools|ErrorText|ToolTitle|WorkingLabel|RecoveryOf|MaxUploadBytes)\b/starSphere$1/g' $(git ls-files '*.dart')
```

## 7. Behaviour changes in the hardening release

- **Token scope.** A request whose path is not a plain path under the gateway base (absolute URL, `..`, encoded
  slash) fails with `ContractViolationException` and is never sent. Ids are sent as one percent-encoded path segment.
  Hosts that call `client.api` with server ids need no change.
- **Temporary files.** Shared and played assets are written under `<systemTemp>/nexa_tmp/` with sanitised names and
  deleted after use and by `signOut()`.
- **Voice end.** From "end" until the room is left (the `DELETE` runs first), the microphone track sends silence. A
  voice join that was still starting when the call ended is abandoned instead of completing.
- **Mocks.** `package:star_sphere_sdk/testing.dart` re-exports the core mocks.

## 8. Removed: default assistant, wake phrase and owner voice (2026-12-01)

The standalone device voice assistant is not part of the product. It was removed, not deprecated: the Android
default-assistant role (assist gesture, assistant panel, lock-screen session), the on-device wake phrase, the
owner-voice check with its setup and benchmark, and the macOS wake helper of the AMEER app. In-app voice calls, the
Android in-call foreground service and voice messages are unchanged.

`star_sphere_assistant` (and the `nexa_assistant` shim, which re-exports it) keeps only the call service:
`NexaAssistant.callStarted`, `callEnded`, `events` (`NexaCallEndRequested`), `callServiceFailures`
(`NexaCallServiceStartFailed`), `supported`, and `NexaCallServiceStart`. Channel names, the plugin class, the Android
namespace and the `nexa_call` notification channel did not change.

**What a host must do**

- Delete code that uses a removed symbol. There is no replacement.
- Remove the `ASSIST` and `VOICE_COMMAND` intent filters from the launcher activity.
- `NexaAssistantEngine` is gone. An activity that returned `NexaAssistantEngine.obtain(context)` from
  `provideFlutterEngine` now creates and caches its own engine (see the AMEER app's `MainActivity.kt`), or uses the
  default `FlutterActivity` engine.
- The plugin no longer merges `RECEIVE_BOOT_COMPLETED`, the voice-interaction and recognition services, the wake
  listener service, the boot receiver or the `RecognitionService` query. `onnxruntime-android` is no longer a
  dependency; remove R8 keep rules for `ai.onnxruntime`.
- Nothing to do for stored data: on the first start after the update the plugin deletes the voice profile and its
  Keystore key, voice-setup and benchmark recordings, the preferences `nexa_assistant` and `nexa_voice_setup` and the
  two old notification channels (`packages/star_sphere_assistant/README.md`, "Upgrade cleanup").

**Removed Dart symbols** (`package:star_sphere_assistant/star_sphere_assistant.dart`)

- `NexaAssistant` members: `status`, `configure`, `activations`, `takePendingActivation`, `surface`, `closePanel`,
  `expandPanel`, `setPanelPosition`, `setIdleTimeout`, `reportSessionEnd`, `openAssistantSettings`,
  `openBatterySettings`, `openBackgroundSettings`, `openAppSettings`, `openSetting`, `capabilities`,
  `requestAssistantRole`, `requestUnlock`, `endLockScreenSession`, `setWakeEnabled`, `setRequireOwnerVoice`,
  `setWakePhrase`, `setSensitivity`, `suspendListening`, `resumeListening`, `followMicrophoneUse`, `wakeTest`,
  `wakeTestEvents`, `testListen`, `startEnrollment`, `recordEnrollmentSample`, `finishEnrollment`,
  `cancelEnrollment`, `deleteVoiceProfile`, `voiceSetupConsent`, `voiceSetupStatus`, `voiceSetupBegin`,
  `voiceSetupEnd`, `voiceSetupRecord`, `voiceSetupCancel`, `voiceSetupFinish`, `voiceSetupDelete`, `setupEvents`,
  `enrollStatus`, `enrollRecord`, `voiceTest`, `benchRecord`, `benchModelSpeed`, `benchClear`, `benchCount`.
- Events (subtypes of `NexaAssistantEvent`): `NexaAssistantActivation`, `NexaAssistantSurface`,
  `NexaWakeListenerChanged`, `NexaWakeDecision`, `NexaRecordingChanged`, `NexaWakeTestEvent`, `NexaSetupEvent`.
  `NexaCallEndRequested` is now the only subtype.
- Models and enums: `NexaAssistantStatus`, `NexaAssistantToggle`, `NexaUnlockResult`, `NexaPanelPosition`,
  `NexaWakeSensitivity`, `NexaWakePhrase`, `NexaWakeTest`, `NexaEnrollmentSample`, `NexaEnrollmentResult`,
  `NexaAssistantCapabilities`, `NexaRoleRequest`, `NexaSetupStep`, `NexaStepId`, `NexaStepState`, `NexaStepAction`,
  `NexaSetupOverall`, `NexaVoiceSetupStatus`, `NexaSetupTake`, `NexaSetupFinish`, `NexaClipMetrics`,
  `NexaSpeakerCalibration`, `NexaEnrollState`, `NexaEnrollStatus`, `NexaEnrollTake`, `NexaPhraseValidation`,
  `NexaPhraseIssue`, `NexaPhraseWarning`, `NexaPhraseReadiness`.
- Functions and constants: `buildAssistantChecklist`, `overallOf`, `validateCustomPhrase`, `maxPhraseGraphemes`,
  `maxPhraseWords`, `minPhraseGraphemes`, `minPhraseSyllables`.

**Removed Android classes** (`com.nexa.assistant`): `NexaAssistantEngine`, `NexaVoiceInteractionService`,
`NexaVoiceInteractionSessionService`, `NexaRecognitionService`, `WakeListenerService`, `NexaAssistantBootReceiver`.

**Not removed.** In `star_sphere_sdk`, `NexaAssistantView.voiceRequests`, `NexaCompactVoicePanel` (with
`voiceVerified` and `activationSource`) and `NexaOrbMode.wake` are generic call UI and stay; the SDK never listened
to the microphone for them.

## 9. Dynamic Interactions Draft 9 (additive public API)

Nothing changes for a host that does not opt in: `StarSphereInteractionsConfig.all` still requests only the Draft 8
tokens, and Draft 9 documents never reach a session that did not negotiate them. Opt in per token (`values`,
`cardsV2`, `standaloneForm`, `detail`, `receipt`) or with `StarSphereInteractionsConfig.draft9`
([docs/sdk/DYNAMIC_INTERACTIONS.md](docs/sdk/DYNAMIC_INTERACTIONS.md), "Draft 9").

**Hosts that switch exhaustively must add cases** (compile errors, not behaviour changes):

| Type | New values / subtypes |
|---|---|
| `InteractionDocument` (sealed) | `DetailDocument`, `ReceiptDocument` |
| `InteractionKind` | `form`, `detail`, `receipt` |
| `InteractionAction` | `submit`, `invoke`, `more` |
| `InteractionCardActionKind` | `invoke` |
| `StarSphereAnswerStatus` | `notInvokable`, `rateLimited`, `voiceSession` |

Other additions (no change needed):

- `star_sphere_core`: `InteractionTypedValue` and its 12 subtypes, `InteractionFact.typed`, `InteractionStatus`,
  `InteractionTone`, `InteractionCardItem.originalPrice` / `.status` / `.action()`, `InteractionCardsSelection`,
  `InteractionSelectionMode`, `InteractionCardsPage`, `CardsDocument.selection` / `.page` / `.expiresAt` /
  `.isMultiSelect`, `InteractionDetailSection`, `InteractionReference`, `InteractionCaps.detail*` /
  `.receiptActions`, `InteractionCapabilities.values` / `.cards2` / `.form2` / `.detail` / `.receipt` / `.forKind`,
  `InteractionReason`, `InteractionKind.isHistory`, `InteractionSelection.itemIds`, `InteractionSubmission`,
  `InteractionOutcome.submitted` / `.isRecorded`, `InteractionInvoked`, `InteractionView.invoked` / `.form` /
  `.detail` / `.receipt`, `InteractionAnswer.selectMany` / `.selectAction` / `.invoke` / `.more` / `.submit` and
  `.itemIds`, `StarSphereInteractionsConfig.values` / `.cardsV2` / `.standaloneForm` / `.detail` / `.receipt` /
  `.draft9`.
- `star_sphere_sdk`: `StarSphereInteractionController.selectMany` / `.selectAction` / `.invoke` / `.more` /
  `.submitForm` / `.grantedTokens` / `.grants` / `.rateLimitedUntil`, `answer(…, itemIds:)`,
  `StarSphereInteractionControl`, `StarSphereInteraction.busy` / `.retryAt` / `.isBusy` / `.isRateLimited` /
  `.retryIn`, `StarSphereAnswerResult.retryAfter` / `.invoked`,
  `StarSphereInteractionException.retryAfterSeconds` / `.retryAfter`,
  `StarSphereActiveInteractionController.beneath` / `.beneathId` / `.closeDetail`.

- `star_sphere_sdk`, renderers: `StarSphereTypedValue`, `StarSphereTypedValuesScope`, `StarSphereFactValue`,
  `StarSphereFactRow`, `StarSphereStatusChip`, `StarSpherePriceText`, `starSphereTypedValueLabel`,
  `starSphereFactValueLabel`, `starSpherePriceSemantics`, `starSphereDurationLabel`, `starSphereDateTimeLabel`,
  `starSphereDecimalLabel`, `starSphereToneColor`, `starSphereToneFill`, `StarSphereDetailBody`,
  `StarSphereReceiptBody`, `StarSphereInteractionLines`, `StarSphereItemBadges`, `StarSphereCardItemRow`;
  `StarSphereCardsView.showSelect` / `.onInvoke` / `.invokeEnabled` / `.invokeBusy` / `.invokeDisabledReason` /
  `.picked` / `.onTogglePick` / `.pickEnabled` / `.canPickMore` / `.trailing`;
  `starSphereDebugLocalTime` (tests only); `StarSphereInteractionForm.submitFallbackLabel` /
  `.submitIcon` / `.submitPrimary` / `.secondary`; `StarSphereActiveInteractionController.dismiss` /
  `.activeYields`; 19 `NexaLocalizations` members (`ixDuration*`, `ixRatingOf`, `ixYes`, `ixNo`, `ixPriceWas`,
  `ixDiscountOff`, `ixSelectedCount`, `ixSelectedCountOf`, `ixSelectAtLeast`, `ixSubmitSelection`, `ixShowMore`,
  `ixShownOfTotal`, `ixRateLimited`, `ixBackToList`, `ixSent`, `ixIssuedOn`). A host class that `implements`
  `NexaLocalizations` (instead of extending a generated language class) must add them.

Behaviour notes:

- With a Draft 9 token granted, `StarSphereInteractionCard` and `StarSphereInteractionList` draw `detail`, `form`
  and `receipt` interactions (they drew nothing for them before), and the chat view shows a receipt as a card in
  the conversation.
- `starSphereDetentFor` returns `sheet` for a detail and `focus` for a standalone form (both were `peek`).
- `yieldToPrompt` and `noteUserMessage` of `StarSphereActiveInteractionController` now also act on a detail and a
  standalone form (see the dartdoc); a review is still never moved.
- `InteractionView.applyUpdate` keeps a recorded `selected` / `submitted` outcome when the update has
  `outcome: null`.
- `InteractionSelection.itemId` is the first chosen item of a multi-selection and an empty string for a detail's
  choice (which names no item); read `itemIds`.
- A host with its own `StarSphereInteractionApi` implementation needs no change: `answerInteraction` still returns
  an `InteractionView` (it now may carry `invoked`).
- A card action of kind `invoke` is drawn only when the session was granted `interactions.cards/2` and `invoke` is
  in the view's `answerable` (`StarSphereCardsView`: only with `onInvoke`).

## 10. Live voice: a call belongs to the client (2026-12-02)

Full rules and the exit table: [docs/sdk/VOICE_LIFECYCLE.md](docs/sdk/VOICE_LIFECYCLE.md).

### Behaviour change: closing the call page no longer ends the call

`NexaAssistantView.callPage()` (and the call page the SDK pushes itself) used to end the call when the page was
disposed; its dartdoc said so. A chat page that had taken a call over ("Chat" on the call page) ended it when that
chat was disposed. **Both now keep the call.** The close button, the system back button, a popped or replaced route
and a disposed widget tree change nothing in the call. It ends by the hang-up button, `voice.end()`, a failure, the
platform, or the app's exit.

| You have | Do |
|---|---|
| A call route with `callPage()` and nothing else | Mount `StarSphereCallOverlay` once above your navigator (below), so the call keeps a control on every screen. Without it a closed call page leaves a live call with no control in the app; the SDK records `voice.call_without_control`. |
| Code that relies on "page closed = call over" (analytics, a follow-up screen) | Listen to `client.voice.events` for `NexaVoiceEnded`, or `client.voice.state`. |
| A product that must end the call with its page | `client.assistantView(endCallOnPop: true)`: the earlier behaviour, unchanged. |
| A bare `client.voiceView()` or `NexaCompactVoicePanel` | No change: `voiceView()` never ended the call; the compact panel still ends it on its own close button and idle timeout. |

The call page opened on a running call attaches to it (it always did when it came back from the chat's pill): the
same voice session, room and microphone track.

```dart
MaterialApp.router(
  routerConfig: router,
  builder: (context, child) => StarSphereCallOverlay(
    client: client,
    onOpenCall: () => router.push('/call'),
    child: child!,
  ),
);
```

### Other behaviour changes

- **Call history** (`NexaHistoryOptions`, device cache): a call is recorded once, when it ends, also when no call
  page is mounted then. It used to be recorded when the call page was disposed, too (a partial entry of a running
  call); that write is gone.
- **`AppLifecycleState.detached`** during a call that nothing holds (`keepAliveInBackground` false) ends it at once
  with `endReason: detached`. It was ignored (the call was left to the platform).
- **The chat's call pill** now also shows a mark and "A request is waiting for you" when a tool approval of the call
  waits (the chat does not draw a call's tool cards).
- **`star_sphere_assistant`, Android.** After `NexaCallEndRequested` the call service stays up until the host calls
  `callEnded()` (at most 5 s); it used to stop at once. A host that already calls `callEnded()` when its call ends
  needs no change. The service is stopped when the Flutter engine that asked for it detaches.

### Additive public API

| Symbol | Purpose |
|---|---|
| `StarSphereCallOverlay(client:, onOpenCall:, child:, bottomOffset:)` | The floating call control, once above the navigator |
| `StarSphereCallControlInsets.of(context)` / `.listenableOf(context)` / `.zero` | The space the floating control takes |
| `StarSphereCallPill(attention:, showFailure:, onDismiss:, inline:)`, `.outerHeight`, `.callFailed(state)` | New optional parameters of the existing pill |
| `StarSphereCallSurface(voice:, child:, kind:)`, `StarSphereCallSurfaceKind`, `StarSphereCallSurfaces` (`voice.callSurfaces`) | A call screen of your own tells the overlay it is on screen |
| `StarSphereCallAttention` (`voice.attention`) | A request of the call waits unseen |
| `NexaAssistantView.endCallOnPop`, `assistantView(endCallOnPop:)` | The earlier end-on-close |
| `StarSphere.initialize(voiceSessionStore:)`, `StarSphereVoiceSessionStore`, `StarSphereOpenVoiceSession`, `JsonFileVoiceSessionStore`, `InMemoryVoiceSessionStore` | The open voice session across a process death |
| `NexaVoiceController.endRememberedSessions()`, `.sessionMemory`, `.noteDetached()` | |
| `NexaVoiceOptions.rememberedSessionEndTimeout` | Bound for ending stored voice sessions (4 s) |
| `NexaCallServiceBinding` (`star_sphere_assistant`) | Call ↔ Android call service wiring |
| Strings `callControlLive`, `callControlAttention`, `callControlFailed`, `callControlRetry`, `callControlDismiss` | en + ar |

No symbol was removed or renamed. No value was added to an existing enum and no subtype to an existing sealed class.
`endReason` (a `String`) can now also be `detached`, and `notification` / `task_removed` when the host passes the
service's reason to `voice.end(reason:)`.

## 11. Location request flow (additive public API, one behaviour change)

Behaviour: an approved `device.location.get_current` call no longer fails at once when the device's location
services are off or the permission is refused for good. It stays `awaiting_client` with a prompt on the tool card
and resumes by itself (`docs/sdk/LOCATION_REQUEST_FLOW.md`). `StarSphereLocationTool.run` called directly (outside
the tool-call controller) answers at once as before.

Added, nothing removed or renamed:

- `StarSphereLocationState`, `StarSphereLocationRequest`, `StarSphereLocationWaitEnd`, `StarSphereCallOpen`.
- `StarSphereToolActivity.location`, `.locationCanRetry` (and `copyWith(location:, locationCanRetry:, clearLocation:)`).
- `StarSphereToolCallController.openLocationSettings`, `retryLocation`, `declineLocation`,
  `recheckLocationRequests`, `sessionEnded`, `voiceCallEnded`; `starSphereLocationPromptTitle`.
- `StarSphereLocationTool.request(...)`; `StarSphereDeviceReasons.fixTimeout`.
- `star_sphere_device`: `LocationServiceEvents` (optional, next to `LocationPlatform`);
  `GeolocatorLocationPlatform` implements it.
- While a location request waits for the user, `StarSphereToolActivity.phase` is `awaitingUser` with status
  `awaiting_client` (before: `running`, then terminal).
- No value was added to an existing enum and no subtype to an existing sealed class.

## 12. Interaction surface: the whole conversation viewport (2026-12-02)

No removal and no rename. Three defaults changed; all can be set back.

| Change | Before | Now | To keep the earlier look |
|---|---|---|---|
| `StarSphereInteractionStyle.sheetMaxHeight` | `0.85` | `1.0`: a Sheet is as tall as its content, up to the conversation viewport | `StarSphereInteractionTheme(style: const StarSphereInteractionStyle(sheetMaxHeight: 0.85), …)` |
| `StarSphereInteractionSurface(voice: true)` | every kind 42 % of the screen, 70 % after ⤢ | a list 42 %, after ⤢ the space it is given; a review, detail or form its content, up to that space (no ⤢) | bound it yourself: wrap it in a `ConstrainedBox(maxHeight: …)` |
| `NexaVoiceCapsule(interaction:)` | at most the area above the controls less 88 px | all of the area the banners and the progress phrase leave | give `interaction` a bounded child |

Also different, with nothing to do in a host that uses `chatView()` / `voiceView()`:

- The same style value sizes the `nexa.ui/1` document surface (`StarSphereUiDocumentSurface`) and the drag target of
  a list. The read-only snapshot sheet stays at 85 %. Peek is unchanged.
- A long list's Sheet can cover the whole chat: there may be no scrim left to tap; ⤡, ✕, a drag on the header and
  back still collapse or minimise it.
- A host that draws its own layout around `StarSphereInteractionHost` under a `StarSphereCallOverlay`: Sheet and
  Focus now end above the floating control by themselves. Pad your composer with
  `StarSphereCallControlInsets.of(context).bottom`.
- The managed chat keeps the user's view of the surface with `client.interactions`
  (`StarSphereActiveInteractionController(keepViewState: true)`): what was minimised stays minimised when the chat
  is opened again on the same session. A controller you create yourself keeps the earlier behaviour (the default
  is `false`).

### Additive public API

| Symbol | Purpose |
|---|---|
| `StarSphereActiveInteractionController(keepViewState:)` | Keep the surface's view state with the conversation's interaction controller |
| `StarSphereInteractionController.noteSurfaceShown(id, detent:, surface:)` / `noteSurfaceHidden(id, reason:)` | Record `interaction.surface_shown` / `interaction.surface_hidden` from a surface of your own |
| `starSphereSurfaceFade(t)`, `starSphereSnapshotMaxHeight`, `starSphereCallListShare` | Motion / size constants of the surface |

## 13. Navigation during a live call (2026-12-03)

Full rules: [docs/sdk/VOICE_LIFECYCLE.md](docs/sdk/VOICE_LIFECYCLE.md), section 6. Nothing was removed or renamed.

### Behaviour changes (only while a voice call is live)

| Call | Before | Now |
|---|---|---|
| `client.newConversation()` | ended the chat session, reset every tool call and interaction (the call's waiting requests too) | throws `StarSphereConversationBlockedException`; nothing changes |
| `client.resumeConversation(anotherId)` | the same, then opened the other conversation under the running call | throws `StarSphereConversationBlockedException`; nothing changes |
| `client.resumeConversation(sameId)` with no usable chat session | reset the call's tool calls and media | keeps them; the next chat starts a new chat session as before |
| `client.endSession()` | reset the conversation's tool calls and media | ends the chat session; keeps the tool calls and media |
| `history.delete(...)` / `history.retryServer(...)` of the call's conversation, all conversations / chats / voice / everything, assets, the device cache | deleted; the call went on without its conversation or lost its request cards | returns `NexaDeletionOutcome(blocked: liveCall)`; nothing is deleted on the device or the server |
| A request of a call that ended unanswered | stayed `awaiting_approval` and answerable; counted by the next call's `voice.attention` | closed for display: `phase: failed`, `localError: 'call_ended'` |
| `voice.attention` | tool approvals and reviews | also an approved location request that waits for the user |
| `interaction.surface_shown` | also for a chat mounted under another route | only for a surface the user can see |

Without a live call every method behaves as before.

### What a host does

Ask before navigating, and remove any guard of your own:

```dart
void openConversation(NexaHistoryEntry entry) {
  if (client.conversationSwitchBlock(to: entry.conversationId) != null) {
    showMessage(l10n.endTheCallFirst); // "End the call to open another conversation."
    return;
  }
  unawaited(client.resumeConversation(entry.conversationId).then((_) => router.push('/c/${entry.conversationId}')));
}
// New conversation: client.conversationSwitchBlock() (no `to`).
// Delete: client.conversationDeletionBlock(scope, conversationId: id).
// A button: ValueListenableBuilder(valueListenable: client.canSwitchConversation, …).
```

A host that uses `assistantView().listPage(...)`, the chat page or `NexaHistoryView` has nothing to do: they ask the
rule and show the explanation. A host that checks `NexaDeletionOutcome` should treat `blocked != null` as "nothing
happened".

### Additive public API

| Symbol | Purpose |
|---|---|
| `StarSphereClient.conversationSwitchBlock({String? to})` | May another conversation (or a new one) be opened now? |
| `StarSphereClient.conversationDeletionBlock(NexaDeletionScope scope, {String? conversationId})` | May this be deleted now? |
| `StarSphereClient.canSwitchConversation` (`ValueListenable<bool>`), `.callConversationId` | For a button; the live call's conversation |
| `StarSphereConversationBlock` (`liveCall`), `StarSphereConversationAction`, `StarSphereConversationBlockedException` | The typed refusal |
| `NexaHistoryController.deletionBlock(scope, {conversation})`, `.deletionGuard`; `NexaDeletionOutcome.blocked` | The same rule on the history controller |
| `StarSphereCallAttention.locationAction`; `StarSphereToolCallController.callEndedCode`; `StarSphereToolActivity.closedWithCall` | |
| Strings `callBlocksOpenConversation`, `callBlocksNewConversation`, `callBlocksDeleteConversation`, `callBlocksDelete` | en + ar |

No value was added to an existing enum and no subtype to an existing sealed class
(`StarSphereConversationBlockedException` implements `Exception`; it is not a `NexaException`). The diagnostics
field `kind` of `voice.request_unseen` / `voice.request_shown` (a `String`) can now also be `location_action`, and
`StarSphereToolActivity.localError` (a `String`) can be `call_ended`.

## 14. Full-viewport interaction layer and entity cards (2026-12-03)

One default changed; it can be set back.

| Change | Before | Now | To keep the earlier look |
|---|---|---|---|
| `StarSphereActiveInteractionController.defaultLayout` (new) | lists opened in Peek above the composer; a Sheet as tall as its content; the call panel's list at 42 % | `StarSphereSurfaceLayout.fullViewport`: every interaction takes the whole conversation viewport (call screen: all the space above the controls), fades in place, no Peek / drag-to-resize / ⤢ | `StarSphereActiveInteractionController.defaultLayout = StarSphereSurfaceLayout.adaptive;` at startup, or `layout:` on a controller you create |

Also different, with nothing to do in a host that uses `chatView()` / `voiceView()`:

- `collapse()` (controller and host) dismisses to the pill in the full-viewport layout (there is no Peek).
- A review's and a form's buttons sit at the lower edge of the layer, Focus included.
- Full list rows wrap their title (up to 3 lines) above 1.3× system text; dense rows keep one line.
- The chat's event stream keeps trying every 20 s after its reconnect budget ran out on a retryable failure (it
  stopped before), and a lost stream's banner says so ("Lost the connection to the conversation. Trying again…").

### Additive public API

| Symbol | Purpose |
|---|---|
| `StarSphereSurfaceLayout`, `StarSphereActiveInteractionController(layout:)`, `.layout`, `.fullViewport`, `.defaultLayout` | The presentation of interactions |
| `StarSphereReceiptEntities` (`client.receiptEntities`), `StarSphereEntityRef`, `StarSphereEntityResolver` | Which entity each receipt documents (host resolver over tool results) |
| `StarSphereEntityCard`, `StarSphereEntityHistoryLine`, `StarSphereEntityPlace`, `starSpherePlaceReceipts` | The entity card and its status history, for custom layouts |
| `InteractionSnapshot.entity`, `StarSphereInteractionController.entities`, `StarSphereToolCallController.entities` | Kept with the receipt's snapshot; wiring |
| `ChatBloc.slowRetryInterval` | The slow reconnect interval (a seam for tests) |
| l10n: `entityActive`, `entityFinal`, `entityUpdated`, `entityEarlier`, `entityShowDetails`, `entityHideDetails`, `entityNotLive`, `connectionLost` | en + ar |

