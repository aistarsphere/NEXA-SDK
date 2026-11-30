# Visual fidelity correction: Chat and Voice (2026-11-30)

Device: Nubia NX679J (`bf5c6761`), AMEER (`com.starsphere.ameer`), production Star Sphere + AMEER Backend.
QA build: release mode, debug-signed for local testing only, of `feature/dynamic-interactions` at `a6b731f`.
Design: canvas "Star Sphere SDK — Chat & Dynamic Interactions". Artboards compared: 02 Chat · Results in Peek, 02 Chat · Expanded results, 02 Chat · English LTR dark (selected state), 04 Voice · Results during a call, 06 Component library (InteractionItemRow, surface header, tokens).

| # | Screen | Before | After | Result |
|---|---|---|---|---|
| 1 | Chat Peek: two full rows, 56 px thumb, title + subtitle + one meta line (price, facts), 36 px tonal Select, full-width "عرض الكل" | `before-01-chat-peek.jpg` (second row clipped, stacked facts) | `after-01-chat-peek.jpg` | PASS on device |
| 2 | Chat Sheet: dense uniform rows (one-line title), five rows on screen, history visible on top | `before-02-chat-sheet.jpg` (rows ~160 px, facts and price on separate lines, two-line descriptions) | `after-02-chat-sheet.jpg` | PASS on device |
| 3 | Select: answer 200; the pressed row shows progress, the other actions lock; the surface folds into the chip after the hold | — | `after-03-select-sending-locked.jpg` | PASS on device (the 600 ms green "✓ تم الاختيار" frame was not captured) |
| 4 | Voice: panel docked directly above the call controls, inset and rounded; numbered rows, 44 px thumb, no Select buttons; meta "… · للعرض فقط"; say-the-number hint; compact state area | `before-03-voice-panel.jpg` (panel at the top of the call screen, greyed Select buttons) | `after-04-voice-panel.jpg` (device, 12:38, a 50-item AMEER menu list during a live call); local render `preview-04-voice-panel-local.jpg` | PASS on device: captions above, panel above the controls, numbered read-only rows, "50 نتيجة · للعرض فقط", hint line, controls unobstructed |
| 5 | Voice expanded (70 %): header and rows visible, controls stay | — | `preview-05-voice-expanded-local.jpg` | Local preview only |
| 6 | Light theme Peek | — | `preview-06-peek-light-local.jpg` | Local preview only (▢ boxes are the button font missing in the test renderer) |

Known gaps (contract, not SDK): no structured availability (unavailable rows cannot be dimmed with a reason); facts carry no icon, so they show as "label value"; no sections / filters / paging for the Sheet's filter chips.
