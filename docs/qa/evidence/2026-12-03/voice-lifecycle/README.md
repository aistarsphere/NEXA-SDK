# Voice lifecycle, location recovery and interaction sheets on a device (2026-12-02 / 03)

Device: Nubia NX679J (Android 13), QA account, production Star Sphere and AMEER Backend (restaurant provider in its test
environment). App: AMEER QA build. "Before" = the build from SDK `56f9375` (AMEER `71a9926`). "After" = AMEER
`app/voice-lifecycle` built against the local SDK branch `voice/integration` (`c0c67fe`) through a path override: **neither is
pushed**. Spoken requests were played from a Mac next to the phone. All traffic is real; no fixtures.

## Before (defects reproduced)
| # | Case | Observed |
|---|---|---|
| 1 | Location permission granted, location services off, request allowed | `tool.answered {ok:false, device_code: unavailable}` at once; the card then says "location services are off" with "Open settings" (`before-01`) |
| 2 | Location turned on in Android Settings, back to the app | nothing resumes; the card is unchanged and the assistant already said it could not get the location (`before-02`) |
| 3 | Android Back on the call page | the call ends (`voice.ended {reason: user}`, DELETE 200) and its list is closed as `session_ended` (screenshot not kept: it showed conversation text) |
| 4 | Force-stop during a call, relaunch, call at once | `POST /v1/sdk/voice/sessions` → 429 `rate_limited`, retry-after 30 (`before-04`); a create about 60 s later succeeded |
| 5 | A list during a call | limited to about half the screen (`before-05`) |

## After
| Test | Case | Result |
|---|---|---|
| E | Back on the call page during a live call | PASS: audio mode stays in-communication, no `voice.ended`; the chat shows the call control with the timer (`after-01`) |
| — | Floating control on the conversation list and in Settings | PASS: state, timer, mute, hang-up; the list's "New conversation" button sits above it (screenshots not kept: they showed conversation titles and the account; `after-01` shows the same control in the chat) |
| G | Tap the control | PASS: the same call opens (timer continues, no new `POST /voice/sessions`) |
| A | Permission granted, services off, Allow | PASS: `tool.location_state checking → servicesOff`, nothing answered, prompt "Turn on location services" with "Open location settings" / "Not now" (`after-04`) |
| C | Location turned on while the app stays in front | PASS: `tool.location_resumed` → `gettingFix` → `tool.answered ok:true` about 5 s later (`after-05` shows the call continuing after the answer) |
| C | "Open location settings" → Android `LocationSettingsActivity` → on → Back | PASS: resumed and answered `ok:true`; the call stayed live |
| J | Force-stop during a call, relaunch, call at once | PASS: `voice.remembered_sessions_ended {found:1, ended:1}` (DELETE 200) 3 s after launch, then create 201 and connected 14 s after the kill; no 429 |
| I | Task removed (the same as swiping the app away) during a call | PASS: `voice.ended {reason: task_removed}`, DELETE 200 within 1 s, the call service gone |
| K | New call after the previous one ended; interactions arrive | PASS (several times in this run) |
| — | List sheet in chat | PASS: reaches the conversation viewport under the header (`after-06`); `interaction.surface_shown {detent: sheet}` |
| — | List during a call, expanded | PASS: uses the space above the call controls, 6 rows instead of 3 (`after-07`) |
| M | Order review during a call | PASS: Confirm / Not now fully visible above the call controls (`after-08`) |
| F | Back from the call view with the review open | PASS: `interaction.surface_hidden {reason: navigation}`, nothing answered; the review is shown in the chat, still pending, with the call control on top marked "a request is waiting" and not covering the buttons (`after-09`) |
| — | Reject the review, hang up from the control | PASS: `rejected / user_rejected`; `voice.ended {reason: user}`, DELETE 200 |

| G | Re-entered through the control over Settings, left again, 90 s of silence | PASS: still in-communication; one `voice.created`, one `voice.local_track_published` for the whole call |
| — | A location request left unanswered while the call page is closed | PASS: the control shows "a request is waiting"; the platform expired the request at its 30 s deadline (`tool.call … expired`) |
| — | Back from the call page while the "turn on location" prompt waits, then re-enter | PASS: nothing answered, the prompt is still there |
| — | Hang up while the prompt waits | PASS: `tool.location_wait_ended {reason: session_ended}`, no `tool.answered` afterwards |
| H | Home for 36 s during a call, then return | PASS: in-communication, the call service in the foreground, the call view re-attached, no `voice.ended` |
| — | Back at the root (conversation list) with a live call | PASS: the app goes to the background like Home; the call continues; the activity is not finished |
| — | Back at the root without a call | PASS: backgrounded; process and activity kept |

## Not tested on the device
B (permission denied / permanently denied: needs `pm revoke`, which restarts the app), D (fix timeout), the notification's End
action, sign-out during a call, N as a timed sequence (list → detail → review happened, transitions were not measured),
L (stream reconnect), TalkBack, 200 % text, the keyboard with the floating control, iPhone.
One call in this run ended about 4.5 minutes in with no speech; the log for that moment was lost (the phone's buffer had
rotated), so the cause is not determined.

## Notes
- The location tool's platform deadline is 30 s (`deadline_seconds` in the contract); the round trip through Settings took
  about 8 s here. A slower user will hit the deadline: Engine question.
- `interaction.surface_shown` is also recorded with `surface: chat` while the call page covers the chat (the chat is mounted
  underneath). The record means "mounted", not "visible to the user", in that case.
