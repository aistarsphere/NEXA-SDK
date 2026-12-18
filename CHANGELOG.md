# Changelog

## Unreleased: SDK hardening (branch `integration/sdk-hardening`)

Package versions and `X-Nexa-Sdk-Version` stay `0.2.0`. No wire identifier changed.

### Changed (interaction layer, 2026-12-03)
- Interactions take the whole conversation viewport by default (`StarSphereSurfaceLayout.fullViewport`): a layer
  that fades in place over the conversation, with the floating call control above it; no Peek, no drag-to-resize.
  The call screen's panel takes the space above the call controls. `adaptive` keeps the earlier detents. See
  [MIGRATION.md §14](MIGRATION.md).
- A review's or form's buttons sit at the lower edge of the layer (Sheet and Focus).
- Full list rows wrap their title with large system text.
- The chat's event stream is tried again every 20 s after its reconnect budget ran out on a retryable failure
  (found on device: an open review stayed disabled after the network came back); the lost-stream banner says so.

### Added (conversation-bound entity cards)
- `StarSphereReceiptEntities` (`client.receiptEntities`), `StarSphereEntityRef`, `StarSphereEntityResolver`: the
  receipts of one entity (an order placed, then its status read, then cancelled) are one card in the conversation;
  earlier receipts are its status history; a terminal entity is read-only history. The entity comes from the
  receipts' tool results through the host's resolver and is kept with the receipt's snapshot.
- `StarSphereEntityCard`, `StarSphereEntityHistoryLine`, `starSpherePlaceReceipts`; eight strings (en + ar).

### Changed (navigation during a live call)
- While a voice call is live, `resumeConversation(anotherId)` and `newConversation()` are refused with a
  `StarSphereConversationBlockedException`, and `history.delete` / `history.retryServer` of the call's own
  conversation, of every scope that includes it, of assets and of the device cache return
  `NexaDeletionOutcome.blocked` and delete nothing. Before, they ended the chat session the call's tools are joined
  to and reset the call's waiting requests, or left the call without its conversation. See
  [MIGRATION.md §13](MIGRATION.md) and docs/sdk/VOICE_LIFECYCLE.md, section 6.
- `resumeConversation(sameId)` and `endSession()` during a live call keep the call's tool calls, media and waiting
  requests.
- The SDK's pages explain a refused action instead of doing it (four new strings, en + ar).

### Added (navigation during a live call)
- `StarSphereClient.conversationSwitchBlock({to})`, `.conversationDeletionBlock(scope, {conversationId})`,
  `.canSwitchConversation`, `.callConversationId`; `StarSphereConversationBlock`,
  `StarSphereConversationAction`, `StarSphereConversationBlockedException`.
- `NexaHistoryController.deletionBlock(scope, {conversation})`, `.deletionGuard`; `NexaDeletionOutcome.blocked`.
- `StarSphereCallAttention.locationAction`: `voice.attention` also counts an approved location request that waits
  for the user (location services off, permission blocked, no fix). Diagnostics kind `location_action`.
- `StarSphereToolCallController.callEndedCode`, `StarSphereToolActivity.closedWithCall`; diagnostics
  `tool.call_ended_closed {count}`.

### Fixed (live voice)
- A call that ended with a consent or a device tool still waiting left it answerable: the next call showed "a
  request is waiting" for it and its card could still send an approval. Such requests are now closed for display
  when the call ends, also when it ends by a failure (which emits no `NexaVoiceEnded`).
- `interaction.surface_shown {surface: chat}` was recorded while the chat was mounted under the call page. It now
  means visible to the user.
- During a call the deletion sheet's buttons, the history's "Continue" button and the conversation list's "New
  conversation" button were under the floating call control; the sheet's actions overflowed at text scale 2.0.

### Changed (interaction surface: the whole conversation viewport)
- A Sheet takes what its content needs, up to the whole conversation viewport (it was capped at 85 %):
  `StarSphereInteractionStyle.sheetMaxHeight` defaults to `1.0`. On the call screen a review, detail or form opens as
  tall as its content and a list expands from 42 % to all the space above the call controls (the "42 % / 70 %"
  rule is superseded). See [MIGRATION.md §11](MIGRATION.md) and docs/sdk/DYNAMIC_INTERACTIONS.md ("The surface").
- The surface, the chat's composer and Focus stay above the host's floating call control
  (`StarSphereCallControlInsets`); every answer button stays visible and tappable, with the keyboard up too.
- Surfaces fade while they rise and leave (existing motion tokens; reduced motion: 120 ms fades).
- The chat's view of its surface (minimised, expanded, opened chip, closed details) is kept with the conversation:
  a chat opened again on the same session shows the same surface once.

### Added (interaction surface)
- `StarSphereActiveInteractionController(keepViewState:)`.
- Diagnostics `interaction.surface_shown {interaction_id, kind, detent, surface}` and
  `interaction.surface_hidden {interaction_id, reason}` (ids only), through
  `StarSphereInteractionController.noteSurfaceShown` / `noteSurfaceHidden`.

### Fixed (interaction surface)
- A long review that ended (cancelled, expired, superseded) overflowed the surface while it left.
- At large text the docked surface could push past the composer (the chat assumed a 96 px composer); it is now
  bounded by the space that is there.
- On the call screen a review footer taller than the panel was cut; with a connection banner and a progress phrase
  at 200 % text the call body overflowed. The footer scrolls and the panel takes what is left.

### Changed (live voice: a call belongs to the client, not to its page)
- Closing the call page (its close button, the system back button, a popped or replaced route) no longer ends the
  call, and neither does closing the chat that had taken the call over. A call ends by a hang-up, a failure, the
  platform or the app's exit. `assistantView(endCallOnPop: true)` keeps the earlier behaviour. See
  [MIGRATION.md §10](MIGRATION.md) and [docs/sdk/VOICE_LIFECYCLE.md](docs/sdk/VOICE_LIFECYCLE.md).
- Opening the call view on a running call attaches to it: no second create, room or microphone track.

### Added (live voice)
- `StarSphereCallOverlay`: mounted once above the host's navigator, it floats the call pill (state, time, mute,
  hang-up, tap to reopen the call) over every route while a call is live, above the keyboard and the safe area, and
  hides while a call view or the chat's pill is on screen. `StarSphereCallControlInsets` reports the space it takes.
- The pill marks a tool approval or a review of the call that waits while no screen draws it
  (`voice.attention`; diagnostics `voice.request_unseen` / `voice.request_shown`, ids only). Nothing is answered.
- A failed call stays in the overlay's pill with "Call again" and "Dismiss".

### Fixed (live voice: `429 rate_limited` on the call after a force-stop during a call)
- A call that died with its process left its voice session open on the platform, which refused the next create
  until the session expired there (about a minute). With `StarSphere.initialize(voiceSessionStore:)` the client
  remembers the open voice session (id and an ends-by time only, per account) and `DELETE`s it before the next
  create. A create that is refused all the same fails with its typed error as before; nothing is retried in a loop.

### Fixed (Android call service: the task swiped away during a call)
- The service told Flutter and stopped at once, so the process could die before the call was ended on the platform.
  It now waits for the host's `callEnded()` (at most 5 s; best effort, the stored voice session is the fallback).
  `NexaCallServiceBinding` is the host wiring.
- A call that nothing holds is ended when the Flutter engine is detached (`endReason: detached`).

### Fixed (location: "location services off" arrived after the request was dead)
- With the permission granted and the device's location services off, Allow on the location card answered the
  platform `failed` at once; the "Open settings" action came after it, so turning location on changed nothing and
  the assistant had already said it could not get the location. The approved request is now a state machine that
  **waits** where the user can fix the device (location services off, permission refused for good, no fix in time)
  and **resumes by itself** when the app comes back or the switch changes, bounded by the call's `deadline_at`.
  It is still answered once; a call the platform closed meanwhile is never answered and no fix is read for it.
  See `docs/sdk/LOCATION_REQUEST_FLOW.md`.

### Fixed (chat session lifecycle: `429 rate_limited` on session create after restarts)
- The open chat session was kept in memory only, so every kill, crash, reinstall or hot restart opened another
  session and left the old one open on the platform for up to an hour; five restarts within the hour exhausted the
  platform's limit of open sessions per user. With a session store the next launch continues the session it
  already has.

### Fixed (opening the same conversation again ended its session)
- `resumeConversation(id)` ended the chat session and created another one even when the live session already
  belonged to that conversation: a host that leaves its chat page for a conversation list and opens the same
  conversation again sent a `DELETE` and a `POST /v1/sdk/sessions` per visit, and a review, list or form waiting in
  that session was cancelled with it. The session is now **kept** in that case (still the active one, not expired,
  client not signed out): nothing is ended, created or cleared, what is open stays answerable (a review keeps its
  revision, payload version and Confirm hold), and the chat opened next shows the earlier messages and the
  session's events once, also for a reply that is still streaming. As after a restart with a session store.
- Unchanged: `resumeConversation(otherId)`, `newConversation()`, `endSession()`, sign-out, an expired or ended
  session and a conversation found gone behave as before (end, clear, create on the next start).
- A kept session the platform ended while no chat was following it: the chat opened next carries on in one new
  session of the conversation (not for an end for the account or its quota).
- Tool calls: a history page that names the request of a call still live in the current session (waiting for the
  user, or its device tool running) no longer takes it over; its result was not sent.
- Diagnostics: `session.kept` `{session_id, reason: same_conversation}`.
- Testing: `MockChatTransport.emitWire(sessionId, type, fields)` emits an event from its wire fields.

### Fixed (an `invoke` / `more` that presented nothing gave no feedback)
- An accepted `invoke` or `more` answered with `invoked {status: "succeeded", interaction_id: null}` and no
  `interaction_presented` after it left the list or detail as it was, with no word to the user. The card now shows
  an inline, non-blocking line: new built-in text `ixInvokeNothing` (EN "Nothing to show for this.", AR
  "لا يوجد ما يمكن عرضه.") for `succeeded`, the existing `ixSendFailed` for `failed`. Any other status shows
  nothing (the set is open; the result may still arrive). Never retried by the SDK; the control is usable again;
  the line goes on the next answer or when an interaction of that tool call is presented. See
  [docs/sdk/DYNAMIC_INTERACTIONS.md](docs/sdk/DYNAMIC_INTERACTIONS.md).

### Added (session store)
- `StarSphere.initialize(sessionStore:)`, `StarSphereSessionStore`, `StarSphereSessionRecord`,
  `InMemorySessionStore`, `JsonFileSessionStore.forAccount(directory, applicationId:, accountKey:)` (file
  `session_<12 hex>_<12 hex>.json`; an empty account key keeps nothing) and `JsonFileSessionStore.deleteAll`.
  See [docs/sdk/FLUTTER_SDK_INTEGRATION_GUIDE.md](docs/sdk/FLUTTER_SDK_INTEGRATION_GUIDE.md), section 1.4.
  Without a store nothing changes.
- The record holds the session id, conversation id, expiry, last applied event sequence, granted capabilities and
  a hash of the creation inputs. Never a token or message content.
- First start of a process: the stored session is continued when it is not within 60 s of its expiry, its creation
  hash matches and it belongs to the conversation in use; otherwise it is ended on the platform (bounded `DELETE`)
  before one session is created. With no conversation chosen the app continues the stored session's conversation
  (earlier messages shown as after `resumeConversation`): **a visible change for hosts that pass a store**, which
  used to get an empty new conversation after a restart.
- `signOut()` removes the record and stops writing to that store for the rest of the client's life.
- Diagnostics: `session.adopted`, `session.adopt_failed`, `session.orphan_ended`, `session.orphan_end_failed`,
  `session.record_written`, `session.record_cleared`, `session.create_rate_limited`, `session.create_deferred`,
  `session.store_failed` (ids, states and counts only).

### Changed
- After a `RateLimitedException` from session create, `startSession()` (and the chat and voice starts that use
  it) send no further create until its `retryAfter` is over: they fail at once with the same typed error carrying
  the time left. With or without a session store.
- Known and by design: a process that dies between the platform's create and the store write leaves one session
  that is not remembered; it expires on the platform.
- Testing: `MockChatTransport` now enforces the platform's limit (5 open sessions per subject, 1 h TTL,
  `RateLimitedException(retryAfter: 30 s)` beyond it; `maxSessionsPerSubject = null` turns it off), answers an
  expired session as expired, and reports a refused event stream through the stream.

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
