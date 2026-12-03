# Project ZAP

Show your AI what's on screen and what you said.

**Team Snack Overflow** · Code Rush 24-hour hackathon, IGNITRON 2K26, GM University · Domain: AI for Education & Smart Learning

> Status: in development. The learning flow is written; full end-to-end testing is still pending.

## Carried over vs built at Code Rush
- **Carried over:** our earlier macOS app (screen and audio capture, AI providers, voice, Live Guide, history, settings), with its enterprise module removed and its folders regrouped. It arrived in commit `ac5d0f2` ("feat: introduce ZAP Study…") together with the first version of the learning flow.
- **Built at Code Rush:** the learning flow (`Core/Study/`, `UI/Study/`, its wiring, tests and the demo), including **Learn a task** (`Core/Study/TaskGuide.swift`).

## Problem
A learner stuck on anything on screen (an error, a sum, a diagram, a new app) has to retype or screenshot it before an AI tool can help, and often just gets the answer.

## Goal
Press a hotkey, say the doubt on any subject, see the relevant text highlighted on screen when there is some, get hints before answers, and revisit it later.

**Learn a task** (switch at the top of the panel): say or type what you want to learn to do in any Mac app, such as "make a new folder and rename it".
1. Zap boxes the control to use next on the real screen and moves on by itself when you click it or press Return.
2. **Now you try:** do it again with no boxes. Hint gives the next step in words; pressing it again on the same step shows the box.
3. Finishing without the box counts as remembered. The task joins the 1 → 3 → 7 day revision, where Practise it on screen starts it again.

The model picks from on-screen text and controls whose positions Zap measured itself (OCR and Accessibility). Only for an unlabelled icon does it give its own box, which Zap snaps to the real control under it.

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
