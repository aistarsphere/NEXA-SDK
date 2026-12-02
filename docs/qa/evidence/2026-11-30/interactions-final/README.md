# Dynamic Interactions — final device check (2026-11-30)

Nubia NX679J, AMEER `com.starsphere.ameer`, QA build (release mode, debug-signed for local testing only) of
`feature/dynamic-interactions` at `92e8bf9` (rows 1–4) and `f2f2701`/`21b6b5a` (rows 5–9). "devpreview" = developer-only
Interactions preview → Chat layout (SAMPLE data, local fake platform; AMEER sends no reviews today).

| # | Check | Result | Evidence |
|---|---|---|---|
| 1 | Sheet over chat + composer with scrim; local filter field (13 items) | PASS (live) | `01-sheet-with-local-filter.jpg` |
| 2 | Filter "zz" → "ما في شي يطابق «zz»"; Sheet above the keyboard | PASS (live) | `02-local-filter-empty-state.jpg` |
| 3 | Force-stop + relaunch: the list's chip comes back from the local snapshot store, "انتهت الجلسة" | PASS (live) | `03-after-restart-chip-from-snapshot.jpg` |
| 4 | Chip → read-only snapshot "انتهت الجلسة — للعرض فقط", no actions | PASS (live) | `04-read-only-snapshot-session-ended.jpg` |
| 5 | Focus covers the whole app screen (host app bar hidden), ⌄ app bar, pinned footer | PASS (devpreview) | `05-focus-full-screen-over-app-bar-devpreview.jpg` |
| 6 | Edited quantity: "معدّل: كان 2" pill; Confirm unavailable until applied | PASS (devpreview) | `06-edited-pill-unsent-devpreview.jpg` |
| 7 | Applied revision after the user's own edit: "تم تحديث المراجعة · راجع القيم الجديدة"; rev ≥ 2 → tap-only hint | PASS (devpreview) | `07-update-notice-after-own-edit-devpreview.jpg` |
| 8 | Confirm sending: spinner, Reject locked, ⌄ hidden (not dismissable) | PASS (devpreview) | `08-confirm-sending-locked-devpreview.jpg` |
| 9 | Succeeded "تم" then fold | PASS (devpreview) | `09-succeeded-fold-devpreview.jpg` |
| — | Confirm arming fill (1.5 s) | NOT captured: `screenrecord` writes 0-byte files on this device and screenshots are too slow; widget-tested |
| — | Call over chat (call pill, call results, "من المكالمة" chips), voice panel on this build | NOT TESTED on device (needs a spoken AMEER call) |
| — | Offline banner (airplane mode with a review open), drag-to-resize, executing strip | NOT TESTED on device; widget-tested |
