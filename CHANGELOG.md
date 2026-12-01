# Changelog

## Unreleased: SDK hardening (branch `integration/sdk-hardening`)

Package versions and `X-Nexa-Sdk-Version` stay `0.2.0`. No wire identifier changed.

### Added (Dynamic Interactions Draft 9: renderers, chat and voice)
- Every Draft 9 document is drawn by the SDK's own views once its token is granted; nothing changes without the
  opt-in (`StarSphereInteractionsConfig.draft9` or the single switches).
- `values/1`: one formatter and widget for typed facts (money, price with struck original / discount / unit, date,
  time, local datetime, duration, quantity, number, percent, rating, status, boolean), status chips coloured by
  `tone` only, struck `original_price` with a spoken label (`StarSphereTypedValue`, `StarSphereStatusChip`,
  `StarSpherePriceText`, `StarSphereFactRow`, `StarSphereTypedValuesScope`).
- `cards/2`: `invoke` buttons (spinner while busy, disabled with a reason after a 429, refusals inline),
  multi-selection with bounds and one submit, the pager, list expiry. Controls are drawn only when their action is
  in `answerable` (none on a voice call).
- `detail/1`: `StarSphereDetailBody`, opened as a Sheet over the list it came from, with "Back to the list".
- `form/2`: the standalone form (Send / Cancel, `invalid_values` on the fields, recorded after submit), in Focus.
- `receipt/1`: `StarSphereReceiptBody`, a card that stays in the conversation and never takes the surface.
- `StarSphereActiveInteractionController.dismiss` and `.activeYields`; `starSphereDetentFor` gives a detail the
  Sheet and a standalone form Focus.
- 19 new built-in strings (English, Modern Standard Arabic), listed in
  [docs/sdk/DYNAMIC_INTERACTIONS.md](docs/sdk/DYNAMIC_INTERACTIONS.md), "Custom-layout hosts".

### Fixed
- A recorded choice or submission is no longer dropped when a later `interaction_updated` (e.g. `superseded`)
  carries `outcome: null`.
- The quantity stepper no longer trips a framework semantics assertion for a field without a default and a unit.
- A list row with two controls at a large text size puts them under the text instead of squeezing it.

### Added (Dynamic Interactions Draft 9: models, routes, controller)
- interaction/v1 Draft 9 (contract §15, Engine `e33936f`), off by default and negotiated per token:
  `interactions.values/1`, `interactions.cards/2`, `interactions.form/2`, `interactions.detail/1`,
  `interactions.receipt/1`. `StarSphereInteractionsConfig.all` is unchanged (Draft 8); the new
  `StarSphereInteractionsConfig.draft9` requests everything; `cardsV2` also requests `cards/1`.
- Models: typed fact values (12 types, `fact.value` kept as the fallback), status chips, `original_price`,
  `invoke` actions, cards `selection` / `page` / `expires_at`, `detail` and `receipt` documents, the standalone
  form as its own interaction kind. Vendored fixtures are parsed in provider and in client-view shape.
- Answers: `selectMany`, `selectAction`, `invoke`, `more`, `submitForm`, form `cancel`, with the exact bodies of
  the handoff; refused locally when not in `answerable` (always on a voice call's lists, details and forms).
  A busy state per control; 409 `not_invokable` / `voice_session`; 429 `rate_limited` holds `invoke` / `more` for
  `retry_after_seconds` and is never resent; 422 `invalid_values` for `submit`.
- Lifecycle: the platform's `superseded` reasons are applied and nothing else is closed locally; a detail keeps
  the list it was opened from beneath it (`StarSphereActiveInteractionController.beneath`, `closeDetail`);
  receipts are history (never answerable, superseded, ended with the session or re-read; their snapshot is drawn
  again unchanged).
- `StarSphereInteractionController.grantedTokens` / `grants(token)` for the session (chat or call) it is bound to.
- Hosts that switch exhaustively over `InteractionDocument`, `InteractionKind`, `InteractionAction`,
  `InteractionCardActionKind` or `StarSphereAnswerStatus` must add cases: [MIGRATION.md §9](MIGRATION.md).
  See [docs/sdk/DYNAMIC_INTERACTIONS.md](docs/sdk/DYNAMIC_INTERACTIONS.md), "Draft 9".

### Removed (breaking, owner decision 2026-12-01)
- The standalone device voice assistant: the Android default-assistant role (assist gesture, assistant panel,
  lock-screen session), the on-device wake phrase, the owner-voice check and its setup, and the AMEER macOS wake
  helper and island. `star_sphere_assistant` keeps only the in-call foreground service (`callStarted`, `callEnded`,
  `events`, `callServiceFailures`). ONNX Runtime, the bundled wake and VAD models, `RECEIVE_BOOT_COMPLETED` and the
  voice-interaction / recognition services are gone from the Android build. Updated installs delete the stored voice
  profile, recordings and settings once. Removed symbols: [MIGRATION.md §8](MIGRATION.md).

### Deprecated (compatible)
- Every public `Labeeb*` type and `labeeb*` function has a client-neutral `StarSphere*` / `starSphere*` name; the old
  names are deprecated aliases. See [MIGRATION.md §6](MIGRATION.md).

### Security
- The bearer token is sent only to the configured gateway: same scheme, host and port, under the base path, by a
  plain relative path. Absolute URLs, `.`/`..` segments (raw or percent-encoded) and encoded slashes are refused
  before the credential is read (`ContractViolationException`). Ids from the server or the model are encoded as one
  path segment (an asset id `../me/assistant-data` used to turn `DELETE /assets/{id}` into
  `DELETE /me/assistant-data`). A cross-host redirect does not carry the `Authorization` header (tested).
- Path traversal: the share tool, the asset card and the audio player wrote downloaded bytes to
  `systemTemp/<asset id or server file name>`. Names are now one sanitised component in `systemTemp/nexa_tmp/`;
  shared files are deleted after the share sheet, and `signOut()` deletes the directory.
- Temporary files, ownership rule (owner decision 2026-12-01): the SDK deletes a file only when the SDK owns it.
  That is a file in its own directories (`systemTemp/nexa_tmp/`, `nexa_media/`), or a temporary copy its own picker
  or camera call made (`PluginImagePicker`, `PluginFilePicker`, `PluginCameraSession` register the path with
  `NexaMediaStore.markOwnedTemporary`); such a copy is deleted after a successful import, after an upload (also a
  failed one) and after a cancelled or refused pick, and only while it lies in the app's temporary or cache
  directory. A failed import keeps it. A host's file is never deleted, wherever it
  lies: a path passed to `NexaMediaStore.importImage` / `importFile`, or returned by a host `imagePicker`,
  `filePicker` or `cameraSessionFactory`. This replaces the location-only rule of the unreleased
  `NexaMediaStore.discardSource` (removed; `discardOwnedTemporary` takes its place), which deleted any source inside
  the cache or temporary directory. `NexaMediaStore.delete` no longer accepts a file in a sibling directory whose
  name starts like the store's.
- Logging: an unparseable event was logged with the `FormatException` text, which quotes the payload (message
  content). Only the reason and offset are logged now. The idle-timeout trace is debug-only.

### Changed (voice end path; defensive, device check pending)
- Voice: a join still starting when the call was ended (for example a recovery rejoin racing "end") completed and
  left a room open; it is now abandoned. A microphone publish that finished after teardown releases its capture.
  After leaving a room the SDK sends livekit_client's `stopLocalRecording` on Android (the WebRTC "prewarm"
  capture that LiveKit starts for every track is otherwise closed only by WebRTC's own stop). Between "end" and
  leaving the room the microphone sends silence. Context: Huawei "mic reopens after end"; its root cause is not
  found and these changes are not proven to fix it. The late-publish release is not covered by a test.

### Added
- `package:star_sphere_sdk/testing.dart` (re-exports the core mocks).
- `apps/star_sphere_example`: generic integration example; in the workspace and `tool/check.sh`.
- Public API surface test, streaming benchmark (`star_sphere_core/test/perf`).

## 0.2.0: Star Sphere SDK

Branch `feature/star-sphere-sdk`, on top of `feature/effective-config` and `feature/voice-stability`.

### Renamed (compatible)
- Packages `nexa_*` → `star_sphere_*`; the old paths are deprecated re-export shims. Type aliases: `Nexa` →
  `StarSphere`, `NexaClient` → `StarSphereClient`, `NexaConfig` → `StarSphereConfig`, `NexaAuthProvider` →
  `StarSphereAuthProvider`. See [MIGRATION.md](MIGRATION.md).
- Intra-SDK dependencies are relative paths: one git or path dependency pulls in the rest.

### Added
- **Auth seam (AMEER client contract).** The host provider throws `StarSphereSignedOutException` for a signed-out
  user. The SDK stops renewing, closes chat and voice, and reports `StarSphereAuthState.signedOut`
  (`client.authState`). Any other provider failure is transient and retried with back-off.
- `StarSphereClient.signOut()`: closes sessions, drops credentials, clears cached conversation data on the device
  (history cache, pending tool calls, media files, current conversation). `resumeAuthentication()` re-arms the
  provider for the next sign-in.
- A session ended by the platform with `server_ended` triggers one immediate credential re-check through the
  host provider (single-flight). A `StarSphereSignedOutException` switches to the signed-out state at once; any other
  outcome keeps the previous behaviour. `user_ended`, `expired` and `quota_exceeded` do not re-check.
- `AuthenticationException.signedOut` and `.retryable` (additive named parameters).
- Headless chat: `client.createChat()` returns a `StarSphereChat`. `ChatState` and `ChatConnection` are exported.
- `client.listConversations()` and `client.conversationMessages()`.
- Automatic SSE → long-poll fallback after two early SSE failures without events (an HTTP error answer, or a stream
  that opened and then dropped with no event). Connection failures before any response do not count.
- `labeebSdkContractV1` constant; frozen-identifier pin test.

### Changed
- A host auth provider that throws (other than signed-out) is retried after 1 s and 3 s, and then surfaces
  `AuthenticationException(retryable: true)` (was: immediately, not retryable). An open chat now reconnects after
  such a transient failure. `NexaOverrides.authRetryDelays` tunes it.
- `X-Nexa-Sdk-Version: 0.2.0`.

### Security (Phase 9 review)
- `StarSphereConfig.validate` requires https for every gateway host. Plain http is allowed only for `localhost`,
  `127.0.0.0/8`, `::1` and `10.0.2.2`, with `NexaEnvironment.development` (before, https was enforced only in
  `production`). `StarSphereConfig.isLocalDevelopmentHost` exposes the rule.
- Voice token refresh: a server-supplied `token_refresh_path` that is not a relative path under the gateway base
  (scheme, authority, `//host`, `..`, backslash, fragment, control characters) is refused before any request,
  with a non-retryable `ContractViolationException`, so the bearer token cannot be sent to another host.

### Fixed
- A provider failure raised inside the HTTP interceptor was reported as a retryable `TransportException`, which made
  the chat reconnect, and call the provider, again and again. It now keeps its type.
- Reference gateway (dev infrastructure): message ids are unique across sessions.

### Merged from `main` (2026-11-28)
- **Recoverable agent errors.** One behaviour: only an explicit `fatal` error (neither `recoverable` nor `retryable`)
  ends the call. Any other error drops the reply, keeps the call listening with the microphone on, sets
  `NexaVoiceState.agentIssue` (a short "say it again" note in the voice view, cleared when the user or the assistant
  speaks, after `NexaVoiceOptions.agentNoticeDuration`, or on a new call) and emits `NexaVoiceAgentIssueOccurred`.
  A non-retryable error triggers one status `GET`; three in a row with no reply played end the call once. The
  voice-stability `NexaVoiceState.notice` / `NexaVoiceAgentIssue` event of `feature/voice-stability` are replaced by
  these (never released). The `client_event` signal and the `aec` event are unchanged.
- **Mute is silence only** (owner decision 2026-11-26): the published microphone track is disabled, not unpublished,
  and no `nexa.voice.listening` signal is sent for a user mute; a phone call hold still unpublishes and signals.
  `NexaVoiceOptions.muteGrace` is removed.
- **Effective configuration:** `configuration.profile_name` (production field) with `name` as fallback; all times UTC.
- Software AGC is off when the platform echo canceller runs (see `NexaAudioProcessingPolicy`).
- `NexaVoiceSignals.update()` reads `client_signals` of `session_state` / `resume` without resetting a running signal.

### Compatibility notes
- No new subclasses of the sealed `NexaException` or `NexaLifecycleEvent`, and no new `NexaErrorCode` values, so
  exhaustive switches in host code keep compiling.
- Fonts are bundled under `star_sphere_ui` (`package: 'nexa_ui'` in host `TextStyle`s must change).
