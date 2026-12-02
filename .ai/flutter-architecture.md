# Star Sphere Flutter SDK and AMEER app — architecture

Last updated: 2026-12-01, from the code and `docs/audit/2026-11-30/ARCH.md` section 1. Read this before changing a package.
Companion files: `.ai/mobile.md` (AMEER app), `.ai/assumptions-and-blockers.md`, `docs/adr/` (0001–0004), `docs/contracts/`,
`MIGRATION.md`, `docs/sdk/FLUTTER_SDK_INTEGRATION_GUIDE.md`.

## 1. Workspace

One pub workspace with one root lockfile (`pubspec.yaml`; Dart ≥ 3.12, Flutter ≥ 3.44).

```
packages/star_sphere_core        pure Dart contracts and models (no Flutter import)
packages/star_sphere_ui          theme, localisation (en/ar), chat and voice widgets
packages/star_sphere_realtime    LiveKit (WebRTC) voice transport, call-audio plugin (Android/iOS)
packages/star_sphere_device      device tools: camera, location, pickers, share, recorder, media store
packages/star_sphere_assistant   Android in-call foreground service (Dart + Kotlin)
packages/star_sphere_sdk         the public SDK: facade, DI, session, gateway, chat, tools, interactions, voice, history
packages/nexa_*                  six deprecated shims; each re-exports its star_sphere_* package (MIGRATION.md)
(AMEER app)                      moved out 2026-12-01: `app/` in `aistarsphere/ameer`, uses these packages as a pinned git dependency
apps/star_sphere_example         generic host sample (mock chat and voice, a company token provider)
tools/nexa_reference_gateway     local scripted gateway (shelf); dev and test only, never deployed
tools/legacy_consumer            compiles against the nexa_* shims to keep them working
tools/aec_lab                    audio lab server (not in the pub workspace)
tool/                            bootstrap.sh, gen.sh, check.sh, ci.sh, e2e.sh, gateway.sh
```

All `star_sphere_*` packages are at 0.2.0 and move together. The shims are at 0.1.1.

## 2. Dependency direction (set by the pubspecs)

| Package | Depends on |
|---|---|
| `star_sphere_core` | nothing from the workspace |
| `star_sphere_ui` | core |
| `star_sphere_realtime` | core |
| `star_sphere_device` | core, ui |
| `star_sphere_assistant` | nothing from the workspace; optional |
| `star_sphere_sdk` | core, ui, realtime, device |

Rules:
* Never import `star_sphere_sdk` from another package. Never import Flutter in `star_sphere_core`.
* No package imports another package's `src/`. Each package has one barrel (`lib/<name>.dart`); core and sdk also have `testing.dart` (mocks).
* `livekit_client` belongs in `star_sphere_realtime`. The AMEER app's developer audio lab (in its own repository) is the one host that imports it directly.
* `star_sphere_sdk` depends on realtime and device (ADR 0003). Every host therefore links WebRTC, camera, geolocator and the other plugins, also a text-only host. The split keeps core pure Dart; it does not make the plugins optional.
* New code goes in `star_sphere_*`. Do not add code to a `nexa_*` shim.

## 3. Public API (`packages/star_sphere_sdk/lib/star_sphere_sdk.dart`)

* The barrel re-exports all of core and device, a `show` list of ui and realtime, and the SDK's own public `src/` files. Anything not exported is private.
* Hosts depend on `star_sphere_sdk` only (plus `star_sphere_assistant` when they want the Android in-call foreground service).
* Lifecycle: `StarSphere.initialize(config, auth, …) → StarSphereClient` → `startSession()` / `openChat(context)` / `chatView()` → `endSession()` → `dispose()` (`lib/src/nexa.dart`). A second `initialize`, also while one is pending, throws `ConfigurationException`. A late failure releases the half-built client.
* Names: `StarSphere*` is current. Many types are still named `Nexa*`. `Labeeb*` names are deprecated typedefs (`lib/src/compat/`).
* Errors reach hosts only as `NexaException` subtypes (sealed; `star_sphere_core/lib/src/errors/nexa_exception.dart`). `mapError` hides Dio (`lib/src/data/network/error_mapper.dart`). Gateway error codes are kept as strings.
* Navigation: `openChat` pushes a plain `MaterialPageRoute`. The SDK never depends on go_router or on a host router.
* Theming knobs for hosts are `NexaThemeOverrides` (seed colour, user bubble colour, corner scale 0.5–1.25, brightness) plus `setLanguage` / `setThemeMode`.
* Frozen identifiers (headers, contract ids, routes, channels, storage keys) are listed in `MIGRATION.md` §5 and pinned by `packages/star_sphere_sdk/test/contract/frozen_identifiers_test.dart`. Never rename them.

## 4. Composition and DI

* `StarSphere.initialize` builds an isolated `GetIt.asNewInstance()` per client (`lib/src/di/sdk_injector.dart`). Never use `GetIt.instance`. The only static is `StarSphere._client`.
* `SdkModule` (`lib/src/di/sdk_module.dart`) registers lazy singletons: logger, diagnostics, permission handler, `CredentialManager`, `Dio`, `NexaGatewayApi`, `ChatTransport`, `SessionManager`, `ConversationReducer`, voice transport, voice provisioner, `NexaVoiceController`. `ChatBloc` is the only factory.
* Tool calls, interactions, surfaces, media, device actions, history and conversations are fields of `StarSphereClient`, wired by hand in `nexa.dart`.
* `NexaVoiceController` is registered for every host, also text-only ones (ARCH-09 in the audit).
* `NexaOverrides` (`lib/src/nexa_overrides.dart`) swaps transports and the provisioner for tests and demos. It warns outside development.
* No second HTTP stack and no second state-management stack.

## 5. State management

Three styles. Each is consistent inside its area; keep it that way.
* `ChatBloc` (`lib/src/features/chat/bloc/`) for transcript and connection. Events are sealed and run sequentially. All message changes go through the pure `ConversationReducer` in core. Blocs never edit messages. Widgets never parse JSON.
* `ChangeNotifier` controllers for id-keyed state: tool calls, interactions, the active interaction, surfaces, media, the conversation coordinator, history.
* `NexaVoiceController` (`lib/src/features/voice/`): a plain class with stream controllers over the core `VoiceSessionMachine`. The machine is the only source of the displayed call phase.

Chat rules that still hold:
* Reconnect policy lives in the bloc, not the transport: back-off with jitter, resume from `EventSequencer.lastApplied`, up to `StarSphereConfig.maxReconnectAttempts`. Authentication, expiry and quota errors are never retried automatically.
* `ChatState.canSend` gates the composer, retry and the bloc. Retries reuse `client_message_id` (gateway idempotency).
* Time comes from `package:clock`, ids from `uuid`; both can be replaced in tests.

## 6. Chat contract `labeeb.sdk/1`

* Id: `labeebSdkContractV1` in `star_sphere_core/lib/src/config/contract_ids.dart`. Snapshot: `docs/contracts/labeeb-sdk-1/contract-1.0.0.json`. A contract test pins the SDK to it (`packages/star_sphere_sdk/test/contract/`).
* Session and event stream: `GatewayChatTransport` (`lib/src/data/gateway/`) over `/v1/sdk/sessions…`, by SSE or long-poll (`StarSphereConfig.eventDelivery`), through the Retrofit `NexaGatewayApi`.
* Everything else in the contract (conversations and history, assets, tool catalogue and tool-call lifecycle, interactions, voice messages, preferences, data deletion): `StarSphereSdkClient` in `lib/src/data/labeeb/labeeb_sdk_client.dart`.
* Event flow: gateway → `GatewayChatTransport` → `SessionManager` → `ConversationEvent.tryParse` (core). Text events go to `ChatBloc` and the reducer. Tool events (`ContractToolCallEvent`, progress, assets, `ui_presented`) skip the reducer and go to the tool-call controller. `interaction_presented` / `interaction_updated` go to the interaction controller.
* `ConversationEvent` is a sealed freezed union: discriminator `type`, snake_case keys. Every event carries `event_id`, `session_id`, `sequence`, `occurred_at`.
* `EventSequencer` drops duplicates, applies contiguous events, buffers early ones (window 64) and reports a gap so the bloc resubscribes.
* An unknown event type with a valid envelope becomes `UnsupportedEvent`; the reducer ignores it and the cursor advances. Input without an envelope is dropped and logged.
* The older proposed gateway contract (`docs/contracts/nexa-gateway-api.proposed.yaml`) is implemented only by the reference gateway.

## 7. Rendering generations (four exist side by side; ARCH-01..03)

1. `ToolResult` union + `NexaToolResultCard`. Fed only by `MockChatTransport` and the reference gateway.
2. `NexaSurface` ("dynamic surface"). Fed only locally (host theme picker, dev gallery).
3. `nexa.ui/1` documents (`ui_presented`), rendered by `NexaUiView` (`lib/src/features/dynamic_ui/`). Live in `labeeb.sdk/1`.
4. interaction/v1 (Dynamic Interactions). Live, opt-in.

Do not add a fifth. New server-driven UI goes through interaction/v1.

## 8. Dynamic Interactions (interaction/v1)

* Model in core: `star_sphere_core/lib/src/interaction/`. `InteractionDocument.parse` never throws, caps lists and accepts `https` URLs only. An unknown kind or schema is never rendered.
* Opt-in per renderer: `StarSphereInteractionsConfig` (proposal, form, cards) in `core/lib/src/config/interactions_config.dart`. The session requests one capability token per renderer; the gateway grants them. A granted session receives reviews as `interaction_presented` instead of the `ui_presented` confirmation card.
* Controllers in `star_sphere_sdk/lib/src/features/interactions/`: `StarSphereInteractionController` (state, revision, answers), `StarSphereActiveInteractionController` (one active surface, detents), snapshots store, call interactions.
* Answers carry the exact revision and are never retried. A stale revision is re-fetched, not resent. Confirm is held for an arming delay after present, update and restore.
* Widgets in `…/interactions/presentation/`: host (Peek / Sheet / Focus over the chat), surface, card, motion.
* The SDK is generic. Nothing in it names a provider, tool or domain: kinds, layouts, fields, lines, totals, money, images, badges and actions all come from the document.
* Reference: `docs/sdk/DYNAMIC_INTERACTIONS.md`; design status in `docs/sdk/DYNAMIC_INTERACTIONS_DESIGN_GAP.md`.

## 9. Live voice (`nexa.voice.v1`)

* Contract owned by the backend: `docs/contracts/voice-v1/`; id `voiceContractV1` in `core/lib/src/voice/voice_grant.dart`. SDK mapping: `docs/voice/`.
* Engine: `livekit_client` inside `star_sphere_realtime` (`LiveKitVoiceTransport`). Audio never passes through Dart.
* Flow: host permission → `SessionManager.start` (`liveVoice` must be granted) → `VoiceProvisioner.provision` (`GatewayVoiceProvisioner`, `POST /v1/sdk/voice/sessions`) → `transport.connect(grant)`. End: `DELETE` the voice session, then leave the room (`nexa_voice_controller.dart`).
* Grants are room-scoped participant tokens. No API key is on the device.
* Agent events arrive as sealed envelopes on a LiveKit data topic. The pure `VoiceEventPipeline` (core) verifies signature (Ed25519), session and gapless sequence before an event can change state.
* Public API: `StarSphereClient.voice`, `voiceView(...)`, `NexaVoiceOptions`, overrides for mocks.
* Call audio routing lives in `star_sphere_realtime` (`call_audio.dart` plus native code). The Android call foreground service is in `star_sphere_assistant` (`CallForegroundService.kt`).

## 10. Voice messages (recorded audio in chat)

* Reference: `docs/sdk/VOICE_MESSAGES_IMPLEMENTATION.md`.
* Opt-in: capability `NexaCapability.voiceMessages`, granted by the session, plus `client.voiceMessages` set by the host. Otherwise the composer is the text composer.
* Core: `VoiceMessagePart` on `ChatMessage`, WAV helpers and limits (`core/lib/src/conversation/voice_message.dart`, `voice_wav.dart`), reducer mapping.
* SDK: `lib/src/features/voice_messages/` (API, options, playback, recorder port). Upload the WAV as an asset, then send a message with `voice_asset_id` under the idempotency key. The recorder itself is in `star_sphere_device`.
* Playback downloads through the SDK's authorised Dio into a private temp file. No SDK playback starts during a live call.

## 11. Auth and credentials

* `StarSphereConfig` has no credential field. Only the host's `StarSphereAuthProvider.fetchSessionCredential()` supplies a short-lived opaque token, minted by the host's backend (`core/lib/src/auth/`).
* `CredentialManager` (core) caches it in memory only, refreshes ahead of expiry (within `min(30 s, lifetime/4)`), and collapses concurrent refreshes. `StarSphereSignedOutException` latches until `resume`. Other provider failures are transient and retried.
* The Dio auth interceptor (`sdk/lib/src/data/network/dio_factory.dart`) attaches the token and retries exactly once after a 401 with a forced refresh. `GatewayScope` sends the token only to the configured gateway.
* Tokens are never logged (`SessionCredential.toString` redacts; the log interceptor logs paths only).
* Headers: `X-Nexa-App-Id`, `X-Nexa-Sdk-Version`, `X-Nexa-Installation-Id`.
* AMEER app: Google sign-in → AMEER Backend session (kept in secure storage, `lib/ameer/ameer_session_store.dart`) → `AmeerAuthProvider` asks AMEER Backend for the Star Sphere token (`POST /v1/me/star-sphere/session-token`). The response also names the application and gateway. The app never holds a Star Sphere client key. Sign-out wipes app and SDK local data.
* Development token: from a secrets file through `--dart-define-from-file` (the host app's README; for AMEER: `app/README.md` in `aistarsphere/ameer`). Never add in-app token entry.

## 12. Permissions

* Microphone and other capability prompts go to the host through `NexaPermissionHandler` (`sdk/lib/src/permissions/`). The default denies.
* Device tools in `star_sphere_device` ask the OS through their own plugin where the plugin requires it (for example `location_tool.dart`).

## 13. What is app and what is SDK

| SDK (`packages/`, this repository) | AMEER app (`app/lib` in `aistarsphere/ameer`) |
|---|---|
| Chat, voice, tools, interactions, history, their widgets and strings | `ameer/`: sign-in, AMEER Backend API, session store |
| Generic contracts; no tenant, provider or brand names | `assistant/`: shell, router (go_router), settings, Android call-service bridge |
| Theme tokens and the approved override knobs | `brand/`: AMEER logo, palette, theme controller |
| | `desktop/`: macOS microphone permission and quit-during-call guard |
| | `dev/`, `playground/`: developer tooling only |

The app uses `star_sphere_sdk` and `star_sphere_assistant`. It imports `star_sphere_core` directly only for mocks and dev samples, and `star_sphere_realtime` only in the audio lab. Nothing depends on an app.

## 14. Localisation, theme and accessibility

* Strings: `packages/star_sphere_ui/lib/l10n/nexa_{en,ar}.arb`; generated files are committed under `lib/l10n/generated`. Never hard-code user-facing text in SDK widgets.
* `NexaChatView` installs its own `Localizations`, `Directionality` and `Theme`, so it works in any host.
* RTL: use the `…Directional` classes and `start` / `end`; never `left` / `right`.
* Colours change only in `ui/lib/src/theme/mocha_palette.dart`; a contrast test enforces ≥ 4.5:1 for text pairs. Fonts are bundled (`NexaTypography`); never `google_fonts` at runtime.
* Motion goes through `NexaMotion` (and `StarSphereMotion` for interactions) so reduced motion is respected.
* Touch targets ≥ 48 dp. Semantics labels on bubbles and buttons. Live regions for status changes.

## 15. Testing and tooling

* `tool/bootstrap.sh` (pub get) → `tool/gen.sh` (build_runner in core and sdk, gen-l10n in ui) → `tool/check.sh` (format, analyze, all tests) → `tool/e2e.sh [device] [test]`.
* Generated files are committed, so a fresh clone builds without running generators.
* New behaviour needs a test at the lowest layer that can express it. A transport change needs a contract fixture update.
* Contract tests pin the public surface and the wire ids (`packages/star_sphere_sdk/test/contract/`).
* Tests against the reference gateway are not service integration tests. Report them as "validated against the reference gateway".
* Lints: root `analysis_options.yaml`; packages include it and may only tighten it.

## 16. Environments

`NexaEnvironment.{development,staging,production}` only tunes defaults: verbose logging outside production, https enforced in production, mock transport warned outside development. The gateway base URL is supplied by the host (`StarSphereConfig.gatewayBaseUri`).
