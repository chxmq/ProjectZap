# Project ZAP

Show your AI what's on screen and what you said.

**Team Snack Overflow** · Code Rush 24-hour hackathon, IGNITRON 2K26, GM University · Domain: AI for Education & Smart Learning

> Status: in development. The learning flow is written; full end-to-end testing is still pending.

## Carried over vs built at Code Rush
- **Carried over from our earlier ZAP app:** screen and audio capture, AI providers, the HUD, Ask, Live, Capture, history and settings, with its enterprise module removed and its folders regrouped. It arrived in commit `ac5d0f2` together with the first version of the learning flow.
- **Carried over from our earlier Waylo project** ([waylo-1/waylo-agent-client](https://github.com/waylo-1/waylo-agent-client), macOS client): the on-screen guide engine in `Sources/Zap/Guide/` (planning, the accessibility, OCR and vision target finder, click detection, the overlay, voice, and the notch panel).
- **Built at Code Rush:**
  - the learning flow (`Core/Study/`, `UI/Study/`, tests, demo);
  - Waylo's backend replaced by direct Gemini calls with its prompts (`Guide/ai/WayloAPIClient.swift`, `WayloPrompts.swift`) and memories kept on this Mac;
  - guidance that backs off as you learn a task (`Guide/guidance/LearnerProgress.swift`);
  - finished guides graded into spaced revision;
  - the engine wired into the HUD, menu and hotkeys.

## Problem
A learner stuck on anything on screen (an error, a sum, a diagram, a new app) has to retype or screenshot it before an AI tool can help, and often just gets the answer.

## Goal
Press a hotkey, say the doubt on any subject, see the relevant text highlighted on screen when there is some, get hints before answers, and revisit it later.

**Learn a task in any Mac app** (⌘⇧G, the HUD's Guide link, hold the right ⌘ key and speak, or the Study panel's "Learn a task"):
1. Zap plans the task against what is on screen. It boxes the control to use next, says the step aloud, and moves on when you click it or press the key.
2. If a control can't be found, it scrolls with you, asks Gemini to relabel or replan from a screenshot, or highlights the area and describes where to look.
3. **It helps less as you learn:**
   - runs 1–2: full spoken steps and the box;
   - runs 3–4: a short cue;
   - run 5 on: you try first, and the box appears only if you wait.
4. Finished tasks join the 1 → 3 → 7 day revision. "Practise it on screen" reruns one in try-first mode, and finishing without help counts as remembered.

Targets come from the app's accessibility tree and on-device OCR first, scored against the step's label. Gemini's box is used only above a confidence floor; otherwise Zap highlights the containing area and describes it.

Hotkeys: ⌘⇧; HUD · ⌘⇧A Ask · ⌘⇧L Live · ⌘⇧C Capture · ⌘⇧G Guide · ⌘⇧Space Study · hold right ⌘ to say a task · Esc stops a guide.

## Setup (macOS 14+, Xcode)
```bash
./scripts/setup-signing.sh   # once, keeps permissions across rebuilds
./scripts/build-app.sh
open build/Zap.app
```
Add your own Google Gemini API key in Settings. Debug builds (the default) store it unencrypted in a private file under `~/Library/Application Support/ZapDevKeys`; release builds use the Keychain. Screenshots and spoken doubts are sent to Google Gemini.

## Project layout
```
Sources/Zap/
  App/                 app entry point and coordinator
  Core/Study/          learning flow: capture, tutor, doubt log
  Guide/               on-screen guide engine (from Waylo): plan, find, point, verify, back off
  Core/Capture/        screen, audio and hotkeys
  Core/Intelligence/   AI providers, screen reading, voice, guide, automation
  Core/Pipeline/       context bundle
  Core/Persistence/    settings, history, Keychain
  Core/Notifications/  system notifications
  UI/Study/            study panel, highlight, revision
  UI/                  chat, guide, floating panels, capture, settings, onboarding, theme
Tests/ZapTests/        unit tests
scripts/               build, signing and icon scripts
assets/                brand artwork
demo/                  sample exercise with a bug
```

## Technologies
Swift, SwiftUI, AppKit, ScreenCaptureKit, Vision, Accessibility API, Speech, Gemini API.

## Team
- Yash Saraogi ([@chxmq](https://github.com/chxmq))
- Tallam Sri Sai Subramanyam ([@tallamSai](https://github.com/tallamSai))
