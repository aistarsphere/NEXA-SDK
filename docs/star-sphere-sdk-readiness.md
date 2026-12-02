# Star Sphere SDK: production readiness audit

Written 2026-11-28 against branch `feature/star-sphere-sdk`, created from `feature/effective-config` (643946b).
That branch contains `feature/voice-stability` on top of `origin/main` (b7b288d). This audit assumes both
unmerged branches are accepted.

**Contract:** the AMEER client contract (`docs/handoff/ameer-client-contract.md` in the platform repository).
**Platform side:** the implemented `labeeb.sdk/1` routes in the platform repository:
`python/gateway/src/nexa_gateway/api/{sdk_routes,conversation_routes,tool_routes}.py`,
`docs/sdk/labeeb-sdk-contract.v1.json` and `docs/handoff/mobile-star-sphere.md`.

Paths are relative to `packages/nexa_sdk/lib/src` (sdk) or `packages/nexa_core/lib/src` (core), as they were
**before** the Star Sphere rename (Phase C). After the rename the same files live under `packages/star_sphere_*`.

The table was written before any code change (commit ca60b39). The **Status** column was updated after the work landed, with the commit that implemented each fix.

## Summary

| # | Capability | Before (exists) | Gap vs the contract / platform | Fix | Status |
|---|---|---|---|---|---|
| 1 | Secure client auth through the host provider | Host seam `NexaAuthProvider.fetchSessionCredential()` returns an opaque `SessionCredential(token, expiresAt, scopes)` (core `auth/session_credential.dart:10-48`). `CredentialManager` caches it and collapses concurrent fetches (core `auth/credential_manager.dart:60-137`). The Dio interceptor adds `Authorization: Bearer` (sdk `data/network/dio_factory.dart:50-72`). No secret field exists in `NexaConfig`. The token is redacted in `toString`. | None for the seam itself. The token is treated as opaque: there is no `nxs_` prefix or length check (`grep nxs_` finds only docs and tests). | — | exists |
| 2 | Token renewal | Proactive: a credential inside `min(30 s, lifetime/4)` of expiry is re-fetched before use (`credential_manager.dart:74-96`). Reactive: one forced refresh and retry after a gateway 401 (`dio_factory.dart:74-106`). | Renewal happens on use, not on a timer. That is enough because the SSE/long-poll connect and every REST call ask for a valid credential, and LiveKit does not use the token after join. | — | exists |
| 3 | Signed-out vs transient failures | **Missing.** Every provider failure becomes a non-retryable `AuthenticationException` (`credential_manager.dart:117-128`). There is no exception the host can throw to say "signed out", no latch to stop renewing, and no signed-out state. | **Bug:** a provider failure inside the Dio interceptor reaches the mapper as `DioException(type: unknown, error: AuthenticationException)`. `_mapDio` unwraps only socket/HTTP errors (`data/network/error_mapper.dart:57-62`), so it becomes a **retryable** `TransportException`. `ChatBloc` then reconnects and calls the provider again (`features/chat/bloc/chat_bloc.dart:660-705`). | Add `StarSphereSignedOutException` for the host to throw. On it, `CredentialManager` latches: no further provider calls, cached credential dropped, `authState = signedOut`. The client then closes the chat session and voice call. Any other provider error is transient: retried with back-off (`transientRetryDelays`), then surfaced as `AuthenticationException(retryable: true)`, which the chat reconnect loop retries. The mapper now unwraps a `NexaException` carried by a `DioException`. A generation guard stops a fetch that was in flight during sign-out from repopulating the cache. | **added** (73cc8f4) |
| 4 | `signOut()` and shared-device isolation | **Missing.** `NexaClient.dispose()` (`nexa.dart:566-590`) ends the session and clears the credential. It leaves on-device data in place: the history cache file (`JsonFileHistoryStore`, `features/history/nexa_history.dart:146-189`), the pending tool-call store (`features/tools/labeeb_pending_store.dart:76-160`), captured or attached media (`nexa_device/lib/src/media_store.dart`, `nexa_media/`, not per account), and the conversation id. | Contract: `signOut()` closes chat and voice and clears every credential and all cached conversation data. The SDK never stores the subject. | `StarSphereClient.signOut()` ends the voice call and chat session (each bounded by a timeout) and latches and clears the credential. It cancels open chat views' streams and reconnect timers and resets their state. It forgets the conversation (including the pending `client_ref`) and clears media, tool calls and surfaces. It empties the history cache (memory and store), the pending store and the media store, and sets `authState = signedOut`. `resumeAuthentication()` re-arms the provider after the next sign-in (account switch without re-initialising). The installation id is app-scoped, not user data, and is kept. | **added** (73cc8f4) |
| 5 | Persistent conversations: list, history, restore | `LabeebSdkClient.conversations/conversation/messages/renameConversation/deleteConversation/clearConversations` (`data/labeeb/labeeb_sdk_client.dart:101-192`) match `GET/POST/PATCH/DELETE /v1/sdk/conversations[...]` and `GET .../messages?before_seq` (platform `conversation_routes.py:52-169`). `NexaHistoryController` provides the list, paging and deletion (`nexa_history.dart:352-671`). `NexaClient.resumeConversation(id)` (`nexa.dart:239-245`) makes the next chat session join `id` and load its earlier messages (`nexa.dart:297-325`). The conversation list page (`features/history/nexa_conversation_list_page.dart:12`) is the managed UI. | Without `history:` the headless path works through `client.api` and `resumeConversation`, but it is spread over the low-level client. | Headless convenience: `listConversations()`, `conversationMessages()` on the client (thin, over `api`). `resumeConversation` is unchanged. | exists; convenience **added** (081520d) |
| 6 | Session creation and restoration (attach to an existing conversation) | `SessionManager.start()` (`session/session_manager.dart:129-219`) creates `POST /v1/sdk/sessions` with `conversation_id` (`data/gateway/gateway_chat_transport.dart:54-90`, platform `sdk_routes.py:40-54,97-124`). The conversation is created once with a stable `client_ref` (`features/conversation/conversation_coordinator.dart:68-97`; the platform scopes `client_ref` per subject, `conversations.py:119-124`). A `410 session_expired` restarts on the same conversation (`chat_bloc.dart:540-555`). Voice calls create with the same `conversation_id` (`data/gateway/gateway_voice_provisioner.dart:41-53`). | A session start in flight during sign-out could adopt user A's conversation after the switch. | Sign-out generation guard in `SessionManager`: a start that completes after `signOut()` is ended and fails with `CancelledException`. | exists; guard **added** (73cc8f4) |
| 7 | Chat streaming: SSE and long-poll | SSE (`GET .../events/stream?after=`) and long-poll (`GET .../events?after&wait_ms`) in `GatewayChatTransport` (`gateway_chat_transport.dart:94-190`), selected by `NexaConfig.eventDelivery`. Events are ordered and de-duplicated by the sequencer and resumed from the last sequence. | **No automatic fallback:** a network or proxy that breaks streaming responses leaves the chat reconnecting over SSE until the attempts run out. | `GatewayChatTransport` switches to long-poll for the rest of its life after 2 consecutive SSE subscriptions that fail or close within 5 s without delivering an event. Only an HTTP error answer, or a stream that opened and then failed or closed with no event, counts. Connection failures before any response (offline, refused, gateway restart), auth, quota and rate-limit errors do not. The switch is logged as a warning. | **added** (0206921) |
| 8 | Voice sessions (LiveKit, `nexa.voice.v1`) | `NexaVoiceController` (`features/voice/nexa_voice_controller.dart`): `start` (258), `end` (297), mute, signed agent events, engine reconnect, `_recover` within the grant's reconnect grace (1385), app background/resume (`noteResumed` 240). Provisioning goes through the same Dio, so it gets the same auth and errors (`gateway_voice_provisioner.dart`). | Covered by the sign-out work (row 4). | — | exists |
| 9 | Reconnect and cancellation | Chat: exponential back-off resubscribe from the cursor, bounded by `maxReconnectAttempts` (`chat_bloc.dart:660-740`). Stop generation: `POST .../messages/{id}/cancel` (`chat_bloc.dart:557-575`, `gateway_chat_transport.dart:291`). Tool-call cancel (`labeeb_sdk_client.dart:96`). Subscriptions are cancelled with Dio `CancelToken`s (`gateway_chat_transport.dart:99-115`). | Transient credential failures were never retried (row 3). | Covered by row 3. | exists; **fixed** via row 3 (73cc8f4) |
| 10 | Managed interface (assistant UI) | `assistantView` (`nexa.dart:518`), `chatView` (447), `voiceView` (483), `openChat` (553), conversation list page, theme picker. | Not part of this work; the UI is unchanged. | — | exists |
| 11 | Headless interface | Voice is headless already (`client.voice`: state, events, start and end). Conversations go through `client.api`. `startSession()` / `endSession()` exist. | **No headless chat:** sending a message and observing the stream needs `ChatBloc`, which is internal (`features/chat/bloc`). | `client.createChat()` returns a `StarSphereChat` over the same `ChatBloc` used by the views. It offers `state`/`states`, `send`, `retry`, `stop`, `loadOlder`, `submitToolAction`, `answerPermission` and `close`. `ChatState`/`ChatConnection` are exported. | **added** (081520d) |

## Contract seam details

### Signed-out vs transient (`StarSphereAuthProvider.fetchSessionCredential()`)

| Host provider outcome | SDK behaviour |
|---|---|
| Returns a credential | Cached and used. `authState = authenticated`. |
| Throws `StarSphereSignedOutException` (contract: 401 after the AMEER refresh, `403 account_disabled` / `subject_blocked`) | No retry. Latched: no further provider call until `resumeAuthentication()`. The cached credential is dropped. Chat session and voice call are closed, and open chat views stop reconnecting. The caller sees `AuthenticationException(signedOut: true)` and `authState = signedOut`. Device data is **not** wiped automatically; the host calls `signOut()`. |
| Throws anything else (for example `503 star_sphere_unavailable`, a timeout or offline) | Transient. Retried after each delay in `transientRetryDelays` (default 1 s, 3 s). If all fail, the caller sees `AuthenticationException(retryable: true)`. The chat stream's automatic reconnect retries it with its own back-off. |
| Throws a `NexaException` | Passed through unchanged (existing behaviour). |

Only the host declares signed-out. A gateway `401` after the single forced refresh, or a `403`, stays an ordinary
`AuthenticationException`. The SDK cannot tell a revoked token from a misconfigured one.

**Behaviour change for existing hosts:** a provider error that used to fail at once now fails after the transient
retries (about 4 s by default; pass `transientRetryDelays: []` to keep the old timing). The surfaced
`AuthenticationException` has `retryable: true`. Hosts that only catch `AuthenticationException` see no type change.

### Host flow for AMEER (no SDK change needed)

The token response carries `application_id` and `base_url`, but `initialize` needs them in the config. The host
calls its token endpoint once after sign-in, builds the config from that response, and passes a provider that
calls the same endpoint again on every renewal. The first credential can be handed to the provider as a primed
cache. See `README.md` (Host integration).

## Consumer dependency path (before the rename)

The README never told consumers how to depend on the SDK. The packages are pub-workspace members
(`resolution: workspace`). Before this work, intra-SDK dependencies were hosted-style constraints (`nexa_core: ^0.1.0`),
so an external app needed path or git dependencies plus `dependency_overrides` for every package. The rename keeps
`packages/nexa_*` as valid packages, and the new packages use relative `path:` dependencies between themselves. A
consumer can therefore depend on one package path (git or path) and get the rest transitively. See the migration guide.

## Still missing / out of scope

- `hostActions` capability and the `host_action` event (platform: implemented additively, see
  `mobile-star-sphere.md` §4). They are optional for AMEER and not added here; adding a `NexaCapability` value is
  also a breaking change for exhaustive switches.
- `locale`/`X-Nexa-Locale` (BCP-47) instead of `language_tag` `en|ar`. The platform still accepts `language_tag`.
- No real-device or iOS build verification on this host; see the report.

## Phase C: naming (done)

- Packages: `star_sphere_{core,ui,realtime,device,assistant,sdk}` (0.2.0). `packages/nexa_*` are deprecated pure-Dart
  re-export shims (0.1.1) covering every public library. Intra-SDK dependencies are relative paths.
- Types: `StarSphere`, `StarSphereClient`, `StarSphereConfig`, `StarSphereAuthProvider`; the old names are deprecated
  typedefs. New types carry Star Sphere names (`StarSphereSignedOutException`, `StarSphereAuthState`,
  `StarSphereChat`).
- Frozen identifiers unchanged and pinned by `packages/star_sphere_sdk/test/contract/frozen_identifiers_test.dart`.
- `tools/legacy_consumer`: old imports and names compile and run through the shims.
- External consumers verified on this host, outside the workspace and offline:
  - path dependency on `packages/nexa_sdk` with `dependency_overrides` for the other `nexa_*` paths (the
    pre-0.2.0 setup): resolves and compiles;
  - a single path dependency on `packages/nexa_sdk` (failed before the rename): resolves and compiles;
  - a single git dependency (`path: packages/nexa_sdk`): resolves `star_sphere_*` transitively from the same
    repository and commit.

  Each produces only deprecation hints.
