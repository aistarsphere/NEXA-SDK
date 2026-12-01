# Chat-session persistence on a device (2026-12-01 UTC)

Device: Nubia NX679J (Android 13), QA account. App: AMEER QA build (debug-signed) with the per-account session store
(`aistarsphere/ameer` `app/session-store`, `9a28398`), SDK code of `88219e7`. Backend: production Star Sphere.
All of this is live platform traffic. Times are UTC. Session ids are given so the Engine owner can read status and
`end_reason` from the `sessions` table; no conversation content was captured.

| Step | Time | Client diagnostics | Requests to `/v1/sdk/sessions` |
|---|---|---|---|
| New conversation after install | 19:24:04 | `session.record_written`, `session.started` `ses_s6Wb9NIJCuPYBTRop-gsIg` | 1 `POST` 201 |
| One message | 19:24 | | none |
| Force-stop and relaunch, reopen the conversation, 6 times | 19:24:48 – 19:26:22 | each time `session.adopted` `ses_s6Wb9NIJCuPYBTRop-gsIg`, `last_sequence` 5, `chat.stream_subscribe after=5`; `expires_in_s` 3558 → 3463 | **none** (0 `POST`, 0 `DELETE`) |
| Message on the adopted session | 19:26 | messages `POST` 202 on `ses_s6Wb9NIJCuPYBTRop-gsIg`; the earlier message shown once | none |
| Back to the conversation list and reopen the same conversation, 10 times | 19:27 – 19:28 | 10 × (`session.ended`, `record_cleared`, `record_written`, `started`) | 10 `DELETE` 204, 10 `POST` 201, one after the other: never 2 open. First ended: `ses_s6Wb9NIJCuPYBTRop-gsIg`; last created: `ses_CcPjncY8XCzPpQN3IMkLIQ` |
| Chat → Settings → back, 10 times, then background and foreground | 19:28 – 19:29 | no session diagnostics | **none** |
| Message afterwards | 19:29 | messages `POST` 202 on `ses_CcPjncY8XCzPpQN3IMkLIQ` | none |
| New conversation | 19:29:28 | `session.ended` `ses_CcPjncY8XCzPpQN3IMkLIQ` reason `new_conversation`; `started` `ses_U1_DzlLgdTa8nCtBTk11qw` | 1 `DELETE` 204, 1 `POST` 201 |
| Sign-out | 19:29:42 | `session.ended` `ses_U1_DzlLgdTa8nCtBTk11qw` reason `signed_out`; `record_cleared` | 1 `DELETE` 204 |
| Sign-in (Google) | 19:30 | SDK initialised; no session until a chat is opened | none |

No 429 at any point. Expected on the platform after this run: 0 open sessions for the QA account; every session above
ended by the client (the Engine owner's `end_reason` should read `user_ended` for each).

Other ended sessions of the reopen loop, in order of their `DELETE`: `ses_6tG2aKlq41Z9kn-WKsA_zg`, `ses_AJ1SKI90Ncvmt1H52f2img`,
`ses_EhSfEO5JItZiVc1pNyz4dw`, `ses_IGRclp8_ZNHQtV7bwPNF1w`, `ses_NHuNoLaxTvpgQxFlUkDAnA`, `ses_YRBxQI5Xs51H5Eiiy2z7kA`,
`ses_cbbhVNS76RkmjVZFRs-dmA`, `ses_nEYLOg9YdpNPReRJrdzWaA`, `ses_nEqD0dleW7ai0tbDhQJR2w` (listed alphabetically; the log was read sorted).

## Notes
- The creation hash was stable across the six relaunches (no `session.adopt_failed`), so declared client tools did not
  change between launches on this device.
- Reopening the **same** conversation from the list ends its session and creates a new one. This is the SDK's existing
  in-process behaviour of `resumeConversation` (it leaves no orphan and never more than one session open). It was not
  changed here; keeping the session when the conversation is the same would be a separate, small improvement.
- Not done on the device: a hot restart in a debug build; an adopted session that the platform has already ended or
  expired (covered by the mock-server tests); account B after account A (one QA account on the phone; covered by tests);
  a voice call started first on an adopted session; the 429 recovery with a stored orphan (the limit was not hit).
