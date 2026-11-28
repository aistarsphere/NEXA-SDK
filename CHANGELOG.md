# Changelog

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
