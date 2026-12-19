# interaction/v1 · `kind: question` — PROPOSED

> **Status: PROPOSED by the SDK.** The Engine has not published this kind. The SDK renders it only behind the
> capability token `interactions.question/1`, which the platform does not grant today. Everything below may change
> when the Engine publishes its own shape. Design: page 15 "Question interaction" (Glass + Pastel boards).

## Capability

- Token: `interactions.question/1`. The SDK requests it when `StarSphereInteractionsConfig.question` is on. It is
  on in the `draft9` preset and off by default.
- The SDK renders a question only when the session **granted** the token. If the token is not granted, the platform
  sends no question interaction. Its own text fallback stands: the question arrives once, as plain assistant text,
  with no card and no duplicate. The SDK does nothing in that case.
- The SDK never parses prose or JSON inside chat text to find a question.

## Document

The document is `interaction/v1`, delivered like every other kind (`interaction_presented`, `GET …/interactions`,
the answer route).

```json
{
  "schema": "interaction/v1",
  "kind": "question",
  "asker": {"kind": "assistant" | "tool", "name": LText?},
  "title": LText?,
  "questions": [
    {
      "id": "q_range",
      "label": LText?,
      "prompt": LText,
      "context": LText?,
      "required": true,
      "answer":
          {"type": "text", "placeholder": LText?, "max_length": 80}
        | {"type": "single", "options": [{"id": "large", "label": LText, "hint": LText?}]}
        | {"type": "multiple", "options": [...], "min": 0?, "max": 3?},
      "escape": {"id": "not_printed", "label": LText}?
    }
  ],
  "skippable": false
}
```

- **Caps.** At most 8 questions and 12 options per question. Further entries are dropped. Ids match
  `[A-Za-z0-9._:-]{1,64}`. They are opaque and never shown. A repeated question id makes the document unusable.
- **Unusable entries.** A question without `prompt`, or with an unknown `answer.type`, is dropped. So is a choice
  with no options. A document left with no question is unknown and is not rendered.
- **Defaults.** `required` defaults to true and `skippable` to false. The longest text answer is 1000 code points;
  `max_length` can lower it.
- **Asker.** When `asker.kind` is `assistant`, the card says «سؤال من <assistant>». The host supplies the assistant's
  name (its brand). When `asker.kind` is `tool`, the card says «سؤال من <asker.name>».
- **Escape.** An escape is shown only when the document carries one. The SDK never invents a choice and never
  guesses a value.

## Answers

Questions use the existing answer route, `POST /v1/sdk/sessions/{sid}/interactions/{iid}/answer`:

| Action | Body | When |
|---|---|---|
| `submit` | `{"action": "submit", "revision": n, "values": {...}}` | Sends the answers. Never an approval. |
| `cancel` | `{"action": "cancel", "revision": n}` | Skip. Only when `skippable` and listed in `answerable`. |

`values[questionId]` is:

- `text`: a string, trimmed.
- `single`: an option id.
- `multiple`: a list of option ids.
- the escape: `{"escape": "<escape id>"}`.

Unanswered optional questions are left out.

**Local checks before any request.** Issue codes are the same as for forms:

- `required` (a required question has no answer);
- `too_long` (over `max_length`);
- `not_an_option` (unknown option or escape id);
- `duplicate`;
- `too_few` / `too_many` (outside `min` / `max`);
- `invalid_type`;
- `unknown_field`.

**Refusals use the existing codes:**

- **422 `invalid_values` with `issues`.** The field is marked and the rest of the draft is kept. A choice issue
  (`not_an_option`, `option_disabled`, or the proposed `option_unavailable`) removes that option from the card and
  says «"X" is no longer available».
- **409 `stale_revision`.** The view is re-read and nothing is resent.
- **410 `interaction_expired`.** The card shows the expired state.
- **Network failure or timeout.** The draft is kept. A retry sends the same values for the same revision.

At most one answer per interaction is in flight. A second tap sends nothing.

## States

| Platform view | Card |
|---|---|
| `presented`, no outcome | Open card. Send is on only when every required question has an answer. |
| `outcome.submitted {values, at}` (state stays `presented`, like a standalone form) | Folds to one chip with the answer: «أجبت», or «بالصوت» when `approved_via == "voice"`. |
| `cancelled`, reason `user_cancelled` | «تم التخطي» |
| `cancelled`, any other reason; ended with the session | «أُلغي» |
| `expired` (or past `expires_at` on the device) | «انتهت المهلة» |
| `superseded` (a newer revision `supersedes` it) | Replaced in place. The new card says «تم تحديث السؤال…». The user's draft carries over for the questions and options the new revision still has. |

- **Recorded once.** A re-delivered presentation of the same revision never reopens a recorded answer.
- **Duplicates.** A duplicate event (same sequence) changes nothing.
- **Snapshots.** Restored history draws the resolved chip and never an open card.

## Typing the answer

While a question is open, the user can still chat. An ordinary message never answers it. After such a message, a
strip above the composer says «سؤال ينتظر جوابك · <label>».

Tapping the strip, or the card's hint «أو اكتب جوابك في المحادثة», ties the composer to the question. While it is
tied, the sent text answers the first unanswered **text** question. It goes through `submit`, together with whatever
is already selected on the card. It is not sent as a chat message. Tapping ✕ unties the composer.

A question with only choices cannot be answered by typing. The SDK never maps prose to an option id.

## Calls

A call uses the same model. Choices are numbered 1, 2, 3 so the user can say the number. The card changes only with
the platform's events: if a tap and a spoken answer race, the first one the platform accepts wins and the card
resolves once. A free-text question shows its input, because no member carries "what was heard" (see below).

## Open questions for the Engine

1. **Kind and token.** Will the kind be `question` and the token `interactions.question/1`, or will this be a
   variant of `form/2`?
2. **Accepted shape.** Is an accepted answer `outcome.submitted` with the state left `presented` (as for forms), or
   a terminal state?
3. **Skip.** Is a skip `cancelled` with `user_cancelled`? Should the document carry a line saying what will not
   happen because of the skip (design "Skipped")?
4. **Withdrawn options.** What is the code for an option that is no longer offered: `option_unavailable`,
   `option_disabled` or `not_an_option`?
5. **Voice.** Which member says an answer came by voice? (The SDK reads `approved_via == "voice"`.) Which member
   carries "what was heard" for a free-text answer in a call?
6. **Other devices.** Which member says an answer was given on another device ("من جهاز ثاني")? There is none today,
   so the SDK does not show it.
7. **Choices by text.** Should a typed answer to a choice-only question be resolved by the Engine (sent as free
   text), or stay a normal message as now?
8. **Chat-only tools.** Should questions from chat-only tools be filtered out of a call's tool session on the
   platform side?
9. **Unknown tokens.** Does the gateway ignore an unknown requested capability token? The SDK's `draft9` preset now
   requests `interactions.question/1`.

## Fixtures

The fixtures are synthetic: no real user, medical or merchant data. They live in
`packages/star_sphere_sdk/test/fixtures/interaction_question/` and are versioned
`interaction-question/0.1.0 (PROPOSED)`:

| File | Contents |
|---|---|
| `single_text_escape.json` | One text question from a tool, with an escape: a lab reference range. |
| `group_single_multiple.json` | A group of single choice, multiple choice and text: a restaurant order. |
| `alone_single.json` | The assistant asks before any tool. |
| `superseded_expired.json` | A revision replaced, then expired (events). |
| `duplicate_event.json` | The same presentation twice, the answer, then a re-delivery (events). |

### Dev fixture adapter (DEV ONLY / SIMULATED)

`StarSphereQuestionFixtures` shows a fixture card and answers it locally. It sends no request and stores nothing in
history. It works whatever the session negotiated, and does nothing unless `enabled` is true:

```dart
const StarSphereQuestionFixtures(enabled: kDebugMode)
    .present(client.interactions, StarSphereQuestionFixture.labRange);
```
