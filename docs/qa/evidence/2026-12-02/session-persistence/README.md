# Chat-session persistence on a device (2026-12-01 UTC)

Device: Nubia NX679J (Android 13), QA account. App: AMEER QA build (debug-signed) with the per-account session store.
The table below ran on a build made from the working trees that became `aistarsphere/ameer` `9a28398` and SDK `88219e7`
(built before those commits existed); the section "Second run" ran on a clean build from the pin (SDK `a852bb9`). Backend: production Star Sphere.
All of this is live platform traffic. Times are UTC. Session ids are given so the Engine owner can read status and
`end_reason` from the `sessions` table; no conversation content was captured.

| Step | Time | Client diagnostics | Requests to `/v1/sdk/sessions` |
|---|---|---|---|
| New conversation after install | 19:24:04 | `session.record_written`, `session.started` `ses_s6Wb9NIJCuPYBTRop-gsIg` | 1 `POST` 201 |
| One message | 19:24 | | none |
| Force-stop and relaunch, reopen the conversation, 6 times | 19:24:48 – 19:26:22 | each time `session.adopted` `ses_s6Wb9NIJCuPYBTRop-gsIg`, `last_sequence` 5, `chat.stream_subscribe after=5`; `expires_in_s` 3558 → 3463 | **none** (0 `POST`, 0 `DELETE`) |
| Message on the adopted session | 19:26 | messages `POST` 202 on `ses_s6Wb9NIJCuPYBTRop-gsIg`; the earlier message shown once | none |
| Back to the conversation list and reopen the same conversation, 10 times | 19:27 – 19:28 | 10 × (`session.ended`, `record_cleared`, `record_written`, `started`) | 10 `DELETE` 204 and 10 `POST` 201. The log was read sorted, so the order of each pair was not observed here; the platform's timestamps can confirm that no two were open together. First ended: `ses_s6Wb9NIJCuPYBTRop-gsIg`; last created: `ses_CcPjncY8XCzPpQN3IMkLIQ` |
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

## Second run: clean build from the pin (SDK `a852bb9`), 19:40 – 19:43 UTC
Session ids of this run are in the AMEER pull request (private repository), not here.

| Step | Result |
|---|---|
| New conversation, a search that presents a list, then force-stop and relaunch, reopen the conversation | `session.adopted` (same session, `last_sequence` 11), no `POST` / `DELETE`; grants restored (8 renderers); `chat.interactions_restored count=1`; no `chat.interaction_dropped`; the list is shown as restored with its controls |
| An action on the restored list ("Details", an `invoke`) | answer 200 on the adopted session; `invoked_status: succeeded` with the new interaction's id; the detail presented |
| Force-stop, relaunch, start a call from the home screen without opening the chat | the app starts a call in a **new** conversation, so the stored session (another conversation) is ended first: `session.orphan_ended`, `DELETE` 204, then one `POST` 201; `voice.created` names the new chat session; the call is granted the Draft 9 tokens; room connected; ended by the user (`DELETE` voice session 200) |

Not reached on the device: a call as the first use of an adopted session in the **same** conversation (the app's home call always
starts a new conversation). The code path for a chat session that is ended or expired when a call first uses it is covered by
mock tests added in `a852bb9` (`session_ended`, `session_expired`, besides `session_not_found`).

## Red before green
`red/red_unfixed_tree.txt`: the unfixed session manager against the limit-enforcing mock (a temporary test, not committed):
two sessions open after the second restart. `red/red_persistence_disabled.txt` and `red/red_limit_429.txt`: the committed
tests with the store disabled: a typed 429 at the sixth launch, and two open sessions after one restart.

## Questions for the Engine owner
- Does a chat session's `expires_at` slide with activity? The client treats the stored `expires_at` as fixed and does not
  `DELETE` a record that is already past it (it ends it only if a create is then refused with 429).
- Reopening the same conversation from the list ends and re-creates its session in-process (existing behaviour, visible as
  ten short sessions in the first run). Should the SDK keep the session in that case too?

## Notes
- The creation hash was stable across the six relaunches (no `session.adopt_failed`), so declared client tools did not
  change between launches on this device.
- Reopening the **same** conversation from the list ends its session and creates a new one. This is the SDK's existing
  in-process behaviour of `resumeConversation` (it leaves no orphan and never more than one session open). It was not
  changed here; keeping the session when the conversation is the same would be a separate, small improvement.
- Not done on the device: a hot restart in a debug build; an adopted session that the platform has already ended or
  expired (covered by the mock-server tests); account B after account A (one QA account on the phone; covered by tests);
  a voice call started first on an adopted session; the 429 recovery with a stored orphan (the limit was not hit).

## Third run: reopening the same conversation keeps its session (SDK `56f9375`), 21:10 – 21:28 UTC
| Step | Result |
|---|---|
| Open another conversation from the list (a different id) | one `DELETE` 204 and one `POST` 201, as before (conversation switching is unchanged) |
| Back to the list and reopen that same conversation, 9 times | 9 × `session.kept {reason: same_conversation}`; **no** `POST`, **no** `DELETE` |
| Messages after the reopens | each shown once; lists from an earlier call shown as history |
| Reopen with an open detail on screen | `session.kept`; no `chat.interaction_dropped`, no `chat.interactions_closed`; the detail still open, and its "Menu" action answered 200 on the kept session and presented the list |
| A pending review across a reopen | NOT TESTED on the device (the provider's restaurants were closed, so no order review could be produced); covered by `session_reopen_test.dart` (approve goes out once with the same revision and payload version) |

## Expiry semantics (read from the Engine source at `e33936f`, to be confirmed by the Engine owner)
No statement outside tests updates `sessions.expires_at` after the create (`chat.py` sets it once from `session_ttl_s`;
the only later updates to a session row are `last_sequence`, the language state and the end), and a maintenance sweep ends
sessions whose `expires_at` has passed. So the expiry is fixed, not sliding, which is what the client assumes. Expiry
recovery in the SDK was not changed.
