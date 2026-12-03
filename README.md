# Project ZAP

Show your AI what's on screen and what you said.

**Team Snack Overflow** · Code Rush 24-hour hackathon, IGNITRON 2K26, GM University · Domain: AI for Education & Smart Learning

> Status: in development. The ZAP Study flow is written; full end-to-end testing is still pending.

## Carried over vs built at Code Rush
- **Carried over:** the commits titled "chore(base): port ... from ZAP" bring in our earlier macOS app, with its enterprise module removed and its folders regrouped.
- **Built at Code Rush:** ZAP Study (`Core/Study/`, `UI/Study/`, its wiring, tests and the demo).

## Problem
A student stuck on an error or a question has to retype or screenshot everything before an AI tool can help, and often just gets the answer.

## Goal
Press a hotkey, say the doubt, see the problem line highlighted on screen, get hints before solutions, and revisit mistakes later.

## Setup (macOS 14+, Xcode)
```bash
./scripts/setup-signing.sh   # once, keeps permissions across rebuilds
./scripts/build-app.sh
open build/Zap.app
```
Add your own Google Gemini API key in Settings. Screenshots and spoken doubts are sent to Google Gemini.

## Project layout
```
Sources/Zap/
  App/                 app entry point and coordinator
  Core/Study/          ZAP Study: capture, tutor, doubt log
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
