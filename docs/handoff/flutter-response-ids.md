<!-- Copied read-only from aistarsphere/NEXA-Backend@migration/star-sphere-agent:docs/handoff/flutter-response-ids.md (blob f1ff05d) on 2026-11-30. The backend copy is normative. -->

# Flutter SDK change list: reply identity (`response_id`) and replacement replies (D232)

Audience: the owner of the Star Sphere / Labeeb Flutter SDK (`LiveKitVoiceTransport`, voice event handling). The backend does
not modify the SDK. Everything here is **conditional on a capability**: when the agent does not advertise it, keep today's v1
behaviour exactly; nothing in this document applies then.

Normative server side: `docs/voice/event-contract.md` §4 and §4.1. Background: `docs/voice/VOICE_STATE_CONTRACT_V2.md` §3–§5,
`docs/voice/STATE_SYNC_CHECK.md` §4.

## 1. Why

One user turn (`turn_id`) can have more than one agent reply. The agent framework (LiveKit Agents) sometimes cancels a reply it
has started and generates a **replacement reply for the same user turn** (for example when a later transcript of the same
utterance supersedes the first one). Under the v1 rules the client ignores every event of a turn after its `interrupted`, so a
replacement reply (its tool calls, its cards, its text, its audio-started) cannot be shown. Production therefore publishes
NOTHING of a replacement reply today (D232, flag off). With the capability on, every reply has its own identity, the
`response_id`, and the server publishes the replacement reply in full under that new id.

## 2. Detecting the capability

* `agent_ready.capabilities.response_ids == true` (the same `capabilities` object is also in every `session_state`).
* Absent or `false` → v1: do none of the changes below (today's behaviour, unchanged).
* The value cannot change during a call. Read it once from `agent_ready` (or the first `session_state` after a reconnect if
  `agent_ready` was missed) and keep it for the call.

## 3. What the server guarantees with the capability

* Every reply-side event carries `response_id` (an opaque short string, the LiveKit SpeechHandle id; do not parse it): `assistant_thinking`,
  `assistant_audio_started`, `assistant_text`, `assistant_turn_ended` (except `reason: no_transcript`, which has no reply),
  `interrupted`, `model_busy`, `model_available`, `tool_call_requested|updated|progress|completed|failed`, `ui_presented`,
  `asset_created`, and `error` when `component` is `tts` or `llm` and the server knows the reply. It can be missing on a
  reply-side event when the server could not tell the reply; treat such an event with the v1 per-turn rule.
* User-side events (`user_speech_started`, `user_speech_ended`, `transcript`) and session events (`agent_ready`,
  `session_state`, `network_quality`, `quota_exceeded`, `session_ended`, `error` of stt/pipeline) never carry it.
* Per `response_id`: `assistant_thinking` < `assistant_audio_started` (≤ once) < `assistant_text`* < `assistant_turn_ended`
  (≤ once), ordered by `seq`. `interrupted(R)` is immediately followed by `assistant_turn_ended(R, reason: interrupted, same
  cancel_id)`. After `interrupted(R)` nothing else carries `R`; after a replacement reply's `assistant_turn_ended(R)` nothing
  carries `R`. For other replies `assistant_turn_ended(R)` is the last TURN-SCOPED event of `R` (v1 per-turn rule); in rare
  cases a turn-less `error` produced by `R` can still arrive after it: rule 2 below drops it.
* After `interrupted` for a turn, the server may publish a replacement reply for that turn: same `turn_id`, a different
  `response_id`, its full lifecycle as above (including tool calls and cards). If the replacement is interrupted in turn, it
  gets its own `interrupted` + `assistant_turn_ended(interrupted)` with a new `cancel_id`.
* A reply that is not a replacement is published exactly as in v1, plus `response_id`.
* Field names, event types, signing, `seq` rules, the resume RPC and the REST contract are unchanged.

## 4. SDK changes (only when `capabilities.response_ids == true`)

1. **Two sets per call**: `cancelledResponseIds` (add `R` on `interrupted` with `response_id: R`) and
   `finishedResponseIds` (add `R` on `assistant_turn_ended` with `response_id: R`, any reason). Bounded is fine (keep the
   last ~200 of each; ids are never reused).
2. **Drop rule**: after the usual `seq` dedupe/ordering (unchanged), drop any event whose `response_id` is in either set.
   Apply it BEFORE mapping the event to `VoiceEvent`s.
3. **Accept rule for replacement replies**: the v1 rule "ignore late events of an interrupted turn" becomes: for a
   reply-side event of turn *T* after *T*'s `interrupted`, ACCEPT it when it carries a `response_id` that is different from
   the interrupted one(s) and not in `finishedResponseIds`. Reply-side events of *T* WITHOUT a `response_id` after its
   `interrupted` keep the v1 rule (ignore). User-side events keep the per-turn v1 rules.
4. **State derivation per reply**: `assistant_thinking(R2)` after `assistant_turn_ended(R1, interrupted)` moves the UI back
   to `thinking`; `assistant_audio_started(R2)` to `ai_speaking`; `assistant_turn_ended(R2)` to `listening`. "At most once"
   checks (audio started, turn ended) are per `response_id`, not per `turn_id`.
5. **Tool cards and `ui_presented`/`asset_created` attach to their reply**: key pending tool cards by
   (`turn_id`, `response_id`, `tool_call_id`). On `interrupted(R)` close or re-read over HTTPS the pending cards of `R` only
   (STATE_SYNC_CHECK §4.5); cards of a replacement reply of the same turn stay open and complete normally.
6. **Captions**: `assistant_text` chunks (`index`, `final`) are assembled per `response_id`; text of a cancelled reply that
   was already shown can stay as "cut off", text arriving for it later is dropped by rule 2.
7. **Audio**: on `interrupted(R)` flush R's buffered/queued agent audio at once (the server stops publishing R's audio; the
   replacement's audio starts after `assistant_audio_started(R2)`). Do not flush on the replacement's
   `assistant_thinking`.
8. **Playback signal (optional, recommended)**: when `capabilities.client_signals.client_event` is advertised, send
   `playback` with `response_id` = the reply whose audio is playing (the latest `assistant_audio_started.response_id`), make
   the playback dedupe key include `response_id` (a new reply means a new `started`), and on `interrupted(R)` send
   `playback stopped` with `response_id: R` immediately (STATE_SYNC_CHECK §4 items 2–4). `response_id` stays optional on
   `playback`; the server accepts it with or without.
9. **Capability absent or false**: keep today's v1 behaviour exactly (per-turn ignore after `interrupted`, no sets, no
   `response_id` on `playback`).

## 5. Example: a replacement reply (synthetic ids, no real content)

Capability on. `R1 = speech_r1`, `R2 = speech_r2`, cancel ids `cx_1`. Only the relevant fields are shown.

| seq | type | turn_id | response_id | other fields | client action |
|---|---|---|---|---|---|
| 21 | `user_speech_started` | turn_7 | – | | user_speaking |
| 22 | `user_speech_ended` | turn_7 | – | | transcribing |
| 23 | `transcript` | turn_7 | – | `is_final: true` | show final |
| 24 | `assistant_thinking` | turn_7 | speech_r1 | | thinking |
| 25 | `tool_call_requested` | turn_7 | speech_r1 | `tool_call_id: tc_1` | open card (turn_7, R1, tc_1) |
| 26 | `interrupted` | turn_7 | speech_r1 | `cancel_id: cx_1`, `by_turn_id: null`, `audio_started: false` | cancel R1, flush R1 audio, close/re-read card tc_1 |
| 27 | `assistant_turn_ended` | turn_7 | speech_r1 | `reason: interrupted`, `cancel_id: cx_1` | R1 finished |
| 28 | `assistant_thinking` | turn_7 | speech_r2 | | **accept** (new id): thinking |
| 29 | `tool_call_requested` | turn_7 | speech_r2 | `tool_call_id: tc_2` | open card (turn_7, R2, tc_2) |
| 30 | `tool_call_completed` | turn_7 | speech_r2 | `tool_call_id: tc_2` | complete card |
| 31 | `ui_presented` | turn_7 | speech_r2 | `tool_call_id: tc_2`, `ui: {…}` | show card UI |
| 32 | `assistant_audio_started` | turn_7 | speech_r2 | | ai_speaking |
| 33 | `assistant_text` | turn_7 | speech_r2 | `index: 0`, `final: true` | caption |
| 34 | `assistant_turn_ended` | turn_7 | speech_r2 | `reason: completed` | listening |

The server never sends an event with `speech_r1` after seq 27 or with `speech_r2` after seq 34; if the client receives one
anyway (it should not), rule 2 drops it. Without the capability the same call publishes seq 21–27 only (no `response_id`
fields) and nothing of R2.

## 6. Rollout order

1. The SDK ships the changes above, gated on `capabilities.response_ids` (no behaviour change against today's servers,
   which do not advertise it).
2. Only after that SDK version is in the apps that call this platform, the platform operator sets
   `NEXA_VOICE_WIRE_RESPONSE_ID=1` on the voice worker (worker restart with zero live calls). SDK first is a REQUIREMENT:
   a client that does not know the capability would receive `response_id` (unknown keys are ignored; signatures cover the
   event as sent) AND replacement replies after an `interrupted`. A client that follows the v1 rule (ignore late events of
   an interrupted turn) ignores them, but whether every shipped SDK version implements that rule exactly is NOT verified
   against the SDK source by the backend; do not rely on it.
3. Rollback: unset the flag; the server returns to exact v1 behaviour (D232, verified identical to the pre-D229 wire output
   for the regeneration scenario).

## 7. How to test on the SDK side

Feed the sequence of §5 (with and without `capabilities.response_ids` in `agent_ready`) through the event pipeline:
with the capability, R2's card, text and turn end are applied and the state ends `listening`; without it, only seq 21–27
are applied. Add: an event carrying `speech_r1` after seq 27 is dropped; a second `assistant_audio_started` for
`speech_r2` is dropped; an `interrupted(speech_r2, cx_2)` + `assistant_turn_ended(speech_r2, interrupted, cx_2)` after seq
32 cancels R2 only.
