# Plan fixture changes

## 4 Dec 2026: after seeing the first run's results

These changes were made after the first eval run, so the earlier scores for these fixtures are not directly comparable. Each fix is for a fixture that was too strict. Real model misses were left as they were.

Two new scorer fields (`Tests/ZapTests/EvalTests.swift`, tested in `EvalScoringTests.swift`):

- `expectAlt`: other equally valid label routes. Recall is the best of `expect` and each alternative, scored per route and never mixed across routes.
- `clarifyOK`: a clarify reply passes, recorded as check `clarify-ok`. Use it only when the request lacks a person or app that the planner's own "ASK FIRST WHEN ONLY THE USER KNOWS" rule says to ask about. A plan still has to reach full recall.

| Fixture | Change | Why |
|---|---|---|
| safari-wikipedia-pdf | `expectAlt: [["file", "export as pdf", "save"]]` | Both models used Safari's File → Export as PDF…, which is a valid way to save the article as a PDF. |
| safari-youtube-speed | `expectAlt: [["settings", "playback speed", "1.5x"]]` | YouTube's menu item reads "1.5x". Matching is whole-word, so "1.5" did not match it. |
| gmail-attach | `clarifyOK: true` | "Send an email with a file attached" names no recipient, and ASK FIRST says to ask who. |
| settings-battery-percentage | Sidebar row `Control Centre` → `Menu Bar`; `expect` `["control centre", "show percentage"]` → `["menu bar", "battery options", "show percentage"]` | On current macOS (checked on 27.2, from the strings in System Settings' ControlCenterSettings extension), the pane is named "Menu Bar", and Show Percentage is in the "Battery Options…" sheet. The old path does not exist there. |

Left unchanged:

- finder-new-folder-sidebar. A drag step names the dragged item ("Taxes"), not the sidebar, and recall reads only what a step points at. A plan that only clicks the folder would match a drag alternative, so none was added.
- settings-caps-lock-escape, settings-night-shift-schedule, safari-bookmark, mail-reply-attach, and the clarify misses. These were real model misses.
