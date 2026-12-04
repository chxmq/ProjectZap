# Changelog

## 1.0.0 — unreleased

The first release, after the Code Rush hackathon build.

### Points more accurately
- The ring follows its target when the window moves or scrolls.
- Zap checks that nothing covers the target (a pop-up, a banner, another window) before pointing at it.
- On a Mac with more than one display, the ring appears on the right one.
- A step moves on only when you click the control it names, not on any click.

### Safer and cheaper
- After its plan, a guided task makes at most 20 AI calls, and at most 2 recovery tries per step, then hands over to you.
- Steps that delete, pay, send money or reset come with a warning that they may not be undoable.
- A password manager's screen is never sent to a cloud model. A local model still works there.
- A vague request gets one question first ("Which app?") instead of a guess.
- Zap never makes up words for you: when a step needs a message, name or password, it tells you what to type and you write it.
- Every AI call is logged on your Mac with its tokens and time. `scripts/zap_report.py` turns the log into cost and accuracy tables.

### Easier to use
- History keeps each task's steps and how the last run went, and each question's follow-up conversation.
- Hotkeys moved to ⌃⌥⌘ (⌃⌥⌘Space opens Zap), so they no longer clash with other apps' ⇧⌘ shortcuts. Custom hotkeys from earlier builds reset once.
- Hindi and Punjabi (beta): speak in your language and get steps back in it.
- Esc cancels a plan while Zap is still making it.
- Clear messages when you are offline, with a pointer to local models.
- Open Zap at login (Settings → Overlay).
- VoiceOver reads out each step.

### Under the hood
- Crash and hang reports from macOS (MetricKit) are saved on your Mac only, in `~/Library/Logs/Zap/diagnostics`.
- The app is signed with the hardened runtime.
- Updates through Sparkle, when the build has an update feed (Check for Updates… in the menu bar).
- Local models through Ollama work again: pick Ollama in Settings and Zap uses Ollama's own API.
