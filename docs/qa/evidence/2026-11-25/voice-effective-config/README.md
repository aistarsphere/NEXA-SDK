# Voice effective configuration: device check (Nubia NX679J, debug build, production gateway)

The backend deployed `GET /v1/sdk/voice/sessions/{id}/config` on 2026-11-25. Times below are UTC.

| # | Check | Result | Evidence |
|---|---|---|---|
| 1 | GET for a call made before the deploy | 404 `voice_session_not_found` (before the deploy it was `not_found`: no route) | direct GET |
| 2 | Call `vs_BTSZvdJsrwOCV-kWFXLnZA` (20:58): app build `ef198bc` | GET `…/config` 200 at +8 s (the 5 s re-read). Every value matched the server's answer except the configuration name: shown as Unknown, because the server sends `profile_name`. The read time was reordered in Arabic. | app log; server JSON |
| 3 | Fix `2e1fbca`, call `vs_tjtZHyWsw91Asu3w_bxU7Q` (21:04) | **PASS**: session; Platform default · version 28; openrouter · deepgram/nova-3; openrouter · anthropic/claude-haiku-5.5; openrouter · google/gemini-3.1-flash-tts-preview; voice Leda; hush · active; read time 2026-11-25 21:04:24 UTC | `settings_voice_config_ar.png` |
| 4 | "Read again" after the call ended | **PASS**: GET 200 | app log 21:05:15 |
| 5 | Values cleared when a new call starts | unit-tested only | `voice_controller_test.dart` |

Not checked on a device: `tts.voice` null (platform-default voice), which shows "Unknown" in the widget test. iOS: not run.
