# QA and performance audit (2026-11-30)

Branch `feature/dynamic-interactions`. Read at `a27c49d`; paths are written as of `a84e0a5` (the app folder moved
from `apps/nexa_example` to `apps/ameer-assistance-app`; contents and line numbers are the same).
Read-only audit. Performance findings are from reading the code; none was measured on a device. Each names what to
measure. Test timings were measured on this Mac by running single files.

## 1. How it works

**Gates.** `tool/check.sh`: `dart format --set-exit-if-changed`, `flutter analyze packages apps tools`, `dart test`
for core and the reference gateway, `flutter test` for ui, realtime, device, assistant, sdk, `tools/legacy_consumer`,
the AMEER app and `star_sphere_example`. `tool/ci.sh`: `check.sh`, then generated files in sync, a debug APK and the
Kotlin unit tests. `.github/workflows/ci.yml` calls `ci.sh` but is not enabled (no remote CI).
`tool/e2e.sh` starts the reference gateway (and `livekit-server` when installed) and runs
`apps/ameer-assistance-app/integration_test` on a device or simulator. Nothing runs it automatically.

**Test levels.**
- Unit, pure Dart: core (reducer, sequencer, credential manager, voice machine, contract parsers).
- Unit and widget with mocks: sdk (72 files), ui (8), app (29). Most sdk tests build a real `StarSphereClient` over
  `MockChatTransport` / `MockRealtimeVoiceTransport` and wait in real time (`waitFor` polls every 10 ms,
  `settle()` sleeps 30 ms).
- Socket integration: `packages/star_sphere_sdk/test/integration/*` run the real Dio client against the in-process
  reference gateway (`tools/nexa_reference_gateway`).
- Live: `test/live/labeeb_live_test.dart` (5 tests) against production, only with `NEXA_REAL_BACKEND`.
- On device: 4 files, 6 tests in `integration_test/` (chat journey, voice journey, device tools, real-backend voice).
- No golden tests anywhere. No coverage run since 2026-11-18.

**Contract fixtures.**
- `voice-v1/handoff-1.0.0-4cd5247`: every file is hash-checked against `MANIFEST.json`; errors, REST bodies, event
  streams and verification vectors are replayed (`voice_events_v1_test.dart`, `gateway_voice_provisioner_test.dart`).
- interaction/v1: vendored in `packages/star_sphere_core/test/fixtures/interaction_v1`, replayed by
  `interaction_contract_test.dart` and `interaction_widgets_test.dart`.
- `labeeb-sdk-1/contract-1.0.0.json`: read only by the reference gateway (it serves it). No SDK test reads it.
- `docs/contracts/fixtures/conversation_events.sample.json`: parsed by `event_contract_test.dart`, "does not throw" only.

**Chat runtime (what the performance findings refer to).**
- `ChatBloc` runs every event type through one shared FIFO (`_sequential`). Stream events pass the
  `EventSequencer` (order, duplicates, gaps), then `ConversationReducer`; one `ChatState` is emitted per batch.
- The stream is SSE (`receiveTimeout` zero) with a long-poll fallback after two early SSE failures. On an
  interruption the bloc reconnects from the last sequence (`after=`), delay `750 ms × 2^(n-1)`, cap 15 s, 5 attempts.
- `_ChatBody` (`nexa_chat_view.dart`) is one `BlocConsumer` over the whole view. Its listener scrolls, announces and
  writes the history cache; its builder rebuilds the timeline list (`ListView.separated`, lazy).
- Persistence: history cache (one JSON file, 50 conversations × 100 messages), pending tool calls, interaction
  snapshots (bounded, read in an isolate), voice recordings in the SDK temp folder.

**Start-up (AMEER).** `main()`: crash handlers → binding → logo asset → support directory → theme file → `runApp`
(sign-in gate) → `controller.start()` in the background: secure-store read → AMEER grant over the network →
`StarSphere.initialize` → signed-in app. Opening a chat: credential → conversation → `POST /sessions` → subscribe →
first history page.

## 2. Coverage map and skipped tests

| Behaviour | Where tested | Level | Gap |
|---|---|---|---|
| Send, stream, cancel, complete | `chat_bloc_test`, `reference_gateway_integration_test` | unit, socket | none found |
| Retry and idempotency key | `chat_bloc_reliability_test`, `reference_gateway_integration_test` (429 → same key) | unit, socket | `idempotency_conflict` (409) never exercised |
| SSE reconnect and resume (`after`) | `chat_bloc_reliability_test`, `event_sequencer_test`, `gateway_chat_transport_test` | unit | repeated idle closes without events (QA-01); silent stream (QA-10) |
| History list, paging, resume | `chat_history_paging_test`, `conversation_list_test`, `conversation_restore_integration_test` | unit, socket | first page fails on resume (QA-09); refresh during load-more (QA-20) |
| Interactions: lifecycle, revisions, arming, supersede, expiry | `interaction_controller_test`, `interaction_states_test`, `interaction_widgets_test`, `active_interaction_test` | unit, widget | on device only through the dev preview (see §5) |
| Interactions: restore from snapshot | `interaction_snapshot_store_test`, `interaction_snapshots_test` | unit | none found |
| Voice state machine | core `voice_session_machine_test`, sdk `voice_controller_test` (86 tests) | unit | real LiveKit path skipped (QA-06); stale end-order test (QA-04) |
| Voice messages: record, upload, retry, transcript | `voice_message_bloc_test`, ui `voice_message_test`, `chat_voice_message_view_test` | unit, widget | no live or socket test (platform switch off) |
| Auth lifecycle | core `credential_manager_test`, sdk `token_lifecycle_test`, `token_scope_test`, app `ameer_auth_provider_test` | unit | on device partly (see §5) |
| Sign-out wipe | `sign_out_test`, `sdk_temp_files_test`, app `ameer_session_controller_test` | unit | different account on device not tested |
| RTL and l10n | Arabic / RTL cases in 24 test files; `large_text_test`; `theme_contrast_test` | widget | no goldens (QA-08) |
| Contract pinning | voice-v1 and interaction/v1 fixtures replayed | unit | labeeb.sdk/1 snapshot not pinned (QA-05) |
| Performance | core `streaming_benchmark_test` (reducer only) | unit | no rebuild, frame or memory test (QA-19) |

### The 13 skipped tests (sdk)

| Count | File | Why |
|---|---|---|
| 7 | `test/integration/voice_provisioning_integration_test.dart:94-216` | `markTestSkipped('livekit-server not running')`: needs a local `livekit-server` |
| 5 | `test/live/labeeb_live_test.dart:61-179` | `skip: !_live`: production checks, need the developer's secrets file |
| 1 | `test/features/voice_end_order_test.dart:94` | repro written for REL-04 on 2026-11-18; still fails with `--run-skipped`, but it now contradicts the contract order and a passing test (QA-04) |

## 3. Findings

| ID | Class | Sev | Finding | Evidence path:line | Proposed action (smallest safe change) | Risk of the fix | Confidence |
|---|---|---|---|---|---|---|---|
| QA-01 | DEFECT | S2 | The chat's reconnect counter is reset only when an event arrives. A stream the server closes while idle is reported as an error and counts as an attempt. Five idle closes with no event in between end in `disconnected` with "Lost connection", and from the second one a `GET` conversation probe is sent each time (guarded only while one is in flight). The long-poll fallback does not step in: it counts only streams that end within 5 s. The call follower treats the same case as "always follow again". Whether production closes idle streams often enough is not known from the code. | `packages/star_sphere_sdk/lib/src/features/chat/bloc/chat_bloc.dart:369-372`, `:844-848`, `:887-890`; `packages/star_sphere_sdk/lib/src/data/gateway/gateway_chat_transport.dart:238-246`, `:76-92`; probe `chat_bloc.dart:621-642`; contrast `features/interactions/star_sphere_call_interactions.dart:53-56`; comment "reconnects routinely (idle closes)" `features/chat/presentation/nexa_chat_view.dart:526` | First add a bloc test: six subscriptions that open and close cleanly with no event must leave the chat connected. Then reset the counter when a stream had opened (HTTP 200) and stayed open longer than the back-off. Measure on device: leave a chat idle 15 min, count `chat.reconnect_scheduled` and the final state. | Low. A server that accepts and drops at once must still hit the budget; keep counting closes shorter than the back-off. | Medium (code path certain; production idle interval unknown) |
| QA-02 | DEBT | S2 | Every change of the message list (each streamed delta, each status change) rewrites the whole history cache: sort, `jsonEncode` of up to 50 conversations × 100 messages, and a file write on the main isolate, then `notifyListeners`. There is no debounce and no "unchanged" check. The writes are not serialised, so two can overlap on one file; a damaged file is read back as empty without a log. Production sends replies in one piece today (`deltas: 0`), so the cost is a few writes per turn now and one per token once streaming is on. | `features/chat/presentation/nexa_chat_view.dart:1293-1299`; `features/history/nexa_history.dart:557-577`, `:636-650`, `:183-190`, `:177-179` | Skip the write when the recorded messages equal the cached ones; write only when a message completes; chain writes on one future. Measure: file writes per reply and main-isolate time in `_persist` with a 50 × 100 cache (profile build, timeline). | Low. Cache only; the server owns history. | High |
| QA-03 | DESIGN-GAP | S2 | All chat events share one FIFO, and two handlers await the network inside it: sending a message and loading an older page. While one waits (up to the 30 s receive timeout) stream events, Stop, reconnect and sign-out handling queue behind it. A slow history page freezes the live reply; Stop cannot act during a hung send. | `features/chat/bloc/chat_bloc.dart:51-79`, `:107-110`, `:302-326`, `:563-572`; timeouts `packages/star_sphere_core/lib/src/config/nexa_config.dart:42-45` | Smallest: run the older-page request outside the queue and re-enter with a result event (the pattern `ChatVoiceUploadFinished` already uses). Add a test: an older page that never answers must not delay a delta. Measure: time from Stop tap to the `cancel` request with a slow send. | Medium. Ordering between a prepended page and live events must stay correct; the dedup by id in `_withOlder` already covers it. | High (code); impact depends on network |
| QA-04 | DEBT | S3 | The skipped REL-04 test is stale and contradicts the code's intent. It demands that the room is left before the server `DELETE` answers. The voice-v1 contract orders the steps: stop capture, `DELETE`, then disconnect; the controller now silences the microphone track first, then `DELETE`, then disconnects, and a passing test is titled "user end: DELETE before leaving the room". What remains of REL-04 is that the room (and the OS microphone indicator) stays up while a slow `DELETE` is pending. | `packages/star_sphere_sdk/test/features/voice_end_order_test.dart:60-97`; `packages/star_sphere_sdk/lib/src/features/voice/nexa_voice_controller.dart:2075-2088`; `packages/star_sphere_sdk/test/features/voice_controller_test.dart:1700`; `docs/contracts/voice-v1/handoff-1.0.0-4cd5247/session-lifecycle.md:37-38` | Rewrite the skipped test to assert what is intended (the track is silenced before the `DELETE` is sent) and unskip it, or delete it. DECISION for the voice owner: bound the `DELETE` wait on end (a short timeout) so the room is not held for up to 30 s. Close REL-04 in the tracker either way. | Low | High (ran with `--run-skipped`: fails at `:88`; code and contract read) |
| QA-05 | DEBT | S2 | The SDK is not pinned to the deployed labeeb.sdk/1 contract. No test in the gate reads `contract-1.0.0.json` (15 SSE events, 35 endpoints, 42 error codes): the only check is the live test's `id` assertion, skipped by default, and the "`errors.codes` snapshot test" listed in the QA plan §4 does not exist. The snapshot is dated 2026-10-28 and has no interaction events, interaction endpoints or voice-message shapes, which the SDK now implements. Its `examples.dir` (`docs/sdk/examples`) does not exist. The only replayed chat fixture is the older "proposed" format and the test asserts only that parsing does not throw. The 2026-11-30 `session_ended {reason: voice_ended}` incident is this gap in practice. Error codes `idempotency_conflict`, `conversation_limit_reached`, `asset_limit_reached`, `payload_too_large` appear in no test and no lib file. | `docs/contracts/labeeb-sdk-1/contract-1.0.0.json`; only reader `tools/nexa_reference_gateway/lib/src/server.dart:764`; `packages/star_sphere_core/test/contracts/event_contract_test.dart:10-13`, `:154-163`; `packages/star_sphere_sdk/test/live/labeeb_live_test.dart:57-61`; `docs/mobile/MOBILE_QA_MASTER_PLAN.md` §4 ("Error codes"); `docs/qa/evidence/2026-11-30/token-lifecycle/README.md` ("Also seen") | Add one core test that loads the snapshot and checks: every `events.sse` type parses to a known event; every `errors.codes` entry maps to the documented retryable flag; every endpoint path the SDK calls is in `endpoints`. PLATFORM part: ask for a current snapshot with interactions and voice messages, and the example payloads. | Low. Test only. May expose real mapping gaps. | High |
| QA-06 | DEBT | S2 | The gate is weaker than it looks. (a) CI is not enabled and pins Flutter 3.44.4; local work uses 3.47.7. (b) Seven voice-provisioning tests skip silently when `livekit-server` is absent, so the suite is green without the real LiveKit path ever running. (c) The six on-device integration tests are in no gate; the last recorded run is before 2026-11-18 ("NOT RUN this round") and they were only path-edited since. (d) `tool/perf.sh` and `docs/qa/perf-baseline.md`, named by the QA plan, do not exist (PERF-04, MISS-07 still open). | `.github/workflows/ci.yml:1-2`, `:21`; `packages/star_sphere_sdk/test/integration/voice_provisioning_integration_test.dart:94`; `tool/e2e.sh`; `docs/mobile/MOBILE_QA_MASTER_PLAN.md` §2 Q9; `docs/mobile/ENGINEERING_QA_REPORT_2026-11-18.md` §5, §10.3 | Align the CI Flutter version; make `ci.sh` fail (or print a loud summary line) when the livekit tests skipped; run `tool/e2e.sh` once on the Nubia before release and record it. DECISION for the owner: enable CI or not. | Low | High |
| QA-07 | DEBT | S3 | Plain `test()` cases wait in real time (`testWidgets` has a fake clock, but the voice lifecycle tests leave it through `runAsync`). Only 2 files use `fakeAsync`. 94 `settle()` sleeps and about 40 fixed sleeps of 100–900 ms are followed by an assertion, several of them "nothing happened" checks that pass by timing. Slowest single tests: 15.0 s (waits for a real 15 s back-stop), 3.3 s ×3, 2.4 s, 2.1 s. Under a loaded machine the short sleeps can flip. | `packages/star_sphere_sdk/test/helpers.dart:49-64`; `test/features/voice_controller_test.dart:1682-1698` (15.0 s, `capBackstop`); `test/security/token_lifecycle_test.dart:142` (2.1 s); `test/integration/reference_gateway_integration_test.dart:259` (2.2 s); `test/features/voice_signals_test.dart:391`, `:470`, `:513`, `:545`; `test/features/voice_early_mic_test.dart:183`, `:268` | Inject the clock where the code already allows it: make `capBackstop` an option the test sets to milliseconds; give `CredentialManager` a clock in the two expiry tests. Leave the bounded `waitFor` polls. Measure: sdk suite wall time before and after; run the voice files 20 times in a row to find flips. | Low. Test code, plus one constructor parameter. | High (timings measured) |
| QA-08 | DESIGN-GAP | S3 | There are no golden tests, though the QA plan expects RTL goldens (T-M01-03). RTL and Arabic are checked by widget assertions only, so mirrored layout, clipping and the visual fixes of 2026-11-30 are held by screenshots taken by hand. | no `matchesGoldenFile` in the repo; `docs/mobile/MOBILE_QA_MASTER_PLAN.md` T-M01-03 | Add a small set (chat Peek, Sheet, review Focus, voice panel; Arabic and English; light and dark) with a bundled font. DECISION: goldens need one pinned Flutter version and host OS. | Low. Maintenance cost on every visual change. | High |
| QA-09 | DEFECT | S2 | COR-05 from the 2026-11-18 report is still open. When the first history page of a resumed conversation fails, the "resume pending" flag is already cleared and the error goes only to diagnostics: the conversation opens empty with no message and no retry. No test covers it. | `features/chat/bloc/chat_bloc.dart:256-273` | Restore the flag on failure and surface the failure through the existing older-page path (keep a cursor so "load older" retries). Add a bloc test: first load fails, second succeeds. | Low | Medium-high (not re-run; read at the code) |
| QA-10 | DEBT | S2 | REL-09 is still open: the SSE request has no receive timeout and no idle watchdog. If the connection stalls without closing (a dead NAT mapping), the chat shows "connected" and the typing dots for ever. The reference gateway sends a keep-alive comment every 15 s; whether production does is not recorded. | `data/gateway/gateway_chat_transport.dart:197-206`; `data/gateway/sse_decoder.dart:52`; `tools/nexa_reference_gateway/lib/src/store.dart:13` | PLATFORM question first: does the gateway send keep-alive comments, and how often. If yes, cancel and reconnect after about three missed intervals (the decoder already sees comment lines). Test with a silent stream. | Medium. A wrong interval causes reconnect churn; make it a config value. | High (code); server behaviour unknown |
| QA-11 | DEBT | S3 | The chat view rebuilds as a whole on every state. The `BlocConsumer` has no `buildWhen`; the builder rebuilds the timeline (with a sort when media, snapshots or dividers exist), the layout, both interaction hosts and the composer. Each visible row gets the whole `ChatState`, so none can be skipped, and message rows have no key. Each visible assistant bubble re-parses its Markdown on every rebuild. Other triggers of the same full rebuild: interaction, media and call notifications, and scroll edge changes. Latent today because replies arrive in one piece. | `features/chat/presentation/nexa_chat_view.dart:1264`, `:1302-1304`, `:841-857`, `:989-1002`, `:1486-1491`, `:555`, `:822`; `packages/star_sphere_ui/lib/src/components/nexa_rich_text.dart:49` | Pass rows only what they use (message, its tool calls, two booleans) so unchanged rows are equal; key rows by message id; cache the parsed blocks per text in the bubble. Measure in a profile build with the reference gateway (`--delta-ms 20`) and 200 messages: rebuild count per delta, build and raster frame times. | Medium. Touches the main view; keep behaviour identical and rely on the widget tests. | High (code); cost not measured |
| QA-12 | DEBT | S3 | Images in scrolling rows are decoded at full size. Attachment thumbnails (220, 64 and 56 px) use `Image.file` / `Image.network` with no `cacheWidth`; the picker allows up to 2560 px wide, about 20 MB decoded per image. Tool and dynamic-UI images use `Image.memory` / `Image.network` the same way. `File(path).existsSync()` runs in `build`. The interaction rows already set `cacheWidth`. | `features/media/nexa_media_widgets.dart:142-145`, `:730-731`; `features/tools/labeeb_tool_call_card.dart:820`; `features/dynamic_ui/nexa_ui_view.dart:742`, `:757`; `features/dynamic_ui/nexa_surface_view.dart:1022`, `:1349`; good example `features/interactions/presentation/star_sphere_interaction_text.dart:197-202`; `packages/star_sphere_device/lib/src/device_ui.dart:20-24` | Set `cacheWidth` to the shown width × device pixel ratio. Measure: image cache bytes and heap after a chat with 10 photos (DevTools memory). | Low | High |
| QA-13 | DEBT | S3 | Reconnect back-off has no jitter: 750 ms, 1.5 s, 3 s, 6 s, 12 s, the same on every device. After a gateway restart all clients retry in step. The call's interaction follower and the voice-message upload retry use the same kind of fixed steps. | `features/chat/bloc/chat_bloc.dart:939-946`, `:1210`; `packages/star_sphere_core/lib/src/config/nexa_config.dart:54-58` | Add ±20 % random jitter in `_backoff` (seedable for tests). | Low. Tests that assert exact delays need the seed. | High |
| QA-14 | DEBT | S3 | Requests have a connect and a receive timeout but no send timeout. An upload (attachment up to 10 MB, voice message) on a stalled link never times out by itself. Voice uploads have a cancel button; attachment uploads rely on the user leaving. | `data/network/dio_factory.dart:19-20`; `data/labeeb/labeeb_sdk_client.dart:331-337` | Set `sendTimeout` on the upload requests only (for example 60 s), mapped to the existing retryable `NetworkException`. | Low. A very slow but moving upload must not be cut: Dio's send timeout is per chunk gap, verify with a throttled test. | Medium |
| QA-15 | DEBT | S3 | Voice-message recordings are never pruned. Sent takes stay as 16 kHz WAV (about 1.9 MB per minute) in the SDK temp folder for local playback, with an index that only grows. They go only on sign-out, on deleting an unsent take, or when the OS clears temp. Finishing a take also reads, trims and scans the whole file on the main isolate. Latent: the feature is not granted in production. | `features/voice_messages/star_sphere_voice_recorder_port.dart:13-22`, `:63-86`, `:186-200`; `features/tools/sdk_temp_files.dart:42-45`; `features/chat/presentation/nexa_chat_view.dart:386` | Cap the folder (for example 50 MB or 30 days, oldest first; the bubble already handles a missing local file by using the server asset). Move `finalise` into `Isolate.run`, as the snapshot store does. Measure: folder size after 50 messages; main-isolate time of `finalise` for a maximum-length take. | Low | Medium-high |
| QA-16 | DEBT | S3 | Per-tick rebuild scope in voice messages. Every voice bubble listens to the one shared playback state and rebuilds its whole body on each position update, including bubbles that are not playing. The recorder ticks every 100 ms and notifies the whole composer. | `packages/star_sphere_ui/lib/src/components/voice/nexa_voice_message_bubble.dart:114-121`; `packages/star_sphere_ui/lib/src/components/voice/nexa_voice_recorder.dart:257-266`; `features/voice_messages/star_sphere_voice_playback.dart:126-132` | In the bubble, rebuild only when this message is the active one or stops being it; wrap the waveform in a `RepaintBoundary`. Measure: rebuild count per second with 10 voice bubbles on screen during playback. | Low | High (code); cost not measured |
| QA-17 | DESIGN-GAP | S3 | Start-up waits that could be shorter. Before the first frame three independent awaits run one after another (logo asset, support directory, theme file). A signed-in cold start then needs a network round trip to AMEER (15 s timeout) before any SDK screen exists, so the cached conversation list cannot be shown while offline. Opening a conversation loads the first history page only after the session is created. | `apps/ameer-assistance-app/lib/main.dart:84-96`; `apps/ameer-assistance-app/lib/ameer/ameer_session_controller.dart:278`, `:301`; `features/chat/bloc/chat_bloc.dart:221`, `:249` | Run the three pre-frame awaits with `Future.wait`. Start the history page request in parallel with the session request. Showing cached content before the grant is a DECISION (auth area). Measure: `flutter run --profile --trace-startup` ×5 for time to first frame, and time from launch to an interactive list (the plan's T-M13-01, never measured). | Low for the first two | High (code); times not measured |
| QA-18 | DEBT | S3 | The post-call reconcile cannot be cancelled. Each ended call starts a loop of two delayed history fetches (0.5 s and 2.5 s later). A second call ended within that window starts another loop for the same conversation, so the same page is fetched up to four times; the fetches also run after the user left the chat. | `packages/star_sphere_sdk/lib/src/nexa.dart:216`, `:435-457`; `features/voice/nexa_voice_state.dart:321-324` | Keep one generation counter; a newer loop cancels the older one. Measure: request count for `GET …/messages` after two quick calls. | Low | Medium |
| QA-19 | DEBT | S3 | Performance has no regression guard. The only benchmark covers the reducer and asserts under 5000 µs per delta; it measures 4–9 µs, so it cannot catch a 100× regression. Nothing measures widget rebuilds, frame times or memory, and the plan's device rows T-M13-01…04 (start-up, scroll jank, 20-call memory, idle rebuilds) have never been run. | `packages/star_sphere_core/test/perf/streaming_benchmark_test.dart:39-51`; `docs/mobile/MOBILE_QA_MASTER_PLAN.md` M-13; `docs/mobile/ENGINEERING_QA_REPORT_2026-11-18.md` §7 | Tighten the guard to about 20× the measured value. Add one widget test that counts `NexaMessageBubble` builds for 100 deltas with 50 messages on screen (a fixed budget). Write `tool/perf.sh` for the four device rows. | Low | High |
| QA-20 | DEFECT | S3 | COR-06 from the 2026-11-18 report is still open: `refresh()` during an in-flight `loadMore()` clears the list and cursor, its own `loadMore()` returns at once because one is running, and the old page then lands in the cleared list with the old cursor. | `features/history/nexa_history.dart:439-447`, `:449-473` | Tag each load with a generation; drop a page from an older generation and run the refresh's load after it. Add the unit test the report names. | Low | Medium-high (read at the code; not reproduced) |
| QA-21 | DEBT | S3 | Some tests assert only that code does not throw. The chat fixture replay is one (QA-05). `large_text_test` checks `takeException()` is null at large text scale, which catches overflow errors but not clipped or hidden text. | `packages/star_sphere_core/test/contracts/event_contract_test.dart:158-162`; `packages/star_sphere_ui/test/components/large_text_test.dart:42`, `:79`, `:102` | In the fixture replay, also assert the parsed type and two fields per event. In the large-text tests, assert the key labels are found and within the screen. | Low | High |
| QA-22 | DEBT | S3 | During a call two timers poll WebRTC statistics: playback energy every 200 ms always, and the diagnostics sampler every 1 s plus a 250 ms state poll when diagnostics are on (QA builds). Cost on the phone is not measured. | `packages/star_sphere_realtime/lib/src/playback_monitor.dart:14`, `:42`; `packages/star_sphere_realtime/lib/src/livekit_stats_sampler.dart:46-48`, `:88-92` | Measure only: CPU of the app's UI and platform threads during a 2-minute call with and without diagnostics (`adb shell top -H`). Change nothing without numbers. | — | Medium |

## 4. Checked and fine

- Dispose pairing. A script compared created subscriptions, timers, controllers and listeners with their cancel /
  dispose / remove in every file of `star_sphere_sdk/lib/src`, `star_sphere_ui/lib/src` and the app. Every mismatch
  was read: all are released (`_ChatBodyState.dispose`, `ChatBloc.close`, `StarSphereClient.dispose`, the playback
  controller) or live for the whole process (`main.dart`). No leak found by reading.
- `ChatBloc.close` cancels the reconnect timer, voice upload timers and the stream; the transport cancels the HTTP
  request through a `CancelToken` when the subscription is cancelled.
- The reducer and state equality cost 4–9 µs per delta with up to 400 messages (benchmark run today).
- The message list is `ListView.separated` (lazy, each row in its own repaint boundary). The conversation lists use
  `ListView.builder`.
- Looping animations (typing dots, caret, skeleton pulse, capsule, orb) stop under reduced motion and are disposed;
  the orb paints inside a `RepaintBoundary`. No blur or `BackdropFilter` in scrolling content.
- Bounded stores: history cache (50 × 100), interaction snapshots (200 interactions, 50 conversations, read
  and written in an isolate), QA log (1 MB, one rotation). The unbounded `MemoryNexaDiagnostics` /
  `MemoryNexaLogger` are test helpers; production uses the no-op diagnostics.
- Silent `on Object {}` blocks (about 45 in the packages) were read: nearly all carry a stated reason (missing
  plugin, experimental API, cache-only state). The ones that hide a real failure are in QA-02 and QA-09.
- Voice-v1 fixtures: all 24 are hash-checked; errors, REST bodies and event streams are replayed.
  interaction/v1 fixtures and vectors are replayed. Arabic and English ARB files have the same 572 keys.
- Token lifecycle and sign-out have direct tests (refused token not re-sent, one renewal for concurrent 401s,
  wipe of history, pending calls, snapshots, temp files).
- Order dependence: three sdk files (63 tests) passed with `--test-randomize-ordering-seed=random`. Not checked for
  the other files.
- Polling: long-poll waits 25 s server-side under a 30 s receive timeout, and sleeps 750 ms only when the wait is
  zero. No client-side polling of chat state was found outside calls (QA-22).
- The 13 skips are all accounted for (table in §2). All files run today passed.

## 5. Still NOT TESTED or BLOCKED on a device (for the device pass)

All 2026-11-30 evidence is from one phone, the Nubia NX679J (Android 13). "Dev preview" and "stub" rows used sample
data and a local fake platform; they are listed separately because they prove the UI, not the live path.

| # | Area | Item | Status | Needs | Source |
|---|---|---|---|---|---|
| 1 | Devices | Anything on the Xiaomi 25010PN30G (the plan's primary phone, Android 16) or on iOS for the 2026-11-30 work | NOT TESTED | the phone | all 2026-11-30 READMEs; QA plan §1 |
| 2 | Voice | Voice panel on the current build. Passed on device at `a6b731f` (12:38); the panel and call-over-chat code changed after it (`5a2d204`, `6cc4c70`, `2dc6c2a`) | NOT TESTED since | a spoken AMEER call | design-audit, visual-fidelity |
| 3 | Voice | Call over chat: call pill, call results in the chat, "from the call" chips | NOT TESTED | a spoken AMEER call | interactions-final |
| 4 | Voice | Voice panel expanded (70 %) | local preview only | a spoken call | visual-fidelity row 5 |
| 5 | Voice | Intermittent uplink ICE failure on Wi-Fi "CTW" | ENV, open (CO-02) | repeat calls on that network | token-lifecycle |
| 6 | Interactions | Reviews (proposal) live: Sheet / Focus, arming hold, confirm, reject, revision, refused edit | dev preview only | AMEER sending proposals (ordering is off) | interactions-phase1 row 6, design-audit rows 6–11, 14–15, interactions-final rows 5–9 |
| 7 | Interactions | Confirm arming fill (1.5 s) | NOT captured (screen recording fails on the Nubia) | another phone or an external camera | interactions-final |
| 8 | Interactions | Offline banner with a review open (airplane mode), drag-to-resize, executing strip | NOT TESTED | airplane mode; a live review | interactions-final |
| 9 | Interactions | English LTR | dev preview only | language switch on a live chat | design-audit row 12 |
| 10 | Voice messages | Live end to end: upload, `user_message_transcribed`, agent reply, history playback | BLOCKED | gateway switch `NEXA_CHAT_VOICE_MESSAGES` (CO-03) | voice-messages |
| 11 | Voice messages | Upload ring, sent state, transcript, failed transcript, retry | stub only (recording and playback were real) | same switch | voice-messages rows 5–11 |
| 12 | Voice messages | Hold mode, slide to cancel, lock, near-limit auto-stop, permission-denied banner, offline queue, deleted audio, history restore | NOT TESTED | stub preview is enough for most | voice-messages |
| 13 | Auth | Refused Star Sphere token: renewed once, replacement refused, concurrent chat + voice 401s | unit and socket tests only | the platform cannot refuse on demand | token-lifecycle |
| 14 | Auth | Sign in as a different Google account (wipe between accounts) | NOT TESTED (CO-04) | a second account | token-lifecycle |
| 15 | Chat | Idle chat for 15 minutes, then send (QA-01) | NOT TESTED | time | this audit |
| 16 | Chat | Stalled network during a reply (QA-10), slow network during Stop and during "load older" (QA-03) | NOT TESTED | a network throttle or a weak-signal spot | this audit |
| 17 | Performance | Cold start to an interactive list ×5, chat scroll frame times with 200 messages, memory over 20 calls, idle call-page rebuilds (T-M13-01…04) | NOT MEASURED | profile build, DevTools | QA plan M-13; 2026-11-18 report §7 |
| 18 | Suites | `tool/e2e.sh` integration tests (chat journey, voice journey, device tools) | NOT RUN as of the 2026-11-18 report; no later evidence folder mentions a run | a phone and the reference gateway | 2026-11-18 report §5 |
| 19 | Older gaps still listed | TalkBack pass, permission revoked at run time, reboot, camera / gallery / location with real data, battery | NOT TESTED as of the 2026-11-18 report; the 2026-11-19…29 evidence folders were not re-read for these | — | 2026-11-18 report §13 |

## 6. Not checked

- `_ChatBody` has no `didUpdateWidget`: a host that swaps the `media`, `interactions`, `toolCalls` or `voice`
  object on a live view would leave listeners on the old one. No host in the repo does this; not confirmed as a leak.
- Tests with no `expect` at all were not searched for one by one.
- Response JSON is decoded on the main isolate by Dio's default transformer; page sizes are 20 conversations and one
  history page per request. Payload sizes and decode times were not measured.
- Line coverage was not re-run (last numbers: 2026-11-18 report §5; realtime was 11 %).
- Kotlin and Swift tests, audio DSP and visual fidelity are outside this audit.
