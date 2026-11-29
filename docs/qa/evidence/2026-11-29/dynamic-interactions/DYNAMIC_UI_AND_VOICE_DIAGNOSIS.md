# Diagnosis: missing Dynamic UI for browsing results, slow Voice (2026-11-29, Nubia NX679J)

Builds `9dc0fa9` → `4a51ade` (adds shape-only diagnostics: result member names, presented UI documents). Application
`app_ITLwCcHMGEt1n5Q-uXnjHg`; identity/token flow unchanged and correct (grant → SDK init → 2xx, no
`application_mismatch`). Evidence: SDK diagnostics in logcat; no tokens, no message text, no coordinates.

## 1. Capability negotiation
`granted_tokens: interactions, interactions.cards/1, interactions.form/1, interactions.proposal/1, textChat,
toolCalling`; `chat.interactions_session {granted:true, renderers:3}`. Not granted: `richResults`, `liveVoice`.

## 2. What tool results actually contain (the root cause)
| Tool (owner) | `result` members | Renderable? | Rendered |
|---|---|---|---|
| `food.search_restaurants` (AMEER provider) | `data` | no | tool chip only ("أداة المساعد · تم") |
| `food.search_meals` (AMEER provider) | `data` | no | tool chip only |
| `food.menu` (AMEER provider) | `data` (earlier runs) | no | tool chip only |
| `news.iraq` (platform managed) | `data, ui` (nexa.ui/1) | yes | `ui.presented` → "Latest news" cards with Open — PASS |
| `device.location.get_current` (client) | `accuracy_m, latitude, longitude, …` | n/a | location card |

No `interaction_presented` / `interaction_updated` event arrived in any chat or voice session. The SDK renders every
document it receives (nexa.ui/1 inline and in the call companion; interaction/v1 cards/list/grid/carousel inline);
AMEER's restaurant tools return data for the model only. Per tool-provider/v1 §14.7 / handoff §3.5, a provider adds an
interaction/v1 `cards` document as `result.interaction` (or a nexa.ui/1 `ui`) to make browsing results visible.
Rendering raw `data` heuristically in the SDK would break the contract ("the model reads data, not the cards") and
the generic-SDK rule, so it is not done.

## 3. "Thinking" state (client)
- Voice: `transcribing → thinking` on `VoiceTranscriptFinal` (server STT final) or `assistant_thinking`;
  `thinking → aiSpeaking` on `assistant_audio_started` (first TTS audio). It does not wait for tool completion or
  TTS end; tool activity switches the orb to its tool mode. Correct.
- Chat: typing indicator from `assistant_message_started` until `assistant_message_completed/failed`. Every reply had
  `deltas: 0` (no `assistant_text_delta` streamed): the whole text arrives at completion — upstream.

## 4. Voice timeline (call `vs_7EEaspz0mHli1ULoAqJkaQ`, 10 turns, seconds after the server's `user_speech_ended`)
| Turn | STT final | tool requested → done | first audio | full text | end |
|---|---|---|---|---|---|
| 1 | +7.5 | — | — | — | interrupted (+12.7) |
| 2 | +2.3 | — | — | — | interrupted (+8.1) |
| 3 | +2.4 | — | — | — | interrupted (+6.0) |
| 4 | +2.2 | — | +13.2 | +20.5 | completed |
| 5 | +2.3 | +8.2 → +8.2 | +14.1 | +41.9 | completed |
| 6 | +2.4 | — | — | — | interrupted (+4.0) |
| 7 | +0.6 | — | — | — | interrupted (+2.5) |
| 8 | +2.1 | +6.7 → +6.8 (1 failed) | +25.5 | +46.2 | completed |
| 9 | +2.2 | — | — | — | failed `llm_error` (+10.8) |
| 10 | +1.9 | +10.2 → +10.3 (failed ×2) | +18.6 | +34.3 | completed |

- STT ≈ 2 s; tools ≈ 30 ms; **LLM + TTS to first audio 11–23 s** (server).
- 5/10 turns `interrupted` with `audio_started:false`: the server ended the user's turn at a short pause, started a
  reply, then cancelled it when the user continued — server end-of-turn (VAD) is too eager for these utterances.
  Not echo (no audio had started).
- `assistant_text` arrives once, final, at the end of speech: no text can be shown while the assistant speaks.
- 2 turns `llm_error` (recoverable).

## 5. Audio capture (client-visible)
LiveKit/WebRTC (Opus), microphone published continuously; no client VAD or endpointing (the server emits
`user_speech_started/ended`). Nubia processing: platform AEC + NS, software AGC + HPF (`voice.audio_processing_state`),
speaker route in communication mode. Client adds no buffering beyond WebRTC.

## 6. Location for "near me"
`device.location.get_current` (client tool) → approval card → user Allow (22:47:03) → Android permission dialog,
user allowed (22:47:04) → fix → result `latitude, longitude, accuracy_m` posted (22:47:05) →
`food.search_restaurants` (22:47:07) → nearby restaurants with distances. Nothing requested or sent before both
approvals. PASS.

## 7. Defects and ownership
| # | Finding | Owner | Status |
|---|---|---|---|
| 1 | Reply failing before any text was invisible | SDK | FIXED `9dc0fa9` (test + device) |
| 2 | Restaurant results carry no `interaction` cards / `ui` | AMEER Backend (provider results) | open |
| 3 | No interaction events at all (no cards, no proposals) | AMEER Backend (cards; `food.account` fails → no order proposal) | open |
| 4 | Chat replies not streamed (`deltas:0`) | Platform | open |
| 5 | Voice: 11–23 s to first audio; text only at end | Platform (LLM/TTS) | open |
| 6 | Voice: eager end-of-turn → 50 % turns interrupted | Platform (voice worker VAD/endpointing) | open |
| 7 | `tool_decision_invalid`, `inference_unavailable`, `llm_error` after tools | Platform | open |
| 8 | `GET /tools` omits the application's provider tools (no display names → generic chip) | Platform | open |
| 9 | `food.account`, some `food.menu` / `food.search_meals` calls fail | AMEER Backend | open |

## 8. What appears once upstream sends it (already implemented in the SDK, no AMEER code in the SDK)
- Chat: interaction/v1 `cards` (`list` / `grid` / `carousel`, items with image, title, subtitle, price, badges, facts,
  actions) render inline under the tool call; nexa.ui/1 documents render inline.
- Voice: nexa.ui/1 documents relayed in the call render in the call companion while the assistant speaks; the voice
  phone session has no interaction/v1 renderer (platform: relayed fallback card for proposals only).
